defmodule MediaCentaur.Acquisition.Jobs.GrabTarget do
  @moduledoc """
  Hands a `grabbing` target's chosen release to Prowlarr (campaign
  durable-work, G1). The target — and this job — are written together when a
  person or a plan chooses a release (`Targets.start_grabbing/4`) or a
  replacement search does (`Targets.choose/3`), so the choice is recorded
  before the grab and is never lost with a page or a task.

  On each run the target is re-read, and the job acts only while it is
  still `grabbing`:

    * **Prowlarr unconfigured or down** — no request; snooze (an hour, or
      the probe cadence), as `PursueTarget` and `RunPlan` do.
    * **The download client refuses the hand-off** (known beforehand from
      availability, or from the grab's answer) — an outage, not a bad
      release: recorded on the target (`Targets.record_hold/3`) and snoozed
      at the probe cadence.
    * **Accepted** — the infohash is resolved and the target moves to
      `acquired`.
    * **Prowlarr no longer holds the release in its cache** (it restarted
      since the search) — an outage, not a bad release. Every other release
      the corpus knows is in the same state, so the corpus's freshness ends
      (`Corpus.expire_freshness!/0`); the searches that hold this release
      run live (`Corpus.search_again/1`), which puts it back in Prowlarr's
      cache; and the grab is made once more. Nothing is recorded against
      the release. If a search cannot run, the grab waits at the probe
      cadence. If Prowlarr still does not hold it afterwards, the indexer
      no longer has it, and that is a refusal.
    * **Refused** — the release is the problem: the target fails
      (`Pursuits.Commands.FailTarget`, `:grab_refused`), and each unit it
      covered moves on to another release or gives up.

  A crash after Prowlarr accepted the grab and before the target is
  written re-grabs on retry. The grab is at-least-once; nothing here
  claims otherwise.
  """

  # Unique among grabs that have not started (ADR-077, rule 6).
  use Oban.Worker,
    queue: :acquisition,
    unique: [period: :infinity, keys: [:target_id], states: [:available, :scheduled, :retryable]]

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.{Corpus, InfoHash, Target, TargetEvents, Targets}
  alias MediaCentaur.Acquisition.Pursuits.Commands.FailTarget
  alias MediaCentaur.Acquisition.Readiness
  alias MediaCentaur.Downloads.QueueMonitor
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.Repo
  alias MediaCentaur.Search.{ProbeJob, Prowlarr, Quality, SearchResult}

  @handoff_slots IntegrationAvailability.handoff_slots()
  # An unconfigured Prowlarr fails every request instantly; nothing to do
  # until Settings change (matches `PursueTarget`).
  @unconfigured_snooze_seconds 60 * 60

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"target_id" => target_id}}) do
    case Repo.get(Target, target_id) do
      %Target{status: "grabbing"} = target -> grab(target, Target.chosen_release(target))
      _gone_or_moved_on -> :ok
    end
  end

  defp grab(target, release) do
    cond do
      not Readiness.ready?() -> {:snooze, @unconfigured_snooze_seconds}
      not IntegrationAvailability.up?(:prowlarr) -> {:snooze, ProbeJob.cadence_seconds()}
      handoff_down?(release) -> hold(target)
      true -> hand_off(target, release)
    end
  end

  defp handoff_down?(%SearchResult{protocol: protocol}) when protocol in @handoff_slots,
    do: not IntegrationAvailability.up?({:handoff, protocol})

  defp handoff_down?(%SearchResult{}), do: false

  defp hand_off(target, release) do
    case grab_outcome(release) do
      :ok -> land(target, release)
      :outage -> hold(target)
      :release_not_cached -> search_and_grab_once_more(target, release)
      :refused -> refuse(target)
    end
  end

  defp search_and_grab_once_more(target, release) do
    Corpus.expire_freshness!()

    with :ok <- Corpus.search_again(release.guid),
         :ok <- grab_outcome(release) do
      land(target, release)
    else
      {:error, _search_failed} -> {:snooze, ProbeJob.cadence_seconds()}
      :outage -> hold(target)
      _still_not_held_or_refused -> refuse(target)
    end
  end

  defp grab_outcome(release) do
    with {:error, reason} <- Prowlarr.grab(release), do: Prowlarr.grab_failure(reason)
  end

  defp hold(target) do
    cadence = ProbeJob.cadence_seconds()
    {:ok, _held} = Targets.record_hold(target, "download_client_unavailable", cadence)
    {:snooze, cadence}
  end

  defp land(target, release) do
    quality = Quality.label(release.quality)

    {:ok, acquired} =
      target
      |> Target.acquire_changeset(quality, release.title, release.guid, InfoHash.resolve(release))
      |> Repo.update()

    Acquisition.broadcast_update(%TargetEvents.Acquired{target: acquired})
    # The client has just been handed the release: refresh the queue
    # snapshot rather than showing "Grabbed" for a whole poll cadence.
    QueueMonitor.poll_now()
    Log.info(:acquisition, "grab accepted #{quality} — #{target.title}")
    :ok
  end

  defp refuse(target) do
    {:ok, _pursuit} = FailTarget.execute(%{target_id: target.id, reason: :grab_refused})

    # `Prowlarr.grab/1` already logged why the grab failed; this line records
    # what the app does about it.
    Log.info(
      :acquisition,
      "grab not taken — #{target.release_title}; moving on for #{target.title}"
    )

    :ok
  end
end
