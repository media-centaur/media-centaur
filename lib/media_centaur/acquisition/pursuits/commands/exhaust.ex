defmodule MediaCentaur.Acquisition.Pursuits.Commands.Exhaust do
  @moduledoc """
  Gives a unit up and refolds the parent (ADR-055). When the refold lands the
  pursuit terminal, cancels every in-flight target so snoozed `PursueTarget`
  Oban jobs early-exit on their next wake, and records the
  `pursuit_exhausted` event.

  Giving up is always the consequence of a failed release, so this runs inside
  the transaction of the command that records the failure (`FailTarget`).
  """

  alias MediaCentaur.Acquisition.Pursuits.Commands.Refold
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.PursuitExhausted
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, State, Unit}
  alias MediaCentaur.Acquisition.Targets
  alias MediaCentaur.Repo

  @spec exhaust_unit(Pursuit.t(), Unit.t(), atom()) :: {:ok, Pursuit.t()} | {:error, term()}
  def exhaust_unit(%Pursuit{} = pursuit, %Unit{} = unit, reason) do
    with {:ok, exhausted_unit} <- Repo.update(Unit.exhaust_changeset(unit)),
         {:ok, refolded, _transition} <- Refold.refold!(pursuit),
         :ok <- maybe_close_and_record(refolded, exhausted_unit, reason) do
      {:ok, refolded}
    end
  end

  defp maybe_close_and_record(%Pursuit{} = pursuit, %Unit{} = unit, reason) do
    if State.terminal?(pursuit.state) do
      :ok = Targets.close_in_flight_for(pursuit.id, nil, "pursuit_exhausted")

      case Events.record(%PursuitExhausted{
             pursuit_id: pursuit.id,
             pursuit_title: pursuit.title,
             occurred_at: DateTime.utc_now(:second),
             attempt_count: Unit.releases_tried(unit),
             reason: Atom.to_string(reason)
           }) do
        {:ok, _event} -> :ok
        {:error, _} = error -> error
      end
    else
      :ok
    end
  end
end
