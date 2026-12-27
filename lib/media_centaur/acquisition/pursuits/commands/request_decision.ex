defmodule MediaCentaur.Acquisition.Pursuits.Commands.RequestDecision do
  @moduledoc "Marks units as waiting for a person to pick a release, and records the prompt."

  alias MediaCentaur.Acquisition.Pursuits.Commands.Runner
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.UserDecisionRequested
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Unit, Units, UnitState}
  alias MediaCentaur.Repo

  @doc """
  Sets `awaiting_decision_at` on the units asked about and records one
  `user_decision_requested` event with the prompt. Lifecycle states are
  unchanged — a unit is still `active`, just blocked on user input.
  Alternatives are fetched just-in-time when the user opens the
  decision card.

  Who is asked about:

    * `:unit_id` — that unit (the unit board's button).
    * `:unit_ids` — those units (a search that found only a pack for
      them, or a typed query's results).
    * `:target_id` — every unit waiting on that release (a stall).
    * neither — the whole download (`Units.pick_scope/1`).

  Idempotent: units already waiting are left as they are, and with none
  left to ask about nothing is recorded, so a caller need not track
  whether it asked before.
  """
  @spec execute(map()) ::
          {:ok, Pursuit.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def execute(%{pursuit_id: id, prompt: prompt} = args) when is_binary(prompt) do
    label = fn pursuit -> "pursuit awaiting decision — #{pursuit.title} — #{prompt}" end
    now = DateTime.utc_now(:second)

    Runner.run(id, label, fn pursuit ->
      pursuit
      |> asked_about(args)
      |> Enum.reject(&UnitState.awaiting_decision?/1)
      |> case do
        [] -> {:ok, pursuit}
        units -> ask(pursuit, units, prompt, now)
      end
    end)
  end

  defp ask(pursuit, units, prompt, now) do
    Enum.each(units, &Repo.update!(Unit.set_awaiting_decision_changeset(&1, now)))

    with {:ok, _event} <-
           Events.record(%UserDecisionRequested{
             pursuit_id: pursuit.id,
             pursuit_title: pursuit.title,
             occurred_at: now,
             prompt: prompt
           }) do
      {:ok, pursuit}
    end
  end

  defp asked_about(_pursuit, %{unit_id: unit_id}) when is_binary(unit_id) do
    {:ok, unit} = Units.fetch(unit_id)
    [unit]
  end

  defp asked_about(_pursuit, %{unit_ids: unit_ids}) when is_list(unit_ids) do
    Enum.map(unit_ids, fn unit_id ->
      {:ok, unit} = Units.fetch(unit_id)
      unit
    end)
  end

  defp asked_about(_pursuit, %{target_id: target_id}) when is_binary(target_id),
    do: Units.waiting_on(target_id)

  defp asked_about(pursuit, _args), do: Units.pick_scope(pursuit)
end
