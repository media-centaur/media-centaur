defmodule MediaCentaur.Acquisition.Pursuits.Action do
  @moduledoc """
  Discriminated union returned by `Pursuits.Policy.evaluate/1`.

  The Watcher dispatches each variant to a single command:

      :no_action                       -> (skip)
      {:fail_target, reason}           -> Commands.FailTarget
      {:request_decision, prompt}      -> Commands.RequestDecision

  Both are about the unit's current target, so the Watcher dispatches each once
  for all the units that share the target.

  ## Variant ↔ Policy ↔ Watcher contract

  Adding a new action variant is a three-step change:

    1. Extend the type below.
    2. Have `Pursuits.Policy.evaluate/1` produce it.
    3. Add a matching `Pursuits.Watcher.dispatch/2` clause.

  Skipping step 3 means the Watcher would crash on the new variant; the
  type definition is the only place that names every clause the
  dispatcher must handle.
  """

  @type t ::
          :no_action
          | {:fail_target, :download_failed | :never_taken | :zero_seeders}
          | {:request_decision, prompt :: String.t()}
end
