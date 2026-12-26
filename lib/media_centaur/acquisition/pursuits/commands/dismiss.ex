defmodule MediaCentaur.Acquisition.Pursuits.Commands.Dismiss do
  @moduledoc """
  Records that a person has dealt with a pursuit that gave up: it leaves the
  Activity tab's Failed group (`Pursuits.Unresolved`) and stays in History.
  Nothing else about the pursuit changes.

  Only an ended pursuit can be dismissed, and only once: a pursuit that is
  still running, or already dismissed, is `{:error, :not_eligible}`.
  """

  alias MediaCentaur.Acquisition.Pursuits.Commands.Runner
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.PursuitDismissed
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, State}
  alias MediaCentaur.Repo

  @spec execute(%{pursuit_id: Ecto.UUID.t()}) ::
          {:ok, Pursuit.t()} | {:error, :not_found | :not_eligible | Ecto.Changeset.t()}
  def execute(%{pursuit_id: id}) do
    Runner.run(id, "pursuit dismissed", fn pursuit ->
      with :ok <- eligible(pursuit),
           {:ok, dismissed} <- Repo.update(Pursuit.dismiss_changeset(pursuit)),
           {:ok, _event} <-
             Events.record(%PursuitDismissed{
               pursuit_id: dismissed.id,
               pursuit_title: dismissed.title,
               occurred_at: dismissed.dismissed_at
             }) do
        {:ok, dismissed}
      end
    end)
  end

  defp eligible(%Pursuit{dismissed_at: nil, state: state}),
    do: if(State.terminal?(state), do: :ok, else: {:error, :not_eligible})

  defp eligible(%Pursuit{}), do: {:error, :not_eligible}
end
