defmodule MediaCentaur.Library.PlayableItems do
  @moduledoc """
  Records and lookup for `PlayableItem` — the canonical playable-leaf
  identity that files, progress, and subtitles key against (Library
  Schema v2 Phase 2).

  An item sits on a leaf, `(container_type, container_id)`, at a
  `position`; the three leaf types are `:movie`, `:episode`, and
  `:video_object`. An episode's item covers an episode range, from its
  container on (`PlayableItem`, ADR-087).

  Two writes make an item, one per reason to want one:

    * `find_or_create_for_range/2` — a file is being linked: the item of
      exactly this first episode and count.
    * `find_or_create_for_leaf/2` — progress is being written: the item
      that plays this leaf, which for an episode may be one that started
      on an earlier episode.

  The items of a leaf come in choice order (`in_choice_order/2`): the
  first is the one the leaf plays.

  There is no DB-level FK from the discriminator pair to the container
  table — see the `PlayableItem` moduledoc for that design decision — so
  callers are responsible for pointing at a container that exists.
  """

  import Ecto.Query

  alias MediaCentaur.Library.{Episode, EpisodeCoverage, Episodes, Movie, PlayableItem, Season}
  alias MediaCentaur.Repo

  @leaf_types [:movie, :episode, :video_object]

  @doc "The leaf types a PlayableItem can point at."
  @spec leaf_types() :: [PlayableItem.container_type()]
  def leaf_types, do: @leaf_types

  @doc """
  Inserts a new `PlayableItem` row. The caller is responsible for
  ensuring the `(container_type, container_id)` pair points at an
  existing container.
  """
  @spec create(map()) :: {:ok, PlayableItem.t()} | {:error, Ecto.Changeset.t()}
  def create(attrs), do: Repo.insert(PlayableItem.create_changeset(attrs))

  @doc "Bang variant of `create/1` — raises on changeset error."
  @spec create!(map()) :: PlayableItem.t()
  def create!(attrs), do: Repo.bang!(create(attrs))

  @doc "Fetches a `PlayableItem` by id."
  @spec fetch(Ecto.UUID.t()) :: {:ok, PlayableItem.t()} | {:error, :not_found}
  def fetch(id) do
    case Repo.get(PlayableItem, id) do
      nil -> {:error, :not_found}
      item -> {:ok, item}
    end
  end

  @doc """
  The playable items of a leaf, in choice order (`in_choice_order/2`).
  For an episode these are the items that cover it, its own and any that
  started on an earlier episode. Empty list when the leaf has none.
  """
  @spec list_for(PlayableItem.container_type(), Ecto.UUID.t()) :: [PlayableItem.t()]
  def list_for(:episode, episode_id) when is_binary(episode_id) do
    from(item in PlayableItem,
      join: coverage in EpisodeCoverage,
      on: coverage.playable_item_id == item.id,
      where: coverage.episode_id == ^episode_id
    )
    |> Repo.all()
    |> in_choice_order(episode_id)
  end

  def list_for(container_type, container_id)
      when container_type in @leaf_types and is_binary(container_id) do
    from(item in PlayableItem,
      where: item.container_type == ^container_type and item.container_id == ^container_id
    )
    |> Repo.all()
    |> in_choice_order(container_id)
  end

  @doc """
  Orders the items of the leaf `leaf_id` by which one it plays: the
  leaf's own items first, by `position`, then items that started on an
  earlier episode and reach this one, by `position`. The head is the
  chosen item. The one statement of that choice.
  """
  @spec in_choice_order([PlayableItem.t()], Ecto.UUID.t()) :: [PlayableItem.t()]
  def in_choice_order(items, leaf_id),
    do: Enum.sort_by(items, &{&1.container_id != leaf_id, &1.position})

  @doc """
  The item the leaf `leaf_id` plays: the first of its items, in choice
  order, that has a file (`file?` answers for an item). `nil` when none
  has.
  """
  @spec playing([PlayableItem.t()], Ecto.UUID.t(), (PlayableItem.t() -> boolean())) ::
          PlayableItem.t() | nil
  def playing(items, leaf_id, file?), do: items |> in_choice_order(leaf_id) |> Enum.find(file?)

  @doc """
  The ids of every episode the given items cover. Read before deleting
  an item: once it is gone, so is its coverage.
  """
  @spec covered_episode_ids([Ecto.UUID.t()]) :: [Ecto.UUID.t()]
  def covered_episode_ids([]), do: []

  def covered_episode_ids(playable_item_ids) do
    Repo.all(
      from(coverage in EpisodeCoverage,
        where: coverage.playable_item_id in ^playable_item_ids,
        distinct: true,
        select: coverage.episode_id
      )
    )
  end

  @doc """
  The item that covers `count` episodes from `first_episode` on, created
  if absent. A file being linked asks for this.

  Every covered episode has a library row when this returns: a missing
  one is made first (`Episodes.ensure_covered/2`), in the same
  transaction. A new item takes the first episode's number as its
  `position`, or the next free position when another item of that
  episode (a cut, or an item of another count) already holds it.
  """
  @spec find_or_create_for_range(Episode.t(), pos_integer()) ::
          {:ok, PlayableItem.t()} | {:error, term()}
  def find_or_create_for_range(%Episode{} = first_episode, count)
      when is_integer(count) and count >= 1 do
    Repo.transact(fn ->
      with :ok <- Episodes.ensure_covered(first_episode, count) do
        case find_range(first_episode.id, count) do
          %PlayableItem{} = item -> {:ok, item}
          nil -> create_for_range(first_episode, count)
        end
      end
    end)
  end

  @doc """
  The item that plays a leaf, created if the leaf has none. Progress and
  the watched mark ask for this.

  For an episode it is the chosen covering item (`list_for/2`), so an
  episode inside another item's range gets its progress on that item and
  never a second, file-less one. A leaf with no item gets a single one
  at its own ordinal: a movie's `position` in its collection, an
  episode's number, 1 otherwise.
  """
  @spec find_or_create_for_leaf(PlayableItem.container_type(), Ecto.UUID.t()) ::
          {:ok, PlayableItem.t()} | {:error, term()}
  def find_or_create_for_leaf(container_type, container_id)
      when container_type in @leaf_types and is_binary(container_id) do
    case list_for(container_type, container_id) do
      [item | _] -> {:ok, item}
      [] -> create_for_leaf(container_type, container_id)
    end
  end

  @doc """
  Resolves top-level entity UUIDs to the set of `PlayableItem` UUIDs
  they own.

    * Movie / VideoObject ids resolve directly via `container_id` on the
      `:movie` / `:video_object` discriminator.
    * TVSeries ids resolve via Season → Episode → PlayableItem.
    * MovieSeries ids resolve via child Movies' PlayableItems.

  Used by `Library.Views.Detail.handle_message/1` to translate
  `EntitiesChanged{entity_ids: ids}` into the per-row set of
  PlayableItems whose detail-projection entries need rebuilding.
  """
  @spec ids_for_entities([Ecto.UUID.t()]) :: [Ecto.UUID.t()]
  def ids_for_entities([]), do: []

  def ids_for_entities(entity_ids) when is_list(entity_ids) do
    direct =
      from(p in PlayableItem,
        where: p.container_type in [:movie, :video_object] and p.container_id in ^entity_ids,
        select: p.id
      )

    via_tv_series =
      from(p in PlayableItem,
        join: e in Episode,
        on: e.id == p.container_id,
        join: s in Season,
        on: s.id == e.season_id,
        where: p.container_type == :episode and s.tv_series_id in ^entity_ids,
        select: p.id
      )

    via_movie_series =
      from(p in PlayableItem,
        join: m in Movie,
        on: m.id == p.container_id,
        where: p.container_type == :movie and m.movie_series_id in ^entity_ids,
        select: p.id
      )

    Enum.uniq(Repo.all(direct) ++ Repo.all(via_tv_series) ++ Repo.all(via_movie_series))
  end

  defp find_range(first_episode_id, count) do
    Repo.one(
      from(item in PlayableItem,
        where:
          item.container_type == :episode and item.container_id == ^first_episode_id and
            item.episode_count == ^count,
        order_by: [asc: item.position],
        limit: 1
      )
    )
  end

  defp create_for_range(%Episode{} = first_episode, count) do
    attrs = %{
      container_type: :episode,
      container_id: first_episode.id,
      episode_count: count,
      position: free_position(:episode, first_episode.id, first_episode.episode_number || 1)
    }

    recovering_from_race(create(attrs), fn -> find_range(first_episode.id, count) end)
  end

  defp create_for_leaf(:episode, episode_id) do
    case Repo.get(Episode, episode_id) do
      %Episode{} = episode -> find_or_create_for_range(episode, 1)
      nil -> {:error, :not_found}
    end
  end

  defp create_for_leaf(container_type, container_id) do
    attrs = %{
      container_type: container_type,
      container_id: container_id,
      position: ordinal(container_type, container_id)
    }

    recovering_from_race(create(attrs), fn -> List.first(list_for(container_type, container_id)) end)
  end

  # A movie's place in its collection; a video object has no ordinal.
  defp ordinal(:movie, movie_id) do
    case Repo.get(Movie, movie_id) do
      %Movie{position: position} when is_integer(position) -> position
      _ -> 1
    end
  end

  defp ordinal(:video_object, _video_object_id), do: 1

  # `wanted` when no item of the leaf holds it, else one past the highest
  # position taken.
  defp free_position(container_type, container_id, wanted) do
    taken =
      Repo.all(
        from(item in PlayableItem,
          where:
            item.container_type == ^container_type and item.container_id == ^container_id and
              not is_nil(item.position),
          select: item.position
        )
      )

    if wanted in taken, do: Enum.max(taken) + 1, else: wanted
  end

  # A concurrent insert of the same item fails on the unique index; the
  # row that won is read back.
  defp recovering_from_race({:ok, item}, _find), do: {:ok, item}

  defp recovering_from_race({:error, %Ecto.Changeset{}} = error, find) do
    case find.() do
      %PlayableItem{} = item -> {:ok, item}
      nil -> error
    end
  end
end
