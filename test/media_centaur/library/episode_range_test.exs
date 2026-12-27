defmodule MediaCentaur.Library.EpisodeRangeTest do
  @moduledoc """
  A playable item of an episode covers an episode range (ADR-087), and
  everything asked from an episode's side is answered through coverage.
  Each test holds one two-episode item on episode 6 of a season, the
  shape of a two-part story delivered as one file.
  """
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Library

  alias MediaCentaur.Library.{
    Deletion,
    EntityShape,
    Episode,
    EpisodeOrder,
    Episodes,
    ExternalIds,
    PlayableItem,
    PlayableItems,
    ProgressRecords,
    SeriesWatchPositions,
    TitleProgress
  }

  alias MediaCentaur.Pipeline.EntityImageContext
  alias MediaCentaur.Profiles.Actor
  alias MediaCentaur.Repo

  @range_path "/media/sample/Sample.Show.S06E06-E07.mkv"

  setup do
    series = create_tv_series(%{name: "Sample Show", tmdb_id: "4242"})

    season =
      create_season(%{
        tv_series_id: series.id,
        season_number: 6,
        name: "Season 6",
        episode_list: [
          %{episode_number: 6, name: "The Story (1)"},
          %{episode_number: 7, name: "The Story (2)"}
        ]
      })

    sixth = create_episode(%{season_id: season.id, episode_number: 6, name: "The Story (1)"})
    %{series: series, season: season, sixth: sixth}
  end

  # `%{series => progress}` keyed by the record, so a test can pin it.
  defp pin_key(progresses, series), do: %{series => Map.fetch!(progresses, series.id)}

  defp seventh(season), do: Repo.get_by!(Episode, season_id: season.id, episode_number: 7)

  defp link_range(sixth) do
    item = create_range_item(sixth, 2)
    create_linked_file(%{playable_item_id: item.id, file_path: @range_path, media_dir: "/media/sample"})
    item
  end

  describe "PlayableItems.find_or_create_for_range/2" do
    test "creates the item on the first episode with its count", %{sixth: sixth} do
      assert {:ok, %PlayableItem{} = item} = PlayableItems.find_or_create_for_range(sixth, 2)
      assert item.container_type == :episode
      assert item.container_id == sixth.id
      assert item.episode_count == 2
    end

    test "gives every covered episode a row, named from the season's list", %{
      sixth: sixth,
      season: season
    } do
      assert Repo.get_by(Episode, season_id: season.id, episode_number: 7) == nil

      {:ok, _item} = PlayableItems.find_or_create_for_range(sixth, 2)

      assert %Episode{name: "The Story (2)"} = seventh(season)
    end

    test "finds the same item again", %{sixth: sixth} do
      {:ok, first} = PlayableItems.find_or_create_for_range(sixth, 2)
      {:ok, second} = PlayableItems.find_or_create_for_range(sixth, 2)

      assert first.id == second.id
    end

    test "an item of another count on the same first episode is a different item", %{sixth: sixth} do
      {:ok, single} = PlayableItems.find_or_create_for_range(sixth, 1)
      {:ok, range} = PlayableItems.find_or_create_for_range(sixth, 2)

      assert single.id != range.id
      assert single.episode_count == 1
      assert range.episode_count == 2
      assert single.position != range.position
    end
  end

  describe "PlayableItem.create_changeset/1" do
    test "refuses a count below one" do
      changeset =
        PlayableItem.create_changeset(%{
          container_type: :episode,
          container_id: Ecto.UUID.generate(),
          episode_count: 0
        })

      assert %{episode_count: [_message]} = errors_on(changeset)
    end

    test "refuses a count above one on anything but an episode" do
      changeset =
        PlayableItem.create_changeset(%{
          container_type: :movie,
          container_id: Ecto.UUID.generate(),
          episode_count: 2
        })

      assert %{episode_count: [_message]} = errors_on(changeset)
    end
  end

  describe "coverage" do
    test "every covered episode plays the item's file", %{sixth: sixth, season: season} do
      link_range(sixth)

      assert {:ok, %Episode{content_url: @range_path}} = Episodes.fetch(sixth.id)
      assert {:ok, %Episode{content_url: @range_path}} = Episodes.fetch(seventh(season).id)
    end

    test "an episode's own item is chosen over one that started earlier", %{sixth: sixth, season: season} do
      link_range(sixth)
      {:ok, own} = PlayableItems.find_or_create_for_range(seventh(season), 1)
      own_path = "/media/sample/Sample.Show.S06E07.mkv"
      create_linked_file(%{playable_item_id: own.id, file_path: own_path, media_dir: "/media/sample"})

      assert {:ok, %Episode{content_url: ^own_path}} = Episodes.fetch(seventh(season).id)
      assert [%PlayableItem{id: first}, _range] = PlayableItems.list_for(:episode, seventh(season).id)
      assert first == own.id
    end

    test "both covered episodes are present by their numbers", %{sixth: sixth, series: series} do
      link_range(sixth)

      assert ExternalIds.present_episode_keys(series.id) == MapSet.new([{6, 6}, {6, 7}])
      assert ExternalIds.find_present_episode("4242", 6, 7) == {:ok, @range_path}
    end

    test "a covered episode's artwork goes where the item's file is", %{sixth: sixth, season: season} do
      link_range(sixth)

      assert EntityImageContext.find_media_dir(seventh(season).id, :episode) == {:ok, "/media/sample"}
    end
  end

  describe "progress on a covered episode" do
    setup %{sixth: sixth, season: season} do
      item = link_range(sixth)
      %{item: item, seventh: seventh(season), actor: Actor.new(create_profile().id)}
    end

    test "is written to the covering item, never to a second one", %{item: item, seventh: seventh} do
      assert {:ok, %PlayableItem{id: id}} = PlayableItems.find_or_create_for_leaf(:episode, seventh.id)
      assert id == item.id
      assert Repo.aggregate(PlayableItem, :count) == 1
    end

    test "the watched control on either episode marks the one item",
         %{item: item, sixth: sixth, seventh: seventh, actor: actor} do
      {:ok, marked} = ProgressRecords.toggle_watched(actor, :episode, seventh.id)

      assert marked.playable_item_id == item.id

      assert {:ok, %{completed: true}} =
               ProgressRecords.fetch_for_container(actor.profile_id, :episode, sixth.id)

      {:ok, unmarked} = ProgressRecords.toggle_watched(actor, :episode, sixth.id)

      assert unmarked.id == marked.id
      refute unmarked.completed
    end

    test "a series' rows carry the item's row under each covered episode",
         %{series: series, sixth: sixth, seventh: seventh, actor: actor} do
      {:ok, _marked} = ProgressRecords.toggle_watched(actor, :episode, sixth.id)

      episode_ids =
        actor.profile_id
        |> ProgressRecords.list_for_container(:tv_series, series.id)
        |> Enum.map(&ProgressRecords.progress_container_id/1)

      assert Enum.sort(episode_ids) == Enum.sort([sixth.id, seventh.id])
    end

    test "the latest episode finished is the last one covered", %{sixth: sixth, actor: actor} do
      {:ok, _marked} = ProgressRecords.toggle_watched(actor, :episode, sixth.id)

      assert ProgressRecords.last_watched_episode(actor.profile_id, 4242) == {6, 7}
    end
  end

  describe "the ordered set" do
    setup %{sixth: sixth, season: season, series: series} do
      fifth =
        create_episode(%{
          season_id: season.id,
          episode_number: 5,
          content_url: "/media/sample/Sample.Show.S06E05.mkv"
        })

      eighth =
        create_episode(%{
          season_id: season.id,
          episode_number: 8,
          content_url: "/media/sample/Sample.Show.S06E08.mkv"
        })

      item = link_range(sixth)

      expected = [
        %{id: fifth.id, key: EpisodeOrder.order_key(6, 5), size: 1},
        %{id: sixth.id, key: EpisodeOrder.order_key(6, 6), size: 2},
        %{id: eighth.id, key: EpisodeOrder.order_key(6, 8), size: 1}
      ]

      %{
        item: item,
        eighth: eighth,
        expected: expected,
        series: series,
        actor: Actor.new(create_profile().id)
      }
    end

    test "holds the item once, at its first episode, read from the series' records",
         %{series: series, expected: expected} do
      {:ok, record} = Library.Containers.fetch_with_associations(:tv_series, series.id)
      entity = EntityShape.to_entity_view(record, :tv_series)

      assert TitleProgress.ordered_set(entity) == expected
    end

    test "is the same set in the bulk read", %{series: series, expected: expected} do
      assert Episodes.ordered_items_by_tv_series([series.id]) == %{series.id => expected}
    end

    test "finishing the item moves the series watch position to its last episode, and next follows it",
         %{series: series, sixth: sixth, eighth: eighth, actor: actor} do
      {:ok, progress} =
        ProgressRecords.find_or_create_for_container(actor.profile_id, :episode, sixth.id)

      {:ok, _finished} = ProgressRecords.finish(progress, 2540.0, actor)

      assert %{order_key: key} = SeriesWatchPositions.get(actor.profile_id, series.id)
      assert key == EpisodeOrder.order_key(6, 7)

      assert %{^series => %TitleProgress{next: %{item_id: next_id}, before_next: 3, total: 4}} =
               pin_key(ProgressRecords.title_progresses(actor.profile_id, [series.id]), series)

      assert next_id == eighth.id
    end
  end

  describe "deletion" do
    test "removing the item's file removes every episode it covered", %{sixth: sixth, series: series} do
      link_range(sixth)

      Deletion.cleanup_removed_files([@range_path])

      assert Repo.aggregate(PlayableItem, :count) == 0
      assert Repo.aggregate(Episode, :count) == 0
      assert Library.Containers.fetch(:tv_series, series.id) == {:error, :not_found}
    end

    test "a covered episode that another item covers stays", %{sixth: sixth, season: season} do
      link_range(sixth)
      {:ok, own} = PlayableItems.find_or_create_for_range(seventh(season), 1)

      create_linked_file(%{
        playable_item_id: own.id,
        file_path: "/media/sample/Sample.Show.S06E07.mkv",
        media_dir: "/media/sample"
      })

      Deletion.cleanup_removed_files([@range_path])

      assert [%Episode{episode_number: 7}] = Repo.all(Episode)
      assert [%PlayableItem{id: id}] = Repo.all(PlayableItem)
      assert id == own.id
    end
  end
end
