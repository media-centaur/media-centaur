defmodule MediaCentaur.Acquisition.Pursuits.Snapshot do
  @moduledoc """
  Frozen view of one unit's world at one instant, consumed by Policy.

  The watcher loop runs per unit (ADR-055): the unit carries the
  attempt thread and observation timestamps; the pursuit rides along
  for the goal-level facts Policy still needs (lifecycle state,
  criteria), and the current target for what was observed of its download.
  The live queue is not here: everything Policy decides on is saved on the
  target by `Pursuits.Observations`.
  """

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Thresholds, Unit}
  alias MediaCentaur.Acquisition.Target

  @enforce_keys [:pursuit, :unit, :current_target, :now, :thresholds]
  defstruct [
    :pursuit,
    :unit,
    :current_target,
    :now,
    :thresholds,
    :stall_observed?,
    :stall_window_elapsed?,
    :zero_seeders_observed?,
    :zero_seeders_window_elapsed?
  ]

  @type t :: %__MODULE__{
          pursuit: Pursuit.t(),
          unit: Unit.t(),
          current_target: Target.t() | nil,
          now: DateTime.t(),
          thresholds: Thresholds.t(),
          stall_observed?: boolean() | nil,
          stall_window_elapsed?: boolean() | nil,
          zero_seeders_observed?: boolean() | nil,
          zero_seeders_window_elapsed?: boolean() | nil
        }
end
