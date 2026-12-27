defmodule MediaCentaur.Playback.PlayableFks do
  @moduledoc """
  Resolves a playable entity and one of its leaves into the identity a
  `Playback.Entry` carries: which playable it is, and for an episode or
  a collection movie the numbers and name it is shown by. Shared by
  `Resolver`, `SessionRecovery` and `NextEpisode` so the per-type mapping
  lives in one place and can't drift when a new entity type is added.

  A leaf is named by its id (an episode's, a collection movie's). A
  caller that holds a file path turns it into a leaf with
  `leaf_id_for_path/1`, which reads the file's own `WatchedFile` row.
  A path is never compared with a leaf's `content_url`: that is the
  playing file only, and a second file of the same leaf would not match.
  """

  alias MediaCentaur.Library
  alias MediaCentaur.Library.{EpisodeOrder, MovieOrder}

  @doc "The id of the leaf the library file at `path` belongs to, or `nil` for a file the library does not know."
  @spec leaf_id_for_path(String.t() | nil) :: Ecto.UUID.t() | nil
  def leaf_id_for_path(path) when is_binary(path) do
    case Library.Files.fetch_leaf_for_path(path) do
      {:ok, {_container_type, container_id}} -> container_id
      {:error, :not_found} -> nil
    end
  end

  def leaf_id_for_path(nil), do: nil

  @doc """
  The identity fields of a `Playback.Entry` for `entity` at the leaf
  `leaf_id`, to be put on the entry whole:

    * a movie or a video object — its own id, whatever leaf is named;
    * a series — the playable item that plays the episode
      (`EpisodeOrder.item_for/2`): the episode it sits at, its season,
      first episode number, episode count and name. An episode inside
      another item's range answers that item;
    * a collection — the movie, with season `0` and its ordinal in the
      episode number.

  `%{}` when the series or collection does not hold the leaf with a
  file, and for an unrecognized type: such an entry is unattributed.
  """
  @spec identity(map(), Ecto.UUID.t() | nil) :: map()
  def identity(%{type: :movie} = entity, _leaf_id), do: %{movie_id: entity.id}

  def identity(%{type: :video_object} = entity, _leaf_id), do: %{video_object_id: entity.id}

  def identity(%{type: :tv_series} = entity, leaf_id) do
    case EpisodeOrder.item_for(entity, leaf_id) do
      %EpisodeOrder.Item{} = item -> item_identity(item)
      nil -> %{}
    end
  end

  def identity(%{type: :movie_series} = entity, leaf_id) do
    case MovieOrder.find_by_id(entity, leaf_id) do
      {ordinal, movie_id, movie_name} ->
        %{movie_id: movie_id, season_number: 0, episode_number: ordinal, episode_name: movie_name}

      nil ->
        %{}
    end
  end

  def identity(_entity, _leaf_id), do: %{}

  @doc "The identity fields of an entry that plays `item`."
  @spec item_identity(EpisodeOrder.Item.t()) :: map()
  def item_identity(%EpisodeOrder.Item{} = item) do
    %{
      episode_id: item.id,
      season_number: item.season_number,
      episode_number: item.episode_number,
      episode_count: item.episode_count,
      episode_name: item.name
    }
  end
end
