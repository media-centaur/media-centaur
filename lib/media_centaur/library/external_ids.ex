defmodule MediaCentaur.Library.ExternalIds do
  @moduledoc """
  Canonical accessors for external identifiers across containers.

  Library Schema v2 Phase 1 Task 6 made `Library.ExternalId` the sole
  source of truth for TMDB / IMDB / TVDB ids on every container
  (`Movie`, `TVSeries`, `MovieSeries`, `VideoObject`). The previous
  scheme — `tmdb_id` / `imdb_id` columns on each container row — has
  been dropped.

  Library Schema v2 Phase 2 Task F collapsed the per-type owner FKs
  (`movie_id`, `tv_series_id`, `movie_series_id`, `video_object_id`)
  into a single `(owner_type, owner_id)` discriminator pair on the
  `ExternalId` row. This module hides that detail so callers continue
  to think in terms of container structs.

  Reads always go through a preloaded `:external_ids` association
  (`get/2`); writes always go through `put/3`. The helper resolves the
  owner type/id from the parent's struct module so callers don't repeat
  the type-dispatch.

  ## Sources

  | Atom              | Stored as          | Used for            |
  |-------------------|--------------------|---------------------|
  | `:tmdb`           | `"tmdb"`           | Movie, TVSeries, VideoObject TMDB ids |
  | `:imdb`           | `"imdb"`           | Movie, TVSeries IMDB ids |
  | `:tvdb`           | `"tvdb"`           | TVSeries TVDB ids   |
  | `:tmdb_collection`| `"tmdb_collection"`| MovieSeries (TMDB collection) ids |
  """

  import Ecto.Query

  alias MediaCentaur.Library.{
    Containers,
    Episode,
    EpisodeCoverage,
    ExternalId,
    Movie,
    MovieSeries,
    PlayableItem,
    PresentableQueries,
    Season,
    TVSeries,
    VideoObject,
    WatchedFile
  }

  alias MediaCentaur.Repo

  @type source :: :tmdb | :imdb | :tvdb | :tmdb_collection

  @type owner :: %Movie{} | %TVSeries{} | %MovieSeries{} | %VideoObject{}

  @sources ~w(tmdb imdb tvdb tmdb_collection)a

  @doc """
  Inserts an `ExternalId` row pointing the given source/external_id pair at
  the given container record. Idempotent — returns the existing row on
  conflict (same `(source, external_id, owner_type, owner_id)`) without
  raising.

  Passing `nil` for the external_id is a no-op (`:ok`) — call sites can
  unconditionally forward optional ids without a guard.
  """
  @spec put(source(), owner(), String.t() | nil) :: {:ok, ExternalId.t()} | :ok | {:error, term()}
  def put(_source, _container, nil), do: :ok

  def put(source, container, external_id) when source in @sources and is_binary(external_id) do
    owner_type = owner_type(container)
    source_str = Atom.to_string(source)

    case Repo.one(
           from(e in ExternalId,
             where:
               e.source == ^source_str and e.external_id == ^external_id and
                 e.owner_type == ^owner_type and e.owner_id == ^container.id,
             limit: 1
           )
         ) do
      %ExternalId{} = existing ->
        {:ok, existing}

      nil ->
        %{
          source: source_str,
          external_id: external_id,
          owner_type: owner_type,
          owner_id: container.id
        }
        |> ExternalId.create_changeset()
        |> Repo.insert()
    end
  end

  @doc """
  Returns the external_id string for the given source from a container
  record whose `:external_ids` association has been preloaded, or `nil`
  if no matching row exists.

  Crashes if `:external_ids` is not preloaded — callers must preload
  explicitly so the access pattern stays explicit.
  """
  @spec get(owner(), source()) :: String.t() | nil
  def get(%{external_ids: ids}, source) when source in @sources and is_list(ids) do
    source_str = Atom.to_string(source)

    Enum.find_value(ids, fn
      %{source: ^source_str, external_id: value} -> value
      _ -> nil
    end)
  end

  def create(attrs) do
    Repo.insert(ExternalId.create_changeset(attrs))
  end

  def create!(attrs), do: Repo.bang!(create(attrs))

  @doc """
  Returns the container of the given type that owns the given TMDB id
  (via `library_external_ids`), or `nil`.

  Library Schema v2 Phase 2 Task F collapsed the per-type FKs on
  `ExternalId` into a single `(owner_type, owner_id)` discriminator
  pair. This helper joins on the discriminator to fetch the typed
  container in a single query.

  Pass `:tmdb_collection` for MovieSeries; everything else uses
  `:tmdb`.
  """
  @spec find_by_external_id(Containers.t(), String.t()) :: owner() | nil
  def find_by_external_id(owner_type, external_id) when is_atom(owner_type) and is_binary(external_id) do
    source = if owner_type == :movie_series, do: "tmdb_collection", else: "tmdb"
    schema = schema_for_owner_type(owner_type)

    Repo.one(
      from(r in schema,
        join: e in ExternalId,
        on: e.owner_id == r.id and e.owner_type == ^owner_type,
        where: e.source == ^source and e.external_id == ^external_id,
        limit: 1
      )
    )
  end

  defp schema_for_owner_type(:movie), do: Movie
  defp schema_for_owner_type(:tv_series), do: TVSeries
  defp schema_for_owner_type(:movie_series), do: MovieSeries
  defp schema_for_owner_type(:video_object), do: VideoObject

  @doc """
  Returns `{:ok, file_path}` if the library has a movie with this TMDB
  id whose file has been linked (a `WatchedFile` exists for the movie's
  `PlayableItem`), otherwise `:not_found`. Used by
  `Acquisition.Pursuits.LibraryReconciler` as the safety-net check
  against the PubSub-driven completion path.

  After Library Schema v2 Phase 2 Task I the on-disk path lives on
  `library_watched_files.file_path` via `PlayableItem`; this query
  walks `Movie → PlayableItem → WatchedFile` rather than reading a
  former `content_url` column on Movie.
  """
  @spec find_present_movie(String.t()) :: {:ok, String.t()} | :not_found
  def find_present_movie(tmdb_id) when is_binary(tmdb_id) do
    case Repo.one(
           from(m in Movie,
             join: e in ExternalId,
             on: e.owner_id == m.id and e.owner_type == :movie,
             join: pi in PlayableItem,
             on: pi.container_id == m.id and pi.container_type == :movie,
             join: w in WatchedFile,
             on: w.playable_item_id == pi.id,
             where: e.source == "tmdb" and e.external_id == ^tmdb_id,
             select: w.file_path,
             limit: 1
           )
         ) do
      nil -> :not_found
      url -> {:ok, url}
    end
  end

  @doc """
  Returns `{:ok, file_path}` if the library has an episode for the
  given `(tmdb_id, season_number, episode_number)` tuple whose file has
  been linked, otherwise `:not_found`. Joins through
  `TVSeries → Season → Episode → coverage → WatchedFile` in a single
  query, so an episode inside another item's range is present.
  """
  @spec find_present_episode(String.t(), integer(), integer()) ::
          {:ok, String.t()} | :not_found
  def find_present_episode(tmdb_id, season_number, episode_number)
      when is_binary(tmdb_id) and is_integer(season_number) and is_integer(episode_number) do
    case Repo.one(
           from(e in Episode,
             join: s in Season,
             on: s.id == e.season_id,
             join: t in TVSeries,
             on: t.id == s.tv_series_id,
             join: ext in ExternalId,
             on: ext.owner_id == t.id and ext.owner_type == :tv_series,
             join: coverage in EpisodeCoverage,
             on: coverage.episode_id == e.id,
             join: w in WatchedFile,
             on: w.playable_item_id == coverage.playable_item_id,
             where:
               ext.source == "tmdb" and ext.external_id == ^tmdb_id and
                 s.season_number == ^season_number and
                 e.episode_number == ^episode_number,
             select: w.file_path,
             limit: 1
           )
         ) do
      nil -> :not_found
      url -> {:ok, url}
    end
  end

  @doc """
  Returns the set of `{season_number, episode_number}` pairs for a TV
  series whose episode has a linked file on disk — the "present-set" used
  by episode mapping to mark which canonical spine nodes are already filled.
  """
  @spec present_episode_keys(Ecto.UUID.t()) :: MapSet.t({integer(), integer()})
  def present_episode_keys(tv_series_id) when is_binary(tv_series_id) do
    from(e in Episode,
      join: s in Season,
      on: s.id == e.season_id,
      join: coverage in EpisodeCoverage,
      on: coverage.episode_id == e.id,
      join: w in WatchedFile,
      on: w.playable_item_id == coverage.playable_item_id,
      where: s.tv_series_id == ^tv_series_id,
      distinct: true,
      select: {s.season_number, e.episode_number}
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Returns every on-disk file path currently linked to a `PlayableItem`
  (i.e. present in the library).

  Used by `Acquisition.Pursuits.LibraryReconciler` to satisfy
  prowlarr-query pursuits, which carry no TMDB id to match on — the only
  binding back to the library is the downloaded file's name, so the
  reconciler matches the pursuit's release title against these basenames.
  """
  @spec list_present_file_paths() :: [String.t()]
  def list_present_file_paths do
    Repo.all(from(w in WatchedFile, select: w.file_path))
  end

  @doc """
  Returns `{tv_series_id, tmdb_id}` pairs for TV series in the given list
  that have a TMDB ExternalId row.
  """
  def tmdb_ids_for_tv_series(tv_series_ids) when is_list(tv_series_ids) do
    Repo.all(
      from(t in TVSeries,
        join: e in ExternalId,
        on: e.owner_id == t.id and e.owner_type == :tv_series,
        where: t.id in ^tv_series_ids and e.source == "tmdb",
        select: {t.id, e.external_id}
      )
    )
  end

  @doc """
  Returns `{movie_id, tmdb_id}` pairs for movies in the given list that
  have a TMDB ExternalId row. Mirror of `tmdb_ids_for_tv_series/1` —
  release tracking uses this to detect when a tracked movie has just
  landed in the library so it can close out the tracking item.
  """
  def tmdb_ids_for_movies(movie_ids) when is_list(movie_ids) do
    Repo.all(
      from(m in Movie,
        join: e in ExternalId,
        on: e.owner_id == m.id and e.owner_type == :movie,
        where: m.id in ^movie_ids and e.source == "tmdb",
        select: {m.id, e.external_id}
      )
    )
  end

  @doc """
  Maps each TMDB id string in `tmdb_ids` to the id of the movie carrying
  it. Ids the library has no movie for are absent. Inverse of
  `tmdb_ids_for_movies/1`.
  """
  @spec movie_ids_for_tmdb_ids([String.t()]) :: %{String.t() => Ecto.UUID.t()}
  def movie_ids_for_tmdb_ids([]), do: %{}

  def movie_ids_for_tmdb_ids(tmdb_ids) when is_list(tmdb_ids) do
    Map.new(
      Repo.all(
        from(ext in ExternalId,
          where: ext.owner_type == :movie and ext.source == "tmdb" and ext.external_id in ^tmdb_ids,
          select: {ext.external_id, ext.owner_id}
        )
      )
    )
  end

  @doc """
  Maps each TMDB id string in `tmdb_ids` to the id of the series carrying
  it, whether or not the series has files (unlike `tmdb_owners/1`, which
  answers for presentable containers only). Ids the library has no
  series for are absent. Inverse of `tmdb_ids_for_tv_series/1`.
  """
  @spec tv_series_ids_for_tmdb_ids([String.t()]) :: %{String.t() => Ecto.UUID.t()}
  def tv_series_ids_for_tmdb_ids([]), do: %{}

  def tv_series_ids_for_tmdb_ids(tmdb_ids) when is_list(tmdb_ids) do
    Map.new(
      Repo.all(
        from(ext in ExternalId,
          where: ext.owner_type == :tv_series and ext.source == "tmdb" and ext.external_id in ^tmdb_ids,
          select: {ext.external_id, ext.owner_id}
        )
      )
    )
  end

  @doc """
  Every TMDB title the library owns, as `{tmdb_id, media_type}` refs —
  the `tmdb` external id of each movie and series (collections carry a
  `tmdb_collection` id and are not TMDB titles). The library's
  references to the TMDB store (`MediaCentaur.Pipeline.TmdbReferences`);
  an id that does not parse is dropped.
  """
  @spec list_tmdb_refs() :: [{pos_integer(), :movie | :tv_series}]
  def list_tmdb_refs do
    from(ext in ExternalId,
      where: ext.source == "tmdb" and ext.owner_type in [:movie, :tv_series],
      select: {ext.owner_type, ext.external_id}
    )
    |> Repo.all()
    |> Enum.flat_map(fn {owner_type, external_id} ->
      case Integer.parse(external_id) do
        {tmdb_id, ""} when tmdb_id > 0 -> [{tmdb_id, owner_type}]
        _other -> []
      end
    end)
  end

  @doc """
  Bulk "does the library have this TMDB title" — maps each
  `{tmdb_id, media_type}` ref to the owning container's id; refs the
  library has no *presentable* container for are absent from the result.

  Semantics: *presentable* — the container must have at least one linked
  file (movie via `PlayableItem → WatchedFile`, tv_series via any
  episode's file), expressed with the same `Library.PresentableQueries`
  presence fragments `Library.Presentable.resolve/1` is built on. The
  result decorates "link to it" affordances (watchlist, search rows)
  whose targets deep-link through `Presentable.resolve/1`, and that
  resolver returns `:not_found` for fileless containers — a looser
  container-exists check here would mint links that open nothing.
  """
  @spec tmdb_owners([{integer(), :movie | :tv_series}]) ::
          %{{integer(), :movie | :tv_series} => Ecto.UUID.t()}
  def tmdb_owners([]), do: %{}

  def tmdb_owners(refs) when is_list(refs) do
    ids = refs |> Enum.map(fn {tmdb_id, _type} -> to_string(tmdb_id) end) |> Enum.uniq()

    lookup =
      Map.new(present_movie_owners(ids) ++ present_tv_series_owners(ids), fn {external_id, owner_type,
                                                                              owner_id} ->
        {{external_id, owner_type}, owner_id}
      end)

    refs
    |> Enum.flat_map(fn {tmdb_id, media_type} = ref ->
      case Map.get(lookup, {to_string(tmdb_id), media_type}) do
        nil -> []
        owner_id -> [{ref, owner_id}]
      end
    end)
    |> Map.new()
  end

  # Movies with a linked file — the shared `PresentableQueries` movie
  # presence fragment over the container bound as `:item`.
  defp present_movie_owners(external_ids) do
    Repo.all(
      from(m in Movie,
        as: :item,
        join: e in ExternalId,
        on: e.owner_id == m.id and e.owner_type == :movie,
        where: e.source == "tmdb" and e.external_id in ^external_ids,
        where: exists(PresentableQueries.movie_present_files_subquery()),
        select: {e.external_id, e.owner_type, e.owner_id}
      )
    )
  end

  # TV series with at least one episode file — the shared
  # `PresentableQueries` tv-series presence fragment over the container
  # bound as `:item`.
  defp present_tv_series_owners(external_ids) do
    Repo.all(
      from(t in TVSeries,
        as: :item,
        join: e in ExternalId,
        on: e.owner_id == t.id and e.owner_type == :tv_series,
        where: e.source == "tmdb" and e.external_id in ^external_ids,
        where: exists(PresentableQueries.tv_series_present_file_subquery()),
        select: {e.external_id, e.owner_type, e.owner_id}
      )
    )
  end

  defp owner_type(%Movie{}), do: :movie
  defp owner_type(%TVSeries{}), do: :tv_series
  defp owner_type(%MovieSeries{}), do: :movie_series
  defp owner_type(%VideoObject{}), do: :video_object
end
