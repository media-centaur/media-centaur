defmodule MediaCentaur.Library.Episodes do
  @moduledoc """
  Records and lookup for `Episode` — the playable leaf beneath a
  `Season`.

  An Episode is identified within its season by `episode_number`, and
  that pair carries a unique index, which is what makes `find_or_create/1`
  safe under concurrent ingest.

  Reads that return an Episode run through `Library.ContentUrls` so the
  virtual `:content_url` is materialised from the WatchedFile chain
  before the struct escapes — Library Schema v2 Phase 2 Task I dropped
  the persisted column.

  Two lookup shapes exist because they answer different questions at
  different points in ingest. `find_by_path/2` walks
  `Episode → PlayableItem → WatchedFile` and is for callers holding a
  path; `find_by_season_episode/3` walks `Episode → Season` and is for
  callers holding the numbers, including `Library.Inbound` at file-link
  time, when the WatchedFile does not exist yet because it is being
  created in the same flow.
  """

  import Ecto.Query

  alias MediaCentaur.Library.{
    ContentUrls,
    Episode,
    EpisodeCoverage,
    EpisodeOrder,
    PlayableItem,
    PlayableItems,
    Season,
    WatchedFile,
    Writes
  }

  alias MediaCentaur.Repo

  @doc """
  Every episode of a TV series keyed by its `{season_number,
  episode_number}` pair, valued by episode id. Episode rows, not linked
  files — an episode the pipeline has recorded counts as present.
  """
  @spec ids_by_season_episode(Ecto.UUID.t()) :: %{
          {non_neg_integer(), non_neg_integer()} => Ecto.UUID.t()
        }
  def ids_by_season_episode(tv_series_id) when is_binary(tv_series_id) do
    Map.new(
      Repo.all(
        from(e in Episode,
          join: s in Season,
          on: e.season_id == s.id,
          where: s.tv_series_id == ^tv_series_id,
          select: {{s.season_number, e.episode_number}, e.id}
        )
      )
    )
  end

  @doc """
  The highest `{season_number, episode_number}` pair a TV series has an
  episode row for, or `nil` when it has none.
  """
  @spec last_season_episode(Ecto.UUID.t()) :: {non_neg_integer(), non_neg_integer()} | nil
  def last_season_episode(tv_series_id) when is_binary(tv_series_id) do
    Repo.one(
      from(e in Episode,
        join: s in Season,
        on: e.season_id == s.id,
        where: s.tv_series_id == ^tv_series_id,
        select: {s.season_number, e.episode_number},
        order_by: [desc: s.season_number, desc: e.episode_number],
        limit: 1
      )
    )
  end

  @doc "Every `Episode` row."
  @spec list_all() :: [Episode.t()]
  def list_all, do: Repo.all(Episode)

  @doc """
  The ordered set of each of the given series, as
  `%{tv_series_id => items}`, in one query. A series with no episode on
  file is absent, and so is an episode with no number or in a season
  with none.

  The same set `EpisodeOrder.ordered_items/1` reads off an entity view,
  and by the same walk: the query reads each episode's covering items
  that have a file, the one it plays is chosen by
  `PlayableItems.playing/3`, and `EpisodeOrder` does the rest.
  For callers holding ids and no view: the bulk read of title progress
  (`ProgressRecords.title_progresses/2`).
  """
  @spec ordered_items_by_tv_series([Ecto.UUID.t()]) :: %{
          Ecto.UUID.t() => [%{id: Ecto.UUID.t(), key: [String.t()], size: pos_integer()}]
        }
  def ordered_items_by_tv_series([]), do: %{}

  def ordered_items_by_tv_series(tv_series_ids) when is_list(tv_series_ids) do
    from(episode in Episode,
      join: season in Season,
      on: season.id == episode.season_id,
      join: coverage in EpisodeCoverage,
      on: coverage.episode_id == episode.id,
      join: item in PlayableItem,
      on: item.id == coverage.playable_item_id,
      join: watched_file in WatchedFile,
      on: watched_file.playable_item_id == item.id,
      where: season.tv_series_id in ^tv_series_ids,
      select:
        {season.tv_series_id, season.season_number, episode.id, episode.episode_number, item,
         watched_file.file_path}
    )
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.map(fn {tv_series_id, rows} ->
      {tv_series_id, EpisodeOrder.ordered_items(%{seasons: seasons_of(rows)})}
    end)
    |> Enum.reject(fn {_tv_series_id, items} -> items == [] end)
    |> Map.new()
  end

  # The rows of one series as the seasons `EpisodeOrder` walks: each
  # episode with a file, the range of the item it plays, and a file of it.
  defp seasons_of(rows) do
    rows
    |> Enum.group_by(fn {_series_id, season_number, _episode_id, _number, _item, _path} ->
      season_number
    end)
    |> Enum.map(fn {season_number, season_rows} ->
      episodes =
        season_rows
        |> Enum.group_by(fn {_series_id, _season_number, episode_id, number, _item, _path} ->
          {episode_id, number}
        end)
        |> Enum.map(fn {{episode_id, number}, episode_rows} ->
          paths =
            Map.new(episode_rows, fn {_series_id, _season_number, _episode_id, _number, item, path} ->
              {item.id, path}
            end)

          playing =
            episode_rows
            |> Enum.map(&elem(&1, 4))
            |> Enum.uniq_by(& &1.id)
            |> PlayableItems.playing(episode_id, &Map.has_key?(paths, &1.id))

          %{
            id: episode_id,
            episode_number: number,
            content_url: paths[playing.id],
            range_first_episode_id: playing.container_id,
            range_episode_count: playing.episode_count
          }
        end)

      %{season_number: season_number, episodes: episodes}
    end)
  end

  @doc """
  Episodes of a season, with `:content_url` materialised. Extra preloads
  may be passed as `load:`.
  """
  @spec list_for_season(Ecto.UUID.t(), keyword()) :: [Episode.t()]
  def list_for_season(season_id, opts \\ []) do
    preloads = List.flatten([ContentUrls.required_preload() | Keyword.get(opts, :load, [])])

    from(e in Episode, where: e.season_id == ^season_id)
    |> Repo.all()
    |> Repo.preload(preloads)
    |> Enum.map(&ContentUrls.populate/1)
  end

  @doc "Fetches an `Episode` by id, with `:content_url` materialised."
  @spec fetch(Ecto.UUID.t()) :: {:ok, Episode.t()} | {:error, :not_found}
  def fetch(id) do
    case Repo.get(Episode, id) do
      nil ->
        {:error, :not_found}

      episode ->
        {:ok, episode |> Repo.preload(ContentUrls.required_preload()) |> ContentUrls.populate()}
    end
  end

  @doc "Inserts an `Episode`."
  @spec create(map()) :: {:ok, Episode.t()} | {:error, Ecto.Changeset.t()}
  def create(attrs), do: Repo.insert(Episode.create_changeset(attrs))

  @doc "Bang variant of `create/1` — raises on changeset error."
  @spec create!(map()) :: Episode.t()
  def create!(attrs), do: Repo.bang!(create(attrs))

  @doc """
  Finds the episode at `(season_id, episode_number)` or creates it.
  Recovers from a concurrent insert via the unique index on that pair.
  """
  @spec find_or_create(map()) :: {:ok, Episode.t()} | {:error, Ecto.Changeset.t()}
  def find_or_create(attrs) do
    Writes.find_or_insert_by(
      Episode,
      [
        season_id: Writes.attr(attrs, :season_id),
        episode_number: Writes.attr(attrs, :episode_number)
      ],
      attrs
    )
  end

  @doc """
  Makes sure every episode an item of `count` episodes on `first_episode`
  covers has a row: the `count - 1` numbers after it, in its season. A
  missing row is made with its number and the name the season's episode
  list gives it; the rest of its details arrive as any episode's do
  (ADR-071). An item never covers an episode the library has no row for.
  """
  @spec ensure_covered(Episode.t(), pos_integer()) :: :ok | {:error, term()}
  def ensure_covered(%Episode{}, 1), do: :ok

  def ensure_covered(%Episode{episode_number: first_number, season_id: season_id}, count)
      when is_integer(first_number) and is_integer(count) and count > 1 do
    names =
      case Repo.get(Season, season_id) do
        %Season{episode_list: entries} -> Map.new(entries || [], &{&1.episode_number, &1.name})
        nil -> %{}
      end

    Enum.reduce_while((first_number + 1)..(first_number + count - 1), :ok, fn number, :ok ->
      case find_or_create(%{season_id: season_id, episode_number: number, name: names[number]}) do
        {:ok, _episode} -> {:cont, :ok}
        {:error, _changeset} = error -> {:halt, error}
      end
    end)
  end

  def ensure_covered(%Episode{}, _count), do: {:error, :first_episode_has_no_number}

  @doc """
  Re-applies an episode's TMDB details — name, overview, runtime, air
  date — from the stored season (`MediaCentaur.Pipeline.TmdbProjection`,
  ADR-071). Cast membership is untouched.
  """
  @spec update(Episode.t(), map()) :: {:ok, Episode.t()} | {:error, Ecto.Changeset.t()}
  def update(%Episode{} = episode, attrs), do: Repo.update(Episode.update_changeset(episode, attrs))

  @doc """
  The episode under `tv_series_id` linked to `file_path` via its
  `PlayableItem → WatchedFile` chain, or `nil`.

  For a file whose item covers an episode range this is the first
  episode covered: the walk is from the item's side, by its container.

  `WatchedFile.file_path` is the sole source of truth for "the file on
  disk for this Episode". A `nil` result is an ordinary case — an ingest
  race or a stale event — and callers must handle it.
  """
  @spec find_by_path(Ecto.UUID.t(), String.t()) :: Episode.t() | nil
  def find_by_path(tv_series_id, file_path) when is_binary(tv_series_id) and is_binary(file_path) do
    Repo.one(
      from(e in Episode,
        join: s in Season,
        on: s.id == e.season_id,
        join: pi in PlayableItem,
        on: pi.container_id == e.id and pi.container_type == :episode,
        join: w in WatchedFile,
        on: w.playable_item_id == pi.id,
        where: s.tv_series_id == ^tv_series_id and w.file_path == ^file_path,
        limit: 1
      )
    )
  end

  @doc """
  The episode under `tv_series_id` at `(season_number, episode_number)`,
  or `nil`. For callers holding the numbers rather than a path.
  """
  @spec find_by_season_episode(Ecto.UUID.t(), integer(), integer()) :: Episode.t() | nil
  def find_by_season_episode(tv_series_id, season_number, episode_number)
      when is_binary(tv_series_id) and is_integer(season_number) and is_integer(episode_number) do
    Repo.one(
      from(e in Episode,
        join: s in Season,
        on: s.id == e.season_id,
        where:
          s.tv_series_id == ^tv_series_id and
            s.season_number == ^season_number and
            e.episode_number == ^episode_number,
        limit: 1
      )
    )
  end
end
