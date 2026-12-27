defmodule MediaCentaur.BootHeal do
  use Boundary, deps: [MediaCentaur.EpisodeMapping, MediaCentaur.Library, MediaCentaur.Pipeline]

  @moduledoc """
  Boot-time self-heals — network-free, idempotent backfills the
  application runs in the background after start so a fix shipped in an
  update reaches existing records on the next restart, with no operator
  action.

  The heals are background work: `MediaCentaur.Application` lists this
  module as a child (`boot/0`, which starts the heals and returns `:ignore`)
  only in an instance with `background_services` on (`Settings.Config`).
  The test env has it off — a boot-spawned task runs outside the test's
  sandbox-owned process — so the sweeps are tested directly instead
  (`Pipeline.ExtraRederive`, `Library.Files.backfill_extras/0`,
  `Library.MediaInfo.probe_missing/0`, `EpisodeMapping.rejudge/1`). The operator-run versions of the
  same sweeps live in `MediaCentaur.Maintenance`.
  """
  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Library
  alias MediaCentaur.Pipeline.ExtraRederive

  @doc false
  def child_spec(_opts), do: %{id: __MODULE__, start: {__MODULE__, :boot, []}, restart: :temporary}

  @doc "Starts every heal on the task supervisor; `:ignore`, there is no process to supervise."
  @spec boot() :: :ignore
  def boot do
    heal_extra_names()
    backfill_extra_files()
    probe_media_info()
    rejudge_episode_links()
    :ignore
  end

  @doc """
  Re-derives extra display names against the current parser rules, so a
  parser-rule improvement heals records already on disk.
  """
  @spec heal_extra_names() :: :started
  def heal_extra_names do
    run_async(fn ->
      {:ok, summary} = ExtraRederive.rederive_all()

      if summary.updated > 0 do
        Log.info(:library, "boot re-derive healed #{summary.updated} extra name(s)")
      end
    end)
  end

  @doc """
  Creates `ExtraFile` rows for extras imported before the ingest path
  wrote them, so they become linked and stop being re-emitted by
  `rescan_unlinked`.
  """
  @spec backfill_extra_files() :: :started
  def backfill_extra_files do
    run_async(fn ->
      %{created: created} = Library.Files.backfill_extras()

      if created > 0 do
        Log.info(:library, "boot ExtraFile backfill linked #{created} extra file(s)")
      end
    end)
  end

  @doc """
  Probes technical metadata (`Library.MediaProbe`) for files that have no
  `FileMediaInfo` row yet — pre-feature imports and files whose earlier
  probe failed (ADR-057).
  """
  @spec probe_media_info() :: :started
  def probe_media_info do
    run_async(fn ->
      %{probed: probed, skipped: skipped} = Library.MediaInfo.probe_missing()

      if probed > 0 or skipped > 0 do
        Log.info(:library, "boot media-info probe filled #{probed} file(s), #{skipped} skipped")
      end
    end)
  end

  @doc """
  Judges every episode file's link against the episode lists the TMDB
  store holds (`EpisodeMapping.rejudge/1`): links made before import
  weighed evidence or read episode ranges, and any a dropped file event
  left unjudged.
  """
  @spec rejudge_episode_links() :: :started
  def rejudge_episode_links do
    run_async(fn ->
      %{flagged: flagged, cleared: cleared} = MediaCentaur.EpisodeMapping.rejudge(:all)

      if flagged > 0 or cleared > 0 do
        Log.info(:library, "boot link check flagged #{flagged} episode file(s), cleared #{cleared}")
      end
    end)
  end

  defp run_async(fun) do
    Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fun)
    :started
  end
end
