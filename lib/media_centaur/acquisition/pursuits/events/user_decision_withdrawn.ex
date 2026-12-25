defmodule MediaCentaur.Acquisition.Pursuits.Events.UserDecisionWithdrawn do
  @moduledoc "Recorded when the user withdraws the question instead of picking a release."

  use MediaCentaur.Acquisition.Pursuits.Events.Define,
    kind: "user_decision_withdrawn",
    payload_keys: []
end
