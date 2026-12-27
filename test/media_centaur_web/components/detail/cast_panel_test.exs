defmodule MediaCentaurWeb.Components.Detail.CastPanelTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaurWeb.Components.Detail.CastPanel

  # Rendering and variation coverage lives in
  # `storybook/detail/cast_panel.story.exs` (enforced by MC0009). This file
  # keeps the play-target membership lookup, which is pure list logic.

  defp series(seasons), do: %{type: :tv_series, seasons: seasons}

  defp episode(id, number, ids, overrides \\ %{}) do
    Map.merge(
      %{id: id, episode_number: number, cast_person_ids: ids, content_url: "/tv/sample.mkv"},
      overrides
    )
  end

  describe "lead/2" do
    test "the next item's membership wins, with where it sits" do
      entity =
        series([
          %{season_number: 1, episodes: [episode("a", 1, [10]), episode("b", 2, [20])]},
          %{season_number: 2, episodes: [episode("c", 1, [30])]}
        ])

      assert %{item: %{season_number: 2, episode_number: 1}, cast_person_ids: [30]} =
               CastPanel.lead(entity, "c")
    end

    test "an item covering two episodes leads with everyone in either" do
      range = %{range_first_episode_id: "f", range_episode_count: 2}

      entity =
        series([
          %{
            season_number: 6,
            episodes: [episode("f", 6, [10, 20], range), episode("g", 7, [20, 30], range)]
          }
        ])

      assert %{item: %{episode_number: 6, episode_count: 2}, cast_person_ids: [10, 20, 30]} =
               CastPanel.lead(entity, "f")
    end

    test "without a next item, the first present episode is what Play would start" do
      entity =
        series([
          %{
            season_number: 1,
            episodes: [episode("a", 1, [10], %{content_url: nil}), episode("b", 2, [20])]
          }
        ])

      assert %{item: %{season_number: 1, episode_number: 2}, cast_person_ids: [20]} =
               CastPanel.lead(entity, nil)
    end

    test "no present episode at all yields no lead" do
      entity = series([%{season_number: 1, episodes: [episode("a", 1, [10], %{content_url: nil})]}])

      assert CastPanel.lead(entity, nil) == nil
    end

    test "an id the series does not hold falls back to the first present episode" do
      entity = series([%{season_number: 1, episodes: [episode("a", 1, [10])]}])

      assert %{item: %{id: "a"}, cast_person_ids: [10]} = CastPanel.lead(entity, "unknown")
    end

    test "an episode without membership data yields empty ids (single-list degrade)" do
      entity = series([%{season_number: 1, episodes: [episode("a", 1, [])]}])

      assert %{cast_person_ids: []} = CastPanel.lead(entity, "a")
    end

    test "movies and entities without seasons have no lead" do
      assert CastPanel.lead(%{type: :movie}, nil) == nil
      assert CastPanel.lead(%{type: :tv_series, seasons: nil}, nil) == nil
    end
  end
end
