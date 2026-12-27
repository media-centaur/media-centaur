defmodule MediaCentaur.Acquisition.Pursuits.Commands.Satisfy do
  @moduledoc """
  Concludes the units whose file landed and refolds the parent pursuit
  (ADR-055).

  The caller names the units (`unit_ids`): the episodes the landed file
  holds, or the one unit of a film or a typed-query download. Nothing is
  widened here. A season pack's file concludes its own episode and leaves
  the others waiting for theirs.

  A release nobody waits on any more, now that these units landed, is
  `succeeded`.

  When the refold lands the pursuit in a terminal state, the command
  also closes out every in-flight target row on the pursuit: each
  `seeking`/`acquired` one is cancelled with reason
  `"pursuit_satisfied"`. This is what prevents a snoozed
  `PursueTarget` Oban job from waking hours later and grabbing a
  duplicate release on a pursuit that's already done. A
  `pursuit_satisfied` event records the terminal transition, naming the
  release of the landing that completed it.
  """

  alias MediaCentaur.Acquisition.CancelReasons

  alias MediaCentaur.Acquisition.Pursuits.Commands.{Refold, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.PursuitSatisfied
  alias MediaCentaur.Acquisition.Pursuits.{State, Unit, UnitState, Units}
  alias MediaCentaur.Acquisition.Pursuits.Pursuit
  alias MediaCentaur.Acquisition.Targets
  alias MediaCentaur.Repo

  @spec execute(%{
          pursuit_id: Ecto.UUID.t(),
          unit_ids: [Ecto.UUID.t()],
          final_release_title: String.t() | nil
        }) :: {:ok, Pursuit.t()} | {:error, :not_found | :not_eligible | Ecto.Changeset.t()}
  def execute(%{pursuit_id: id, unit_ids: unit_ids, final_release_title: title})
      when is_list(unit_ids) do
    Runner.run(id, "pursuit satisfied", fn pursuit ->
      # Terminal pursuits don't re-satisfy — without this guard a second
      # call would record a duplicate pursuit_satisfied event.
      with true <- pursuit.state in State.in_flight() || {:error, :not_eligible},
           {:ok, landed} <- satisfy_units(pursuit, unit_ids),
           :ok <- Targets.succeed_delivered(target_ids(landed)),
           {:ok, refolded, _transition} <- Refold.refold!(pursuit),
           :ok <- maybe_close_and_record(refolded, List.first(target_ids(landed)), title) do
        {:ok, refolded}
      end
    end)
  end

  defp satisfy_units(pursuit, unit_ids) do
    pursuit.id
    |> Units.for_pursuit()
    |> Enum.filter(&(&1.id in unit_ids and not UnitState.terminal?(&1.state)))
    |> Enum.reduce_while({:ok, []}, fn unit, {:ok, satisfied} ->
      case Repo.update(Unit.satisfy_changeset(unit)) do
        {:ok, updated} -> {:cont, {:ok, [updated | satisfied]}}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp target_ids(units),
    do: units |> Enum.map(& &1.current_target_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()

  defp maybe_close_and_record(%Pursuit{} = pursuit, target_id, title) do
    if State.terminal?(pursuit.state) do
      :ok = Targets.close_in_flight_for(pursuit.id, CancelReasons.pursuit_satisfied())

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
