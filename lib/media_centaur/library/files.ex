defmodule MediaCentaur.Library.Files do
  @moduledoc """
  The library's file rows — the link between a path on disk and the
  thing in the library it belongs to.

  Two tables, because the library has two kinds of file-bearing thing:

    * `WatchedFile`, pointing at a `PlayableItem` (Movie / Episode /
      VideoObject).
    * `ExtraFile`, pointing at an `Extra` (featurette, deleted scene),
      which is not a `PlayableItem`.

  They are deliberately adjacent — the same "upsert a row for this path,
  stamping its `FilePresence` first" shape serves both, and
  `upsert_by_path/2` is now written once. The one real difference stays
  visible at the call site: linking a `WatchedFile` makes sure the file
  has media info, linking an `ExtraFile` does not. That duplication resolves when
  `Extra` becomes a `PlayableItem`, not before.

  This module also resolves a file back to the **top-level entity** the
  user navigated to — the Movie / TVSeries / VideoObject — by climbing
  `WatchedFile → PlayableItem → container`, with episodes climbing on
  through `Season → TVSeries`.
  """

  import Ecto.Query

  alias MediaCentaur.Library.{
    Episode,
    ExternalId,
    Extra,
    ExtraFile,
    FileMediaInfo,
    FilePresence,
    MediaInfo,
    Movie,
    PlayableItem,
    PlayableItems,
    Season,
    TVSeries,
    WatchedFile,
    Writes
  }

  alias MediaCentaur.Repo

  # ---- WatchedFile ---------------------------------------------------------

  @doc "Every `WatchedFile` row."
  @spec list_all() :: [WatchedFile.t()]
  def list_all, do: Repo.all(WatchedFile)

  @doc """
  Inserts (or re-points by `file_path`) a `WatchedFile` row, then makes
  sure the file has media info.

  Import has usually probed the file already (`MediaInfo.probe_file/2`);
  a file that reached here another way is probed now. The probe is
  best-effort — `MediaInfo.ensure/2` returns `:skipped` when ffprobe is
  unavailable or the file is unreadable, and a later sweep can always
  retry because the data is recomputable.
  """
  @spec link(map()) :: {:ok, WatchedFile.t()} | {:error, Ecto.Changeset.t()}
  def link(attrs) do
    result = upsert_by_path(WatchedFile, attrs)

    case result do
      {:ok, %WatchedFile{} = watched_file} ->
        MediaInfo.ensure(watched_file.file_presence_id, watched_file.file_path)

      _error ->
        :ok
    end

    result
  end

  @doc "Bang variant of `link/1` — raises on changeset error."
  @spec link!(map()) :: WatchedFile.t()
  def link!(attrs), do: Repo.bang!(link(attrs))

  @doc "Watched files at any of the given paths."
  @spec list_by_paths([String.t()]) :: [WatchedFile.t()]
  def list_by_paths(file_paths), do: Repo.all(from(w in WatchedFile, where: w.file_path in ^file_paths))

  @doc "Watched files under a media directory."
  @spec list_by_media_dir(String.t()) :: [WatchedFile.t()]
  def list_by_media_dir(media_dir),
    do: Repo.all(from(w in WatchedFile, where: w.media_dir == ^media_dir))

  @doc """
  Watched files that sit directly in any of the given directories.

  Filters in Elixir for the reason `paths_under/1` does: a literal `%`
  or `_` in a real path must not act as a SQL wildcard.
  """
  @spec list_in_directories([String.t()]) :: [WatchedFile.t()]
  def list_in_directories([]), do: []

  def list_in_directories(directories) do
    directories = MapSet.new(directories)

    WatchedFile
    |> Repo.all()
    |> Enum.filter(&MapSet.member?(directories, Path.dirname(&1.file_path)))
  end

  @doc """
  Paths of already-imported files that live under `dir` — used to check
  whether a folder is safe to delete wholesale (it isn't, if anything
  other than the files being deleted also lives there).

  Filters in Elixir rather than a SQL `LIKE` so a literal `%` or `_` in a
  real path can't be misread as a wildcard.
  """
  @spec paths_under(String.t()) :: [String.t()]
  def paths_under(dir) do
    prefix = dir <> "/"

    from(w in WatchedFile, select: w.file_path)
    |> Repo.all()
    |> Enum.filter(&String.starts_with?(&1, prefix))
  end

  @doc """
  `WatchedFile` rows in playing order: the first row of a playable item
  is its **playing file**, the one that plays and that the UI shows.

  Highest resolution first (the probed `height`), then the largest file,
  then the earliest linked. A file with no probe result or no recorded
  size ranks below one that has it (SQLite sorts `NULL` last on a
  descending key). `inserted_at` has one-second precision, so two files
  linked in the same second are told apart by `rowid`, which SQLite
  assigns in insertion order.

  This is the only definition of the order. A preload takes it through
  `Library.ContentUrls.required_preload/0`; nothing sorts an item's files
  any other way.
  """
  @spec by_playing_order(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_playing_order(queryable \\ WatchedFile) do
    from(w in queryable,
      left_join: p in FilePresence,
      on: p.id == w.file_presence_id,
      left_join: m in FileMediaInfo,
      on: m.file_presence_id == p.id,
      order_by: [desc: m.height, desc: p.size, asc: w.inserted_at, asc: fragment("?.rowid", w)]
    )
  end

  @doc """
  The path of the file a leaf plays, or `nil` when it has none: the
  playing file (`by_playing_order/1`) of the item it plays
  (`PlayableItems.playing/3`). For an episode that item may be one that
  covers it from an earlier episode.
  """
  @spec playing_file_path(PlayableItem.container_type(), Ecto.UUID.t()) :: String.t() | nil
  def playing_file_path(container_type, container_id) do
    items = PlayableItems.list_for(container_type, container_id)
    files = items |> Enum.map(& &1.id) |> list_by_playable_items()

    with %PlayableItem{id: id} <-
           PlayableItems.playing(items, container_id, &Map.has_key?(files, &1.id)),
         do: hd(files[id]).file_path
  end

  @doc """
  The files of each of the given playable items, in playing order, keyed
  by playable item id. An item with no file has no key.
  """
  @spec list_by_playable_items([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => [WatchedFile.t()]}
  def list_by_playable_items([]), do: %{}

  def list_by_playable_items(playable_item_ids) do
    from(w in by_playing_order(), where: w.playable_item_id in ^playable_item_ids)
    |> Repo.all()
    |> Enum.group_by(& &1.playable_item_id)
  end

  @doc """
  Every file linked to an episode, with where it is linked and what is
  known about it: the series (its id, name and TMDB id), the season and
  episode numbers, and the probed duration (nil when there is none).

  `:tmdb_id` narrows it to one series, `:file_path` to one file. Episode
  mapping reads this to judge links against TMDB's episode list.
  """
  @spec list_episode_files(keyword()) :: [
          %{
            file_path: String.t(),
            media_dir: String.t() | nil,
            playable_item_id: Ecto.UUID.t(),
            tv_series_id: Ecto.UUID.t(),
            series_name: String.t() | nil,
            tmdb_id: String.t(),
            season_number: integer() | nil,
            episode_number: integer() | nil,
            episode_count: pos_integer(),
            duration_seconds: integer() | nil
          }
        ]
  def list_episode_files(opts \\ []) do
    query =
      from(w in WatchedFile,
        join: p in PlayableItem,
        on: p.id == w.playable_item_id and p.container_type == :episode,
        join: e in Episode,
        on: e.id == p.container_id,
        join: s in Season,
        on: s.id == e.season_id,
        join: t in TVSeries,
        on: t.id == s.tv_series_id,
        join: x in ExternalId,
        on: x.owner_id == t.id and x.owner_type == :tv_series and x.source == "tmdb",
        left_join: m in FileMediaInfo,
        on: m.file_presence_id == w.file_presence_id,
        select: %{
          file_path: w.file_path,
          media_dir: w.media_dir,
          playable_item_id: p.id,
          tv_series_id: t.id,
          series_name: t.name,
          tmdb_id: x.external_id,
          season_number: s.season_number,
          episode_number: e.episode_number,
          episode_count: p.episode_count,
          duration_seconds: m.duration_seconds
        }
      )

    opts
    |> Enum.reduce(query, fn
      {:tmdb_id, tmdb_id}, query ->
        from([..., x, _m] in query, where: x.external_id == ^to_string(tmdb_id))

      {:file_path, file_path}, query ->
        from([w] in query, where: w.file_path == ^file_path)
    end)
    |> Repo.all()
  end

  @doc """
  An Ecto query selecting `file_path` and `tmdb_id` (an integer) for
  every file linked to an episode: the path, and the TMDB id of the
  series it is linked under. Exposed, like `linked_paths_subquery/0`, so
  another context can ask "is this file linked under this show" inside
  its own query.
  """
  @spec episode_links_query() :: Ecto.Query.t()
  def episode_links_query do
    from(w in WatchedFile,
      join: p in PlayableItem,
      on: p.id == w.playable_item_id and p.container_type == :episode,
      join: e in Episode,
      on: e.id == p.container_id,
      join: s in Season,
      on: s.id == e.season_id,
      join: x in ExternalId,
      on: x.owner_id == s.tv_series_id and x.owner_type == :tv_series and x.source == "tmdb",
      select: %{file_path: w.file_path, tmdb_id: fragment("CAST(? AS INTEGER)", x.external_id)}
    )
  end

  @doc """
  The leaf a file belongs to: `{container_type, container_id}` of the
  `PlayableItem` its `WatchedFile` row points at.

  This is how a path is turned into an episode, movie or video object.
  Comparing a path with a leaf's `content_url` only recognises the
  playing file, so a second file of the same leaf would go unrecognised.
  """
  @spec fetch_leaf_for_path(String.t()) ::
          {:ok, {PlayableItem.container_type(), Ecto.UUID.t()}} | {:error, :not_found}
  def fetch_leaf_for_path(file_path) when is_binary(file_path) do
    leaf =
      Repo.one(
        from(w in WatchedFile,
          join: p in PlayableItem,
          on: p.id == w.playable_item_id,
          where: w.file_path == ^file_path,
          select: {p.container_type, p.container_id}
        )
      )

    case leaf do
      nil -> {:error, :not_found}
      leaf -> {:ok, leaf}
    end
  end

  @doc """
  An Ecto subquery selecting `file_path` from every linked file — both
  presence tables, `WatchedFile` and `ExtraFile`.

  The single definition of "linked". It selected `WatchedFile` alone
  until 2026-09-15, which made every imported bonus feature look
  stranded to `Watcher.Rescan.rescan_unlinked/0` and re-emitted it on
  every boot; `Pipeline.Discovery` had the right definition privately,
  and now shares this one.

  Exposed so cross-context queries can compose against linked-file
  state without reaching into the schemas.
  """
  @spec linked_paths_subquery() :: Ecto.Query.t()
  def linked_paths_subquery do
    union_all(
      from(w in WatchedFile, select: w.file_path),
      ^from(e in ExtraFile, select: e.file_path)
    )
  end

  @doc """
  Every linked file path, both presence tables.

  For callers that need to test a rule against the whole library rather
  than a known set of paths — the Settings ignore-rule guard.
  """
  @spec all_linked_paths() :: [String.t()]
  def all_linked_paths, do: Repo.all(linked_paths_subquery())

  @doc """
  The subset of `file_paths` owned by either presence table.

  The in-memory form of `linked_paths_subquery/0`, for callers holding
  a list of paths rather than composing a query. Two indexed queries
  rather than one union so the result is a plain `MapSet` without a
  subquery wrapper.
  """
  @spec linked_paths([String.t()]) :: MapSet.t(String.t())
  def linked_paths([]), do: MapSet.new()

  def linked_paths(file_paths) when is_list(file_paths) do
    watched = Repo.all(from(w in WatchedFile, where: w.file_path in ^file_paths, select: w.file_path))
    extras = Repo.all(from(e in ExtraFile, where: e.file_path in ^file_paths, select: e.file_path))

    MapSet.new(watched ++ extras)
  end

  @doc """
  True when `file_path` is owned by either presence table.

  Derived from `linked_paths/1` rather than repeating the two-table
  disjunction, so there is one definition of "linked" and not three.
  """
  @spec linked?(String.t()) :: boolean()
  def linked?(file_path) when is_binary(file_path) do
    file_path in linked_paths([file_path])
  end

  @doc """
  Watched files belonging to a top-level entity, whichever container type
  owns them. Used when you hold an entity UUID but don't know its type
  table (e.g. `Library.Rematch.release/1`).

  Resolution walks through PlayableItem: Movie / VideoObject directly,
  Episode through its season's TVSeries, MovieSeries through its child
  Movies. Each file carries its `playable_item`, so a caller can tell
  which child a file belongs to (a collection's member delete).
  """
  @spec list_by_entity_id(Ecto.UUID.t()) :: [WatchedFile.t()]
  def list_by_entity_id(entity_id) do
    movie_or_video =
      from(p in PlayableItem,
        where: p.container_type in [:movie, :video_object] and p.container_id == ^entity_id,
        select: p.id
      )

    episodes =
      from(p in PlayableItem,
        join: e in Episode,
        on: e.id == p.container_id,
        join: s in Season,
        on: s.id == e.season_id,
        where: p.container_type == :episode and s.tv_series_id == ^entity_id,
        select: p.id
      )

    movie_series_children =
      from(p in PlayableItem,
        join: m in Movie,
        on: m.id == p.container_id,
        where: p.container_type == :movie and m.movie_series_id == ^entity_id,
        select: p.id
      )

    Repo.all(
      from(w in WatchedFile,
        where:
          w.playable_item_id in subquery(movie_or_video) or
            w.playable_item_id in subquery(episodes) or
            w.playable_item_id in subquery(movie_series_children),
        preload: [:playable_item]
      )
    )
  end

  # ---- file → entity resolution --------------------------------------------

  @doc """
  Resolves a WatchedFile to the top-level entity the user navigated to —
  the Movie / TVSeries / VideoObject.

  Walks `WatchedFile → PlayableItem → container`; `:movie` and
  `:video_object` containers already *are* the top-level entity, while
  `:episode` climbs on through `Season → TVSeries`.

  Returns `nil` when the file is dangling (no PlayableItem) or its
  container has been deleted out from under it.
  """
  @spec top_level_entity_id(WatchedFile.t()) :: Ecto.UUID.t() | nil
  def top_level_entity_id(%WatchedFile{playable_item_id: nil}), do: nil

  def top_level_entity_id(%WatchedFile{playable_item_id: playable_item_id}) do
    case Repo.get(PlayableItem, playable_item_id) do
      nil ->
        nil

      %PlayableItem{container_type: type, container_id: container_id}
      when type in [:movie, :video_object] ->
        container_id

      %PlayableItem{container_type: :episode, container_id: episode_id} ->
        Repo.one(tv_series_id_for_episodes([episode_id]))
    end
  end

  @doc """
  Batched `top_level_entity_id/1` for a set of `FilePresence` ids — two
  queries regardless of how many presences are passed.
  """
  @spec top_level_entity_ids_for_presences([Ecto.UUID.t()]) :: [Ecto.UUID.t()]
  def top_level_entity_ids_for_presences(presence_ids) do
    containers =
      Repo.all(
        from(w in WatchedFile,
          join: p in PlayableItem,
          on: p.id == w.playable_item_id,
          where: w.file_presence_id in ^presence_ids,
          select: {p.container_type, p.container_id}
        )
      )

    {episode_ids, direct_ids} =
      Enum.reduce(containers, {[], []}, fn
        {:episode, id}, {episodes, direct} -> {[id | episodes], direct}
        {_type, id}, {episodes, direct} -> {episodes, [id | direct]}
      end)

    series_ids =
      if episode_ids == [] do
        []
      else
        Repo.all(tv_series_id_for_episodes(episode_ids))
      end

    Enum.uniq(direct_ids ++ series_ids)
  end

  # ---- ExtraFile -----------------------------------------------------------

  @doc """
  Inserts (or re-points by `file_path`) an `ExtraFile` row linking a
  bonus-feature path to an `Extra`. The `ExtraFile` counterpart of
  `link/1`, minus the media-info probe.
  """
  @spec create_extra(map()) :: {:ok, ExtraFile.t()} | {:error, Ecto.Changeset.t()}
  def create_extra(attrs), do: upsert_by_path(ExtraFile, attrs)

  @doc "Bang variant of `create_extra/1` — raises on changeset error."
  @spec create_extra!(map()) :: ExtraFile.t()
  def create_extra!(attrs), do: Repo.bang!(create_extra(attrs))

  @doc "Every `ExtraFile` row for an extra."
  @spec list_for_extra(Ecto.UUID.t()) :: [ExtraFile.t()]
  def list_for_extra(extra_id) when is_binary(extra_id),
    do: Repo.all(from(f in ExtraFile, where: f.extra_id == ^extra_id))

  @doc "Deletes an `ExtraFile` row."
  @spec destroy_extra(ExtraFile.t()) :: {:ok, ExtraFile.t()} | {:error, Ecto.Changeset.t()}
  def destroy_extra(extra_file), do: Repo.delete(extra_file)

  @doc """
  Backfills `ExtraFile` rows for extras imported before the ingest path
  wrote them — those carrying a `content_url`, lacking any `ExtraFile`,
  and with a resolvable `FilePresence` for the path (the source of
  `media_dir`).

  Network-free and idempotent; runs on boot so existing extras become
  "linked" and stop being re-emitted by `rescan_unlinked`.
  """
  @spec backfill_extras() :: %{created: non_neg_integer()}
  def backfill_extras do
    extras =
      Repo.all(
        from(e in Extra,
          left_join: f in ExtraFile,
          on: f.extra_id == e.id,
          where: not is_nil(e.content_url) and is_nil(f.id),
          select: e
        )
      )

    # Resolve every media_dir in one query rather than a Repo.get_by per
    # extra — this runs on boot over the whole unlinked-extra set.
    content_urls = Enum.map(extras, & &1.content_url)

    media_dirs_by_path =
      from(f in FilePresence,
        where: f.file_path in ^content_urls,
        select: {f.file_path, f.media_dir}
      )
      |> Repo.all()
      |> Map.new()

    created =
      Enum.reduce(extras, 0, fn extra, count ->
        with media_dir when is_binary(media_dir) <- Map.get(media_dirs_by_path, extra.content_url),
             {:ok, _} <-
               create_extra(%{
                 file_path: extra.content_url,
                 media_dir: media_dir,
                 extra_id: extra.id
               }) do
          count + 1
        else
          # No FilePresence (can't resolve media_dir), or the row was
          # created concurrently by a rescan re-ingest — either way,
          # leave it.
          _ -> count
        end
      end)

    %{created: created}
  end

  # ---- internals -----------------------------------------------------------

  # Upsert a file row keyed on its path, stamping FilePresence first so
  # the row's NOT-NULL `file_presence_id` is satisfiable. Shared by
  # WatchedFile and ExtraFile, which differ only in schema.
  defp upsert_by_path(schema, attrs) do
    file_path = Writes.attr(attrs, :file_path)
    media_dir = Writes.attr(attrs, :media_dir)
    attrs = ensure_file_presence_id(attrs, file_path, media_dir)

    case Repo.get_by(schema, file_path: file_path) do
      nil -> Repo.insert(schema.create_changeset(attrs))
      existing -> Repo.update(schema.update_changeset(existing, attrs))
    end
  end

  # Stamps FilePresence for the path so the upcoming insert satisfies its
  # NOT-NULL changeset validation and FK constraint. Falls through
  # unchanged when either input is missing or blank, so the downstream
  # changeset surfaces the missing-field error rather than crashing
  # inside `FilePresence.stamp/3`.
  defp ensure_file_presence_id(attrs, file_path, media_dir)
       when is_binary(file_path) and byte_size(file_path) > 0 and is_binary(media_dir) and
              byte_size(media_dir) > 0 do
    presence = FilePresence.stamp(file_path, media_dir)
    Map.put(attrs, :file_presence_id, presence.id)
  end

  defp ensure_file_presence_id(attrs, _file_path, _media_dir), do: attrs

  defp tv_series_id_for_episodes(episode_ids) do
    from(e in Episode,
      join: s in Season,
      on: s.id == e.season_id,
      where: e.id in ^episode_ids,
      select: s.tv_series_id
    )
  end
end
