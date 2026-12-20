defmodule MediaCentaur.Library do
  use Boundary,
    deps: [MediaCentaur.Profiles, MediaCentaur.Retention, MediaCentaur.Subtitles],
    exports: [
      Supervisor,
      AbsenceSweeper,
      Browser,
      ChangeLog,
      Completeness,
      Containers,
      ContentUrls,
      Deletion,
      EntityCascade,
      EntityShape,
      EntityView,
      Episode,
      EpisodeCoverage,
      EpisodeOrder,
      EpisodeOrder.Item,
      Episodes,
      Events,
      Events.EntitiesChanged,
      Events.MoviesAdded,
      ExternalId,
      ExternalIds,
      Extra,
      ExtraFile,
      Extras,
      FileEventHandler,
      FilePresence,
      Files,
      Rematch,
      Image,
      ImageCache,
      ImageHealth,
      Images,
      MediaFileAvailability,
      MediaInfo,
      PlaybackOverride,
      PlaybackOverrides,
      ModalEntry,
      Movie,
      MovieOrder,
      MovieSeries,
      Presentable,
      Person,
      PlayableItem,
      PlayableItems,
      Artwork,
      Progress,
      Progress.Events,
      Progress.Events.ProgressFlushed,
      Progress.Events.ProgressHydrated,
      Progress.Events.ProgressTicked,
      Progress.Worker,
      ProgressRecords,
      Relink,
      SearchIndex,
      Sidecars,
      Season,
      Seasons,
      Stats,
      TitleProgress,
      TVSeries,
      TypeResolver,
      VideoObject,
      Views,
      Views.BrowseItem,
      Views.ContinueWatching,
      Views.ContinueWatchingItem,
      Views.Detail,
      Views.DetailItem,
      Views.DetailItem.WatchedFile,
      Views.HeroCandidates,
      Views.HeroCandidatesItem,
      Views.RecentlyAdded,
      Views.RecentlyAddedItem,
      WatchedFile
    ]

  @moduledoc """
  The media library context.

  Nearly all of the library lives in modules beneath this one, each
  owning a single idea. This module keeps only what belongs to the
  context as a whole — subscribing to change events, and the home-page
  feed delegators the `Views.*` projections read through.

  ## Where things live

  | Concern | Module |
  |---|---|
  | Container records (TVSeries / MovieSeries / Movie / VideoObject) | `Library.Containers` |
  | Seasons, episodes, extras | `Library.Seasons`, `Library.Episodes`, `Library.Extras` |
  | Playable-leaf identity | `Library.PlayableItems` |
  | Files on disk (WatchedFile + ExtraFile) | `Library.Files` |
  | Probed technical metadata | `Library.MediaInfo` |
  | Relink-on-move | `Library.Relink`, `Library.MoveMatcher` |
  | Watch state (DB) | `Library.ProgressRecords` |
  | Watch state (in-memory projection) | `Library.Progress` |
  | Artwork | `Library.Images`, `Library.Artwork`, `Library.ImageHealth` |
  | External identifiers | `Library.ExternalIds` |
  | Remembered audio/subtitle tracks | `Library.PlaybackOverrides` |
  | Movie-vs-collection hoist rule | `Library.Presentable`, `Library.PresentableQueries` |
  | Detail-modal view-model | `Library.ModalEntry` |
  | Search catalogue | `Library.SearchIndex` |
  | Status-page counts | `Library.Stats` |
  | Change feed | `Library.ChangeLog` |
  | Idempotent write primitives | `Library.Writes` |
  | Read projections | `Library.Views.*`, `Library.Browser`, `Library.HomeFeed` |
  """

  alias MediaCentaur.Library.{HomeFeed, Helpers}
  alias MediaCentaur.Topics

  @doc "Subscribe the caller to library entity change events."
  @spec subscribe() :: :ok | {:error, term()}
  def subscribe do
    Topics.subscribe(Topics.library_updates())
  end

  @doc """
  Broadcasts `{:entities_changed, entity_ids}` to the `"library:updates"`
  PubSub topic.
  """
  defdelegate broadcast_entities_changed(entity_ids), to: Helpers

  @doc "The image server reports a library artwork path it could not serve — see `Library.Images.report_missing_file/1`."
  defdelegate report_missing_artwork_file(relative_path),
    to: MediaCentaur.Library.Images,
    as: :report_missing_file

  @doc "See `MediaCentaur.Library.HomeFeed.list_in_progress/2` (one profile's Continue Watching)."
  def list_in_progress(profile_id, opts \\ []), do: HomeFeed.list_in_progress(profile_id, opts)

  @doc "See `MediaCentaur.Library.ProgressRecords.watched_tv_series/1`."
  @spec watched_tv_series(String.t()) :: [map()]
  defdelegate watched_tv_series(profile_id), to: MediaCentaur.Library.ProgressRecords

  @doc "See `MediaCentaur.Library.ProgressRecords.last_watched_episode/2`."
  @spec last_watched_episode(String.t(), integer()) :: {pos_integer(), pos_integer()} | nil
  defdelegate last_watched_episode(profile_id, tmdb_id), to: MediaCentaur.Library.ProgressRecords

  @doc "See `MediaCentaur.Library.HomeFeed.list_recently_added/1`."
  def list_recently_added(opts \\ []), do: HomeFeed.list_recently_added(opts)

  @doc "See `MediaCentaur.Library.HomeFeed.list_hero_candidates/1`."
  def list_hero_candidates(opts \\ []), do: HomeFeed.list_hero_candidates(opts)
end
