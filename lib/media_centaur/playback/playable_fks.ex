defmodule MediaCentaur.Playback.PlayableFks do
  @moduledoc """
  Resolves a playable entity and one of its leaves into the type-specific
  identifiers the playback layer needs: the WatchProgress FK map and the
  season/episode (or movie-series ordinal) display context. Shared by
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
  The WatchProgress FK map for `entity` at the leaf `leaf_id`:
  `%{movie_id: id}`, `%{video_object_id: id}`, or `%{episode_id: id}` —
  `%{}` for an unrecognized type. A series or collection that does not
  hold the leaf answers a `nil` id.
  """
  @spec resolve(map(), Ecto.UUID.t() | nil) :: map()
  def resolve(%{type: :movie} = entity, _leaf_id), do: %{movie_id: entity.id}

  def resolve(%{type: :video_object} = entity, _leaf_id), do: %{video_object_id: entity.id}

  def resolve(%{type: :tv_series} = entity, leaf_id) do
    case EpisodeOrder.position_of(entity, leaf_id) do
      nil -> %{episode_id: nil}
      _position -> %{episode_id: leaf_id}
    end
  end

  def resolve(%{type: :movie_series} = entity, leaf_id) do
    case MovieOrder.find_by_id(entity, leaf_id) do
      nil -> %{movie_id: nil}
      _found -> %{movie_id: leaf_id}
    end
  end

  def resolve(_entity, _leaf_id), do: %{}

  @doc """
  The `{season_or_zero, episode_or_ordinal, name}` context for `entity` at
  the leaf `leaf_id`: movie_series → `{0, ordinal, name}`, tv_series →
  `{season, episode, name}`, anything else → `{nil, nil, nil}`.
  """
  @spec context(map(), Ecto.UUID.t() | nil) ::
          {non_neg_integer() | nil, non_neg_integer() | nil, String.t() | nil}
  def context(%{type: :movie_series} = entity, leaf_id) do
    case MovieOrder.find_by_id(entity, leaf_id) do
      {ordinal, _movie_id, movie_name} -> {0, ordinal, movie_name}
      nil -> {nil, nil, nil}
    end
  end

  def context(%{type: :tv_series} = entity, leaf_id) do
    case EpisodeOrder.position_of(entity, leaf_id) do
      {season, episode} ->
        {season, episode, EpisodeOrder.find_episode_name(entity, season, episode)}

      nil ->
        {nil, nil, nil}
    end
  end

  def context(_entity, _leaf_id), do: {nil, nil, nil}
end
