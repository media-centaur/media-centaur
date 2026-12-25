defmodule MediaCentaurWeb.StatusLive.SubsystemView do
  @moduledoc "Typed view-model for one subsystem tile (MC0008 typed-attr target)."

  @enforce_keys [:component, :label, :glyph, :state, :error_count, :warning_count]
  defstruct [:component, :label, :glyph, :state, :error_count, :warning_count, :missing]

  @type t :: %__MODULE__{
          component: atom(),
          label: String.t(),
          glyph: String.t(),
          state: :ok | :dormant | :warning | :error,
          # The prerequisite a dormant tile lacks (`HealthBoard.dormant_remedy/1`).
          missing: atom() | nil,
          error_count: non_neg_integer(),
          warning_count: non_neg_integer()
        }
end
