defmodule MediaCentaur.Acquisition.Pursuits.Commands.CloseDecision do
  @moduledoc """
  Ends a question for the units it was about, whether it was answered
  (`PickTarget`) or withdrawn (`WithdrawDecision`), and sees to it that each
  of them has a release or a search. Clearing the flag alone could leave a
  unit with neither, because work stops while a question is open:

    * its release failed, and nothing replaced it (`Policy.after_failure/2`);
    * its search stopped to ask, so its job is over;
    * its release stalled, and the elapsed window would ask again at the
      watcher's next pass. The window starts afresh.

  Runs inside the calling command's transaction.
  """

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Unit, Units}
  alias MediaCentaur.Acquisition.{Target, Targets, TargetStatus}
  alias MediaCentaur.Repo

  @spec close(Pursuit.t(), [Unit.t()]) :: :ok | {:error, term()}
  def close(%Pursuit{} = pursuit, units) do
    # Read again: a pick has just moved some of them to its release.
    closed =
      Enum.map(units, fn unit ->
        unit |> Repo.reload!() |> Unit.clear_awaiting_decision_changeset() |> Repo.update!()
      end)

    {live, ended} =
      closed
      |> Enum.map(&{&1, Units.current_target(&1)})
      |> Enum.split_with(fn {_unit, target} -> target && TargetStatus.cancellable?(target.status) end)

    with :ok <- live |> Enum.map(&elem(&1, 1)) |> Enum.uniq_by(& &1.id) |> resume(),
         {:ok, _searches} <- Targets.seek_again(pursuit, Enum.map(ended, &elem(&1, 0))) do
      :ok
    end
  end

  defp resume(targets) do
    Enum.reduce_while(targets, :ok, fn target, :ok ->
      case resume_one(target) do
        {:ok, _target} -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp resume_one(%Target{} = target) do
    if Target.stopped_to_ask?(target),
      do: target |> Target.search_afresh_changeset() |> Targets.start_seeking(),
      else: target |> Target.restart_stall_window_changeset() |> Repo.update()
  end
end
