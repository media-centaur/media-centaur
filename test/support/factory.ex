defmodule MediaCentaur.TestFactory do
  use Boundary, top_level?: true, check: [in: false, out: false]

  @moduledoc """
  Shared test data builders.

  - `build_*` functions return structs or maps with sensible defaults (no DB).
    Use for pure-function tests (Serializer, Mapper, TitleProgress, etc.).
    Note: `build_entity` returns a plain map (normalized entity shape);
    `build_tv_series`, `build_movie_series`, etc. return Ecto structs.
  - `create_*` functions persist via context functions and return loaded records.
    Use for resource tests and channel tests.
  """

  alias MediaCentaur.Watchlist.TitleIntent
  alias MediaCentaur.Library
  alias MediaCentaur.Repo

  alias MediaCentaur.Library.ImageCache
  alias MediaCentaur.Settings.Config
  alias MediaCentaur.TestFactory.OwnerRef

  alias MediaCentaur.Library.{
    Extra,
    Image,
    ExternalId,
    Movie,
    MovieSeries,
    Person,
    PlayableItem,
    Season,
    Episode,
    TVSeries,
    VideoObject
  }

  alias MediaCentaur.Review
  alias MediaCentaur.TMDB
  alias MediaCentaur.TmdbStubs

  # ---------------------------------------------------------------------------
  # build_* — plain structs, no database
  # ---------------------------------------------------------------------------

  @doc """
  An actor — a person acting (`Profiles.Actor`), for a write that may be
  shared. Its profile need not exist: sending an activity reads only that
  a person acted.
  """
  def build_actor, do: MediaCentaur.Profiles.Actor.new(Ecto.UUID.generate())

  def build_entity(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      type: :movie,
      name: "Test Movie",
      description: nil,
      date_published: nil,
      genres: nil,
      content_url: nil,
      url: nil,
      duration_seconds: nil,
      director: nil,
      content_rating: nil,
      number_of_seasons: nil,
      aggregate_rating_value: nil,
      vote_count: nil,
      tagline: nil,
      original_language: nil,
      studio: nil,
      country_code: nil,
      network: nil,
      status: nil,
      cast: [],
      crew: [],
      imdb_id: nil,
      images: [],
      external_ids: [],
      movies: [],
      extras: [],
      seasons: [],
      watched_files: [],
      watch_progress: [],
      extra_progress: []
    }

    Map.merge(defaults, overrides)
  end

  def build_image(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      role: "poster",
      content_url: nil,
      extension: "jpg",
      owner_type: nil,
      owner_id: nil
    }

    struct(Image, Map.merge(defaults, OwnerRef.normalise(Map.new(overrides), :image)))
  end

  def build_external_id(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      source: "tmdb",
      external_id: "12345",
      owner_type: nil,
      owner_id: nil
    }

    struct(ExternalId, Map.merge(defaults, OwnerRef.normalise(Map.new(overrides), :external_id)))
  end

  @doc """
  Builds a `MediaCentaur.Library.Person` embedded struct — used for
  cast and crew fixtures on `Movie` and `TVSeries`. Defaults to a
  cast-shaped entry (with `character` + `order`); pass `job` and
  `department` in overrides for crew-shaped entries.
  """
  def build_person(overrides \\ %{}) do
    defaults = %{
      name: "Sample Person",
      character: nil,
      order: nil,
      job: nil,
      department: nil,
      profile_path: nil,
      tmdb_person_id: nil
    }

    struct(Person, Map.merge(defaults, overrides))
  end

  def build_movie(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      name: "Child Movie",
      description: nil,
      date_published: nil,
      duration_seconds: nil,
      director: nil,
      content_rating: nil,
      content_url: nil,
      url: nil,
      aggregate_rating_value: nil,
      position: 0,
      status: nil,
      cast: [],
      crew: [],
      images: []
    }

    struct(Movie, Map.merge(defaults, overrides))
  end

  def build_extra(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      name: "Behind the Scenes",
      content_url: "/path/to/extra.mkv",
      position: 0,
      owner_type: nil,
      owner_id: nil
    }

    struct(Extra, Map.merge(defaults, OwnerRef.normalise(Map.new(overrides), :extra)))
  end

  def build_season(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      season_number: 1,
      episode_list: [],
      name: "Season 1",
      episodes: [],
      extras: []
    }

    struct(Season, Map.merge(defaults, overrides))
  end

  def build_episode(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      episode_number: 1,
      name: "Pilot",
      description: nil,
      duration_seconds: nil,
      content_url: nil,
      season_id: nil,
      images: []
    }

    struct(Episode, Map.merge(defaults, overrides))
  end

  def build_progress(overrides \\ %{}) do
    overrides = Map.new(overrides)

    # Backward-compatible legacy FK keys. Pure-function tests still pass
    # `:movie_id` / `:episode_id` / `:video_object_id` because that's
    # how progress is conceptually identified. We synthesise the
    # `:playable_item` field (same shape `EntityShape.attach_container/3`
    # uses at runtime) so pure helpers can read the container id back.
    {container_type, container_id, overrides} =
      cond do
        movie_id = overrides[:movie_id] ->
          {:movie, movie_id, Map.delete(overrides, :movie_id)}

        episode_id = overrides[:episode_id] ->
          {:episode, episode_id, Map.delete(overrides, :episode_id)}

        video_object_id = overrides[:video_object_id] ->
          {:video_object, video_object_id, Map.delete(overrides, :video_object_id)}

        true ->
          {nil, nil, overrides}
      end

    playable_item =
      cond do
        Map.has_key?(overrides, :playable_item) ->
          overrides[:playable_item]

        container_id != nil ->
          %{container_type: container_type, container_id: container_id}

        true ->
          nil
      end

    # Pure-function tests use the legacy FK key as the conceptual identity
    # of the progress record. Since `LibraryProgress.merge_progress_records/2`
    # keys solely on `:playable_item_id` (Phase 2 Task C), fall back to the
    # legacy id when no `:playable_item_id` was passed so each record retains
    # a stable, unique key.
    playable_item_id =
      overrides[:playable_item_id] || container_id

    defaults = %{
      profile_id: Ecto.UUID.generate(),
      playable_item_id: playable_item_id,
      playable_item: playable_item,
      position_seconds: 0.0,
      duration_seconds: 0.0,
      completed: false,
      last_watched_at: DateTime.utc_now()
    }

    Map.merge(defaults, Map.delete(overrides, :playable_item))
  end

  def build_tv_series(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      name: "Test TV Series",
      description: nil,
      date_published: nil,
      genres: nil,
      url: nil,
      aggregate_rating_value: nil,
      number_of_seasons: nil,
      status: nil,
      seasons: [],
      images: [],
      extras: [],
      external_ids: [],
      watched_files: []
    }

    struct(TVSeries, Map.merge(defaults, overrides))
  end

  def build_movie_series(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      name: "Test Movie Series",
      description: nil,
      date_published: nil,
      genres: nil,
      url: nil,
      aggregate_rating_value: nil,
      vote_count: nil,
      tagline: nil,
      original_language: nil,
      studio: nil,
      country_code: nil,
      status: nil,
      cast: [],
      crew: [],
      movies: [],
      images: [],
      extras: [],
      external_ids: [],
      watched_files: []
    }

    struct(MovieSeries, Map.merge(defaults, overrides))
  end

  def build_video_object(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      name: "Test Video",
      description: nil,
      date_published: nil,
      content_url: nil,
      url: nil,
      images: [],
      external_ids: [],
      watched_files: []
    }

    struct(VideoObject, Map.merge(defaults, overrides))
  end

  def build_playable_item(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      container_type: :movie,
      container_id: Ecto.UUID.generate(),
      position: 1,
      duration_seconds: nil,
      name: nil
    }

    struct(PlayableItem, Map.merge(defaults, overrides))
  end

  def build_standalone_movie(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      name: "Test Standalone Movie",
      description: nil,
      date_published: nil,
      duration_seconds: nil,
      director: nil,
      content_rating: nil,
      content_url: nil,
      url: nil,
      aggregate_rating_value: nil,
      genres: nil,
      position: 0,
      status: nil,
      movie_series_id: nil,
      cast: [],
      crew: [],
      images: [],
      extras: [],
      external_ids: [],
      watched_files: []
    }

    struct(Movie, Map.merge(defaults, overrides))
  end

  def build_parser_result(overrides \\ %{}) do
    defaults = %{
      file_path: "/media/Sample.Movie.1999.mkv",
      title: "Sample Movie",
      year: 1999,
      type: :movie,
      season: nil,
      episode: nil,
      episode_title: nil,
      parent_title: nil,
      parent_year: nil
    }

    struct(MediaCentaur.Parser.Result, Map.merge(defaults, overrides))
  end

  # ---------------------------------------------------------------------------
  # create_* — persisted via context functions, returns loaded records
  # ---------------------------------------------------------------------------

  def create_entity(attrs \\ %{}) do
    type = attrs[:type] || :movie
    defaults = %{name: "Test Movie"}
    tmdb_id = attrs[:tmdb_id]
    imdb_id = attrs[:imdb_id]
    content_url = attrs[:content_url]

    merged = Map.merge(defaults, Map.drop(attrs, [:type, :tmdb_id, :imdb_id, :content_url]))

    record = Library.Containers.create!(type, merged)

    # TMDB / IMDB ids now live on `library_external_ids` rows
    # (Library Schema v2 Phase 1 Task 6). Forward any test-supplied
    # `tmdb_id` / `imdb_id` through `ExternalIds.put/3` so existing
    # test fixtures keep working without explicit `external_id`
    # plumbing.
    tmdb_source = if type == :movie_series, do: :tmdb_collection, else: :tmdb
    _ = Library.ExternalIds.put(tmdb_source, record, tmdb_id)
    _ = Library.ExternalIds.put(:imdb, record, imdb_id)

    # `Movie.content_url` / `VideoObject.content_url` are virtual after
    # Library Schema v2 Phase 2 Task I. Legacy fixtures still pass
    # `content_url: "/path/to/file"` as shorthand for "make this entity
    # playable" — translate it into a present WatchedFile so the
    # downstream resolvers and the virtual field both behave as before.
    record = link_factory_content_url(record, type, content_url)

    record
  end

  defp link_factory_content_url(record, _type, nil), do: record
  defp link_factory_content_url(record, :movie_series, _url), do: record
  defp link_factory_content_url(record, :tv_series, _url), do: record

  defp link_factory_content_url(record, :movie, url) when is_binary(url) do
    do_link_factory_content_url(record, :movie, url, record.position || 1)
  end

  defp link_factory_content_url(record, :video_object, url) when is_binary(url) do
    do_link_factory_content_url(record, :video_object, url, 1)
  end

  defp do_link_factory_content_url(record, container_type, url, position) do
    playable_item = find_or_create_factory_playable_item(container_type, record.id, position)

    Library.Files.link!(%{
      playable_item_id: playable_item.id,
      file_path: url,
      media_dir: "/media/test"
    })

    %{record | content_url: url}
  end

  def create_image(attrs) do
    attrs |> Map.new() |> OwnerRef.normalise(:image) |> Library.Images.create!()
  end

  @doc """
  Registers `dir` as a configured media directory for the current sync
  test, so the read models and the image server look there for artwork
  files. `GlobalStateSandbox` restores the config at exit; pair with
  `@tag :tmp_dir` for the directory itself.
  """
  def register_media_dir(dir) do
    config = :persistent_term.get({Config, :config}, %{})
    :persistent_term.put({Config, :config}, Map.update(config, :media_dirs, [dir], &[dir | &1]))
    dir
  end

  @doc """
  Writes a placeholder artwork file for `image` into the image cache of
  `media_dir` (default: the first registered media directory), where
  `Library.ImageCache.resolve_path/1` finds it. Returns the path.
  """
  def write_image_file(%Image{content_url: content_url}, media_dir \\ nil) do
    media_dir = media_dir || registered_media_dir!()
    path = Path.join(ImageCache.dir_for(media_dir), content_url)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, "fake-jpeg-bytes")
    path
  end

  @doc "`create_image/1` plus its file on disk (`write_image_file/2`) — artwork the read models will project."
  def create_image_with_file(attrs, media_dir \\ nil) do
    image = create_image(attrs)
    write_image_file(image, media_dir)
    image
  end

  defp registered_media_dir! do
    case Config.get(:media_dirs) do
      [dir | _] -> dir
      _ -> raise "no media directory registered — call register_media_dir/1 (with @tag :tmp_dir) first"
    end
  end

  def create_external_id(attrs) do
    attrs |> Map.new() |> OwnerRef.normalise(:external_id) |> Library.ExternalIds.create!()
  end

  def create_season(attrs) do
    Library.Seasons.create!(attrs)
  end

  def create_episode(attrs) do
    attrs = Map.new(attrs)
    content_url = attrs[:content_url]
    clean_attrs = Map.delete(attrs, :content_url)
    episode = Library.Episodes.create!(clean_attrs)
    link_factory_content_url_for_episode(episode, content_url)
  end

  def create_movie(attrs) do
    create_with_external_ids(:movie, %{}, attrs)
  end

  @doc "Persists an app (launcher entry) via the Apps context."
  def create_app(attrs) do
    defaults = %{
      name: "Sample App #{System.unique_integer([:positive])}",
      command: "sample-app",
      origin: %{"source" => "manual"}
    }

    {:ok, app} = MediaCentaur.Apps.add_app(Map.merge(defaults, Map.new(attrs)))
    app
  end

  @doc "A paired player, through the public pairing flow: a code is minted and redeemed with the name."
  def create_player(attrs \\ %{}) do
    attrs = Map.new(attrs)
    %MediaCentaur.Players.Pairing.Code{code: code} = MediaCentaur.Players.start_pairing()
    {:ok, player} = MediaCentaur.Players.pair(code, Map.get(attrs, :name, "Sample Player"))
    player
  end

  @doc "Persists a viewer profile through `MediaCentaur.Profiles.add/1`; `hue:` and `name:` override."
  def create_profile(attrs \\ %{}) do
    attrs = Map.new(attrs)
    {:ok, profile} = MediaCentaur.Profiles.add(Map.get(attrs, :name, "Sample Profile"))

    case Map.get(attrs, :hue) do
      nil ->
        profile

      hue ->
        {:ok, profile} = MediaCentaur.Profiles.set_hue(profile, hue)
        profile
    end
  end

  @doc """
  The owner profile the phase 1 migration created ("Me"): the profile a
  `ConnCase` test mounts as when it does not pick one with `with_profile/2`,
  and the default profile of the watching-row factories as phase 2 gives
  them one.
  """
  def owner_profile_id, do: MediaCentaur.Profiles.owner().id

  def create_tv_series(attrs \\ %{}) do
    create_with_external_ids(:tv_series, %{name: "Test TV Series"}, attrs)
  end

  def create_movie_series(attrs \\ %{}) do
    create_with_external_ids(:movie_series, %{name: "Test Movie Series"}, attrs)
  end

  def create_video_object(attrs \\ %{}) do
    create_with_external_ids(:video_object, %{name: "Test Video"}, attrs)
  end

  # Routes test-supplied `tmdb_id` / `imdb_id` through `ExternalIds.put/3`
  # rather than the container changeset (Library Schema v2 Phase 1 Task 6
  # moved both off the container columns and into ExternalId rows).
  # Also translates the legacy `content_url:` shorthand into a present
  # WatchedFile so callers' `record.content_url` reads keep working after
  # Library Schema v2 Phase 2 Task I dropped the persisted column.
  defp create_with_external_ids(type, defaults, attrs) do
    attrs = Map.new(attrs)
    tmdb_id = attrs[:tmdb_id]
    imdb_id = attrs[:imdb_id]
    content_url = attrs[:content_url]
    clean_attrs = defaults |> Map.merge(attrs) |> Map.drop([:tmdb_id, :imdb_id, :content_url])

    record = Library.Containers.create!(type, clean_attrs)
    tmdb_source = if type == :movie_series, do: :tmdb_collection, else: :tmdb
    _ = Library.ExternalIds.put(tmdb_source, record, tmdb_id)
    _ = Library.ExternalIds.put(:imdb, record, imdb_id)
    link_factory_content_url(record, type, content_url)
  end

  def create_standalone_movie(attrs \\ %{}) do
    attrs = Map.new(attrs)
    # `position: 1` matches the convention `Library.Inbound` uses for
    # standalone Movies in production — a single PlayableItem at
    # position 1. Defaulting to 0 here (the pre-Phase-3.2 factory
    # value) caused split-PlayableItem fixtures: the file-linking path
    # hardcoded position 1, the watch-progress path read Movie.position
    # (= 0), producing two separate PlayableItems for the same Movie
    # and breaking the projection's canonical-leaf lookup.
    defaults = %{name: "Test Standalone Movie", position: 1}
    tmdb_id = attrs[:tmdb_id]
    imdb_id = attrs[:imdb_id]
    content_url = attrs[:content_url]

    movie_attrs =
      defaults |> Map.merge(attrs) |> Map.drop([:tmdb_id, :imdb_id, :content_url])

    record = Library.Containers.create!(:movie, movie_attrs)
    _ = Library.ExternalIds.put(:tmdb, record, tmdb_id)
    _ = Library.ExternalIds.put(:imdb, record, imdb_id)
    link_factory_content_url(record, :movie, content_url)
  end

  defp link_factory_content_url_for_episode(episode, nil), do: episode

  defp link_factory_content_url_for_episode(episode, url) when is_binary(url) do
    do_link_factory_content_url(episode, :episode, url, episode.episode_number || 1)
  end

  def create_extra(attrs) do
    attrs |> Map.new() |> OwnerRef.normalise(:extra) |> Library.Extras.create!()
  end

  @doc """
  Persists an `ExtraFile` row linking a path on disk to an Extra. Mirrors
  `create_linked_file/1` for the WatchedFile/PlayableItem side, but for
  bonus features.
  """
  def create_extra_file(attrs \\ %{}) do
    defaults = %{
      file_path: "/media/test/extras/#{Ecto.UUID.generate()}.mkv",
      media_dir: "/media/test"
    }

    merged = Map.merge(defaults, Map.new(attrs))
    Library.Files.create_extra!(merged)
  end

  @doc """
  Convenience helper: creates an `ExtraFile` linked to the given Extra
  struct. Defaults file_path to the Extra's `content_url` when set.
  """
  def create_extra_file_for_extra(%Extra{id: extra_id, content_url: content_url}, overrides \\ %{}) do
    defaults = %{
      extra_id: extra_id,
      file_path: content_url || "/media/test/extras/#{Ecto.UUID.generate()}.mkv",
      media_dir: "/media/test"
    }

    create_extra_file(Map.merge(defaults, Map.new(overrides)))
  end

  @doc """
  Persists a `PlayableItem` row via `Library.PlayableItems.create!/1`. The
  caller supplies `:container_type` / `:container_id` pointing at an
  existing container; defaults fill in `:position` when unset.
  """
  def create_playable_item(attrs) do
    defaults = %{position: 1}
    Library.PlayableItems.create!(Map.merge(defaults, Map.new(attrs)))
  end

  @doc """
  Convenience helper: returns the canonical `PlayableItem` for the given
  movie struct, creating it idempotently if absent. The factory's auto
  `content_url` linkage (Library Schema v2 Phase 2 Task I) may have
  created the row already; this helper plays nicely with both flows.
  """
  def create_playable_item_for_movie(%Movie{id: movie_id, position: position}, overrides \\ %{}) do
    overrides = Map.new(overrides)
    position = overrides[:position] || position || 1
    find_or_create_factory_playable_item(:movie, movie_id, position)
  end

  @doc """
  Convenience helper: returns the canonical `PlayableItem` for the given
  episode struct, creating it idempotently if absent. Position defaults
  to the episode's `episode_number` (or 1 if not set).
  """
  def create_playable_item_for_episode(
        %Episode{id: episode_id, episode_number: episode_number},
        overrides \\ %{}
      ) do
    overrides = Map.new(overrides)
    position = overrides[:position] || episode_number || 1
    find_or_create_factory_playable_item(:episode, episode_id, position)
  end

  @doc """
  Convenience helper: returns the canonical `PlayableItem` for the given
  video-object struct, creating it idempotently if absent.
  """
  def create_playable_item_for_video_object(%VideoObject{id: video_object_id}, overrides \\ %{}) do
    overrides = Map.new(overrides)
    position = overrides[:position] || 1
    find_or_create_factory_playable_item(:video_object, video_object_id, position)
  end

  # The single item of a leaf at an explicit `position`, which is how a
  # test lays down a second cut. Production code never names a position:
  # it asks `Library.PlayableItems` for the item of a range or of a leaf.
  defp find_or_create_factory_playable_item(container_type, container_id, position) do
    existing =
      container_type
      |> Library.PlayableItems.list_for(container_id)
      |> Enum.find(&(&1.container_id == container_id and &1.position == position))

    existing ||
      Library.PlayableItems.create!(%{
        container_type: container_type,
        container_id: container_id,
        position: position
      })
  end

  @doc """
  The playable item that covers `count` episodes from `first_episode`
  on, with a row for every covered episode: the shape of a multi-episode
  file. Link a file to it with `create_linked_file/1`.
  """
  def create_range_item(%Episode{} = first_episode, count) do
    {:ok, item} = Library.PlayableItems.find_or_create_for_range(first_episode, count)
    item
  end

  def create_entity_with_associations(attrs \\ %{}) do
    type = attrs[:type] || :movie
    # `create_entity` writes TMDB / IMDB ExternalId rows from
    # `attrs[:tmdb_id] / attrs[:imdb_id]` if present. Ensure a TMDB row
    # exists by defaulting tmdb_id to "99999" when not supplied so the
    # legacy contract — "this factory ALWAYS attaches a TMDB external
    # id" — holds for callers that don't pass one explicitly.
    attrs_with_default_tmdb = Map.put_new(attrs, :tmdb_id, "99999")
    record = create_entity(attrs_with_default_tmdb)
    fk = type_fk(type)

    create_image(%{
      fk => record.id,
      role: "poster",
      content_url: "#{record.id}/poster.jpg",
      extension: "jpg"
    })

    # Reload with associations. The call is already type-dispatched, so the
    # four-way case only restated its argument.
    {:ok, reloaded} = Library.Containers.fetch_with_associations(type, record.id)
    reloaded
  end

  defp type_fk(:movie), do: :movie_id
  defp type_fk(:tv_series), do: :tv_series_id
  defp type_fk(:movie_series), do: :movie_series_id
  defp type_fk(:video_object), do: :video_object_id

  @doc """
  Persists a `WatchedFile` linked to a `PlayableItem`. The factory
  accepts both the new direct API (`:playable_item_id` or `:playable_item`)
  and the legacy per-type FK keys (`:movie_id`, `:tv_series_id`,
  `:movie_series_id`, `:video_object_id`) — the legacy keys are
  translated to a PlayableItem on the fly so existing test setups keep
  working through the Library Schema v2 Phase 2 Task B refit:

    * `:movie_id` — ensures the movie's `PlayableItem`.
    * `:video_object_id` — ensures the video object's `PlayableItem`.
    * `:tv_series_id` — auto-creates a Season + Episode under the series
      whose `content_url == file_path`, then a `PlayableItem(:episode, …)`.
    * `:movie_series_id` — auto-creates a child Movie under the series
      whose `content_url == file_path`, then a `PlayableItem(:movie, …)`.
  """
  def create_linked_file(attrs \\ %{}) do
    defaults = %{
      file_path: "/media/test/#{Ecto.UUID.generate()}.mkv",
      media_dir: "/media/test"
    }

    merged = Map.merge(defaults, Map.new(attrs))

    playable_item_id = resolve_playable_item_id_for_factory(merged)

    Library.Files.link!(%{
      file_path: merged.file_path,
      media_dir: merged.media_dir,
      playable_item_id: playable_item_id
    })
  end

  @doc """
  Records what a probe and the watcher would know about a linked file:
  `:height` (and any other `FileMediaInfo` field) and `:size` in bytes.
  The playing-file order (`Library.Files.by_playing_order/1`) reads both.
  """
  def describe_file(%Library.WatchedFile{} = file, attrs) do
    describe_path(file.file_path, file.media_dir, attrs)
    file
  end

  @doc """
  `describe_file/2` for a path the library has not linked: a file in
  the episode-mapping queue, or one about to be imported.
  """
  def describe_path(file_path, media_dir, attrs) do
    {size, media_info} = attrs |> Map.new() |> Map.pop(:size)
    presence = Library.FilePresence.stamp(file_path, media_dir, DateTime.utc_now(), size: size)
    if media_info != %{}, do: Library.MediaInfo.store(presence.id, media_info)
    :ok
  end

  # Translates the factory's legacy-shape attrs into a PlayableItem id.
  defp resolve_playable_item_id_for_factory(%{playable_item_id: id}) when is_binary(id), do: id

  defp resolve_playable_item_id_for_factory(%{playable_item: %{id: id}}), do: id

  defp resolve_playable_item_id_for_factory(%{movie_id: movie_id} = _attrs) when is_binary(movie_id) do
    ensure_factory_playable_item(:movie, movie_id)
  end

  defp resolve_playable_item_id_for_factory(%{video_object_id: video_object_id})
       when is_binary(video_object_id) do
    ensure_factory_playable_item(:video_object, video_object_id)
  end

  defp resolve_playable_item_id_for_factory(%{tv_series_id: tv_series_id, file_path: file_path})
       when is_binary(tv_series_id) do
    # Re-use an Episode under this series already linked to the file
    # path via its `PlayableItem → WatchedFile` chain; create one when
    # none exists. The shape parallels production Inbound — the leaf
    # Episode is the PlayableItem container. After Library Schema v2
    # Phase 2 Task I `Episode.content_url` no longer exists; the link
    # is recorded only on the WatchedFile.
    episode =
      Library.Episodes.find_by_path(tv_series_id, file_path) ||
        create_factory_episode_for_tv_series(tv_series_id)

    ensure_factory_playable_item(:episode, episode.id)
  end

  defp resolve_playable_item_id_for_factory(%{movie_series_id: movie_series_id, file_path: file_path})
       when is_binary(movie_series_id) do
    movie =
      Library.Containers.find_child_movie_by_path(movie_series_id, file_path) ||
        create_factory_movie_for_series(movie_series_id)

    ensure_factory_playable_item(:movie, movie.id)
  end

  # Factory-created Episodes live in a synthetic season (9001) so they
  # never collide with an explicit episode the test creates. Within
  # that season they are numbered sequentially: the series detail
  # gap-fills every number below a season's highest episode, so a
  # global counter here would render thousands of Missing rows and
  # grow with every test that ran before.
  defp create_factory_episode_for_tv_series(tv_series_id) do
    {:ok, season} =
      Library.Seasons.find_or_create(%{
        tv_series_id: tv_series_id,
        season_number: 9001,
        name: "Factory Season"
      })

    episode_number = length(Library.Episodes.list_for_season(season.id)) + 1

    {:ok, episode} =
      Library.Episodes.find_or_create(%{
        season_id: season.id,
        episode_number: episode_number,
        name: "Factory Episode"
      })

    episode
  end

  defp create_factory_movie_for_series(movie_series_id) do
    {:ok, movie} =
      Library.Containers.create(:movie, %{
        name: "Factory Child Movie #{System.unique_integer([:positive])}",
        movie_series_id: movie_series_id,
        position: 1
      })

    movie
  end

  defp ensure_factory_playable_item(container_type, container_id) do
    {:ok, item} = Library.PlayableItems.find_or_create_for_leaf(container_type, container_id)
    item.id
  end

  @doc "A `Review.PendingFile` struct, not persisted — for pure tests."
  def build_pending_file(overrides \\ %{}) do
    struct!(
      Review.PendingFile,
      Map.merge(
        %{
          id: Ecto.UUID.generate(),
          file_path: "/media/test/#{Ecto.UUID.generate()}.mkv",
          media_directory: "/media/test",
          parsed_title: "Test File",
          confidence: 0.5,
          tmdb_id: 12_345,
          tmdb_type: "movie",
          match_title: "Test Match",
          status: :pending
        },
        overrides
      )
    )
  end

  def create_pending_file(attrs \\ %{}) do
    defaults = %{
      file_path: "/media/test/#{Ecto.UUID.generate()}.mkv",
      media_directory: "/media/test",
      parsed_title: "Test File",
      confidence: 0.5,
      tmdb_id: 12_345,
      tmdb_type: "movie",
      match_title: "Test Match"
    }

    Review.create_pending_file!(Map.merge(defaults, attrs))
  end

  @doc """
  Persists a watch-progress row. Callers identify the row by its container
  (`movie_id:`, `episode_id:`, `video_object_id:`) and, optionally, its
  `profile_id:` — the owner profile when absent.
  """
  def create_watch_progress(attrs) do
    defaults = %{position_seconds: 0.0, duration_seconds: 0.0}
    merged = Map.merge(defaults, Map.new(attrs))
    profile_id = Map.get_lazy(merged, :profile_id, &owner_profile_id/0)

    # The writer takes the container as an explicit `(type, id)` pair, so
    # the key is translated here rather than smuggled through the attrs map.
    {container_type, container_id} = container_ref(merged)
    progress_attrs = Map.drop(merged, [:movie_id, :episode_id, :video_object_id, :profile_id])

    result =
      Library.ProgressRecords.find_or_create_for_container(
        profile_id,
        container_type,
        container_id,
        progress_attrs
      )

    # Preload `:playable_item` so tests can read the container_id back
    # without an extra DB round-trip (Library Schema v2 Phase 2 Task C
    # removed the direct `movie_id` / `episode_id` / `video_object_id`
    # columns; the container link lives on the PlayableItem).
    then(result, fn {:ok, record} ->
      MediaCentaur.Repo.preload(record, :playable_item)
    end)
  end

  @doc """
  Persists a series watch position through the real writer:
  `%{profile_id, playable_item_id}` plus optional `:finished_at`. The item
  must belong to a series.
  """
  def create_series_watch_position(attrs) do
    attrs = Map.new(attrs)
    finished_at = Map.get(attrs, :finished_at, DateTime.utc_now(:second))

    {:ok, position} =
      Library.SeriesWatchPositions.record_finish(
        attrs.profile_id,
        attrs.playable_item_id,
        finished_at
      )

    position
  end

  defp container_ref(%{movie_id: id}) when not is_nil(id), do: {:movie, id}
  defp container_ref(%{episode_id: id}) when not is_nil(id), do: {:episode, id}
  defp container_ref(%{video_object_id: id}) when not is_nil(id), do: {:video_object, id}

  @doc "Persists one profile's progress on an extra — the owner profile when `profile_id:` is absent."
  def create_extra_progress(attrs) do
    defaults = %{position_seconds: 0.0, duration_seconds: 0.0}

    defaults
    |> Map.merge(Map.new(attrs))
    |> Map.put_new_lazy(:profile_id, &owner_profile_id/0)
    |> Library.ProgressRecords.find_or_create_for_extra()
    |> then(fn {:ok, progress} -> progress end)
  end

  # ---------------------------------------------------------------------------
  # Release Tracking
  # ---------------------------------------------------------------------------

  alias MediaCentaur.Activities.Activity
  alias MediaCentaur.TMDB.Title

  @doc "A pure `Activity` struct — a friend's like of a sample movie unless overridden."
  def build_activity(overrides \\ %{}) do
    tmdb_id = Map.get(overrides, :tmdb_id, 777)
    media_type = Map.get(overrides, :media_type, :movie)

    defaults = %{
      id: Ecto.UUID.generate(),
      kind: :review,
      event_id: Ecto.UUID.generate(),
      author_pubkey: String.duplicate("f", 64),
      tmdb_id: tmdb_id,
      media_type: media_type,
      title: Title.new!(%{tmdb_id: tmdb_id, media_type: media_type, name: "Sample Movie"}),
      sentiment: :like,
      text: nil,
      episode: nil,
      acted_at: ~U[2026-09-01 12:00:00Z],
      raw_event: %{},
      deleted_at: nil,
      deletion_event: nil
    }

    struct(Activity, Map.merge(defaults, overrides))
  end

  alias MediaCentaur.ReleaseTracking

  def build_tracking_item(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      tmdb_id: :rand.uniform(999_999),
      media_type: :tv_series,
      name: "Test Tracked Series",
      library_container_type: nil,
      library_container_id: nil,
      last_library_season: 0,
      last_library_episode: 0,
      season_sizes: %{},
      releases: []
    }

    struct(ReleaseTracking.Item, Map.merge(defaults, overrides))
  end

  def build_tracking_release(overrides \\ %{}) do
    defaults = %{
      id: Ecto.UUID.generate(),
      air_date: Date.add(Date.utc_today(), 30),
      title: "Episode 1",
      season_number: 1,
      episode_number: 1,
      released: false,
      item_id: nil
    }

    struct(ReleaseTracking.Release, Map.merge(defaults, overrides))
  end

  @doc """
  Creates a tracked title *and* the title intent it is derived from,
  because a tracked title with no record behind it is a state the app
  cannot produce — `set_rung/3` writes both, and everything that reads a
  title's behaviour reads the rung.

  `:rung` picks where the record sits (default `:grab`). Pass `rung: nil`
  for the deliberately
  unreachable shape — a tracked title nobody asked for — which is what
  the reconcile and migration tests are about.
  """
  def create_tracking_item(attrs \\ %{}) do
    {rung, attrs} = Map.pop(attrs, :rung, :grab)
    {stored?, attrs} = Map.pop(attrs, :stored, true)
    {payload, attrs} = Map.pop(attrs, :payload)
    {etag, attrs} = Map.pop(attrs, :etag, ~s(W/"v1"))
    tmdb_id = Map.get(attrs, :tmdb_id, :rand.uniform(999_999))
    media_type = Map.get(attrs, :media_type, :tv_series)
    name = Map.get(attrs, :name, "Test Tracked Series")

    # An item cannot exist without its stored title (ADR-071): the
    # tracked title's name, identity and season sizes are read from the
    # store. `stored: false` is the state the checker's first contact
    # repairs.
    if stored?,
      do:
        store_title(
          tmdb_id,
          media_type,
          payload || default_stored_payload(media_type, tmdb_id, name),
          etag
        )

    attrs =
      %{tmdb_id: tmdb_id, media_type: media_type}
      |> Map.merge(attrs)
      |> Map.delete(:name)

    {:ok, item} = ReleaseTracking.track_item(attrs)

    if rung,
      do:
        create_title_intent(%{
          tmdb_id: tmdb_id,
          media_type: media_type,
          name: name,
          rung: rung,
          stored: stored?
        })

    ReleaseTracking.get_item(item.id)
  end

  # Seeds the store once: a record a test already stored — the tracked
  # item's, before its intent — is the one it meant.
  defp store_title(tmdb_id, media_type, payload, etag) do
    if is_nil(TMDB.Store.get({tmdb_id, media_type})) do
      {:ok, _record} = TMDB.Store.record_fetched({tmdb_id, media_type}, payload, etag)
    end

    :ok
  end

  defp default_stored_payload(:movie, tmdb_id, name) do
    TmdbStubs.movie_detail(%{
      "id" => tmdb_id,
      "title" => name,
      "release_date" => Date.utc_today() |> Date.add(30) |> Date.to_iso8601()
    })
  end

  defp default_stored_payload(:tv_series, tmdb_id, name) do
    TmdbStubs.tv_detail(%{
      "id" => tmdb_id,
      "name" => name,
      "status" => "Returning Series",
      "seasons" => []
    })
  end

  def create_tracking_release(attrs) do
    ReleaseTracking.create_release!(attrs)
  end

  # ---------------------------------------------------------------------------
  # TMDB store
  # ---------------------------------------------------------------------------

  @doc """
  A stored TMDB title as a pure struct: a released sample movie with the
  heartbeat due in seven days. Override `:media_type` to `:tv_series`
  for a sample show.
  """
  def build_title_record(overrides \\ %{}) do
    now = DateTime.utc_now(:second)
    tmdb_id = Map.get(overrides, :tmdb_id, :rand.uniform(999_999))
    media_type = Map.get(overrides, :media_type, :movie)

    defaults = %{
      id: Ecto.UUID.generate(),
      tmdb_id: tmdb_id,
      media_type: media_type,
      payload: default_title_payload(media_type, tmdb_id),
      etag: ~s(W/"v1"),
      fetched_at: now,
      changed_at: now,
      next_event_on: nil,
      next_check_at: DateTime.add(now, 7, :day),
      settled_at: nil
    }

    struct(TMDB.Store.TitleRecord, Map.merge(defaults, overrides))
  end

  @doc """
  Records a title through the store, exactly as a fetch would. The
  payload defaults to a sample movie released within the last month
  (unsettled, heartbeat due) or, for `:tv_series`, a returning sample
  show.
  """
  def create_title_record(attrs \\ %{}) do
    tmdb_id = Map.get(attrs, :tmdb_id, :rand.uniform(999_999))
    media_type = Map.get(attrs, :media_type, :movie)
    payload = Map.get_lazy(attrs, :payload, fn -> default_title_payload(media_type, tmdb_id) end)
    etag = Map.get(attrs, :etag, ~s(W/"v1"))

    {:ok, record} = TMDB.Store.record_fetched({tmdb_id, media_type}, payload, etag)
    record
  end

  @doc "Records a season through the store, exactly as a fetch would."
  def create_season_record(attrs) do
    tmdb_id = Map.fetch!(attrs, :tmdb_id)
    season_number = Map.get(attrs, :season_number, 1)

    payload =
      Map.get_lazy(attrs, :payload, fn ->
        TmdbStubs.season_detail(%{"season_number" => season_number})
      end)

    {:ok, record} =
      TMDB.Store.record_season_fetched(
        tmdb_id,
        season_number,
        payload,
        Map.get(attrs, :etag, ~s(W/"v1"))
      )

    record
  end

  @doc """
  Records a series and its seasons through the store, as first contact
  would. `seasons` maps a season number to its episode count, or to its
  episode payloads when a test sets the air dates. Counted episodes
  aired a year ago, one day apart. `title:` overrides the show payload.
  """
  def create_stored_series(tmdb_id, seasons, opts \\ []) when is_map(seasons) do
    tmdb_id = if is_binary(tmdb_id), do: String.to_integer(tmdb_id), else: tmdb_id

    episodes_by_season =
      Map.new(seasons, fn {season, episodes} -> {season, stored_episodes(episodes)} end)

    create_title_record(%{
      tmdb_id: tmdb_id,
      media_type: :tv_series,
      payload:
        TmdbStubs.tv_detail(
          Map.merge(
            %{
              "id" => tmdb_id,
              "number_of_seasons" => map_size(seasons),
              "seasons" =>
                for {season, episodes} <- Enum.sort(episodes_by_season) do
                  %{"season_number" => season, "episode_count" => length(episodes)}
                end
            },
            Keyword.get(opts, :title, %{})
          )
        )
    })

    create_stored_seasons(tmdb_id, episodes_by_season)
  end

  @doc """
  Records seasons of an already stored series: `seasons` as for
  `create_stored_series/3`.
  """
  def create_stored_seasons(tmdb_id, seasons) when is_map(seasons) do
    for {season, episodes} <- Enum.sort(seasons) do
      create_season_record(%{
        tmdb_id: tmdb_id,
        season_number: season,
        payload:
          TmdbStubs.season_detail(%{
            "season_number" => season,
            "episodes" => stored_episodes(episodes)
          })
      })
    end

    :ok
  end

  defp stored_episodes(episodes) when is_list(episodes), do: episodes

  defp stored_episodes(size) when is_integer(size) do
    first_air = Date.add(Date.utc_today(), -365)

    for episode <- 1..size//1 do
      %{
        "episode_number" => episode,
        "name" => "Episode #{episode}",
        "air_date" => first_air |> Date.add(episode) |> Date.to_iso8601()
      }
    end
  end

  @doc """
  Records a hand-built `Targeting.Selection` in the store and returns
  it. A real selection is read from the store, so a plan made from one
  always has its title's facts there.
  """
  def store_selection(%MediaCentaur.Acquisition.Targeting.Selection{} = selection) do
    today = Date.utc_today()

    seasons =
      Map.new(selection.seasons, fn season ->
        {season.season_number,
         for episode <- season.episodes do
           air_date = episode.air_date || Date.add(today, if(episode.aired?, do: -365, else: 365))

           %{
             "episode_number" => episode.episode_number,
             "name" => episode.label,
             "air_date" => Date.to_iso8601(air_date)
           }
         end}
      end)

    :ok = create_stored_series(selection.tmdb_id, seasons, title: %{"name" => selection.title})
    selection
  end

  defp default_title_payload(:movie, tmdb_id) do
    recent = Date.utc_today() |> Date.add(-30) |> Date.to_iso8601()
    TmdbStubs.movie_detail(%{"id" => tmdb_id, "release_date" => recent})
  end

  defp default_title_payload(:tv_series, tmdb_id) do
    TmdbStubs.tv_detail(%{
      "id" => tmdb_id,
      "status" => "Returning Series",
      "seasons" => []
    })
  end

  # ---------------------------------------------------------------------------
  # Watchlist (title intents)
  # ---------------------------------------------------------------------------

  @doc """
  Puts a title on the ladder through the context, so provenance
  validation and the identity derivation run exactly as in the app.

  Writes the record only — `:rung` defaults to `:list`. A test that wants
  the *machinery* a rung derives goes through
  `ReleaseTracking.set_rung/3`, which is the app's one write path.

  A listed title's snapshot is the TMDB store's (ADR-071), so the store
  is seeded with a title record carrying `:name` — or the `:payload`
  given — unless it already holds one; `stored: false` leaves the store
  empty, the state the checker's first contact repairs.
  """
  def create_title_intent(attrs \\ %{}) do
    {stored?, attrs} = Map.pop(attrs, :stored, true)
    {payload, attrs} = Map.pop(attrs, :payload)
    {etag, attrs} = Map.pop(attrs, :etag, ~s(W/"v1"))
    tmdb_id = Map.get(attrs, :tmdb_id, :rand.uniform(999_999))
    media_type = Map.get(attrs, :media_type, :tv_series)
    name = Map.get(attrs, :name, "Sample Show")
    rung = Map.get(attrs, :rung, :list)

    if stored?,
      do:
        store_title(
          tmdb_id,
          media_type,
          payload || default_stored_payload(media_type, tmdb_id, name),
          etag
        )

    title = Title.new!(%{tmdb_id: tmdb_id, media_type: media_type, name: name})
    {caught_up, attrs} = Map.pop(attrs, :caught_up)
    intent_attrs = Map.drop(attrs, [:tmdb_id, :media_type, :name, :rung])

    # `Watchlist.put_rung/3`'s two branches, minus its `ensure_artwork_async/1`
    # — a supervised task that calls TMDB. That task outlives the test process
    # that owns the Req.Test stub, so it dies with `cannot find mock/stub
    # :tmdb` and the crash lands in a later test's captured log. "Writes the
    # record only" has to mean the record only.
    intent =
      case Repo.get_by(TitleIntent, tmdb_id: tmdb_id, media_type: media_type) do
        nil -> title |> TitleIntent.create_changeset(rung, intent_attrs) |> Repo.insert!()
        existing -> existing |> TitleIntent.rung_changeset(rung, title) |> Repo.update!()
      end

    # `caught_up: {season, episode}` sets the point through its changeset.
    case caught_up do
      nil -> intent
      point -> intent |> TitleIntent.caught_up_changeset(point) |> Repo.update!()
    end
  end

  @doc """
  Puts an already-created tracked title's own ref on the ladder at
  `rung` — the record side of a title whose machinery a test built
  directly with `create_tracking_item/1`.
  """
  def create_intent_for(%{tmdb_id: tmdb_id, media_type: media_type} = item, rung, name \\ nil) do
    create_title_intent(%{
      tmdb_id: tmdb_id,
      media_type: media_type,
      name: name || Map.get(item, :name) || "Sample Show",
      rung: rung
    })
  end

  # ---------------------------------------------------------------------------
  # WatchHistory
  # ---------------------------------------------------------------------------

  def create_watch_event(attrs \\ %{}) do
    defaults = %{
      entity_type: :movie,
      title: "Test Movie",
      duration_seconds: 7200.0,
      completed_at: DateTime.utc_now(:second)
    }

    event_attrs =
      defaults
      |> Map.merge(Map.new(attrs))
      |> Map.put_new_lazy(:profile_id, &owner_profile_id/0)

    {:ok, [event]} = MediaCentaur.WatchHistory.create_events([event_attrs])

    event
  end

  # ---------------------------------------------------------------------------
  # ErrorReports — diagnostic events & incidents
  # ---------------------------------------------------------------------------

  # Attrs map for `ErrorReports.Store.insert_event/1`. `:message`/`:metadata`
  # are assumed already-redacted (the store does not redact).
  def build_diagnostic_event_attrs(overrides \\ %{}) do
    defaults = %{
      fingerprint: "fp_" <> Integer.to_string(:rand.uniform(999_999)),
      component: "pipeline",
      level: :error,
      message: "[Pipeline] something went wrong",
      module: "Elixir.MediaCentaur.Pipeline",
      metadata: %{},
      occurred_at: DateTime.utc_now()
    }

    Map.merge(defaults, Map.new(overrides))
  end

  # Attrs map for `ErrorReports.Store.upsert_log_incident/1`.
  def build_log_incident_attrs(overrides \\ %{}) do
    now = DateTime.utc_now()

    defaults = %{
      fingerprint: "fp_" <> Integer.to_string(:rand.uniform(999_999)),
      component: "pipeline",
      severity: :error,
      occurred_at: now,
      app_version_at_first: "0.77.6",
      app_version_at_last: "0.77.6"
    }

    Map.merge(defaults, Map.new(overrides))
  end

  # Unit-level thread attrs (ADR-055) — routed onto the pursuit's unit
  # rather than the pursuit row.
  @pursuit_unit_keys [
    # Identity lives on units (ADR-055) — season/episode route onto the
    # unit as well as the pursuit (the parent copy is the auto-path
    # idempotency key).
    :season_number,
    :episode_number,
    :awaiting_decision_at,
    :tried_release_guids,
    :current_target_id,
    :label,
    :query,
    :position
  ]

  def create_pursuit(attrs \\ %{}) do
    defaults = %{
      tmdb_id: "12345",
      tmdb_type: "movie",
      title: "Sample Movie",
      origin: "auto"
    }

    merged = Map.merge(defaults, attrs)

    cast_keys = [
      :tmdb_id,
      :tmdb_type,
      :title,
      :year,
      :season_number,
      :episode_number,
      :origin,
      :criteria
    ]

    cast_attrs = Map.take(merged, cast_keys)
    unit_attrs = Map.take(merged, @pursuit_unit_keys)
    internal_attrs = merged |> Map.drop(cast_keys) |> Map.drop(@pursuit_unit_keys)

    {:ok, pursuit} =
      MediaCentaur.Repo.insert(MediaCentaur.Acquisition.Pursuits.Pursuit.create_changeset(cast_attrs))

    pursuit =
      if internal_attrs == %{} do
        pursuit
      else
        {:ok, updated} =
          pursuit
          |> Ecto.Changeset.change(internal_attrs)
          |> MediaCentaur.Repo.update()

        updated
      end

    create_pursuit_unit(pursuit, unit_attrs)
    pursuit
  end

  @doc """
  Inserts the pursuit's unit — the attempt-thread carrier (ADR-055).
  Unit state mirrors the pursuit state unless overridden. Every factory
  pursuit is single-unit; multi-unit composites are built by the
  batch-grab collapse paths under test.
  """
  def create_pursuit_unit(pursuit, attrs \\ %{}) do
    now = DateTime.utc_now(:second)

    base = %{
      pursuit_id: pursuit.id,
      state: Map.get(attrs, :state, pursuit.state),
      inserted_at: now,
      updated_at: now
    }

    {:ok, unit} =
      %MediaCentaur.Acquisition.Pursuits.Unit{}
      |> Ecto.Changeset.change(Map.merge(Map.take(attrs, @pursuit_unit_keys), base))
      |> MediaCentaur.Repo.insert()

    unit
  end

  @doc "The pursuit's sole unit — factory pursuits are single-unit (ADR-055)."
  def pursuit_unit(pursuit), do: MediaCentaur.Acquisition.Pursuits.Units.single!(pursuit.id)

  def create_pursuit_event(pursuit, kind, attrs \\ %{}) do
    defaults = %{
      pursuit_id: pursuit.id,
      denormalized_pursuit_title: pursuit.title,
      kind: kind,
      payload: %{},
      occurred_at: DateTime.utc_now(:second)
    }

    {:ok, event} =
      MediaCentaur.Repo.insert(
        MediaCentaur.Acquisition.Pursuits.Event.create_changeset(Map.merge(defaults, attrs))
      )

    event
  end

  @doc """
  Inserts a Pursuit + a current Target in `seeking` and returns `{pursuit, target}`.

  Replaces the legacy `create_grab/1` factory after the Pursuit/Target
  refactor — the recipe lives on the pursuit, target carries per-attempt
  facts. Tests that only want a Target can `{_, target} = create_pursuit_with_target(...)`.

  Pursuit-level overrides (recipe_type, tmdb_id, tmdb_type, season_number,
  episode_number, year, title, origin, manual_query, state) and
  target-level overrides (status, release_title, etc.)
  may both be supplied via `attrs` — keys are routed by their place
  on the schema.
  """
  def create_pursuit_with_target(attrs \\ %{}) do
    pursuit_keys = [
      :recipe_type,
      :tmdb_id,
      :tmdb_type,
      :title,
      :year,
      :imdb_id,
      :tvdb_id,
      :original_title,
      :season_number,
      :episode_number,
      :origin,
      :manual_query,
      :criteria,
      :state
    ]

    target_keys = [
      :status,
      :release_title,
      :quality,
      :acquired_at,
      :last_attempt_at,
      :last_attempt_outcome,
      :cancelled_at,
      :cancelled_reason,
      :failure_reason,
      :prowlarr_guid,
      :torrent_hash,
      :content_path,
      :first_seen_in_queue_at,
      :last_queue_state,
      :last_queue_health,
      :stall_first_seen_at,
      :zero_seeders_first_seen_at
    ]

    defaults = %{
      recipe_type: "tmdb",
      tmdb_id: "12345",
      tmdb_type: "movie",
      title: "Sample Movie",
      origin: "auto"
    }

    merged = Map.merge(defaults, attrs)
    # Thread-level keys (tried_release_guids, awaiting_decision_at, …)
    # route onto the unit (ADR-055).
    pursuit_attrs = Map.take(merged, pursuit_keys)
    unit_attrs = Map.take(merged, @pursuit_unit_keys)
    target_attrs = Map.take(merged, target_keys)

    now = DateTime.utc_now(:second)

    {:ok, pursuit} =
      %MediaCentaur.Acquisition.Pursuits.Pursuit{}
      |> Ecto.Changeset.change(Map.put_new(pursuit_attrs, :state, "active"))
      |> Ecto.Changeset.change(inserted_at: now, updated_at: now)
      |> MediaCentaur.Repo.insert()

    target_base =
      target_attrs
      |> Map.put_new(:status, "seeking")
      |> Map.put(:pursuit_id, pursuit.id)
      |> Map.put(:title, pursuit.title)
      |> Map.put(:origin, pursuit.origin)
      |> Map.put(:inserted_at, now)
      |> Map.put(:updated_at, now)

    {:ok, target} =
      %MediaCentaur.Acquisition.Target{}
      |> Ecto.Changeset.change(target_base)
      |> MediaCentaur.Repo.insert()

    unit = create_pursuit_unit(pursuit, Map.put(unit_attrs, :current_target_id, target.id))

    {:ok, _coverage} =
      %MediaCentaur.Acquisition.Pursuits.TargetUnit{}
      |> Ecto.Changeset.change(%{
        target_id: target.id,
        unit_id: unit.id,
        inserted_at: now,
        updated_at: now
      })
      |> MediaCentaur.Repo.insert()

    {pursuit, target}
  end

  @doc "Convenience: just the target from `create_pursuit_with_target/1`."
  def create_target(attrs \\ %{}) do
    {_pursuit, target} = create_pursuit_with_target(attrs)
    target
  end

  @doc """
  A Target on `pursuit` covering the given `units` (composite ADR-055
  shape — e.g. a season pack covering several episode units). Writes
  the TargetUnit coverage rows and points each unit's
  `current_target_id` at the new target.
  """
  def create_covering_target(pursuit, units, attrs \\ %{}) do
    now = DateTime.utc_now(:second)

    target_base =
      attrs
      |> Map.put_new(:status, "seeking")
      |> Map.put_new(:release_title, "Sample.Release.Pack")
      |> Map.put(:pursuit_id, pursuit.id)
      |> Map.put(:title, pursuit.title)
      |> Map.put(:origin, pursuit.origin)
      |> Map.put(:inserted_at, now)
      |> Map.put(:updated_at, now)

    {:ok, target} =
      %MediaCentaur.Acquisition.Target{}
      |> Ecto.Changeset.change(target_base)
      |> MediaCentaur.Repo.insert()

    for unit <- units do
      {:ok, _coverage} =
        %MediaCentaur.Acquisition.Pursuits.TargetUnit{}
        |> Ecto.Changeset.change(%{
          target_id: target.id,
          unit_id: unit.id,
          inserted_at: now,
          updated_at: now
        })
        |> MediaCentaur.Repo.insert()

      {:ok, _unit} =
        unit
        |> Ecto.Changeset.change(current_target_id: target.id)
        |> MediaCentaur.Repo.update()
    end

    target
  end

  # ---------------------------------------------------------------------------
  # Forced setup — states the public API deliberately refuses to produce
  # ---------------------------------------------------------------------------

  @doc """
  Writes `attrs` straight onto a persisted record, bypassing its changeset.

  Some setups need a starting state no public function will hand you: a
  pursuit already mid-flight, a row inserted a year ago, a unit pointing at
  a target it would normally reach only through a command. Forcing it is
  legitimate — but it is still *setup*, so it belongs in the factory rather
  than as a raw `Repo` write in a test file (see MC0023).

  Reach for `backdate/3` or `force_state/2` when they fit; they say why.
  """
  @spec force_attrs(struct(), keyword() | map()) :: struct()
  def force_attrs(record, attrs) do
    record
    |> Ecto.Changeset.change(Map.new(attrs))
    |> MediaCentaur.Repo.update!()
  end

  @doc """
  Forces `set` onto every row matching `queryable`, returning how many rows
  were written.

  The bulk sibling of `force_attrs/2`, for setup that is naturally a query
  rather than a record: ageing every row in a table past a retention
  window, or planting a sentinel value the application would never write.
  """
  @spec force_where(Ecto.Queryable.t(), keyword()) :: non_neg_integer()
  def force_where(queryable, set) do
    {count, _returned} = MediaCentaur.Repo.update_all(queryable, set: set)
    count
  end

  @doc """
  Moves a timestamp field into the past.

  For tests about age — retention sweeps, staleness windows, "older than"
  queries — where the record has to predate its own insertion.
  """
  @spec backdate(struct(), atom(), DateTime.t()) :: struct()
  def backdate(record, field, %DateTime{} = datetime), do: force_attrs(record, [{field, datetime}])

  @doc """
  Forces a record's `state`, skipping the state machine that guards it.

  Pursuits, units and plans only advance through commands; a test that
  needs to *start* from a late state would otherwise have to replay the
  whole ladder to get there.
  """
  @spec force_state(struct(), String.t() | atom()) :: struct()
  def force_state(record, state), do: force_attrs(record, state: state)

  # ---------------------------------------------------------------------------
  # Polymorphic owner translation (Library Schema v2 Phase 2 Tasks D, E, F)
  # ---------------------------------------------------------------------------

  # Test sites still use the legacy per-type FK keys (`movie_id:`,
  # `tv_series_id:`, `season_id:`, …) when building Image / Extra /
  # ExternalId rows. The schemas now carry a single `(owner_type,
  # owner_id)` discriminator pair. This translation lets existing tests
  # keep their natural call shape; new tests can write either form.
  #
  # If both legacy and modern keys are present, the modern keys win.
end
