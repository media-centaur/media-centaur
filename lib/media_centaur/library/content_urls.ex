defmodule MediaCentaur.Library.ContentUrls do
  @moduledoc """
  Materialises the virtual `:content_url` field on fetched records from
  the WatchedFile chain.

  The leaf types `Movie`, `Episode`, and `VideoObject` carry
  `content_url` as a *virtual* schema field — Library Schema v2 Phase 2
  Task I dropped the persisted column, so the on-disk path now lives
  only on `library_watched_files.file_path`, reachable via
  `PlayableItem`. This module is the single read-time seam that stamps
  the virtual back onto the struct, so downstream consumers
  (`EntityShape`, `EpisodeOrder`, `MovieOrder`, the detail panel) keep
  their natural `record.content_url` reads.

  `populate/1` walks the record's preloaded `playable_items.watched_files`
  and records the playing file's `file_path` on the leaf, stamping `nil`
  when no WatchedFile is linked — the same shape the dropped column
  carried. A leaf's `playable_items` are the items that cover it (for an
  episode, through `Library.EpisodeCoverage`), and the one it plays is
  the first in `PlayableItems.in_choice_order/2` with a file; an episode
  is also stamped with that item's episode range
  (`range_first_episode_id`, `range_episode_count`). The playing file is the head of the preloaded list, because
  `required_preload/0` loads the files in `Library.Files.by_playing_order/1`. Containers recurse: `:seasons → :episodes` for
  `TVSeries`, `:movies` for `MovieSeries`.

  Callers must preload `required_preload/0` at the leaf level, never a
  bare `playable_items: :watched_files`, whose file order is whatever the
  database returned. `Library.Containers.full_preloads_by_type/0` and
  every `Containers.fetch*` path already include it.
  """

  alias MediaCentaur.Library.{
    Episode,
    Files,
    Movie,
    MovieSeries,
    PlayableItem,
    PlayableItems,
    Season,
    TVSeries,
    VideoObject,
    WatchedFile
  }

  @doc """
  The preload chain `populate/1` needs at the leaf level.

  Owned here rather than by each caller so the stamping rule and the
  preload it depends on can never drift apart.
  """
  @spec required_preload() :: keyword()
  def required_preload, do: [playable_items: [watched_files: Files.by_playing_order()]]

  @doc """
  Stamps `:content_url` on a record and any preloaded leaves beneath it.

  Returns the record unchanged when it carries no `content_url` surface,
  and `nil` for `nil` so it composes in a fetch pipeline.
  """
  @spec populate(struct() | nil) :: struct() | nil
  def populate(nil), do: nil

  def populate(%Movie{} = movie), do: populate_leaf(movie)

  def populate(%Episode{} = episode), do: populate_leaf(episode)

  def populate(%VideoObject{} = video), do: populate_leaf(video)

  def populate(%TVSeries{seasons: seasons} = tv_series) when is_list(seasons) do
    %{tv_series | seasons: Enum.map(seasons, &populate_season/1)}
  end

  def populate(%MovieSeries{movies: movies} = movie_series) when is_list(movies) do
    %{movie_series | movies: Enum.map(movies, &populate_leaf/1)}
  end

  def populate(other), do: other

  defp populate_season(%Season{episodes: episodes} = season) when is_list(episodes) do
    %{season | episodes: Enum.map(episodes, &populate_leaf/1)}
  end

  defp populate_season(season), do: season

  defp populate_leaf(%{playable_items: playable_items} = leaf) when is_list(playable_items) do
    # A leaf with several items (cuts of a movie, or an episode that
    # an earlier episode's range also reaches) plays the first in
    # choice order that has a file.
    playing =
      playable_items
      |> PlayableItems.in_choice_order(leaf.id)
      |> Enum.find(
        &match?(
          %PlayableItem{watched_files: [%WatchedFile{file_path: path} | _]} when is_binary(path),
          &1
        )
      )

    stamp(leaf, playing)
  end

  defp populate_leaf(%{playable_items: %Ecto.Association.NotLoaded{}} = leaf) do
    # Loud failure replaces a Phase 2 silent-nil: callers must preload
    # `playable_items: :watched_files`. The pre-Phase-3.2 silent path
    # masked missing-preload bugs (leaf rendered with `content_url:
    # nil`) until the consumer dereferenced the missing field at render
    # time. Raising here surfaces the bug at the test boundary instead.
    raise ArgumentError,
          "ContentUrls.populate/1 called on #{inspect(leaf.__struct__)} without :playable_items preloaded. " <>
            "Preload `ContentUrls.required_preload/0` before calling this function."
  end

  defp populate_leaf(leaf), do: leaf

  defp stamp(leaf, nil), do: %{leaf | content_url: nil}

  # An episode also states the range of the item it plays.
  defp stamp(
         %Episode{} = episode,
         %PlayableItem{watched_files: [%WatchedFile{file_path: path} | _]} = item
       ) do
    %{
      episode
      | content_url: path,
        range_first_episode_id: item.container_id,
        range_episode_count: item.episode_count
    }
  end

  defp stamp(leaf, %PlayableItem{watched_files: [%WatchedFile{file_path: path} | _]}),
    do: %{leaf | content_url: path}
end
