defmodule MediaCentaur.Acquisition.Pursuits.Policy do
  @moduledoc """
  Pure decisions about a unit: what its `Snapshot` calls for
  (`evaluate/1`), and what follows when its release fails
  (`after_failure/2`). No I/O, no DB access, no PubSub.

  The snapshot is unit-scoped (ADR-055): the thread — decision flag, releases
  tried — lives on the unit, and what was observed of the download lives on
  its current target.

  ## `evaluate/1`, in order

  1. Pursuit or unit already terminal → `:no_action`
  2. The target's release cannot become a library file
     (`Target.failure_reason`) → `{:fail_target, :download_failed}`
  3. Sustained zero-seeders confirmed → `{:fail_target, :zero_seeders}`
  4. Unit awaiting user input (`awaiting_decision_at` set) → `:no_action`
  5. Sustained stall confirmed → `{:request_decision, prompt}`
  6. Otherwise → `:no_action`

  Rules 2 and 3 are facts about the release, so they hold whether or not a
  unit is waiting for a pick; `after_failure/2` leaves such a unit its
  question. They fire only while the target is live: a unit waiting for a pick
  still points at the target that failed.

  Rule 2 has **no observation window**: retrying the same release fails the
  same way. Stall and zero-seeders fire only once their window has elapsed
  (`*_window_elapsed?`, derived in `Snapshots`).

  ## After a failure

  A unit is given another release for as long as there is one: nothing
  counts them. It ends when its replacement search finds none left
  (`Jobs.PursueTarget`), or here, when Prowlarr refuses two grabs in a row.
  One refusal is that release's failure. Two with no download between them
  are more likely the indexer (a grab limit, an outage), and replacing would
  mark every release of the episode failed within seconds.
  """

  alias MediaCentaur.Acquisition.Pursuits.{Action, Snapshot, State, Unit, UnitState}
  alias MediaCentaur.Acquisition.{CancelReasons, Target, TargetStatus}

  @spec evaluate(Snapshot.t()) :: Action.t()
  def evaluate(%Snapshot{} = snapshot) do
    cond do
      State.terminal?(snapshot.pursuit.state) -> :no_action
      UnitState.terminal?(snapshot.unit.state) -> :no_action
      release_failed?(snapshot) -> {:fail_target, :download_failed}
      zero_seeders_confirmed?(snapshot) -> {:fail_target, :zero_seeders}
      UnitState.awaiting_decision?(snapshot.unit) -> :no_action
      stall_confirmed?(snapshot) -> {:request_decision, stall_prompt(snapshot)}
      true -> :no_action
    end
  end

  @typedoc """
  `:replace` searches for another release; `:give_up` ends the unit, because
  Prowlarr refused this release and the one before it; `:wait` leaves it
  waiting for a person's pick.
  """
  @type next :: :replace | :give_up | :wait

  @refused CancelReasons.grab_refused()

  @doc """
  What a live unit does when the release it was waiting on fails.
  `recent_outcomes` is why its latest releases ended, newest first, the one
  that has just failed included (`Units.recent_outcomes/1`).
  """
  @spec after_failure(Unit.t(), [String.t() | nil]) :: next()
  def after_failure(%Unit{} = unit, recent_outcomes) when is_list(recent_outcomes) do
    cond do
      UnitState.awaiting_decision?(unit) -> :wait
      match?([@refused, @refused | _], recent_outcomes) -> :give_up
      true -> :replace
    end
  end

  defp release_failed?(%Snapshot{current_target: %Target{failure_reason: reason} = target}),
    do: is_binary(reason) and live?(target)

  defp release_failed?(%Snapshot{}), do: false

  defp zero_seeders_confirmed?(%Snapshot{
         current_target: %Target{} = target,
         zero_seeders_observed?: true,
         zero_seeders_window_elapsed?: true
       }), do: live?(target)

  defp zero_seeders_confirmed?(%Snapshot{}), do: false

  defp live?(%Target{status: status}), do: TargetStatus.cancellable?(status)

  defp stall_confirmed?(%Snapshot{stall_observed?: true, stall_window_elapsed?: true}), do: true
  defp stall_confirmed?(%Snapshot{}), do: false

  defp stall_prompt(%Snapshot{thresholds: %{stall_window_hours: hours}}),
    do: "Download stalled for #{hours}+ hours — pick an alternative release."
end
