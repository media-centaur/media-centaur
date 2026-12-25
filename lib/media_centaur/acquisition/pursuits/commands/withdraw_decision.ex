defmodule MediaCentaur.Acquisition.Pursuits.Commands.WithdrawDecision do
  @moduledoc "Withdraws the open question: nobody picks, and the download goes on by itself."

  alias MediaCentaur.Acquisition.Pursuits.Commands.{CloseDecision, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.UserDecisionWithdrawn
  alias MediaCentaur.Acquisition.Pursuits.Units

  @doc """
  Closes the question for every unit it is about and says what happens next
  (`Units.withdrawal/1`): `:keep` the release in hand, or `:search`.
  `{:error, :not_eligible}` when no question is open, or there is nothing to
  go back to.

  An episode that has used up its releases is searched for once more: a person
  asked for it.
  """
  @spec execute(%{pursuit_id: Ecto.UUID.t()}) ::
          {:ok, :keep | :search} | {:error, :not_found | :not_eligible | term()}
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
    with :ok <- CloseDecision.close(pursuit, Units.pick_scope(pursuit)),
         {:ok, _event} <-
           Events.record(%UserDecisionWithdrawn{
             pursuit_id: pursuit.id,
             pursuit_title: pursuit.title,
             occurred_at: DateTime.utc_now(:second)
           }) do
      {:ok, {pursuit, next}}
    end
  end
end
