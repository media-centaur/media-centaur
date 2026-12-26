defmodule MediaCentaur.EpisodeMapping.Placement do
  @moduledoc """
  A proposed link from an artifact to a **position** on the canonical
  spine. The atom of an `Interpretation` — confirming an interpretation
  turns its placements into real file↔episode links, never fabricated
  structure.

  A position is an episode range, `{season, first, count}`: `count`
  consecutive episodes of a season from `first` on, 1 in the ordinary
  case. It is how everything in episode mapping says where a file is or
  goes: what the engine decides, where the library has a file now, what a
  person confirms.
  """

  alias MediaCentaur.EpisodeMapping.SpineNode

  @enforce_keys [:artifact_id, :season, :episode, :episode_count]
  defstruct [:artifact_id, :season, :episode, :episode_count]

  @type position :: {season :: integer(), first :: integer(), count :: pos_integer()}

  @type t :: %__MODULE__{
          artifact_id: String.t(),
          season: integer(),
          episode: integer(),
          episode_count: pos_integer()
        }

  @spec new(String.t(), position()) :: t()
  def new(artifact_id, {season, episode, count}),
    do: %__MODULE__{artifact_id: artifact_id, season: season, episode: episode, episode_count: count}

  @spec position(t()) :: position()
  def position(%__MODULE__{season: season, episode: episode, episode_count: count}),
    do: {season, episode, count}

  @doc "The `{season, episode}` of every episode a position covers, in order."
  @spec covered(position()) :: [{integer(), integer()}]
  def covered({season, first, count}),
    do: for(episode <- first..(first + count - 1)//1, do: {season, episode})

  @doc "The spine's nodes a position covers, or nil when the spine lacks one of them."
  @spec nodes([SpineNode.t()], position()) :: [SpineNode.t()] | nil
  def nodes(spine, position) do
    covered = covered(position)
    nodes = Enum.filter(spine, &({&1.season, &1.episode} in covered))
    if length(nodes) == length(covered), do: Enum.sort_by(nodes, & &1.episode)
  end
end
