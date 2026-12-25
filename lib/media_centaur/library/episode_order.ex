defmodule MediaCentaur.Library.EpisodeOrder do
  @moduledoc """
  The order of a TV series' playable items: sorting its seasons and
  episodes, the items in story order (`items/1`), the item that plays a
  given episode and the one that follows it. Used by TitleProgress (the
  ordered set) and the playback resolver.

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

  defmodule Item do
    @moduledoc """
    One item of a series' ordered set: a playable item where it sits.

    `id` is the episode it sits at, the first it covers; `episode_number`
    is that episode's number and `episode_count` how many episodes it
    reaches from there (1 for a single episode). `episode_ids` are those
    episodes' ids in order, `name` their names (`EpisodeOrder.name_of/1`)
    and `content_url` the file the item plays.
    """
    @enforce_keys [:id, :season_number, :episode_number, :episode_count, :episode_ids, :content_url]
    defstruct [:id, :season_number, :episode_number, :episode_count, :episode_ids, :name, :content_url]

    @type t :: %__MODULE__{
            id: Ecto.UUID.t(),
            season_number: integer() | nil,
            episode_number: integer() | nil,
            episode_count: pos_integer(),
            episode_ids: [Ecto.UUID.t()],
            name: String.t() | nil,
            content_url: String.t()
          }
  end

  @doc """
  The series' playable items in story order: the one walk every ordered
  set of a series comes from.

  The episodes with a file are walked in order. Each is an item sitting
  there, reaching the last episode of the range its file's playable item
  covers (`range_first_episode_id` and `range_episode_count` on the
  episode, stated by whatever picked its file); the episodes it reaches
  are passed over. So a two-episode item sits once, at its first
  episode, and the next item starts after its last.

  An episode with no number, or in a season with none, has no place in
  the order and is left out.
  """
  @spec items(map()) :: [Item.t()]
  def items(entity) do
    for %Item{season_number: season, episode_number: episode} = item <- every_item(entity),
        is_integer(season) and is_integer(episode),
        do: item
  end

  @doc """
  The item that plays the episode `episode_id`: the one sitting there,
  or the one that reaches it from an earlier episode. `nil` for an
  episode with no file, or one the series does not hold.
  """
  @spec item_for(map(), Ecto.UUID.t() | nil) :: Item.t() | nil
  def item_for(entity, episode_id), do: Enum.find(every_item(entity), &(episode_id in &1.episode_ids))

  @doc """
  What a run of episodes is called: their names in order, joined with
  ` / `. The one statement of a playable item's name, so the episode list
  and the playback overlay call it the same. An episode with no name is
  passed over; `nil` when none has one.
  """
  @spec name_of([map()]) :: String.t() | nil
  def name_of(episodes) do
    case for %{name: name} when is_binary(name) and name != "" <- episodes, do: name do
      [] -> nil
      names -> Enum.join(names, " / ")
    end
  end

  @doc "The order key of an episode: where it sits in the series, independent of its record."
  @spec order_key(integer(), integer()) :: [String.t()]
  def order_key(season_number, episode_number), do: [pad(season_number), pad(episode_number)]

  @doc """
  The series' ordered set: `%{id, key, size}` for every item of `items/1`,
  `size` being the number of episodes it covers.
  """
  @spec ordered_items(map()) :: [%{id: Ecto.UUID.t(), key: [String.t()], size: pos_integer()}]
  def ordered_items(entity) do
    for item <- items(entity) do
      %{id: item.id, key: order_key(item.season_number, item.episode_number), size: item.episode_count}
    end
  end

  defp pad(number), do: number |> Integer.to_string() |> String.pad_leading(5, "0")

  @doc """
  The item that follows the one playing `episode_id`: the item on the
  episode right after its last, or `nil` when there is no playable
  successor.

  The walk is over *all* episodes, not just downloaded ones: when the
  literally-next episode has no file, the result is `nil` rather than
  the next available item — auto-advance must never skip a gap in story
  order. `nil` is also returned after the final episode and for an
  unknown `episode_id`.
  """
  @spec next_item_after(map(), Ecto.UUID.t()) :: Item.t() | nil
  def next_item_after(entity, episode_id) do
    with %Item{episode_ids: episode_ids} <- item_for(entity, episode_id) do
      last_id = List.last(episode_ids)

      following =
        (entity.seasons || [])
        |> sort_seasons()
        |> Enum.flat_map(&sort_episodes(&1.episodes))
        |> Enum.drop_while(&(&1.id != last_id))
        |> Enum.at(1)

      following && item_for(entity, following.id)
    end
  end

  # Every item, an unnumbered episode's included: such an episode can be
  # played when named, though it has no place in the order.
  defp every_item(entity) do
    (entity.seasons || [])
    |> sort_seasons()
    |> Enum.flat_map(&season_items/1)
  end

  defp season_items(season) do
    episodes = sort_episodes(season.episodes)

    numbers =
      for %{id: id, episode_number: number} <- episodes, is_integer(number), into: %{}, do: {id, number}

    {items, _reached} =
      Enum.reduce(episodes, {[], nil}, fn episode, {items, reached} ->
        cond do
          is_nil(episode.content_url) ->
            {items, reached}

          is_integer(reached) and is_integer(episode.episode_number) and
              episode.episode_number <= reached ->
            {items, reached}

          true ->
            last = last_number(episode, numbers)
            {[item(season, episode, last, episodes) | items], last}
        end
      end)

    Enum.reverse(items)
  end

  # The number of the last episode the item this episode plays covers. An
  # episode that states no range plays an item of its own.
  defp last_number(%{episode_number: number}, _numbers) when not is_integer(number), do: nil

  defp last_number(episode, numbers) do
    first = Map.get(numbers, Map.get(episode, :range_first_episode_id), episode.episode_number)
    max(first + (Map.get(episode, :range_episode_count) || 1) - 1, episode.episode_number)
  end

  defp item(season, episode, nil, _episodes), do: build_item(season, episode, 1, [episode])

  defp item(season, episode, last, episodes) do
    covered = Enum.filter(episodes, &(&1.episode_number in episode.episode_number..last//1))
    build_item(season, episode, last - episode.episode_number + 1, covered)
  end

  defp build_item(season, episode, count, covered) do
    %Item{
      id: episode.id,
      season_number: season.season_number,
      episode_number: episode.episode_number,
      episode_count: count,
      episode_ids: Enum.map(covered, & &1.id),
      name: name_of(covered),
      content_url: episode.content_url
    }
  end
end
