defmodule MediaCentaur.Acquisition.Pursuits.Events.TargetChanged do
  @moduledoc """
  Recorded when a unit gets a new target because its release failed
  (`Commands.FailTarget`). `target_id` is the **new** target.
  """

  use MediaCentaur.Acquisition.Pursuits.Events.Define,
    kind: "target_changed",
    payload_keys: [:target_id]
end
