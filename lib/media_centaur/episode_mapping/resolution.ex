defmodule MediaCentaur.EpisodeMapping.Resolution do
  @moduledoc """
  The engine's verdict for one show's batch. It
  maps the placement states onto distinct fields rather than tagging
  each placement:

  - `recommended` — the synthesized best mapping for the unpinned batch (the
    `model: :recommended` interpretation), or `nil` when nothing could be
    placed. It always awaits the user: only `Engine.place/3` links without
    one.
  - `alternatives` — the raw per-model interpretations, ranked by confidence,
    for the review surface (the collapsed alternative chips).
  - `pinned` — user-overridden placements the engine honored (models
    re-propose around them, never overturn).
  - `unplaced` — artifact ids no model could place (fully manual).
  """

  alias MediaCentaur.EpisodeMapping.{Interpretation, Placement}

  defstruct recommended: nil, alternatives: [], pinned: [], unplaced: []

  @type t :: %__MODULE__{
          recommended: Interpretation.t() | nil,
          alternatives: [Interpretation.t()],
          pinned: [Placement.t()],
          unplaced: [String.t()]
        }
end
