defmodule MediaCentaur.Acquisition.Pursuits.Commands.Helpers do
  @moduledoc "Steps shared by the pursuit command modules."

  alias MediaCentaur.Acquisition.{Target, TargetStatus}
  alias MediaCentaur.Acquisition.Pursuits.Unit
  alias MediaCentaur.Repo

  @doc """
  Fails the unit's current target (if any, and not already terminal) with
  `reason`, so a replacement can be sought. Returns `{:ok, prior_target |
  nil}` or the failed-update result.
  """
  @spec fail_current_target(Unit.t(), String.t()) ::
          {:ok, Target.t() | nil} | {:error, Ecto.Changeset.t()}
  def fail_current_target(%Unit{current_target_id: nil}, _reason), do: {:ok, nil}

  def fail_current_target(%Unit{current_target_id: target_id}, reason) do
    case Repo.get(Target, target_id) do
      nil ->
        {:ok, nil}

      %Target{status: status} = target ->
        if TargetStatus.terminal?(status) do
          {:ok, target}
        else
          target
          |> Target.failed_changeset(reason)
          |> Repo.update()
        end
    end
  end
end
