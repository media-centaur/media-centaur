defmodule MediaCentaurWeb.Components.Detail.SeasonListTest do
  use MediaCentaurWeb.ConnCase, async: true

  import MediaCentaur.TestFactory
  import Phoenix.LiveViewTest

  alias MediaCentaurWeb.Components.Detail.SeasonList
  alias MediaCentaurWeb.ViewModel.EpisodeRow
  alias MediaCentaurWeb.ViewModel.SeasonView

  defp season_view do
    %SeasonView{
      season_number: 1,
      name: "Season 1",
      kind: :library,
      items: [
        %EpisodeRow.Missing{
          season_number: 1,
          episode_number: 2,
          title: "Second Sample",
          air_date: Date.add(Date.utc_today(), -3)
        }
      ],
      extras: [],
      watched_count: 0,
      total_count: 2
    }
  end

  # The same season with its gap filled — every episode the season has.
  defp complete_season_view do
    %{
      season_view()
      | items: [
          %EpisodeRow.Library{
            episode: build_episode(%{episode_number: 1, name: "First Sample"}),
            season_number: 1,
            is_resume_target: false
          }
        ],
        total_count: 1
    }
  end

  defp assigns(overrides) do
    Map.merge(
      %{
        seasons: [season_view()],
        entity_id: "entity-1",
        expanded_seasons: MapSet.new([1]),
        expanded_item_details: MapSet.new(),
        all_episode_details_open: false,
        extras: [],
        extra_progress_by_id: %{},
        on_play: "play",
        spoiler_free: false,
        available: true,
        series_tmdb_id: "4556",
        acquisition?: true
      },
      overrides
    )
  end

  describe "Download more of this show" do
    test "opens the plan picker for the series on the page it is on" do
      html = render_component(&SeasonList.season_list/1, assigns(%{}))

      assert html =~ "Download more of this show"
      # The host (`Live.PlanHost`) answers `plan_open`; no trip to Downloads.
      assert html =~ ~s(phx-click="plan_open")
      assert html =~ ~s(phx-value-tmdb_id="4556")
      assert html =~ ~s(phx-value-tmdb_type="tv")
    end

    test "absent without a TMDB id" do
      html = render_component(&SeasonList.season_list/1, assigns(%{series_tmdb_id: nil}))

      refute html =~ "Download more of this show"
    end

    test "absent when acquisition is not configured" do
      html = render_component(&SeasonList.season_list/1, assigns(%{acquisition?: false}))

      refute html =~ "Download more of this show"
    end

    test "absent when the library holds every season and every aired episode" do
      html =
        render_component(
          &SeasonList.season_list/1,
          assigns(%{seasons: [complete_season_view()], number_of_seasons: 1})
        )

      refute html =~ "Download more of this show"
    end

    test "present when the series has a season the library holds nothing of" do
      html =
        render_component(
          &SeasonList.season_list/1,
          assigns(%{seasons: [complete_season_view()], number_of_seasons: 2})
        )

      assert html =~ "Download more of this show"
    end
  end

  describe "the row of an item covering two episodes" do
    test "is one row with its numbers, both names and one watched control, acting on its first episode" do
      first = build_episode(%{episode_number: 6, name: "The Story (1)", duration_seconds: 1260})
      second = build_episode(%{episode_number: 7, name: "The Story (2)", duration_seconds: 1260})

      row = %EpisodeRow.Library{
        episode: first,
        later_episodes: [second],
        episode_count: 2,
        season_number: 1,
        is_resume_target: false
      }

      html =
        render_component(
          &SeasonList.season_list/1,
          assigns(%{seasons: [%{season_view() | items: [row]}]})
        )

      document = LazyHTML.from_fragment(html)
      drawn = LazyHTML.query(document, "[data-role='episode-row']")

      assert Enum.count(drawn) == 1
      assert LazyHTML.attribute(drawn, "phx-value-id") == [first.id]

      controls = LazyHTML.query(document, "[phx-click='toggle_watched']")
      assert LazyHTML.attribute(controls, "phx-value-container-id") == [first.id]

      text = LazyHTML.text(drawn)
      assert text =~ "6–7"
      assert text =~ "The Story (1) / The Story (2)"
      assert text =~ "42m"
    end
  end

  describe "the missing episode row" do
    test "carries the download event and the episode's title and date" do
      html = render_component(&SeasonList.season_list/1, assigns(%{}))

      assert html =~ ~s(phx-click="download_missing_episode")
      assert html =~ ~s(phx-value-season="1")
      assert html =~ ~s(phx-value-episode="2")
      assert html =~ "Second Sample"
      assert html =~ "aired 3d ago"
    end

    test "is inert and unfocusable without acquisition" do
      html = render_component(&SeasonList.season_list/1, assigns(%{acquisition?: false}))
      document = LazyHTML.from_fragment(html)

      assert Enum.count(LazyHTML.query(document, "[data-role='missing-episode-row']")) == 1
      assert Enum.empty?(LazyHTML.query(document, "[data-role='missing-episode-row'][phx-click]"))
      assert Enum.empty?(LazyHTML.query(document, "[data-role='missing-episode-row'][data-nav-item]"))
      assert Enum.empty?(LazyHTML.query(document, "[data-role='missing-episode-row'][tabindex]"))
    end

    test "an old air date is not shown — the gap already says it aired" do
      season = %{
        season_view()
        | items: [
            %EpisodeRow.Missing{
              season_number: 1,
              episode_number: 2,
              title: "Second Sample",
              air_date: ~D[1998-05-18]
            }
          ]
      }

      html = render_component(&SeasonList.season_list/1, assigns(%{seasons: [season]}))

      assert html =~ "Second Sample"
      refute html =~ "May 18"
      assert html =~ ~s(phx-click="download_missing_episode")
    end

    test "falls back to the episode number when the list has no title" do
      season = %{season_view() | items: [%EpisodeRow.Missing{season_number: 1, episode_number: 4}]}
      html = render_component(&SeasonList.season_list/1, assigns(%{seasons: [season]}))

      assert html =~ "Episode 4"
    end
  end

  describe "the in-flight episode row" do
    test "says it is downloading and offers nothing to click" do
      season = %{
        season_view()
        | items: [
            %EpisodeRow.InFlight{
              season_number: 1,
              episode_number: 2,
              title: "Second Sample",
              air_date: Date.add(Date.utc_today(), -3)
            }
          ]
      }

      html = render_component(&SeasonList.season_list/1, assigns(%{seasons: [season]}))

      assert html =~ ~s(data-role="in-flight-episode-row")
      assert html =~ "Downloading"
      assert html =~ "Second Sample"
      refute html =~ "download_missing_episode"
      refute html =~ ~s(data-role="missing-episode-row")
    end
  end
end
