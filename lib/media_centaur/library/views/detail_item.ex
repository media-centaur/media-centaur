defmodule MediaCentaur.Library.Views.DetailItem do
  @moduledoc """
  View-model for a single playable leaf (one `Library.PlayableItem`) plus
  the container metadata the detail panel renders. The public read
  contract of `MediaCentaur.Library.Views.detail/1` and
  `MediaCentaur.Library.Views.detail_by_container/2`.

  Per ADR-041, this struct decouples render shape from storage shape —
  UI consumers depend only on the field set declared here, not on the
  source-of-truth Ecto schemas.

  ## Composition with other view-models

  This projection holds Library-context-owned **static** data only.
  Two slices are deliberately overlaid by consumers at read time
  rather than embedded here:

    * **Watch progress** — embedding it would invalidate the
      projection on every playback position-tick.
      `Library.Progress.get/2` (Pillar-2 GenServer, ETS-backed,
      microsecond reads) is the canonical hot read; consumers
      overlay it onto `DetailItem.Episode` / `DetailItem.MovieEntry`
      at render time (same pattern as `BrowseItem` in Phase 3.1).
    * **Cross-context overlays** — `ReleaseTracking` releases,
      `Playback.MpvSession` now-playing, and a title's rung are
      composed at the LiveView layer, not in the projection.

  ## Field set

    * `:playable_item_id`           — UUID of the underlying `PlayableItem` (table key).
    * `:container_type`             — `:movie | :episode | :video_object` (leaf-level type).
    * `:container_id`               — UUID of the leaf container (Movie / Episode / VideoObject).
    * `:name`                       — leaf name (episode name) OR container name for solo containers.
    * `:position`                   — 1-based position of the PlayableItem within its container.
    * `:duration_seconds`           — leaf playback duration.
    * `:date_published`             — leaf-level publish date (falls back to container).
    * `:description`                — leaf-level description (falls back to container).
    * `:parent_container_type`      — for Episodes, `:tv_series`; nil otherwise.
    * `:parent_container_id`        — for Episodes, the TVSeries UUID; nil otherwise.
    * `:parent_container_name`      — for Episodes, the TVSeries name; nil otherwise.
    * `:container_name`             — top-level entity display name (TVSeries name for an
                                       episode, Movie name for a movie, etc.).
    * `:container_description`      — top-level entity description.
    * `:container_date_published`   — top-level container release date (movie release date,
                                       TVSeries first air date).
    * `:container_url`              — TMDB URL on the container.
    * `:container_tagline`          — marketing tagline (Movie / TVSeries).
    * `:container_genres`           — list of genre strings.
    * `:container_studio`           — production studio (Movie).
    * `:container_country_code`     — ISO 3166 country code.
    * `:container_original_language` — ISO 639 language code.
    * `:container_network`          — broadcast network (TVSeries).
    * `:container_status`           — production status atom.
    * `:container_duration_seconds` — runtime in seconds (Movie / Episode).
    * `:container_content_rating`   — MPAA/TV rating (Movie).
    * `:container_aggregate_rating` — float rating (Movie / TVSeries).
    * `:container_vote_count`       — TMDB vote count.
    * `:container_number_of_seasons` — TVSeries season count.
    * `:container_director`         — director name (Movie only).
    * `:shared_key`                 — the `{entity_type, entity_id}` grouping this row belongs
                                       to. `Views.Detail` stores the entity-level fields
                                       (`:cast`, `:crew`, `:seasons`, `:movies`, `:images`,
                                       `:external_ids`) once per key in a companion ETS table
                                       and re-attaches them on read — ETS deep-copies every
                                       row, so storing them inline duplicated one series' cast
                                       into all of its episodes' rows.
    * `:cast`                       — `[%Library.Person{}]` embedded cast list.
    * `:crew`                       — `[%Library.Person{}]` embedded crew list.
    * `:extras`                     — `[%Library.Extra{}]` bonus features.
    * `:external_ids`               — `[%Library.ExternalId{}]` ID rows (TMDB, IMDB, etc.).
    * `:imdb_id`                    — convenience: IMDB id pulled from external_ids.
    * `:tmdb_id`                    — convenience: TMDB id pulled from external_ids.
    * `:present?`                   — `true` when at least one backing WatchedFile exists for
                                       the PlayableItem. Presence is structural after Phase 3
                                       (`WatchedFile.file_presence_id` FK with cascade-delete
                                       from `Library.FilePresence`).
    * `:images`                     — `[%Library.Image{}]` for hero / poster / logo render.
    * `:seasons`                    — `[%DetailItem.Season{}]` for TV-series containers
                                       (nil for movie / movie_series / video_object).
    * `:movies`                     — `[%DetailItem.MovieEntry{}]` for MovieSeries containers
                                       (nil for movie / tv_series / video_object).
    * `:watched_files`              — `[%DetailItem.WatchedFile{}]` — backing files on disk for
                                       this leaf's PlayableItem. Drives the modal's
                                       delete-file UX.
    * `:subtitle_tracks`            — `[%DetailItem.SubtitleTrack{}]` — detected subtitle tracks
                                       (embedded streams + sidecar files) for this leaf.
  """

  alias MediaCentaur.Library.EntityView

  @enforce_keys [:playable_item_id, :container_type, :container_id, :name]
  defstruct [
    :playable_item_id,
    :container_type,
    # Materialized hoist decision — how this row should be presented
    # (`:movie | :movie_series | :tv_series | :video_object`). Computed
    # once at build time from the collection's present-movie count so
    # `to_entity_view/1` never has to re-infer it from the struct shape.
    :presented_as,
    :container_id,
    :name,
    :position,
    :duration_seconds,
    :date_published,
    :description,
    :parent_container_type,
    :parent_container_id,
    :parent_container_name,
    :container_name,
    :container_description,
    :container_date_published,
    :container_url,
    :container_tagline,
    :container_genres,
    :container_studio,
    :container_country_code,
    :container_original_language,
    :container_network,
    :container_status,
    :container_duration_seconds,
    :container_content_rating,
    :container_aggregate_rating,
    :container_vote_count,
    :container_number_of_seasons,
    :container_director,
    :shared_key,
    :cast,
    :crew,
    :extras,
    :external_ids,
    :imdb_id,
    :tmdb_id,
    :present?,
    :images,
    :seasons,
    :movies,
    :watched_files,
    :subtitle_tracks,
    available?: true
  ]

  @type container_type :: :movie | :episode | :video_object

  @type t :: %__MODULE__{
          playable_item_id: Ecto.UUID.t(),
          container_type: container_type(),
          presented_as: :movie | :movie_series | :tv_series | :video_object | nil,
          container_id: Ecto.UUID.t(),
          name: String.t(),
          position: integer() | nil,
          duration_seconds: integer() | nil,
          date_published: Date.t() | nil,
          description: String.t() | nil,
          parent_container_type: :tv_series | nil,
          parent_container_id: Ecto.UUID.t() | nil,
          parent_container_name: String.t() | nil,
          container_name: String.t() | nil,
          container_description: String.t() | nil,
          container_date_published: Date.t() | nil,
          container_url: String.t() | nil,
          container_tagline: String.t() | nil,
          container_genres: [String.t()] | nil,
          container_studio: String.t() | nil,
          container_country_code: String.t() | nil,
          container_original_language: String.t() | nil,
          container_network: String.t() | nil,
          container_status: atom() | nil,
          container_duration_seconds: integer() | nil,
          container_content_rating: String.t() | nil,
          container_aggregate_rating: float() | nil,
          container_vote_count: integer() | nil,
          container_number_of_seasons: integer() | nil,
          container_director: String.t() | nil,
          shared_key: {atom(), Ecto.UUID.t()} | nil,
          cast: [struct()] | nil,
          crew: [struct()] | nil,
          extras: [struct()] | nil,
          external_ids: [struct()] | nil,
          imdb_id: String.t() | nil,
          tmdb_id: String.t() | nil,
          present?: boolean() | nil,
          images: [struct()] | nil,
          seasons: [__MODULE__.Season.t()] | nil,
          movies: [__MODULE__.MovieEntry.t()] | nil,
          watched_files: [__MODULE__.WatchedFile.t()] | nil,
          subtitle_tracks: [__MODULE__.SubtitleTrack.t()] | nil,
          available?: boolean()
        }

  defmodule Season do
    @moduledoc """
    A TV-series season bucket inside `DetailItem.seasons`. Carries
    static season metadata + the `Episode` list. Per-episode watch
    progress is overlaid at the consumer (`Library.Progress.get/2`).

    `:episode_list` mirrors the Season schema field — TMDB's episodes for
    the season, including ones the library has no file for. Carried as
    plain maps like the rest of this lean projection, and read by
    `SeriesDetail.build/4` to decide which numbers become
    `EpisodeRow.Missing` and which become `EpisodeRow.Upcoming`.
    """

    @enforce_keys [:season_number, :episodes]
    defstruct [:season_number, :name, :episodes, :episode_list, extras: []]

    @type episode_list_entry :: %{
            episode_number: non_neg_integer(),
            name: String.t() | nil,
            air_date: Date.t() | nil
          }

    @type t :: %__MODULE__{
            season_number: non_neg_integer(),
            name: String.t() | nil,
            episodes: [MediaCentaur.Library.Views.DetailItem.Episode.t()],
            episode_list: [episode_list_entry()] | nil,
            extras: [struct()]
          }
  end

  defmodule Episode do
    @moduledoc """
    A single TV episode inside `DetailItem.Season.episodes`. Static
    episode metadata only. `WatchProgress` is overlaid at the consumer.

    `:content_url` is the file path of the first linked `WatchedFile`
    under the `PlayableItem` the episode plays, which for an episode
    inside another item's range is that item — needed by `TitleProgress` (an
    episode with a file is in the ordered set) and the episode-list
    renderer to wire the play button.

    `:range_first_episode_id` and `:range_episode_count` are the episode
    range that `PlayableItem` covers: its first episode, which is this one
    unless the range started earlier, and how many. The ordered set and
    the episode list hold a range once by them
    (`Library.EpisodeOrder.items/1`).

    `:images` carries per-episode `Library.Image` rows (typically a
    `"thumb"` for the episode-row render). Defaults to `[]` so consumers
    that dot-access `:images` cannot `KeyError` on episodes without
    artwork.

    `:cast_person_ids` is the episode's cast membership — TMDB person
    ids referencing the parent series' aggregate-cast embeds (see
    `Library.Episode`). Read by the Cast view to lead with the
    play-target episode's cast. `[]` for pre-backfill rows.
    """

    @enforce_keys [:episode_id, :playable_item_id, :season_number, :episode_number, :name]
    defstruct [
      :episode_id,
      :playable_item_id,
      :season_number,
      :episode_number,
      :name,
      :description,
      :date_published,
      :duration_seconds,
      :present?,
      :content_url,
      :range_first_episode_id,
      range_episode_count: 1,
      images: [],
      cast_person_ids: []
    ]

    @type t :: %__MODULE__{
            episode_id: Ecto.UUID.t(),
            playable_item_id: Ecto.UUID.t(),
            season_number: non_neg_integer(),
            episode_number: non_neg_integer(),
            name: String.t(),
            description: String.t() | nil,
            date_published: Date.t() | nil,
            duration_seconds: integer() | nil,
            present?: boolean() | nil,
            content_url: String.t() | nil,
            range_first_episode_id: Ecto.UUID.t() | nil,
            range_episode_count: pos_integer(),
            images: [struct()],
            cast_person_ids: [integer()]
          }
  end

  defmodule MovieEntry do
    @moduledoc """
    A single constituent movie inside `DetailItem.movies` for a
    MovieSeries container. Static movie metadata; `WatchProgress` is
    overlaid at the consumer.

    Carries the member movie's **full detail fields** (tagline, facet
    facts, cast, crew), because the movie-first collection modal
    (UIDR-023) renders a selected member through the same panel a
    standalone movie gets — the member map must be able to stand in for
    a `:movie` entity map.

    `:images` carries the movie's own `Library.Image` rows (typically a
    `"poster"` for the rail tile). `:tmdb_id` is the parsed TMDB id from
    the movie's external ids — the key the release-tracking overlay's
    `part_tmdb_id` matches against.
    """

    @enforce_keys [:movie_id, :playable_item_id, :name]
    defstruct [
      :movie_id,
      :playable_item_id,
      :name,
      :date_published,
      :collection_position,
      :content_url,
      :present?,
      :description,
      :duration_seconds,
      :tmdb_id,
      :tagline,
      :genres,
      :studio,
      :country_code,
      :original_language,
      :status,
      :content_rating,
      :aggregate_rating_value,
      :vote_count,
      :director,
      cast: [],
      crew: [],
      images: []
    ]

    @type t :: %__MODULE__{
            movie_id: Ecto.UUID.t(),
            playable_item_id: Ecto.UUID.t(),
            name: String.t(),
            date_published: Date.t() | nil,
            collection_position: integer() | nil,
            content_url: String.t() | nil,
            present?: boolean() | nil,
            description: String.t() | nil,
            duration_seconds: non_neg_integer() | nil,
            tmdb_id: integer() | nil,
            tagline: String.t() | nil,
            genres: [String.t()] | nil,
            studio: String.t() | nil,
            country_code: String.t() | nil,
            original_language: String.t() | nil,
            status: atom() | nil,
            content_rating: String.t() | nil,
            aggregate_rating_value: float() | nil,
            vote_count: integer() | nil,
            director: String.t() | nil,
            cast: [struct()],
            crew: [struct()],
            images: [struct()]
          }
  end

  defmodule WatchedFile do
    @moduledoc """
    A backing file on disk for a leaf's `PlayableItem`. The modal's
    delete-file UX renders one row per `WatchedFile`; the More-info
    pane renders `media_info` (when probed) so the file's own claims —
    container title, measured duration, codecs — sit next to the
    matched metadata.
    """

    @enforce_keys [:path, :media_dir]
    defstruct [:path, :media_dir, :media_info]

    @typedoc """
    Probed technical metadata (`Library.FileMediaInfo`), or nil when
    the file hasn't been probed (missing ffprobe, pre-feature import).
    """
    @type media_info :: %{
            container_title: String.t() | nil,
            duration_seconds: non_neg_integer() | nil,
            video_codec: String.t() | nil,
            width: pos_integer() | nil,
            height: pos_integer() | nil,
            audio_summary: String.t() | nil
          }

    @type t :: %__MODULE__{
            path: String.t(),
            media_dir: String.t(),
            media_info: media_info() | nil
          }
  end

  defmodule SubtitleTrack do
    @moduledoc """
    A detected subtitle track. `:embedded` tracks live inside the
    video container (`source` is the ffmpeg stream index); `:sidecar`
    tracks are external `.srt` / `.ass` files (`source` is the
    sidecar path).
    """

    @enforce_keys [:kind, :language]
    defstruct [:kind, :language, :source]

    @type kind :: :embedded | :sidecar
    @type t :: %__MODULE__{
            kind: kind(),
            language: String.t(),
            source: String.t() | nil
          }
  end

  @doc """
  Adapts a `DetailItem` into the `MediaCentaur.Library.EntityView` the
  detail components, `MediaCentaurWeb.ViewModel.SeriesDetail` /
  `CollectionDetail`, `Library.ModalEntry` and
  `Playback.ProgressBroadcaster` consume — the projection-sourced
  counterpart of `Library.EntityShape.to_entity_view/2`.

  Dispatches on the materialized `presented_as` (falling back to the
  container types for rows built without it):

    * `:tv_series` → the series view; the row is the canonical episode
      carrying the full `:seasons` tree.
    * `:movie_series` → the collection view; the row is a constituent
      movie carrying the full `:movies` list.
    * `:movie` → a standalone or hoisted-collection movie, with
      `:collection` naming the collection it belongs to.
    * `:video_object` → a video object.

  Pure: no DB, no side effects.
  """
  @spec to_entity_view(t()) :: EntityView.t()
  def to_entity_view(%__MODULE__{presented_as: :tv_series} = item), do: tv_series_entity_view(item)
  def to_entity_view(%__MODULE__{presented_as: :movie_series} = item), do: movie_series_entity_view(item)
  def to_entity_view(%__MODULE__{presented_as: :movie} = item), do: movie_entity_view(item)
  def to_entity_view(%__MODULE__{presented_as: :video_object} = item), do: video_object_entity_view(item)

  def to_entity_view(%__MODULE__{parent_container_type: :tv_series} = item),
    do: tv_series_entity_view(item)

  def to_entity_view(%__MODULE__{parent_container_type: :movie_series, container_type: :movie} = item),
    do: movie_series_entity_view(item)

  def to_entity_view(%__MODULE__{container_type: :movie} = item), do: movie_entity_view(item)

  def to_entity_view(%__MODULE__{container_type: :video_object} = item),
    do: video_object_entity_view(item)

  defp tv_series_entity_view(%__MODULE__{} = item) do
    struct!(EntityView,
      id: item.parent_container_id,
      type: :tv_series,
      collection: nil,
      name: item.container_name,
      description: item.container_description,
      date_published: item.container_date_published,
      content_url: nil,
      url: item.container_url,
      tagline: item.container_tagline,
      genres: item.container_genres,
      studio: item.container_studio,
      country_code: item.container_country_code,
      original_language: item.container_original_language,
      network: item.container_network,
      status: item.container_status,
      duration_seconds: item.container_duration_seconds,
      content_rating: item.container_content_rating,
      aggregate_rating_value: item.container_aggregate_rating,
      vote_count: item.container_vote_count,
      number_of_seasons: item.container_number_of_seasons,
      director: nil,
      cast: item.cast || [],
      crew: item.crew || [],
      extras: item.extras || [],
      external_ids: item.external_ids || [],
      imdb_id: item.imdb_id,
      tmdb_id: item.tmdb_id,
      images: item.images || [],
      available?: item.available?,
      seasons: Enum.map(item.seasons || [], &season_to_map(&1, item.available?)),
      movies: [],
      watched_files: item.watched_files || [],
      subtitle_tracks: [],
      extra_progress: [],
      watch_progress: [],
      inserted_at: nil,
      updated_at: nil,
      playback_override: nil
    )
  end

  defp movie_series_entity_view(%__MODULE__{} = item) do
    struct!(EntityView,
      id: item.parent_container_id,
      type: :movie_series,
      collection: nil,
      name: item.container_name,
      description: item.container_description,
      date_published: item.container_date_published,
      content_url: nil,
      url: item.container_url,
      tagline: item.container_tagline,
      genres: item.container_genres,
      studio: item.container_studio,
      country_code: item.container_country_code,
      original_language: item.container_original_language,
      network: nil,
      status: item.container_status,
      duration_seconds: nil,
      content_rating: item.container_content_rating,
      aggregate_rating_value: item.container_aggregate_rating,
      vote_count: item.container_vote_count,
      number_of_seasons: nil,
      director: nil,
      cast: item.cast || [],
      crew: item.crew || [],
      extras: item.extras || [],
      external_ids: item.external_ids || [],
      imdb_id: item.imdb_id,
      tmdb_id: item.tmdb_id,
      images: item.images || [],
      available?: item.available?,
      seasons: [],
      movies: Enum.map(item.movies || [], &movie_entry_to_map(&1, item.available?)),
      watched_files: item.watched_files || [],
      subtitle_tracks: [],
      extra_progress: [],
      watch_progress: [],
      inserted_at: nil,
      updated_at: nil,
      playback_override: nil
    )
  end

  defp movie_entity_view(%__MODULE__{} = item) do
    struct!(EntityView,
      id: item.container_id,
      type: :movie,
      collection: collection_ref(item),
      name: item.container_name,
      description: item.container_description,
      date_published: item.date_published,
      content_url: first_watched_file_path(item),
      url: item.container_url,
      tagline: item.container_tagline,
      genres: item.container_genres,
      studio: item.container_studio,
      country_code: item.container_country_code,
      original_language: item.container_original_language,
      network: nil,
      status: item.container_status,
      duration_seconds: item.container_duration_seconds,
      content_rating: item.container_content_rating,
      aggregate_rating_value: item.container_aggregate_rating,
      vote_count: item.container_vote_count,
      number_of_seasons: nil,
      director: item.container_director,
      cast: item.cast || [],
      crew: item.crew || [],
      extras: item.extras || [],
      external_ids: item.external_ids || [],
      imdb_id: item.imdb_id,
      tmdb_id: item.tmdb_id,
      images: item.images || [],
      available?: item.available?,
      seasons: [],
      movies: [],
      watched_files: item.watched_files || [],
      subtitle_tracks: item.subtitle_tracks || [],
      extra_progress: [],
      watch_progress: [],
      inserted_at: nil,
      updated_at: nil,
      playback_override: nil
    )
  end

  defp video_object_entity_view(%__MODULE__{} = item) do
    struct!(EntityView,
      id: item.container_id,
      type: :video_object,
      collection: nil,
      name: item.container_name,
      description: item.container_description,
      date_published: item.date_published,
      content_url: first_watched_file_path(item),
      url: item.container_url,
      tagline: nil,
      genres: item.container_genres,
      studio: nil,
      country_code: item.container_country_code,
      original_language: item.container_original_language,
      network: nil,
      status: nil,
      duration_seconds: item.container_duration_seconds,
      content_rating: nil,
      aggregate_rating_value: item.container_aggregate_rating,
      vote_count: item.container_vote_count,
      number_of_seasons: nil,
      director: nil,
      cast: item.cast || [],
      crew: item.crew || [],
      extras: item.extras || [],
      external_ids: item.external_ids || [],
      imdb_id: item.imdb_id,
      tmdb_id: item.tmdb_id,
      images: item.images || [],
      available?: item.available?,
      seasons: [],
      movies: [],
      watched_files: item.watched_files || [],
      subtitle_tracks: item.subtitle_tracks || [],
      extra_progress: [],
      watch_progress: [],
      inserted_at: nil,
      updated_at: nil,
      playback_override: nil
    )
  end

  # The collection reference carried on a movie view (presented_as :movie)
  # so the detail surface can show a "Part of <collection>" badge without
  # the movie morphing into the collection. nil when the movie isn't in a
  # collection.
  defp collection_ref(%__MODULE__{
         parent_container_type: :movie_series,
         parent_container_id: id,
         parent_container_name: name
       })
       when is_binary(id), do: %{id: id, name: name}

  defp collection_ref(_), do: nil

  # Child shapes carry the entity's `available?` so `LiveHelpers.image_url/2`
  # withholds an episode thumb or a member poster on the same rule as the
  # entity's own artwork.
  defp season_to_map(%__MODULE__.Season{} = season, available?) do
    %{
      season_number: season.season_number,
      name: season.name,
      episode_list: season.episode_list || [],
      extras: season.extras || [],
      episodes: Enum.map(season.episodes || [], &episode_to_map(&1, available?))
    }
  end

  defp episode_to_map(%__MODULE__.Episode{} = episode, available?) do
    %{
      id: episode.episode_id,
      available?: available?,
      episode_number: episode.episode_number,
      name: episode.name,
      description: episode.description,
      date_published: episode.date_published,
      duration_seconds: episode.duration_seconds,
      content_url: episode.content_url,
      range_first_episode_id: episode.range_first_episode_id,
      range_episode_count: episode.range_episode_count,
      images: episode.images || [],
      cast_person_ids: episode.cast_person_ids || []
    }
  end

  defp first_watched_file_path(%__MODULE__{watched_files: [%__MODULE__.WatchedFile{path: path} | _]}),
    do: path

  defp first_watched_file_path(_), do: nil

  defp movie_entry_to_map(%__MODULE__.MovieEntry{} = entry, available?) do
    %{
      id: entry.movie_id,
      available?: available?,
      name: entry.name,
      date_published: entry.date_published,
      collection_position: entry.collection_position,
      content_url: entry.content_url,
      present?: entry.present?,
      description: entry.description,
      duration_seconds: entry.duration_seconds,
      tmdb_id: entry.tmdb_id,
      tagline: entry.tagline,
      genres: entry.genres,
      studio: entry.studio,
      country_code: entry.country_code,
      original_language: entry.original_language,
      status: entry.status,
      content_rating: entry.content_rating,
      aggregate_rating_value: entry.aggregate_rating_value,
      vote_count: entry.vote_count,
      director: entry.director,
      cast: entry.cast || [],
      crew: entry.crew || [],
      images: entry.images || []
    }
  end
end
