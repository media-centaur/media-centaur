defmodule MediaCentaur.Library.EpisodeCoverage do
  @moduledoc """
  Coverage: which playable items cover which episodes. One row per
  `(episode, playable item)` pair, read from the `library_episode_coverage`
  view and never written.

  A playable item of an episode covers an episode range: the episode its
  `container_id` names and the `episode_count - 1` that follow it in the
  same season (`MediaCentaur.Library.PlayableItem`). This is the one
  definition of that. Every question asked from the episode's side (does
  it have a file, is it watched, which item plays it) joins here, never
  on `container_id`, which names only the first episode covered.

  Reading `container_id` stays right from the item's side: it climbs to
  the item's season and series, and it is where the item's range starts.
  """
  use Ecto.Schema

  @primary_key false
  @foreign_key_type Ecto.UUID

  @type t :: %__MODULE__{}

  schema "library_episode_coverage" do
    belongs_to :episode, MediaCentaur.Library.Episode
    belongs_to :playable_item, MediaCentaur.Library.PlayableItem
  end
end
