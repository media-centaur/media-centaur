defmodule MediaCentaur.Acquisition.Pursuits.Events.PursuitDismissed do
  @moduledoc "Recorded when a person dismisses a pursuit that gave up."

  use MediaCentaur.Acquisition.Pursuits.Events.Define,
    kind: "pursuit_dismissed",
    payload_keys: []
end
