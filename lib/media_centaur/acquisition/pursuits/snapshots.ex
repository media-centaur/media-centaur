defmodule MediaCentaur.Acquisition.Pursuits.Snapshots do
  @moduledoc "Assembles the `Snapshot` that `Policy` decides on."

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Snapshot, Thresholds, Unit}
  alias MediaCentaur.Acquisition.Target

  @doc """
  The Snapshot of one unit (ADR-055: the watcher loop runs per unit) and its
  current target, or nil when it has none. The `*_observed?` and
  `*_window_elapsed?` flags come from the target's observation windows, which
  `Pursuits.Observations.observe!/4` keeps current on every queue snapshot.
  """
  @spec build(Pursuit.t(), Unit.t(), Target.t() | nil) :: Snapshot.t()
  def build(%Pursuit{} = pursuit, %Unit{} = unit, current_target) do
    now = DateTime.utc_now(:second)
    thresholds = Thresholds.load()

    %Snapshot{
      pursuit: pursuit,
      unit: unit,
      current_target: current_target,
      now: now,
      thresholds: thresholds,
      stall_observed?: not is_nil(stall_first_seen_at(current_target)),
      stall_window_elapsed?:
        window_elapsed?(stall_first_seen_at(current_target), thresholds.stall_window_hours, now),
      zero_seeders_observed?: not is_nil(zero_seeders_first_seen_at(current_target)),
      zero_seeders_window_elapsed?:
        window_elapsed?(
          zero_seeders_first_seen_at(current_target),
          thresholds.zero_seeders_window_hours,
          now
        )
    }
  end

  # The observation windows live on the target — they are readings of one
  # download, and a release may cover many units (`Pursuits.TargetUnit`), so a
  # unit-level copy would be N identical rows that could disagree mid-pass.
  defp stall_first_seen_at(%Target{stall_first_seen_at: at}), do: at
  defp stall_first_seen_at(nil), do: nil

  defp zero_seeders_first_seen_at(%Target{zero_seeders_first_seen_at: at}), do: at
  defp zero_seeders_first_seen_at(nil), do: nil

  defp window_elapsed?(nil, _hours, _now), do: false

  defp window_elapsed?(%DateTime{} = first_seen, hours, %DateTime{} = now) do
    DateTime.diff(now, first_seen, :second) >= hours * 3600
  end
end
