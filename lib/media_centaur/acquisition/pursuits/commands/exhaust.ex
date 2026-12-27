defmodule MediaCentaur.Acquisition.Pursuits.Commands.Exhaust do
  @moduledoc """
  Gives a unit up and refolds the parent (ADR-055). When the refold lands the
  pursuit terminal, cancels every in-flight target so waiting jobs early-exit
  on their next wake, and records the `pursuit_exhausted` event.

  A unit gives up for one of two causes, and each owns its entry:

    * its replacement search found nothing to try (`execute/1`, from
      `Jobs.PursueTarget`): the search's target fails with the reason, and
      the unit ends in the same transaction;
    * Prowlarr refused two releases in a row (`exhaust_unit/3`, inside
      `FailTarget`'s transaction, which has already failed the target).

  The reason is the one on the unit's current target
  (`Target.cancelled_reason`), which is where the page reads it.
  """

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.{CancelReasons, Target, TargetEvents, Targets, TargetStatus}
  alias MediaCentaur.Acquisition.Pursuits.Commands.{Refold, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.PursuitExhausted
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, State, Unit, Units}
  alias MediaCentaur.Repo

  @type search_verdict :: :no_release_left | :outside_quality | :only_a_pack

  @doc """
  Ends `unit` because its search (`target_id`, still `seeking`) found no
  release to try. A target that has already ended, or a unit that has, is
  `{:error, :not_eligible}`.
  """
  @spec execute(%{unit_id: Ecto.UUID.t(), target_id: Ecto.UUID.t(), reason: search_verdict()}) ::
          {:ok, Pursuit.t()} | {:error, :not_found | :not_eligible | term()}
  def execute(%{unit_id: unit_id, target_id: target_id, reason: reason}) when is_atom(reason) do
    with {:ok, unit} <- Units.fetch(unit_id),
         {:ok, {pursuit, failed}} <- run(unit, target_id, reason) do
      Acquisition.broadcast_update(%TargetEvents.Failed{target: failed})
      {:ok, pursuit}
    end
  end

  defp run(%Unit{} = unit, target_id, reason) do
    label = fn pursuit -> "gave up (#{reason}) — #{pursuit.title}" end

    Runner.run(unit.pursuit_id, label, fn pursuit ->
      with {:ok, target} <- fetch_searching(target_id),
           {:ok, failed} <-
             Repo.update(Target.failed_changeset(target, CancelReasons.for_give_up(reason))),
           {:ok, refolded} <- exhaust_unit(pursuit, Repo.reload!(unit), reason) do
        {:ok, {refolded, failed}}
      end
    end)
  end

  defp fetch_searching(target_id) do
    case Repo.get(Target, target_id) do
      %Target{status: status} = target ->
        if TargetStatus.in_flight?(status), do: {:ok, target}, else: {:error, :not_eligible}

      nil ->
        {:error, :not_found}
    end
  end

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
