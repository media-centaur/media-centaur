defmodule MediaCentaurWeb.Components.Detail.SeasonListTest do
  use MediaCentaurWeb.ConnCase, async: true

  import MediaCentaur.TestFactory
  import Phoenix.LiveViewTest

  alias MediaCentaur.Library.EpisodeOrder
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

  describe "episodes sharing one file" do
    test "each has an ordinary row acting on itself, saying which episodes the file holds" do
      episodes =
        for number <- 6..8,
            do:
              build_episode(%{
                episode_number: number,
                name: "The Story (#{number})",
                description: "Synopsis #{number}",
                duration_seconds: 1260,
                content_url: "/s06e06-e08.mkv"
              })

      range = %{range_first_episode_id: hd(episodes).id, range_episode_count: 3}
      episodes = Enum.map(episodes, &struct!(&1, range))

      [item] = EpisodeOrder.items(%{seasons: [%{season_number: 6, episodes: episodes}]})
      ids = Enum.map(episodes, & &1.id)

      rows =
        for episode <- episodes,
            do: %EpisodeRow.Library{
              episode: episode,
              playable_item: item,
              season_number: 6,
              is_resume_target: false
            }

      html =
        render_component(
          &SeasonList.season_list/1,
          assigns(%{
            seasons: [%{season_view() | items: rows}],
            expanded_item_details: MapSet.new([Enum.at(ids, 1)])
          })
        )

      document = LazyHTML.from_fragment(html)
      drawn = LazyHTML.query(document, "[data-role='episode-row']")
      assert LazyHTML.attribute(drawn, "phx-value-id") == ids

      controls = LazyHTML.query(document, "[phx-click='toggle_watched']")
      assert LazyHTML.attribute(controls, "phx-value-container-id") == ids

      labels = LazyHTML.query(document, "[data-role='shared-file']")
      assert Enum.map(labels, &String.trim(LazyHTML.text(&1))) == List.duplicate("6–8 in one file", 3)

      # Only the opened row's own details show.
      assert LazyHTML.text(drawn) =~ "Synopsis 7"
      refute LazyHTML.text(drawn) =~ "Synopsis 6"
    end

    test "an episode with a file of its own says nothing about files" do
      episode = build_episode(%{episode_number: 1, content_url: "/s01e01.mkv"})
      [item] = EpisodeOrder.items(%{seasons: [%{season_number: 1, episodes: [episode]}]})

      row = %EpisodeRow.Library{
        episode: episode,
        playable_item: item,
        season_number: 1,
        is_resume_target: false
      }

      html =
        render_component(
          &SeasonList.season_list/1,
          assigns(%{seasons: [%{season_view() | items: [row]}]})
        )

      refute html =~ "in one file"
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
