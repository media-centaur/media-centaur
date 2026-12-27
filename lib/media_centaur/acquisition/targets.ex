defmodule MediaCentaur.Acquisition.Targets do
  @moduledoc """
  Target-row query + lifecycle operations sitting *between* the typed
  command surface (`Pursuits.Commands.*`) and the facade.

  `cancel_target/2` flips a single target row in place. It is reached
  through `cancel_active_targets_for/3`.

  **`list_auto_targets/1` and `rearm_target/1` have no caller in the app.**
  Both were shaped for a per-target admin table with row-level
  affordances; Downloads shows pursuits, not target rows, so nothing
  lists targets flatly and nothing offers "re-arm this row" — a user
  re-plans the title instead. They are kept, tested, and reachable only
  from tests. Either build the surface that opens them or remove them
  and `TargetStatus.rearmable?/1` with them; leaving a capability with
  no door is the state this comment exists to make visible.

  `cancel_active_targets_for/3` bulk-cancels every in-flight target on
  every pursuit matching a TMDB tuple — used by the Reactor when a
  tracked item is removed and the user has effectively withdrawn
  consent to keep chasing it.

  All operations broadcast a `MediaCentaur.Acquisition.TargetEvents`
  struct on `acquisition:updates`, so subscribers see the same typed
  event regardless of which entry point fired the flip.
  """

  import Ecto.Query

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.Jobs.{GrabTarget, PursueTarget}
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, TargetUnit, Unit}
  alias MediaCentaur.Acquisition.{Target, TargetEvents, TargetStatus}
  alias MediaCentaur.Repo
  alias MediaCentaur.Search.SearchResult

  @doc """
  Lists `acquisition_targets` filtered by lifecycle stage.

  - `:all` — every row, newest-updated first
  - `:active` — `seeking` (the live job set)
  - `:failed` — terminal failure
  - `:cancelled` — explicitly cancelled
  - `:acquired` — release picked and submitted
  - `:succeeded` — file landed
  """
  @spec list_auto_targets(:all | :active | :failed | :cancelled | :acquired | :succeeded) ::
          [Target.t()]
  def list_auto_targets(filter \\ :all) do
    Target
    |> auto_targets_filter(filter)
    |> order_by([t], desc: t.updated_at)
    |> Repo.all()
  end

  @doc """
  Finds the `content_path` (the download client's reported save location,
  captured once by `DownloadIdentity` and never overwritten) that
  `file_path` falls under — an exact match for a single-file release, or
  an ancestor-directory match for a multi-file pack. `nil` when no target
  relates to it.

  Resolved fresh from the file's *current* path on every call rather than
  cached anywhere, so a later move can only ever make this stop matching
  (falling back to no folder boundary) — never falsely match the wrong
  folder. Used by `MediaCentaur.DeleteTargets` to find the exact footprint
  of a download, rather than guessing folder boundaries from disk layout.
  """
  @spec find_content_path_for(String.t()) :: String.t() | nil
  def find_content_path_for(file_path) do
    Target
    |> where([t], not is_nil(t.content_path))
    |> select([t], t.content_path)
    |> Repo.all()
    |> Enum.find(fn content_path ->
      file_path == content_path or String.starts_with?(file_path, content_path <> "/")
    end)
  end

  defp auto_targets_filter(query, :all), do: query

  defp auto_targets_filter(query, :active), do: where(query, [t], t.status in ^TargetStatus.in_flight())

  defp auto_targets_filter(query, status), do: where(query, [t], t.status == ^to_string(status))

  @doc """
  Writes a target in `"grabbing"` for `release`, chosen for `units` of
  `pursuit`: the target, a coverage row and the pointer for each unit, and
  the `Jobs.GrabTarget` job that hands the release to Prowlarr — in one
  transaction, joining the caller's (ADR-077, rule 1). Each unit
  records the release as tried, which is what counts it. The caller has already closed each unit's previous target
  and records its own events.
  Option `origin:` defaults to the pursuit's.
  """
  @spec start_grabbing(Pursuit.t(), SearchResult.t(), [Unit.t()], keyword()) ::
          {:ok, Target.t()} | {:error, term()}
  def start_grabbing(%Pursuit{} = pursuit, %SearchResult{} = release, [_ | _] = units, opts \\ []) do
    changeset =
      Target.grabbing_changeset(release,
        pursuit_id: pursuit.id,
        title: pursuit.title,
        origin: Keyword.get(opts, :origin, pursuit.origin)
      )

    Repo.transaction(fn ->
      with {:ok, target} <- Repo.insert(changeset),
           :ok <- cover(target, units, release.guid),
           {:ok, _job} <- Oban.insert(GrabTarget.new(%{"target_id" => target.id})) do
        target
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Hands the release a search chose for `unit` to the grab: the `seeking`
  `target` becomes `grabbing` with the release, the unit records it as
  tried, and the `Jobs.GrabTarget` job is written, in one transaction. From
  here the target is the same as one born grabbing (`start_grabbing/4`).
  """
  @spec choose(Target.t(), Unit.t(), SearchResult.t()) :: {:ok, Target.t()} | {:error, term()}
  def choose(%Target{} = target, %Unit{} = unit, %SearchResult{} = release) do
    Repo.transaction(fn ->
      with {:ok, chosen} <- Repo.update(Target.choose_changeset(target, release)),
           {:ok, _unit} <- record_choice(unit, release.guid),
           {:ok, _job} <- Oban.insert(GrabTarget.new(%{"target_id" => chosen.id})) do
        chosen
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Gives each of `units` a new seeking target of its own, with its search
  (`start_seeking/1`), coverage and pointer, in one transaction: the
  replacement for a release that failed. Returns the new targets.
  """
  @spec seek_again(Pursuit.t(), [Unit.t()]) :: {:ok, [Target.t()]} | {:error, term()}
  def seek_again(%Pursuit{} = pursuit, units) do
    Repo.transaction(fn ->
      Enum.map(units, fn unit ->
        {:ok, target} =
          %{pursuit_id: pursuit.id, title: pursuit.title, origin: pursuit.origin}
          |> Target.create_changeset()
          |> start_seeking()

        :ok = cover(target, [unit], nil)
        target
      end)
    end)
  end

  @doc """
  Records that `target`'s work is held by an outage — `outcome` without
  charging an attempt, and when it will be tried again — and broadcasts
  the snooze. The caller returns `{:snooze, seconds}`.
  """
  @spec record_hold(Target.t(), String.t(), pos_integer()) :: {:ok, Target.t()}
  def record_hold(%Target{} = target, outcome, seconds) do
    next_at = DateTime.add(DateTime.utc_now(:second), seconds, :second)

    {:ok, scheduled} =
      target
      |> Target.outcome_changeset(outcome)
      |> Ecto.Changeset.put_change(:next_attempt_at, next_at)
      |> Repo.update()

    Acquisition.broadcast_update(%TargetEvents.Snoozed{target: scheduled})
    {:ok, scheduled}
  end

  # Coverage and the unit's pointer; with a chosen release's guid, the
  # release on the unit's list of those tried.
  defp record_choice(unit, nil), do: {:ok, unit}
  defp record_choice(unit, guid), do: Repo.update(Unit.record_release_changeset(unit, guid))

  defp cover(%Target{} = target, units, chosen_guid) do
    Enum.reduce_while(units, :ok, fn unit, :ok ->
      with {:ok, _coverage} <-
             Repo.insert(TargetUnit.create_changeset(%{target_id: target.id, unit_id: unit.id})),
           {:ok, attempted} <- record_choice(unit, chosen_guid),
           {:ok, _unit} <- Repo.update(Unit.set_current_target_changeset(attempted, target.id)) do
        {:cont, :ok}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  @doc """
  Writes a target into `"seeking"` — a new target's insert changeset or an
  existing target's update — and inserts the `PursueTarget` job that
  searches for it, in one transaction (joining the caller's, when there
  is one). A seeking target is owed a search and nothing else searches,
  so the two commit together or not at all (ADR-077, rule 1): an insert
  failure rolls the write back and returns `{:error, _}`.
  """
  @spec start_seeking(Ecto.Changeset.t()) :: {:ok, Target.t()} | {:error, term()}
  def start_seeking(%Ecto.Changeset{} = changeset) do
    Repo.transaction(fn ->
      with {:ok, target} <- Repo.insert_or_update(changeset),
           {:ok, _job} <- Oban.insert(PursueTarget.new(%{"target_id" => target.id})) do
        target
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Re-arms a terminal target back to `seeking` and re-enqueues a
  `PursueTarget` Oban job. Broadcasts `%TargetEvents.Armed{}`.

  No-op for already-active targets (returns the target as-is).
  """
  @spec rearm_target(Ecto.UUID.t()) :: {:ok, Target.t()} | {:error, :not_found}
  def rearm_target(target_id) do
    case Repo.get(Target, target_id) do
      nil ->
        {:error, :not_found}

      %Target{} = target ->
        if TargetStatus.rearmable?(target.status) do
          {:ok, restart_target(target, "target re-armed")}
        else
          {:ok, target}
        end
    end
  end

  defp restart_target(%Target{} = target, log_label) do
    {:ok, restarted} =
      target
      |> Ecto.Changeset.change(
        status: "seeking",
        acquired_at: nil,
        cancelled_at: nil,
        cancelled_reason: nil,
        last_attempt_outcome: nil
      )
      |> start_seeking()

    Acquisition.broadcast_update(%TargetEvents.Armed{target: restarted})
    Log.info(:acquisition, "#{log_label} — #{restarted.title}")
    restarted
  end

  @doc """
  Cancels an active target (status `seeking`). No-op for terminal-state
  targets; broadcasts `%TargetEvents.Cancelled{}` only when the row
  was actually flipped.
  """
  @spec cancel_target(Ecto.UUID.t(), String.t()) ::
          {:ok, Target.t()} | {:error, :not_found}
  def cancel_target(target_id, reason) when is_binary(reason) do
    case Repo.get(Target, target_id) do
      nil ->
        {:error, :not_found}

      %Target{} = target ->
        if TargetStatus.in_flight?(target.status) do
          {:ok, cancelled} = Repo.update(Target.cancelled_changeset(target, reason))
          Acquisition.broadcast_update(%TargetEvents.Cancelled{target: cancelled})
          Log.info(:acquisition, "target cancelled — #{target.title} (#{reason})")
          {:ok, cancelled}
        else
          {:ok, target}
        end
    end
  end

  @doc """
  Torrent hashes of the pursuit's in-flight (cancellable-status)
  targets that have a captured download — the client items a pursuit
  cancellation must stop (campaign pursuit-identity-and-lifecycle:
  cancel must not mint orphans). Read *before* `close_in_flight_for/3`
  flips their status.
  """
  @spec in_flight_hashes(Ecto.UUID.t()) :: [String.t()]
  def in_flight_hashes(pursuit_id) when is_binary(pursuit_id) do
    Repo.all(
      from(t in Target,
        where:
          t.pursuit_id == ^pursuit_id and t.status in ^TargetStatus.cancellable() and
            not is_nil(t.torrent_hash),
        select: t.torrent_hash
      )
    )
  end

  @doc """
  Closes the in-flight target pursuing `download_id`, if one owns it.

  Cancelling a download at the client used to leave its target in `seeking`:
  `Pursuits.Policy` decides on queue *observations* and has no rule for "the
  item is gone", so nothing closed the row until the attempt budget ran out.
  The user's act closes it directly.

  Torrent ids are the infohash the target already stores. A usenet id is the
  client's own job id, which no target carries, so those fall through
  untouched — the watcher remains their only closer. The complete fix is a
  `Pursuits.Policy` rule for "the download left the queue", which needs an
  observation window so a single missing snapshot cannot cancel a live
  download; that is why this closes the row from the user's act instead.
  """
  @spec cancel_for_download(String.t(), String.t()) :: :ok
  def cancel_for_download(download_id, reason) when is_binary(download_id) and is_binary(reason) do
    query =
      from(t in Target,
        where: t.torrent_hash == ^download_id and t.status in ^TargetStatus.cancellable(),
        limit: 1
      )

    case Repo.one(query) do
      nil -> :ok
      %Target{id: id} -> with {:ok, _cancelled} <- cancel_target(id, reason), do: :ok
    end
  end

  @doc """
  Unit-scoped variant of `in_flight_hashes/1`: hashes of the
  in-flight targets *covering one unit* — what a pivot or swap
  abandons. Read before the command flips their status.
  """
  @spec in_flight_hashes_for_unit(Ecto.UUID.t()) :: [String.t()]
  def in_flight_hashes_for_unit(unit_id) when is_binary(unit_id) do
    covering = from(tu in TargetUnit, where: tu.unit_id == ^unit_id, select: tu.target_id)

    Repo.all(
      from(t in Target,
        where:
          t.id in subquery(covering) and t.status in ^TargetStatus.cancellable() and
            not is_nil(t.torrent_hash),
        select: t.torrent_hash
      )
    )
  end

  @doc """
  Closes every in-flight target for a pursuit at the moment the pursuit
  itself transitions to a terminal state.

  - `final_target_id` (optional, only meaningful for `Satisfy`) — the
    target that landed the file. Marked `succeeded`.
  - Every other target on the pursuit that is still
    `seeking` / `acquired` — marked `cancelled` with `cancel_reason`.

  Why this exists: snoozed `PursueTarget` Oban jobs survive across the
  pursuit's terminal transition. Without this cleanup, those jobs wake
  hours later, see a `seeking` target row on a satisfied pursuit, and
  grab a duplicate release. Cancelling the targets here turns the
  worker's existing target-status guard into a hard stop on its next
  wake — no Prowlarr call, no duplicate download.

  Idempotent: re-running on already-cancelled rows is a no-op `update_all`.

  No broadcasts. The pursuit's own terminal event (`PursuitSatisfied`,
  `PursuitExhausted`, `PursuitCancelled`) is what the UI listens for at
  the per-pursuit level; per-target cancellation broadcasts in this path
  would just duplicate that signal.
  """
  @spec close_in_flight_for(Ecto.UUID.t(), Ecto.UUID.t() | nil, String.t()) :: :ok
  def close_in_flight_for(pursuit_id, final_target_id, cancel_reason)
      when is_binary(pursuit_id) and is_binary(cancel_reason) do
    now = DateTime.utc_now(:second)

    if is_binary(final_target_id) do
      Repo.update_all(
        from(t in Target,
          where: t.pursuit_id == ^pursuit_id and t.id == ^final_target_id
        ),
        set: [status: "succeeded", next_attempt_at: nil, updated_at: now]
      )
    end

    cancel_query =
      from(t in Target,
        where: t.pursuit_id == ^pursuit_id and t.status in ^TargetStatus.cancellable()
      )

    cancel_query =
      case final_target_id do
        nil -> cancel_query
        id when is_binary(id) -> from(t in cancel_query, where: t.id != ^id)
      end

    Repo.update_all(cancel_query,
      set: [
        status: "cancelled",
        cancelled_at: now,
        cancelled_reason: cancel_reason,
        next_attempt_at: nil,
        updated_at: now
      ]
    )

    :ok
  end

  @doc """
  Cancels every active target whose pursuit matches `(tmdb_id, tmdb_type)`.
  Used by the `Reactor` when a tracked item is removed.

  The cancellation is one `update_all` regardless of how many targets
  match — broadcasts still fire per target so subscribers (LiveViews,
  decision-card refreshers) receive one `%TargetEvents.Cancelled{}` each.
  """
  @spec cancel_active_targets_for(String.t(), String.t(), String.t()) :: :ok
  def cancel_active_targets_for(tmdb_id, tmdb_type, reason) when is_binary(reason) do
    # Current targets live on the units (ADR-055) — one join query
    # collects every matching pursuit's unit-level current_target_id.
    target_ids =
      Repo.all(
        from(u in Unit,
          join: p in Pursuit,
          on: p.id == u.pursuit_id,
          where: p.recipe_type == "tmdb" and p.tmdb_id == ^tmdb_id and p.tmdb_type == ^tmdb_type,
          where: not is_nil(u.current_target_id),
          select: u.current_target_id
        )
      )

    case target_ids do
      [] ->
        :ok

      ids ->
        bulk_cancel_targets(ids, reason)
        :ok
    end
  end

  # Single SQL update for all in-flight targets, then per-target
  # broadcast off the returning rows so subscribers see the same shape
  # as the single-target `cancel_target/2` path.
  defp bulk_cancel_targets(target_ids, reason) do
    now = DateTime.utc_now(:second)

    {_count, updated} =
      Repo.update_all(
        from(t in Target,
          where: t.id in ^target_ids and t.status in ^TargetStatus.in_flight(),
          select: t
        ),
        set: [
          status: "cancelled",
          cancelled_at: now,
          cancelled_reason: reason,
          next_attempt_at: nil,
          updated_at: now
        ]
      )

    Enum.each(updated, fn %Target{} = target ->
      Acquisition.broadcast_update(%TargetEvents.Cancelled{target: target})
      Log.info(:acquisition, "target cancelled — #{target.title} (#{reason})")
    end)
  end
end
