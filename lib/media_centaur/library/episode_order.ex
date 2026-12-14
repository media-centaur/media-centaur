defmodule MediaCentaur.Library.EpisodeOrder do
  @moduledoc """
  Ordering and position lookup over a TV series entity's seasons and
  episodes: sorting, the playable sequence, and finding an episode by
  position or by id. Used by TitleProgress (the ordered set)
  and the playback resolver.

  The movie-collection parallel is `MediaCentaur.Library.MovieOrder`.
  Reading a progress record — its container id, its watch state, indexing
  a list of them — belongs to `MediaCentaur.Library.ProgressRecords`, and
  lived here until 2026-09-13.
  """

  @doc "Sorts seasons by season_number."
  def sort_seasons(seasons) when is_list(seasons), do: Enum.sort_by(seasons, & &1.season_number)
  def sort_seasons(_), do: []

  @doc "Sorts episodes by episode_number."
  def sort_episodes(episodes) when is_list(episodes), do: Enum.sort_by(episodes, & &1.episode_number)

  def sort_episodes(_), do: []

  @doc """
  Returns a flat list of `{season_number, episode_number, content_url, episode_id}` tuples
  for episodes that have a content_url, sorted by season then episode.
  """
  def list_available(entity) do
    (entity.seasons || [])
    |> sort_seasons()
    |> Enum.flat_map(fn season ->
      (season.episodes || [])
      |> Enum.filter(& &1.content_url)
      |> sort_episodes()
      |> Enum.map(&{season.season_number, &1.episode_number, &1.content_url, &1.id})
    end)
  end

  @doc "The order key of an episode: where it sits in the series, independent of its record."
  @spec order_key(integer(), integer()) :: [String.t()]
  def order_key(season_number, episode_number), do: [pad(season_number), pad(episode_number)]

  @doc """
  The series' ordered set: `%{id, key}` for every episode with a file, in
  story order. An episode with no number, or in a season with none, has no
  place in the order and is left out, as it is from
  `MediaCentaur.Library.Episodes.ordered_items_by_tv_series/1`.
  """
  @spec ordered_items(map()) :: [%{id: Ecto.UUID.t(), key: [String.t()]}]
  def ordered_items(entity) do
    for {season, episode, _url, id} <- list_available(entity),
        is_integer(season) and is_integer(episode),
        do: %{id: id, key: order_key(season, episode)}
  end

  defp pad(number), do: number |> Integer.to_string() |> String.pad_leading(5, "0")

  @doc """
  Returns the episode that immediately follows `episode_id` in season/episode
  order, as a `{season_number, episode_number, content_url, episode_id}` tuple,
  or `nil` when there is no playable successor.

  The walk is over *all* episodes, not just downloaded ones: when the
  literally-next episode has no `content_url`, the result is `nil` rather
  than the next available episode — auto-advance must never skip a gap in
  story order. `nil` is also returned after the final episode and for an
  unknown `episode_id`.
  """
  def next_episode_after(entity, episode_id) do
    ordered =
      (entity.seasons || [])
      |> sort_seasons()
      |> Enum.flat_map(fn season ->
        season.episodes
        |> sort_episodes()
        |> Enum.map(&{season.season_number, &1.episode_number, &1.content_url, &1.id})
      end)

    case Enum.find_index(ordered, fn {_season, _episode, _url, id} -> id == episode_id end) do
      nil ->
        nil

      index ->
        case Enum.at(ordered, index + 1) do
          {_season, _episode, nil, _id} -> nil
          next -> next
        end
    end
  end

  @doc """
  Finds the name of a specific episode in an entity.

  Returns the episode name string or `nil`.
  """
  def find_episode_name(_entity, nil, _episode_number), do: nil
  def find_episode_name(_entity, _season_number, nil), do: nil

  def find_episode_name(entity, season_number, episode_number) do
    (entity.seasons || [])
    |> Enum.find(&(&1.season_number == season_number))
    |> case do
      nil -> nil
      season -> Enum.find(season.episodes || [], &(&1.episode_number == episode_number))
    end
    |> case do
      nil -> nil
      episode -> episode.name
    end
  end

  @doc """
  The `{season_number, episode_number}` of the episode with `episode_id`,
  or `nil` when the series has no such episode.
  """
  @spec position_of(map(), Ecto.UUID.t() | nil) :: {integer(), integer()} | nil
  def position_of(entity, episode_id) do
    Enum.find_value(entity.seasons || [], fn season ->
      Enum.find_value(season.episodes || [], fn episode ->
        if episode.id == episode_id do
          {season.season_number, episode.episode_number}
        end
      end)
    end)
  end
end
