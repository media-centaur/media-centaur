defmodule MediaCentaur.Library.EpisodeOrderTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Library.EpisodeOrder

  import MediaCentaur.TestFactory

  # Season 6: episode 5, a two-episode item on 6 and 7, and episode 8.
  # Episode 7 plays the item that sits at 6, as coverage has it.
  defp two_part_entity(overrides \\ %{}) do
    range = %{
      range_first_episode_id: "e6",
      range_episode_count: 2,
      content_url: "/tv/sample/S06E06-E07.mkv"
    }

    episodes = [
      %{id: "e5", episode_number: 5, name: "Five", content_url: "/tv/sample/S06E05.mkv"},
      Map.merge(%{id: "e6", episode_number: 6, name: "The Story (1)"}, range),
      Map.merge(%{id: "e7", episode_number: 7, name: "The Story (2)"}, range),
      Map.merge(
        %{id: "e8", episode_number: 8, name: "Eight", content_url: "/tv/sample/S06E08.mkv"},
        overrides
      )
    ]

    %{seasons: [%{season_number: 6, episodes: episodes}]}
  end

  describe "items/1" do
    test "lists the episodes with a file in story order, across seasons" do
      entity =
        build_entity(%{
          seasons: [
            build_season(%{
              season_number: 2,
              episodes: [build_episode(%{episode_number: 1, content_url: "/s2e1.mkv"})]
            }),
            build_season(%{
              season_number: 1,
              episodes: [
                build_episode(%{episode_number: 3, content_url: "/s1e3.mkv"}),
                build_episode(%{episode_number: 2, content_url: nil}),
                build_episode(%{episode_number: 1, content_url: "/s1e1.mkv"})
              ]
            })
          ]
        })

      assert [
               %{season_number: 1, episode_number: 1, episode_count: 1, content_url: "/s1e1.mkv"},
               %{season_number: 1, episode_number: 3, content_url: "/s1e3.mkv"},
               %{season_number: 2, episode_number: 1, content_url: "/s2e1.mkv"}
             ] = EpisodeOrder.items(entity)
    end

    test "handles a series with no seasons" do
      assert EpisodeOrder.items(build_entity(%{seasons: []})) == []
    end

    test "an item covering two episodes is one item, named for both" do
      assert [_five, item, _eight] = EpisodeOrder.items(two_part_entity())

      assert %EpisodeOrder.Item{
               id: "e6",
               season_number: 6,
               episode_number: 6,
               episode_count: 2,
               episode_ids: ["e6", "e7"],
               name: "The Story (1) / The Story (2)",
               content_url: "/tv/sample/S06E06-E07.mkv"
             } = item
    end
  end

  describe "name_of/1" do
    test "is the names of the episodes in order, passing over an unnamed one" do
      assert EpisodeOrder.name_of([%{name: "One"}]) == "One"
      assert EpisodeOrder.name_of([%{name: "One"}, %{name: nil}, %{name: "Three"}]) == "One / Three"
      assert EpisodeOrder.name_of([%{name: nil}]) == nil
    end
  end

  describe "item_for/2" do
    test "an episode of its own is its own item" do
      assert %{id: "e5", episode_count: 1} = EpisodeOrder.item_for(two_part_entity(), "e5")
    end

    test "a covered episode answers the item that reaches it" do
      assert %{id: "e6", episode_number: 6, episode_count: 2} =
               EpisodeOrder.item_for(two_part_entity(), "e7")
    end

    test "an episode with no file, or one the series does not hold, has none" do
      entity = two_part_entity(%{content_url: nil})

      assert EpisodeOrder.item_for(entity, "e8") == nil
      assert EpisodeOrder.item_for(entity, "unknown") == nil
    end

    test "an episode with no number is an item when named" do
      entity = %{
        seasons: [
          %{season_number: 1, episodes: [%{id: "x", episode_number: nil, content_url: "/x.mkv"}]}
        ]
      }

      assert %{id: "x", episode_count: 1} = EpisodeOrder.item_for(entity, "x")
      assert EpisodeOrder.items(entity) == []
    end
  end

  describe "next_item_after/2" do
    setup do
      episode_s1e1 = build_episode(%{episode_number: 1, content_url: "/s1e1.mkv"})
      episode_s1e2 = build_episode(%{episode_number: 2, content_url: "/s1e2.mkv"})
      episode_s2e1 = build_episode(%{episode_number: 1, content_url: "/s2e1.mkv", name: "Opener"})

      entity =
        build_entity(%{
          seasons: [
            build_season(%{season_number: 1, episodes: [episode_s1e1, episode_s1e2]}),
            build_season(%{season_number: 2, episodes: [episode_s2e1]})
          ]
        })

      %{
        entity: entity,
        episode_s1e1: episode_s1e1,
        episode_s1e2: episode_s1e2,
        episode_s2e1: episode_s2e1
      }
    end

    test "returns the next item within a season", context do
      assert %{season_number: 1, episode_number: 2, content_url: "/s1e2.mkv", id: id} =
               EpisodeOrder.next_item_after(context.entity, context.episode_s1e1.id)

      assert id == context.episode_s1e2.id
    end

    test "crosses a season boundary", context do
      assert %{season_number: 2, episode_number: 1, name: "Opener", id: id} =
               EpisodeOrder.next_item_after(context.entity, context.episode_s1e2.id)

      assert id == context.episode_s2e1.id
    end

    test "returns nil after the final episode", context do
      assert EpisodeOrder.next_item_after(context.entity, context.episode_s2e1.id) == nil
    end

    test "returns nil when the next episode has no content_url — never skips a gap" do
      episode_a = build_episode(%{episode_number: 1, content_url: "/s1e1.mkv"})
      episode_b = build_episode(%{episode_number: 2, content_url: nil})
      episode_c = build_episode(%{episode_number: 3, content_url: "/s1e3.mkv"})

      entity =
        build_entity(%{
          seasons: [
            build_season(%{season_number: 1, episodes: [episode_a, episode_b, episode_c]})
          ]
        })

      assert EpisodeOrder.next_item_after(entity, episode_a.id) == nil
    end

    test "returns nil for an unknown episode id", context do
      assert EpisodeOrder.next_item_after(context.entity, Ecto.UUID.generate()) == nil
    end

    test "the item before a two-episode item is followed by it" do
      assert %{id: "e6", episode_count: 2} = EpisodeOrder.next_item_after(two_part_entity(), "e5")
    end

    test "a two-episode item is followed by the item after its last episode" do
      assert %{id: "e8"} = EpisodeOrder.next_item_after(two_part_entity(), "e6")
      assert %{id: "e8"} = EpisodeOrder.next_item_after(two_part_entity(), "e7")
    end

    test "a two-episode item before a missing episode has no successor" do
      assert EpisodeOrder.next_item_after(two_part_entity(%{content_url: nil}), "e6") == nil
    end
  end

  describe "ordered_items/1" do
    test "lists episodes with a file in story order, each with its order key" do
      first = %{id: "a", episode_number: 1, content_url: "/tv/sample/S01E01.mkv"}
      absent = %{id: "b", episode_number: 2, content_url: nil}
      tenth = %{id: "c", episode_number: 10, content_url: "/tv/sample/S02E10.mkv"}

      entity = %{
        seasons: [
          %{season_number: 2, episodes: [tenth]},
          %{season_number: 1, episodes: [absent, first]}
        ]
      }

      assert EpisodeOrder.ordered_items(entity) == [
               %{id: "a", key: ["00001", "00001"], size: 1},
               %{id: "c", key: ["00002", "00010"], size: 1}
             ]
    end

    test "a season or an episode with no number is not in the ordered set" do
      numbered = %{id: "a", episode_number: 1, content_url: "/tv/sample/S01E01.mkv"}
      unnumbered_episode = %{id: "b", episode_number: nil, content_url: "/tv/sample/extra.mkv"}
      in_unnumbered_season = %{id: "c", episode_number: 1, content_url: "/tv/sample/special.mkv"}

      entity = %{
        seasons: [
          %{season_number: nil, episodes: [in_unnumbered_season]},
          %{season_number: 1, episodes: [unnumbered_episode, numbered]}
        ]
      }

      assert EpisodeOrder.ordered_items(entity) == [%{id: "a", key: ["00001", "00001"], size: 1}]
    end

    test "an item covering two episodes sits once, at its first, with a size of two" do
      entity = two_part_entity()

      assert EpisodeOrder.ordered_items(entity) == [
               %{id: "e5", key: ["00006", "00005"], size: 1},
               %{id: "e6", key: ["00006", "00006"], size: 2},
               %{id: "e8", key: ["00006", "00008"], size: 1}
             ]
    end

    test "order_key/2 sorts episode 10 after episode 9" do
      assert EpisodeOrder.order_key(1, 9) < EpisodeOrder.order_key(1, 10)
    end
  end
end
