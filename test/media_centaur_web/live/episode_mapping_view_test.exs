defmodule MediaCentaurWeb.EpisodeMappingViewTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.{
    AwaitingFile,
    Interpretation,
    Placement,
    Resolution,
    ShowReview,
    SpineNode
  }

  alias MediaCentaurWeb.EpisodeMappingView

  defp spine do
    [
      %SpineNode{season: 1, episode: 29, title: "Gamma", present?: false},
      %SpineNode{season: 1, episode: 30, title: nil, present?: false},
      %SpineNode{season: 1, episode: 1, title: "Alpha", present?: true}
    ]
  end

  describe "node encoding" do
    test "round-trips a node through encode/decode" do
      assert EpisodeMappingView.encode_node(%{season: 1, episode: 29}) == "1-29"
      assert EpisodeMappingView.decode_node("1-29") == {1, 29}
      assert EpisodeMappingView.decode_node("skip") == :skip
    end
  end

  describe "the episode picker" do
    test "the option for no choice asks for one" do
      assert {"skip", "Choose an episode"} = EpisodeMappingView.skip_option()
    end

    test "groups the episodes by season in order, the specials under their own heading" do
      spine = [%SpineNode{season: 0, episode: 2, title: "Extra"} | spine()]

      assert [{"Specials", [special]}, {"Season 1", season_one}] =
               EpisodeMappingView.episode_groups(spine)

      assert {"0-2", "Special 2 — Extra"} = special
      assert Enum.map(season_one, &elem(&1, 0)) == ["1-1", "1-29", "1-30"]
    end

    test "an option names its season and episode, so the closed picker reads alone" do
      [{"Season 1", options}] = EpisodeMappingView.episode_groups(spine())

      assert {"1-29", "S1 E29 — Gamma"} in options
      # A title-less node shows only the number.
      assert {"1-30", "S1 E30"} in options
    end

    test "an episode the library already has a file for says so" do
      [{"Season 1", options}] = EpisodeMappingView.episode_groups(spine())

      assert {"1-1", "S1 E1 — Alpha (has a file)"} in options
    end

    test "any_chosen?/1 is false until a file has an episode" do
      refute EpisodeMappingView.any_chosen?(%{})
      refute EpisodeMappingView.any_chosen?(%{"a" => "skip"})
      assert EpisodeMappingView.any_chosen?(%{"a" => "skip", "b" => "1-29"})
    end
  end

  describe "initial_targets/1 and included_targets/1" do
    test "seeds select values from the recommendation and drops skips on confirm" do
      resolution = %Resolution{
        recommended: %Interpretation{
          model: :recommended,
          confidence: 0.9,
          rationale: "x",
          placements: [%Placement{artifact_id: "a", season: 1, episode: 29}]
        },
        alternatives: []
      }

      targets = EpisodeMappingView.initial_targets(resolution)
      assert targets == %{"a" => "1-29"}

      # A user excludes "a" and adds "b".
      adjusted = %{"a" => "skip", "b" => "1-30"}
      assert EpisodeMappingView.included_targets(adjusted) == %{"b" => {1, 30}}
    end

    test "no recommendation seeds no targets" do
      assert EpisodeMappingView.initial_targets(%Resolution{recommended: nil}) == %{}
    end
  end

  describe "file_rows/2" do
    defp review_of(files, spine \\ spine(), durations \\ %{}) do
      ShowReview.assemble(%{tmdb_id: 42, awaiting_files: files, spine: spine, durations: durations})
    end

    test "builds a row per awaiting file: its file name, what the name says, its current target" do
      review =
        review_of([
          %AwaitingFile{
            id: "a",
            file_path: "/m/Sample Show/S02E01.mkv",
            claimed_season: 2,
            claimed_episode: 1
          },
          %AwaitingFile{id: "b", file_path: "/m/loose.mkv", claimed_season: nil, claimed_episode: nil}
        ])

      [row_a, row_b] = EpisodeMappingView.file_rows(review, %{"a" => "1-29"})

      assert row_a.file_name == "S02E01.mkv"
      assert row_a.file_path == "/m/Sample Show/S02E01.mkv"
      assert row_a.claimed == "The name says season 2, episode 1"
      assert row_a.target_value == "1-29"

      assert row_b.claimed == "The name gives no episode"
      assert row_b.target_value == "skip"
    end

    test "a name with an episode number and no season says both" do
      review = review_of([%AwaitingFile{id: "a", file_path: "/m/x - 14.mkv", claimed_episode: 14}])

      assert [%{claimed: "The name says episode 14, no season"}] =
               EpisodeMappingView.file_rows(review, %{})
    end

    test "a name with a season and no episode says both" do
      review = review_of([%AwaitingFile{id: "a", file_path: "/m/x.mkv", claimed_season: 2}])

      assert [%{claimed: "The name says season 2, no episode"}] =
               EpisodeMappingView.file_rows(review, %{})
    end

    test "a file whose name claims only a year shows the year" do
      review = review_of([%AwaitingFile{id: "s", file_path: "/m/Special.2025.mkv", claimed_year: 2025}])

      assert [%{claimed: "The name says 2025"}] = EpisodeMappingView.file_rows(review, %{})
    end
  end

  describe "a file whose episode exists and something says it is not that episode" do
    test "its row says its length against the episode's" do
      spine = [%SpineNode{season: 1, episode: 1, title: "First", runtime_seconds: 1260}]
      file = %AwaitingFile{id: "a", file_path: "/m/S01E01.mkv", claimed_season: 1, claimed_episode: 1}

      review = review_of([file], spine, %{"/m/S01E01.mkv" => 2496})

      assert [%{contradiction: "It runs 42 min, and that episode runs 21 min."}] =
               EpisodeMappingView.file_rows(review, %{})

      assert review.resolution.recommended == nil
    end

    test "its row says which episode its title is" do
      spine = [
        %SpineNode{season: 1, episode: 1, title: "First"},
        %SpineNode{season: 1, episode: 2, title: "Second"}
      ]

      file = %AwaitingFile{
        id: "a",
        file_path: "/m/S01E01.mkv",
        claimed_season: 1,
        claimed_episode: 1,
        claimed_title: "Second"
      }

      assert [%{contradiction: "Its title is the title of S1 E2."}] =
               EpisodeMappingView.file_rows(review_of([file], spine), %{})
    end

    test "a file that waits for its name alone has no such line" do
      file = %AwaitingFile{id: "a", file_path: "/m/loose.mkv"}

      assert [%{contradiction: nil}] = EpisodeMappingView.file_rows(review_of([file]), %{})
    end
  end

  describe "files the library already has linked" do
    defp shifted_review do
      # Two 21-minute episodes and an 84-minute finale; the files are
      # numbered one later, so the finale is named episode 4.
      spine =
        for episode <- 1..3 do
          %SpineNode{
            season: 1,
            episode: episode,
            runtime_seconds: if(episode == 3, do: 5040, else: 1260)
          }
        end

      files =
        for episode <- 2..4 do
          %AwaitingFile{
            id: "f#{episode}",
            file_path: "/m/S01E0#{episode}.mkv",
            claimed_season: 1,
            claimed_episode: episode
          }
        end

      ShowReview.assemble(%{
        tmdb_id: 42,
        awaiting_files: files,
        spine: spine,
        linked: %{"f2" => {1, 2}, "f3" => {1, 3}},
        durations: %{"/m/S01E02.mkv" => 1270, "/m/S01E03.mkv" => 1270, "/m/S01E04.mkv" => 5050}
      })
    end

    test "a row says where the library has the file now" do
      assert [
               %{linked: "In your library as S1 E2."},
               %{linked: "In your library as S1 E3."},
               %{linked: nil}
             ] =
               EpisodeMappingView.file_rows(shifted_review(), %{})
    end

    test "the show's reason is the shift, in one sentence" do
      assert EpisodeMappingView.reason(shifted_review()) ==
               "These 3 files are numbered one episode later than the episode list."
    end

    test "dismissing says keep only when every waiting file is linked" do
      assert {"Dismiss all", _armed} = EpisodeMappingView.dismiss_labels(shifted_review())

      all_linked = %{shifted_review() | linked: %{"f2" => {1, 2}, "f3" => {1, 3}, "f4" => {1, 4}}}

      assert {"Keep as they are", "Press again to keep them"} =
               EpisodeMappingView.dismiss_labels(all_linked)
    end
  end

  describe "reason/1 — why a show's files wait" do
    defp one_season_spine do
      for(episode <- 1..13, do: %SpineNode{season: 1, episode: episode}) ++
        [%SpineNode{season: 0, episode: 1}]
    end

    test "numbers with no season that run past a one-season show's last episode" do
      review =
        review_of(
          [
            %AwaitingFile{id: "a", file_path: "/m/x - 14.mkv", claimed_episode: 14},
            %AwaitingFile{id: "b", file_path: "/m/x - 15.mkv", claimed_episode: 15}
          ],
          one_season_spine()
        )

      assert EpisodeMappingView.reason(review) ==
               "Season 1 has 13 episodes, and these file names number past it."
    end

    test "a season the episode list does not have" do
      review =
        review_of([
          %AwaitingFile{id: "a", file_path: "/m/S02E01.mkv", claimed_season: 2, claimed_episode: 1}
        ])

      assert EpisodeMappingView.reason(review) == "The episode list has no season 2."
    end

    test "a number with no season on a show with several seasons" do
      spine = [%SpineNode{season: 1, episode: 1}, %SpineNode{season: 2, episode: 1}]
      review = review_of([%AwaitingFile{id: "a", file_path: "/m/x - 05.mkv", claimed_episode: 5}], spine)

      assert EpisodeMappingView.reason(review) ==
               "The file names give no season, and the show has more than one."
    end

    test "no episode in the name" do
      review = review_of([%AwaitingFile{id: "a", file_path: "/m/loose.mkv"}])

      assert EpisodeMappingView.reason(review) == "The file names give no episode number."
    end

    test "is nil when the files wait for different reasons" do
      review =
        review_of([
          %AwaitingFile{id: "a", file_path: "/m/loose.mkv"},
          %AwaitingFile{id: "b", file_path: "/m/S02E01.mkv", claimed_season: 2, claimed_episode: 1}
        ])

      assert EpisodeMappingView.reason(review) == nil
    end
  end

  describe "show_summaries/1" do
    test "groups awaiting files by show with a count, sorted by title" do
      files = [
        %AwaitingFile{id: "1", tmdb_id: 42, series_title: "Beta Show"},
        %AwaitingFile{id: "2", tmdb_id: 42, series_title: "Beta Show"},
        %AwaitingFile{id: "3", tmdb_id: 7, series_title: "Alpha Show"}
      ]

      assert [alpha, beta] = EpisodeMappingView.show_summaries(files)
      assert alpha.title == "Alpha Show" and alpha.count == 1
      assert beta.title == "Beta Show" and beta.count == 2 and beta.tmdb_id == 42
    end
  end

  describe "display helpers" do
    test "confidence_pct and humanize_model" do
      assert EpisodeMappingView.confidence_pct(0.9) == "90%"
      assert EpisodeMappingView.confidence_pct(nil) == nil
      assert EpisodeMappingView.humanize_model(:title_match) == "Episode titles"
      assert EpisodeMappingView.humanize_model(:gap_fill) == "Fills the gap, in order"
      assert EpisodeMappingView.humanize_model(:year_in_title) == "Year in the episode title"
      assert EpisodeMappingView.humanize_model(:air_date_year) == "Year it aired"
    end
  end
end
