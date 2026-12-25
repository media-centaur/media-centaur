defmodule MediaCentaur.Acquisition.Pursuits.Commands.Satisfy do
  @moduledoc """
  Satisfies the unit(s) waiting on a landed release and refolds the
  parent pursuit (ADR-055).

  The units are those pointing at `final_target_id`
  (`Units.waiting_on/1`), the target whose release actually landed. An
  episode somebody moved to another release is not among them. When none
  is, an explicit `fallback_unit_id` (the landed unit, passed by the
  IdentityVerifier) scopes the satisfy to that one unit; without either,
  falls back to every unit on the pursuit (legacy single-unit rows).

  When the refold lands the pursuit in a terminal state, the command
  also closes out every in-flight target row on the pursuit: the
  `final_target_id` is promoted to `succeeded`, and every other
  `seeking`/`acquired` sibling is cancelled with reason
  `"pursuit_satisfied"`. This is what prevents a snoozed
  `PursueTarget` Oban job from waking hours later and grabbing a
  duplicate release on a pursuit that's already done. A
  `pursuit_satisfied` event records the terminal transition.
  """

  alias MediaCentaur.Acquisition.CancelReasons

  alias MediaCentaur.Acquisition.Pursuits.Commands.{Refold, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.PursuitSatisfied
  alias MediaCentaur.Acquisition.Pursuits.{State, Unit, UnitState, Units}
  alias MediaCentaur.Acquisition.Pursuits.Pursuit
  alias MediaCentaur.Acquisition.Targets
  alias MediaCentaur.Repo

  @spec execute(map()) ::
          {:ok, Pursuit.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def execute(%{pursuit_id: id, final_target_id: target_id, final_release_title: title} = command) do
    fallback_unit_id = Map.get(command, :fallback_unit_id)

    Runner.run(id, "pursuit satisfied", fn pursuit ->
      # Terminal pursuits don't re-satisfy — without this guard a second
      # call would record a duplicate pursuit_satisfied event.
      with true <- pursuit.state in State.in_flight() || {:error, :not_eligible},
           {:ok, _units} <- satisfy_units(pursuit, target_id, fallback_unit_id),
           {:ok, refolded, _transition} <- Refold.refold!(pursuit),
           :ok <- maybe_close_and_record(refolded, target_id, title) do
        {:ok, refolded}
      end
    end)
  end

  defp satisfy_units(pursuit, target_id, fallback_unit_id) do
    pursuit
    |> units_to_satisfy(target_id, fallback_unit_id)
    |> Enum.reject(&UnitState.terminal?(&1.state))
    |> Enum.reduce_while({:ok, []}, fn unit, {:ok, satisfied} ->
      case Repo.update(Unit.satisfy_changeset(unit)) do
        {:ok, updated} -> {:cont, {:ok, [updated | satisfied]}}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp units_to_satisfy(pursuit, target_id, fallback_unit_id) do
    case target_id && Units.waiting_on(target_id) do
      waiting when is_list(waiting) and waiting != [] ->
        waiting

      _ ->
        case fallback_unit_id && Repo.get(Unit, fallback_unit_id) do
          %Unit{} = unit -> [unit]
          _ -> Units.for_pursuit(pursuit.id)
        end
    end
  end

  defp maybe_close_and_record(%Pursuit{} = pursuit, target_id, title) do
    if State.terminal?(pursuit.state) do
      :ok = Targets.close_in_flight_for(pursuit.id, target_id, CancelReasons.pursuit_satisfied())

      case Events.record(%PursuitSatisfied{
             pursuit_id: pursuit.id,
             pursuit_title: pursuit.title,
             occurred_at: DateTime.utc_now(:second),
             final_target_id: target_id,
             final_release_title: title
           }) do
        {:ok, _event} -> :ok
        {:error, _} = error -> error
      end
    else
      :ok
    end
  end
end
