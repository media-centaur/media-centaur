defmodule MediaCentaur.Watcher do
  use Boundary,
    # `Supervisor.set_enabled/1` persists the start flag (`Settings.Services`).
    deps: [
      MediaCentaur.FlagSupervisor,
      MediaCentaur.Library,
      MediaCentaur.Settings,
      MediaCentaur.Subtitles
    ],
    # `IgnoreRules` is exported because "is this path library content?"
    # is asked outside this subsystem too: Settings validates a new rule
    # against the same matcher rather than re-deriving path matching in
    # the web layer.
    exports: [IgnoreRules, Rescan, Supervisor, VideoFile]

  @moduledoc """
  Per-directory inotify GenServer plus the watcher subsystem's module-level
  public functions.

  This module wears two hats:

  - **GenServer:** one process per watched directory, registered in
    `MediaCentaur.Watcher.Registry`. Started by `MediaCentaur.Watcher.Supervisor`.
    Per-pid functions (`status/1`, `dir/1`, `scan/1`) are mostly internal —
    callers go through the supervisor's aggregate APIs (`statuses/0`, `scan/0`).

  - **Module-level facade:** stateless entry points that don't need a pid:

      MediaCentaur.Watcher.validate_dir(entry, existing)
      MediaCentaur.Watcher.record_seen(attrs)

    Aggregate operations (subscribe, statuses, running?, set_enabled, suspend)
    live on `MediaCentaur.Watcher.Supervisor` — the supervisor module is the
    operational facade for "do this across every running watcher"; the set
    of running watchers follows the configured media dirs through
    `Watcher.Dirs.Controller`.

  ## Event-driven pipeline integration

  Instead of creating database records, the watcher broadcasts PubSub events
  to `MediaCentaur.Topics.pipeline_input()`. The Pipeline Producer subscribes
  to this topic and converts events into Payloads for Broadway processing.

  - `detect_file/2` broadcasts `{:file_detected, %{path, media_dir}}`
  - scans read existing WatchedFile file_paths to skip already-processed files

  ## Sidecar subtitles

  A subtitle file beside a video is not library content, but it changes
  what a linked file's track records should say, and it can arrive long
  after the import. An event on a sidecar path (created, modified,
  deleted) buffers its directory; after a quiet second the buffered
  directories go to `Library.Sidecars.refresh_directories/1`. No
  size-stability poll: a record holds the sidecar's name and language,
  never its content. Every scan ends with
  `Library.Sidecars.refresh_media_dir/1`, which covers what happened
  while nothing was watching.

  ## Internal helpers

  Pure modules pulled out of this GenServer to keep the file focused on
  inotify-event routing and lifecycle management:

  - `Watcher.DeletionBuffer` — debouncing buffer for deleted-path events
  - `Watcher.Walk` — recursive directory walk with FS adapter
  - `Watcher.MountStatus` — health-check decision logic
  - `Watcher.IgnoreRules` — the single "is this path library content?"
    predicate, shared by the inotify event filter, the scan and
    `Watcher.Rescan.rescan_unlinked/0`
  - `Watcher.VideoFile` — canonical video extension list and predicate

  ## Mount Resilience

  Media directories may reside on removable drives, NAS shares, or external
  mounts. The watcher handles transient mount failures:

  - **Unmount detection:** inotify fires `IN_UNMOUNT` when a watched filesystem
    is ejected. The watcher transitions to `:unavailable` and stops forwarding events.
  - **Health check re-watch:** a periodic check (every 30s) detects when the
    directory becomes accessible again and re-initialises the file system watcher.

  ## State Lifecycle

      :initializing → :watching → :unavailable → :watching
  """
  use GenServer
  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Settings.Config

  alias MediaCentaur.Library
  alias MediaCentaur.Library.FilePresence
  alias MediaCentaur.Library.WatchedFile
  alias MediaCentaur.Platform.WatcherEvents
  alias MediaCentaur.Watcher.DeletionBuffer
  alias MediaCentaur.Watcher.IgnoreRules
  alias MediaCentaur.Watcher.MountStatus
  alias MediaCentaur.Watcher.Walk

  @size_stability_interval 5_000
  @size_stability_checks 2
  @deletion_debounce_ms 3_000
  @sidecar_debounce_ms 1_000
  defstruct [
    :dir,
    :watcher_pid,
    :deletion_timer,
    :device_id,
    state: :initializing,
    unavailable_reason: nil,
    was_unavailable: false,
    pending_files: %{},
    deletion_buffer: %DeletionBuffer{},
    # Directories with a sidecar event since the last flush, and the
    # sliding-window timer that flushes them.
    sidecar_dirs: MapSet.new(),
    sidecar_timer: nil,
    # Built in `init/1` and refreshed on a config broadcast; cached here
    # purely to keep a config read off the inotify event path.
    ignore_rules: nil
  ]

  def start_link(dir) do
    GenServer.start_link(__MODULE__, dir, name: {:via, Registry, {MediaCentaur.Watcher.Registry, dir}})
  end

  def status(pid), do: GenServer.call(pid, :status)

  @doc """
  Returns a per-dir status detail used by the Status page's watcher activity
  narrative: the current state, the failure cause when `:unavailable`, and the
  live in-flight counts (files in the size-stability poll, deletions buffered
  for the debounce flush).
  """
  @spec status_detail(pid()) :: %{
          state: atom(),
          reason: atom() | nil,
          settling_count: non_neg_integer(),
          pending_deletions: non_neg_integer()
        }
  def status_detail(pid), do: GenServer.call(pid, :status_detail)

  @doc """
  Walks the watched directory recursively, detects video files not yet tracked.
  Returns `{:ok, count}` where count is the number of newly detected files.
  """
  def scan(pid), do: GenServer.call(pid, :scan, 60_000)

  @doc """
  Validates a media-directory form entry against all 11 rules. Returns
  `%{errors: [...], warnings: [...], preview: nil | %{...}}`.

  Thin facade over `MediaCentaur.Watcher.DirValidator` — binds the production
  filesystem adapter so callers don't need to reach into Watcher internals.
  """
  @spec validate_dir(map(), [map()]) :: map()
  def validate_dir(entry, existing_entries) do
    MediaCentaur.Watcher.DirValidator.validate(
      entry,
      existing_entries,
      MediaCentaur.Watcher.DirValidator.real_fs()
    )
  end

  @doc """
  Every library-content file at `path` or under it, as a scan of its media
  directory admits them (`Watcher.Walk`, `IgnoreRules`). `[]` for a path
  outside the media directories or not on disk.

  Read from the disk, not from `Library.FilePresence`: a file is stamped
  only once its size has settled, so the stamps lag what a finished download
  has put there.
  """
  @spec content_files(String.t()) :: [String.t()]
  def content_files(path) when is_binary(path) do
    case Enum.find(Config.get(:media_dirs) || [], &(path == &1 or String.starts_with?(path, &1 <> "/"))) do
      nil ->
        []

      media_dir ->
        rules = IgnoreRules.load(media_dir)

        if File.dir?(path),
          do: Walk.walk(path, rules),
          else: Enum.filter([path], &(File.regular?(&1) and IgnoreRules.library_content?(&1, rules)))
    end
  end

  @doc """
  Records a file as seen by the watcher AND linked to a library entity.
  Used by the showcase seeder and any future caller that needs the
  presence stamp + library link written atomically.

  `attrs` must include `file_path`, `media_dir`, and `playable_item_id`
  (Library Schema v2 Phase 2 Task B — formerly one of the per-type FK
  columns `movie_id` / `tv_series_id` / `movie_series_id` /
  `video_object_id`).

  After campaign Phase 7 there is no longer a parallel `watcher_files`
  row to coordinate with — `Library.Files.link/1` auto-stamps a
  `Library.FilePresence` row via the Phase-3 FK so the transaction
  wrapper is no longer load-bearing for cross-table consistency.
  """
  @spec record_seen(map()) :: {:ok, %WatchedFile{}} | {:error, term()}
  def record_seen(%{file_path: _file_path, media_dir: _media_dir} = attrs) do
    Library.Files.link(attrs)
  end

  @impl true
  def init(dir) do
    Process.flag(:trap_exit, true)
    send(self(), :start_watching)
    :ok = Config.subscribe()

    {:ok, %__MODULE__{dir: dir, ignore_rules: IgnoreRules.load(dir)}}
  end

  @impl true
  def handle_call(:status, _from, state), do: {:reply, state.state, state}

  def handle_call(:status_detail, _from, state) do
    detail = %{
      state: state.state,
      reason: state.unavailable_reason,
      settling_count: map_size(state.pending_files),
      pending_deletions: deletion_count(state)
    }

    {:reply, detail, state}
  end

  def handle_call(:__stop_backend_for_test__, _from, %{watcher_pid: pid} = state) when is_pid(pid) do
    Process.exit(pid, :kill)
    {:reply, :ok, state}
  end

  def handle_call(:scan, from, state) do
    dir = state.dir
    rules = state.ignore_rules

    Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fn ->
      count = scan_directory(dir, rules)
      GenServer.reply(from, {:ok, count})
    end)

    {:noreply, state}
  end

  @impl true
  def handle_info(:start_watching, state) do
    state = teardown_file_system(state)

    case FileSystem.start_link(dirs: [state.dir], recursive: true) do
      {:ok, pid} ->
        start_or_recover(state, pid)

      {:error, reason} ->
        Log.warning(
          :watcher,
          "could not start file_system watcher for #{state.dir}: #{inspect(reason)}"
        )

        schedule_health_check(nil)
        broadcast_state(state.dir, :unavailable)
        {:noreply, mark_unavailable(state, :backend_error)}

      :ignore ->
        Log.warning(:watcher, "watcher unavailable — inotify-tools missing?")
        schedule_health_check(nil)
        broadcast_state(state.dir, :unavailable)
        {:noreply, mark_unavailable(state, :inotify_missing)}
    end
  end

  def handle_info({:file_event, _pid, {path, events}}, state) do
    # Translate backend-specific event atoms (inotify on Linux, FSEvents
    # on macOS) into the Watcher's domain vocabulary. Without this,
    # macOS deletes (`:removed`) and unmounts (`:unmount`) would slip
    # past the pattern-match below and silently lose state.
    domain_events = WatcherEvents.normalize(events)

    cond do
      :unmounted in domain_events ->
        Log.warning(:watcher, "directory unmounted — #{state.dir}")
        broadcast_state(state.dir, :unavailable)
        {:noreply, mark_unavailable(state, :unmounted)}

      :scan_required in domain_events ->
        # FSEvents advisory signals (dropped events, event-ID rollover,
        # atomic renames) collapse to this — directory-level "go look"
        # that bypasses the per-path interesting? filter.
        Log.info(:watcher, "rescan-required signal — scheduling auto-scan for #{state.dir}")
        send(self(), {:auto_scan, recovery: false})
        {:noreply, state}

      sidecar_change?(path, domain_events, state) ->
        {:noreply, buffer_sidecar_change(state, Path.dirname(path))}

      not interesting?(path, state) ->
        {:noreply, state}

      :created in domain_events or :modified in domain_events ->
        Log.info(:watcher, "detected file event — #{Path.basename(path)}, checking size")
        send(self(), {:check_size, path, nil, 0})
        {:noreply, track_settling(state, path)}

      :deleted in domain_events ->
        {:noreply, buffer_deletion(state, path)}

      true ->
        {:noreply, state}
    end
  end

  # The backend ended (`:stop`) or died (a trapped `EXIT` from the linked
  # `FileSystem` process): no event will arrive again, so the directory is
  # unavailable until the fast health check finds it accessible and re-runs
  # `:start_watching`. A `:stop` is followed by the `EXIT`, which then finds
  # no backend pid to match and is ignored below.
  def handle_info({:file_event, _pid, :stop}, state), do: {:noreply, backend_gone(state, :stop)}

  def handle_info({:EXIT, pid, reason}, %{watcher_pid: pid} = state),
    do: {:noreply, backend_gone(state, reason)}

  def handle_info({:EXIT, _other, _reason}, state), do: {:noreply, state}

  def handle_info({:check_size, path, last_size, count}, state) do
    case File.stat(path) do
      {:ok, %{size: size}} when size == last_size and count >= @size_stability_checks - 1 ->
        Log.info(:watcher, "size stabilized — #{Path.basename(path)}")
        # Live single-file detection: pass the stabilised size straight
        # through (already statted here). Relink-on-move runs on the scan
        # path, not this live path — a bulk move surfaces via the startup
        # scan when the media dir changes.
        detect_file(path, state.dir, size)
        {:noreply, untrack_settling(state, path)}

      {:ok, %{size: size}} ->
        Process.send_after(self(), {:check_size, path, size, count + 1}, @size_stability_interval)
        {:noreply, state}

      {:error, _} ->
        {:noreply, untrack_settling(state, path)}
    end
  end

  def handle_info(:health_check, state) do
    current_device_id = read_device_id(state.dir)

    case MountStatus.action(state.state, state.device_id, current_device_id) do
      :keep_watching ->
        schedule_health_check(state.device_id)
        {:noreply, state}

      :keep_unavailable ->
        schedule_health_check(nil)
        {:noreply, state}

      :reinit_restored ->
        Log.info(:watcher, "directory restored — re-watching #{state.dir}")
        send(self(), :start_watching)
        {:noreply, %{state | state: :initializing}}

      :reinit_remount ->
        Log.info(:watcher, "device id changed — remount detected, re-watching #{state.dir}")
        send(self(), :start_watching)
        {:noreply, %{state | state: :initializing, was_unavailable: true}}

      :transition_unavailable ->
        Log.warning(:watcher, "directory inaccessible — #{state.dir}")
        broadcast_state(state.dir, :unavailable)
        schedule_health_check(nil)
        {:noreply, mark_unavailable(state, :inaccessible)}
    end
  end

  def handle_info({:auto_scan, opts}, state) do
    dir = state.dir
    rules = state.ignore_rules

    Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fn ->
      scan_directory(dir, rules, opts)
    end)

    {:noreply, state}
  end

  def handle_info(:auto_scan, state) do
    send(self(), {:auto_scan, recovery: false})
    {:noreply, state}
  end

  def handle_info({:config_updated, key, _value}, state) when key in [:exclude_dirs, :skip_dirs] do
    state = %{state | ignore_rules: IgnoreRules.load(state.dir)}
    rules = state.ignore_rules

    Log.info(
      :watcher,
      "ignore rules refreshed — #{length(rules.path_rules)} path, " <>
        "#{length(rules.name_rules)} name (#{state.dir})"
    )

    {:noreply, state}
  end

  def handle_info({:config_updated, _key, _value}, state), do: {:noreply, state}

  def handle_info(:flush_deletions, state) do
    flush_deletions(state, "flushed #{deletion_count(state)} deletion events")
    {:noreply, %{state | deletion_buffer: DeletionBuffer.new(), deletion_timer: nil}}
  end

  def handle_info(:flush_sidecar_changes, state) do
    directories = MapSet.to_list(state.sidecar_dirs)

    Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fn ->
      Library.Sidecars.refresh_directories(directories)
    end)

    {:noreply, %{state | sidecar_dirs: MapSet.new(), sidecar_timer: nil}}
  end

  @impl true
  def terminate(_reason, state) do
    flush_deletions(state, "flushed #{deletion_count(state)} buffered deletions — shutdown")
    :ok
  end

  @doc false
  # Kills the inotify backend, as a crash of inotifywait would.
  def __stop_backend_for_test__(pid), do: GenServer.call(pid, :__stop_backend_for_test__)

  defp backend_gone(%{watcher_pid: nil} = state, _reason), do: state

  defp backend_gone(state, reason) do
    Log.warning(:watcher, "file watcher backend exited — #{state.dir}: #{inspect(reason)}")
    broadcast_state(state.dir, :unavailable)
    schedule_health_check(nil)
    %{mark_unavailable(state, :backend_exit) | watcher_pid: nil}
  end

  # FileSystem.start_link returns :ok even when the underlying inotifywait
  # subprocess can't actually attach (path doesn't exist, eg. a symlink to
  # a not-yet-mounted volume during the boot-time race). When that happens
  # File.stat on the path returns :enoent and read_device_id/1 → nil. Treat
  # nil device_id the same as a hard failure: tear down the dead watcher
  # and stay in :unavailable so the fast health-check loop reconciles once
  # the mount appears, rather than silently sitting on a deaf inotify pid.
  defp start_or_recover(state, pid) do
    case read_device_id(state.dir) do
      nil ->
        Process.unlink(pid)
        Process.exit(pid, :shutdown)

        # A boot-time race: the watch dir's volume isn't mounted yet. The
        # health-check loop scheduled just below reconciles once the mount
        # appears, and the `:unavailable` state broadcast is the real surface
        # (the watcher tile reflects it). So this self-healing transient stays in
        # the console but mints no `:log` incident (`mc_incident: :skip`) — a
        # sustained "never mounts" condition shows as the persistent
        # `:unavailable` watcher state, not a one-shot crash report.
        Log.warning(
          :watcher,
          "watch path not accessible — #{state.dir} (waiting for mount)",
          mc_incident: :skip
        )

        schedule_health_check(nil)
        broadcast_state(state.dir, :unavailable)

        {:noreply, %{mark_unavailable(state, :never_mounted) | watcher_pid: nil}}

      device_id ->
        FileSystem.subscribe(pid)
        Log.info(:watcher, "started watching #{state.dir}")
        schedule_health_check(device_id)
        broadcast_state(state.dir, :watching)

        # Always scan on startup to catch files added while we were down (ADR-023)
        send(self(), {:auto_scan, recovery: state.was_unavailable})

        {:noreply,
         %{
           state
           | watcher_pid: pid,
             state: :watching,
             unavailable_reason: nil,
             was_unavailable: false,
             device_id: device_id
         }}
    end
  end

  defp deletion_count(state), do: state.deletion_buffer |> DeletionBuffer.paths() |> length()

  defp flush_deletions(state, log_message) do
    if not DeletionBuffer.empty?(state.deletion_buffer) do
      paths = DeletionBuffer.paths(state.deletion_buffer)
      Log.info(:watcher, log_message)

      # Post-Phase-7: presence rows aren't marked absent inline anymore —
      # the `{:files_removed, paths}` broadcast triggers
      # `Library.FileEventHandler`, which runs `Library.Deletion`'s cleanup cascade
      # and deletes the `Library.FilePresence` rows (FK cascade-deletes
      # the dependent `WatchedFile` / `ExtraFile`).
      MediaCentaur.Topics.publish(
        MediaCentaur.Topics.library_file_events(),
        {:files_removed, paths}
      )
    end
  end

  defp interesting?(path, state), do: IgnoreRules.library_content?(path, state.ignore_rules)

  # Buffered sidecar changes are not flushed at shutdown: the scan the
  # next start runs reconciles every linked file's sidecars.
  defp sidecar_change?(path, domain_events, state) do
    domain_events != [] and MediaCentaur.Subtitles.sidecar?(path) and
      not IgnoreRules.ignored?(path, state.ignore_rules)
  end

  defp buffer_sidecar_change(state, directory) do
    if state.sidecar_timer, do: Process.cancel_timer(state.sidecar_timer)
    timer = Process.send_after(self(), :flush_sidecar_changes, @sidecar_debounce_ms)

    %{state | sidecar_dirs: MapSet.put(state.sidecar_dirs, directory), sidecar_timer: timer}
  end

  defp buffer_deletion(state, path) do
    buffer = DeletionBuffer.add(state.deletion_buffer, path, state.dir)

    # Cancel existing timer and start a new one (sliding window debounce)
    if state.deletion_timer, do: Process.cancel_timer(state.deletion_timer)
    timer = Process.send_after(self(), :flush_deletions, @deletion_debounce_ms)

    %{state | deletion_buffer: buffer, deletion_timer: timer}
  end

  defp scan_directory(dir, %IgnoreRules{} = rules, opts \\ []) do
    recovery = Keyword.get(opts, :recovery, false)
    Log.info(:watcher, "scanning #{dir}#{if recovery, do: " (recovery)", else: ""}")

    # `Library.FilePresence` is the sole presence record post-Phase-7;
    # `watcher_files` and the dual-write KnownFile module are gone.
    known_paths = FilePresence.list_paths_for_media_dir(dir)
    scan_directory_with_paths(dir, rules, known_paths, recovery: recovery)
  end

  defp scan_directory_with_paths(dir, %IgnoreRules{} = rules, known_paths, opts) do
    start_time = System.monotonic_time()

    video_files_with_size =
      dir
      |> Walk.walk(rules)
      |> Enum.map(fn path -> {path, file_size(path)} end)

    new_files_with_size =
      Enum.reject(video_files_with_size, fn {path, _size} -> MapSet.member?(known_paths, path) end)

    # Relink-on-move: before importing a "new" file, check whether it's
    # actually a file the library already knows about that moved here
    # (same relative path + size, old path gone). Those get re-pointed to
    # the new location instead of re-imported; only the genuinely-new files
    # flow on to the pipeline.
    %{relinked: relinked, still_new: still_new} =
      Library.Relink.moved_files(new_files_with_size, dir)

    if relinked != [] do
      Log.info(:watcher, "relinked #{length(relinked)} moved file(s) — #{dir}")
    end

    sizes_by_path = Map.new(new_files_with_size)
    Enum.each(still_new, fn path -> detect_file(path, dir, Map.get(sizes_by_path, path)) end)
    dispatched = length(still_new)

    # Refresh `last_seen_at` in Library.FilePresence for every video
    # file currently visible on disk. Idempotent UPSERT — new paths
    # got their initial stamp via `detect_file/3` above; this bulk
    # refresh keeps existing rows' `last_seen_at` from drifting into
    # AbsenceSweeper purge territory across normal scans, and backfills
    # `size` for rows that predate the column (recorded sizes are never
    # overwritten). One bulk write per scan keeps the cost flat
    # regardless of library size.
    FilePresence.stamp_many(video_files_with_size, dir)

    # Sidecars written, renamed or deleted while nothing was watching.
    Library.Sidecars.refresh_media_dir(dir)

    # No need to rebroadcast entity changes for "restored" files —
    # post-Phase-7 there is no `:present | :absent` state to flip;
    # files that were missed during a drive-offline window are
    # re-stamped above and naturally re-render through the entity
    # change broadcasts that fired when they were first ingested.

    # On recovery from :unavailable, re-push ALL entities for this media dir
    # so the channel re-serializes with now-available image paths.
    if Keyword.get(opts, :recovery, false) do
      all_entity_ids = unique_entity_ids(Library.Files.list_by_media_dir(dir))

      if all_entity_ids != [] do
        Log.info(
          :watcher,
          "re-pushed #{length(all_entity_ids)} entities — recovery image re-resolution"
        )

        broadcast_entities_changed(all_entity_ids)
      end
    end

    duration = System.monotonic_time() - start_time

    :telemetry.execute(
      [:media_centaur, :watcher, :scan, :stop],
      %{duration: duration},
      %{
        dir: dir,
        total_video_files: length(video_files_with_size),
        known: length(video_files_with_size) - length(new_files_with_size),
        dispatched: dispatched,
        relinked: length(relinked)
      }
    )

    Log.info(
      :watcher,
      "scan completed — #{dispatched} new, #{length(relinked)} relinked, #{length(video_files_with_size)} total"
    )

    dispatched
  end

  defp detect_file(path, media_dir, size) do
    Log.info(:watcher, "detected #{Path.basename(path)}")

    # Record byte size on first detection so a future move of this file can
    # be recognised by relink-on-move (relative path + size). The bulk
    # last_seen_at refresh also carries sizes, but only to backfill rows
    # whose size is nil — a recorded size is never overwritten. See
    # MoveMatcher.
    FilePresence.stamp(path, media_dir, DateTime.utc_now(), size: size)

    MediaCentaur.Topics.publish(
      MediaCentaur.Topics.pipeline_input(),
      {:file_detected, %{path: path, media_dir: media_dir}}
    )

    :ok
  end

  defp file_size(path) do
    case File.stat(path) do
      {:ok, %{size: size}} -> size
      {:error, _} -> nil
    end
  end

  defp schedule_health_check(device_id) do
    Process.send_after(self(), :health_check, MountStatus.interval(device_id))
  end

  defp read_device_id(path) do
    case File.stat(path) do
      {:ok, %{major_device: major, minor_device: minor}} -> {major, minor}
      {:error, _} -> nil
    end
  end

  defp teardown_file_system(%{watcher_pid: nil} = state), do: state

  defp teardown_file_system(%{watcher_pid: pid} = state) do
    if Process.alive?(pid) do
      # Unlink first so the resulting EXIT signal isn't delivered as an
      # unhandled message to this trap_exit'd GenServer.
      Process.unlink(pid)
      Process.exit(pid, :shutdown)
    end

    %{state | watcher_pid: nil}
  end

  # Single place that flips a watcher into the unavailable state, tagging the
  # cause so the Status page can explain *why* live detection stopped instead of
  # showing a bare "unavailable". `device_id` is cleared so the health-check loop
  # treats the next successful stat as a fresh mount.
  defp mark_unavailable(state, reason) do
    %{state | state: :unavailable, unavailable_reason: reason, was_unavailable: true, device_id: nil}
  end

  # In-flight size-stability poll bookkeeping. `pending_files` is keyed by path
  # so repeated create/modify events for the same arrival collapse to one entry;
  # `map_size/1` of it is the "N files settling" count surfaced via status_detail.
  defp track_settling(state, path) do
    %{state | pending_files: Map.put(state.pending_files, path, true)}
  end

  defp untrack_settling(state, path) do
    %{state | pending_files: Map.delete(state.pending_files, path)}
  end

  defp broadcast_state(dir, internal_state) do
    state = if internal_state == :watching, do: :available, else: :unavailable

    MediaCentaur.Topics.publish(
      MediaCentaur.Topics.dir_state(),
      {:dir_state_changed, dir, :media_dir, state}
    )
  end

  defp unique_entity_ids(records) do
    records
    |> Enum.map(&MediaCentaur.Library.Files.top_level_entity_id/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp broadcast_entities_changed(entity_ids) do
    MediaCentaur.Library.Events.broadcast(%MediaCentaur.Library.Events.EntitiesChanged{
      entity_ids: entity_ids
    })
  end
end
