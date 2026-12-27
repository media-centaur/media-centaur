defmodule MediaCentaur.Acquisition.Pursuits.Commands.FailTarget do
  @moduledoc """
  Ends a target whose release cannot become a library file, and gives the
  units still waiting on it what comes next.

  A target is one grab of one release, so a release fails once however many
  units it covers. Four facts bring a target here: the client declared the
  download failed, its file list shows no usable video, or it finished
  without the episodes still waiting on it (`:download_failed`, whose words
  are the target's `failure_reason`), it has had no seeders for the whole window
  (`:zero_seeders`), Prowlarr refused the release (`:grab_refused`), or
  the download client never took it (`:never_taken`).
  A stalled download is a matter of taste and goes to `RequestDecision`.

  ## Side effects

  Inside one Repo transaction:

  1. The target becomes `failed` with the reason. The words that say why are
     already on it (`Target.failure_reason`).
  2. One `auto_cancelled` event names the target and carries those words.
  3. Each live unit whose current target this is gets
     `Policy.after_failure/2`'s verdict:
     * `:replace`: a new `seeking` target with its `Jobs.PursueTarget`
       (`Targets.seek_again/2`, ADR-077 rule 1) and a `target_changed` event.
     * `:give_up`: the unit is exhausted (`Exhaust.exhaust_unit/3`) with
       this release's reason, because its hand-off and the one before it
       failed.
     * `:wait`: nothing. The unit is waiting for a person's pick.

  Units that landed or moved to another release are not touched. After the
  transaction the download is removed from the client, unless the library
  holds a file of it (`ClientCleanup`).

  A target that has already ended is `{:error, :not_eligible}`, so two passes
  over the same failure act once.
  """

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.{CancelReasons, Target, TargetEvents, Targets, TargetStatus}
  alias MediaCentaur.Acquisition.Pursuits.Commands.{ClientCleanup, Exhaust, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.{AutoCancelled, TargetChanged}
  alias MediaCentaur.Acquisition.Pursuits.{Policy, Pursuit, Units}
  alias MediaCentaur.Repo

  @type reason :: :download_failed | :zero_seeders | :grab_refused | :never_taken

  @spec execute(%{target_id: Ecto.UUID.t(), reason: reason()}) ::
          {:ok, Pursuit.t()} | {:error, :not_found | :not_eligible | Ecto.Changeset.t()}
  def execute(%{target_id: target_id, reason: reason}) when is_atom(reason) do
    case Repo.get(Target, target_id) do
      nil -> {:error, :not_found}
      %Target{pursuit_id: pursuit_id} -> run(pursuit_id, target_id, reason)
    end
  end

  defp run(pursuit_id, target_id, reason) do
    label = fn pursuit -> "release failed (#{reason}) — #{pursuit.title}" end

    result =
      Runner.run(pursuit_id, label, fn pursuit ->
        with {:ok, target} <- fetch_live(target_id),
             {:ok, failed} <-
               Repo.update(Target.failed_changeset(target, CancelReasons.for_failure(reason))),
             {:ok, _event} <- record_failure(pursuit, failed),
             {:ok, moved_on} <- move_on(pursuit, failed, reason) do
          {:ok, {moved_on, failed}}
        end
      end)

    with {:ok, {pursuit, failed}} <- result do
      Acquisition.broadcast_update(%TargetEvents.Failed{target: failed})
      ClientCleanup.stop_downloads(pursuit.title, [failed])
      {:ok, pursuit}
    end
  end

  defp fetch_live(target_id) do
    target = Repo.get!(Target, target_id)
    if TargetStatus.cancellable?(target.status), do: {:ok, target}, else: {:error, :not_eligible}
  end

  defp record_failure(pursuit, %Target{} = failed) do
    Events.record(%AutoCancelled{
      pursuit_id: pursuit.id,
      pursuit_title: pursuit.title,
      occurred_at: failed.cancelled_at,
      reason: failed.cancelled_reason,
      detail: failed.failure_reason,
      target_id: failed.id
    })
  end

  defp move_on(pursuit, %Target{} = failed, reason) do
    verdicts =
      failed.id
      |> Units.waiting_on()
      |> Enum.group_by(&Policy.after_failure(&1, Units.recent_outcomes(&1)))

    with {:ok, replacements} <- Targets.seek_again(pursuit, Map.get(verdicts, :replace, [])),
         :ok <- record_replacements(pursuit, replacements, failed.cancelled_at) do
      give_up(pursuit, Map.get(verdicts, :give_up, []), reason)
    end
  end

  defp record_replacements(pursuit, replacements, now) do
    Enum.reduce_while(replacements, :ok, fn target, :ok ->
      event = %TargetChanged{
        pursuit_id: pursuit.id,
        pursuit_title: pursuit.title,
        occurred_at: now,
        target_id: target.id
      }

      case Events.record(event) do
        {:ok, _event} -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp give_up(pursuit, units, reason) do
    Enum.reduce_while(units, {:ok, pursuit}, fn unit, {:ok, pursuit} ->
      case Exhaust.exhaust_unit(pursuit, unit, reason) do
        {:ok, refolded} -> {:cont, {:ok, refolded}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end
end
