defmodule MediaCentaur.Acquisition.Pursuits.Commands.WithdrawDecision do
  @moduledoc "Withdraws the open question: nobody picks, and the download goes on by itself."

  alias MediaCentaur.Acquisition.Pursuits.Commands.{CloseDecision, Exhaust, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.UserDecisionWithdrawn
  alias MediaCentaur.Acquisition.Pursuits.{Unit, Units}
  alias MediaCentaur.Repo

  @doc """
  Closes the question for every unit it is about and says what happens next
  (`Units.withdrawal/1`): `:keep` the release in hand, `:search`, or `:skip`.
  `{:error, :not_eligible}` when no question is open, or there is nothing to
  go back to.

  An episode that has used up its releases is searched for once more: a person
  asked for it. An episode only a pack has is not: the search would find the
  same pack and ask again, so declining ends it with the reason
  `only_a_pack` (`Units.pack_questions/1`). The pack was never taken, so it
  is not recorded as a release that failed, and Search again can offer it.
  """
  @spec execute(%{pursuit_id: Ecto.UUID.t()}) ::
          {:ok, :keep | :skip | :search} | {:error, :not_found | :not_eligible | term()}
  def execute(%{pursuit_id: id}) do
    outcome =
      Runner.run(id, "pursuit decision withdrawn", fn pursuit ->
        case Units.withdrawal(pursuit) do
          nil -> {:error, :not_eligible}
          next -> withdraw(pursuit, next)
        end
      end)

    with {:ok, {_pursuit, next}} <- outcome, do: {:ok, next}
  end

  defp withdraw(pursuit, next) do
    asked = Units.pick_scope(pursuit)
    declined = Units.pack_questions(asked)
    declined_ids = MapSet.new(declined, fn {unit, _search} -> unit.id end)

    with :ok <- decline(declined),
         :ok <- CloseDecision.close(pursuit, Enum.reject(asked, &MapSet.member?(declined_ids, &1.id))),
         {:ok, _event} <-
           Events.record(%UserDecisionWithdrawn{
             pursuit_id: pursuit.id,
             pursuit_title: pursuit.title,
             occurred_at: DateTime.utc_now(:second)
           }) do
      {:ok, {pursuit, next}}
    end
  end

  defp decline(pack_questions) do
    Enum.reduce_while(pack_questions, :ok, fn {unit, search}, :ok ->
      Repo.update!(Unit.clear_awaiting_decision_changeset(unit))

      case Exhaust.execute(%{unit_id: unit.id, target_id: search.id, reason: :only_a_pack}) do
        {:ok, _pursuit} -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end
end
