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

  ## The limit

  A unit is given `max_attempts` releases, and gives up when the last of them
  fails, never while it is still downloading. The limit is releases, not age:
  when every release of an episode fails at the client, an age limit let one
  unit try 48 of them in 13 hours.
  """

  alias MediaCentaur.Acquisition.Pursuits.{Action, Snapshot, State, Thresholds, Unit, UnitState}
  alias MediaCentaur.Acquisition.{Target, TargetStatus}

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
  the failed release was its last; `:wait` leaves it waiting for a person's
  pick.
  """
  @type next :: :replace | :give_up | :wait

  @doc "What a live unit does when the release it was waiting on fails."
  @spec after_failure(Unit.t(), Thresholds.t()) :: next()
  def after_failure(%Unit{} = unit, %Thresholds{max_attempts: limit}) do
    cond do
      UnitState.awaiting_decision?(unit) -> :wait
      Unit.releases_tried(unit) >= limit -> :give_up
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
