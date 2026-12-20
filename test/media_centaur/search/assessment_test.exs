defmodule MediaCentaur.Search.AssessmentTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.SpineNode
  alias MediaCentaur.Search.{Assessment, Criteria, SearchResult}

  @gigabyte 1024 * 1024 * 1024

  defp result(title, attrs \\ %{}) do
    struct(
      %SearchResult{
        title: title,
        guid: "guid-1",
        indexer_id: 1,
        quality: :hd_1080p,
        size_bytes: @gigabyte
      },
      attrs
    )
  end

  defp movie, do: %Criteria{type: :tmdb, tmdb_type: :movie, title: "Sample Movie", year: 2010}

  defp episode,
    do: %Criteria{type: :tmdb, tmdb_type: :tv, title: "Sample Show", season_number: 1, episode_number: 3}

  defp series, do: %Criteria{type: :tmdb, tmdb_type: :tv, title: "Sample Show"}

  describe "assess/3 — a release nothing rejects" do
    test "a movie's release is accepted with the :movie scope" do
      assessment = Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL"), movie())

      assert assessment.reasons == []
      assert assessment.scope == :movie
      assert Assessment.accepted?(assessment)
      assert Assessment.reason(assessment) == nil
    end
  end

  describe "assess/3 — each gate names its reason" do
    test "a bait-shaped release is :red_flag" do
      assert Assessment.assess(result("Sample.Movie.2010.1080p.exe"), movie()).reasons == [:red_flag]

      assert Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL", %{size_bytes: 1024}), movie()).reasons ==
               [:red_flag]
    end

    test "a release the caller excluded is :excluded" do
      assessment =
        Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL"), movie(),
          excluded: MapSet.new(["guid-1"])
        )

      assert assessment.reasons == [:excluded]
    end

    test "a release of something else is :identity" do
      assert Assessment.assess(result("Another.Movie.2010.1080p.WEB-DL"), movie()).reasons == [:identity]
      assert Assessment.assess(result("Sample.Movie.1975.1080p.BluRay"), movie()).reasons == [:identity]
    end

    test "a release outside the quality bounds is :quality, only when bounds are given" do
      release = result("Sample.Movie.2010.1080p.WEB-DL")

      assert Assessment.assess(release, movie(), quality: {"uhd_4k", "uhd_4k"}).reasons == [:quality]
      assert Assessment.assess(release, movie(), quality: {"hd_1080p", "uhd_4k"}).reasons == []
      assert Assessment.assess(release, movie()).reasons == []
    end

    test "every failed gate is listed, in gate order, and reason/1 is the first" do
      assessment =
        Assessment.assess(result("Another.Movie.2010.1080p.exe"), movie(),
          excluded: MapSet.new(["guid-1"]),
          quality: {"uhd_4k", "uhd_4k"}
        )

      assert assessment.reasons == [:red_flag, :excluded, :identity, :quality]
      assert Assessment.reason(assessment) == :red_flag
      refute Assessment.accepted?(assessment)
    end
  end

  describe "assess/3 — a release posted before the unit existed" do
    test "is :published_early when it predates the criteria's available_from" do
      criteria = %{movie() | available_from: ~D[2010-07-16]}
      release = result("Sample.Movie.2010.1080p.WEB-DL", %{publish_date: "2010-03-01T12:00:00Z"})

      assert Assessment.assess(release, criteria).reasons == [:published_early]
    end

    test "a release posted on or after that date passes" do
      criteria = %{movie() | available_from: ~D[2010-07-16]}

      for published <- ["2010-07-16T00:30:00Z", "2011-01-01"] do
        release = result("Sample.Movie.2010.1080p.WEB-DL", %{publish_date: published})
        assert Assessment.assess(release, criteria).reasons == []
      end
    end

    test "an unknown date on either side never rejects" do
      dated = %{movie() | available_from: ~D[2010-07-16]}

      assert Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL"), dated).reasons == []

      assert Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL", %{publish_date: "soon"}), dated).reasons ==
               []

      assert Assessment.assess(
               result("Sample.Movie.2010.1080p.WEB-DL", %{publish_date: "2001-01-01"}),
               movie()
             ).reasons == []
    end

    test "it sits between identity and quality in gate order" do
      criteria = %{movie() | available_from: ~D[2010-07-16]}
      release = result("Sample.Movie.2010.1080p.WEB-DL", %{publish_date: "2010-03-01"})

      assert Assessment.assess(release, criteria, quality: {"uhd_4k", "uhd_4k"}).reasons ==
               [:published_early, :quality]
    end
  end

  describe "assess/3 — a retail release posted before the film's home release" do
    defp in_theaters, do: %{movie() | available_from: ~D[2010-07-16], retail_from: ~D[2010-11-02]}

    test "is :published_early, whatever source its name claims" do
      for name <- [
            "Sample.Movie.2010.1080p.WEB.h264-GRP",
            "Sample.Movie.2010.1080p.WEB-DL",
            "Sample.Movie.2010.2160p.BluRay.REMUX",
            "Sample.Movie.2010.x264-GRP"
          ] do
        release = result(name, %{publish_date: "2010-07-17T08:00:00Z"})
        assert Assessment.assess(release, in_theaters()).reasons == [:published_early], name
      end
    end

    test "a copy made in the theater can exist from the opening, so the date gate passes it" do
      release =
        result("Sample.Movie.2010.HDCAM.x264-GRP", %{
          quality: :pre_release,
          publish_date: "2010-07-17T08:00:00Z"
        })

      assert Assessment.assess(release, in_theaters()).reasons == []
    end

    test "a retail release posted on or after the home release passes" do
      release = result("Sample.Movie.2010.1080p.WEB.h264-GRP", %{publish_date: "2010-11-02T03:00:00Z"})

      assert Assessment.assess(release, in_theaters()).reasons == []
    end

    test "criteria with no home date are judged on the first release alone" do
      criteria = %{movie() | available_from: ~D[2010-07-16]}
      release = result("Sample.Movie.2010.1080p.WEB.h264-GRP", %{publish_date: "2010-07-17T08:00:00Z"})

      assert Assessment.assess(release, criteria).reasons == []
    end
  end

  describe "assess/3 — a single episode whose title is another episode's" do
    defp listed do
      spine =
        for {number, title} <- [{1, "The Arrival"}, {2, "The Second One"}, {3, "The Third One"}] do
          %SpineNode{season: 1, episode: number, title: title}
        end

      %{episode() | spine: spine, season_count: 1}
    end

    test "is :numbering when the title in its name is listed under another number" do
      release = result("Sample.Show.S01E03.The.Second.One.1080p.WEB-DL")

      assert Assessment.assess(release, listed()).reasons == [:numbering]
    end

    test "a title that is the claimed episode's, or no listed episode's, passes" do
      for name <- [
            "Sample.Show.S01E03.The.Third.One.1080p.WEB-DL",
            "Sample.Show.S01E03.Something.Else.1080p.WEB-DL",
            "Sample.Show.S01E03.1080p.WEB-DL"
          ] do
        assert Assessment.assess(result(name), listed()).reasons == []
      end
    end

    test "nothing is judged without the episode list, and a pack is never judged" do
      release = result("Sample.Show.S01E03.The.Second.One.1080p.WEB-DL")
      assert Assessment.assess(release, episode()).reasons == []

      pack = result("Sample.Show.S01.The.Second.One.1080p.WEB-DL")
      assert Assessment.assess(pack, listed(), scope: :covering).reasons == []
    end
  end

  describe "assess/3 — how much of a TV release's scope must line up" do
    test ":exact (the default) accepts only the unit itself" do
      assert Assessment.assess(result("Sample.Show.S01E03.1080p.WEB-DL"), episode()).reasons == []
      assert Assessment.assess(result("Sample.Show.S01.1080p.WEB-DL"), episode()).reasons == [:coverage]
    end

    test "the title's other parts are :coverage, another title is :identity" do
      for scope <- [:exact, :covering] do
        other_episode =
          Assessment.assess(result("Sample.Show.S01E04.1080p.WEB-DL"), episode(), scope: scope)

        other_show =
          Assessment.assess(result("Another.Show.S01E03.1080p.WEB-DL"), episode(), scope: scope)

        assert other_episode.reasons == [:coverage]
        assert other_show.reasons == [:identity]
      end
    end

    test ":coverage sits between identity and the date in gate order" do
      assert Assessment.reasons() ==
               [:red_flag, :excluded, :identity, :coverage, :numbering, :published_early, :quality]
    end

    test ":covering accepts any release that contains the unit, and carries its scope" do
      single = Assessment.assess(result("Sample.Show.S01E03.1080p.WEB-DL"), episode(), scope: :covering)
      pack = Assessment.assess(result("Sample.Show.S01.1080p.WEB-DL"), episode(), scope: :covering)
      other = Assessment.assess(result("Sample.Show.S02.1080p.WEB-DL"), episode(), scope: :covering)

      assert {single.reasons, single.scope} == {[], {:episode, 1, 3}}
      assert {pack.reasons, pack.scope} == {[], {:season, 1}}
      assert {other.reasons, other.scope} == {[:coverage], nil}
    end

    test ":any accepts every scope of the show, and carries it" do
      pack = Assessment.assess(result("Sample.Show.S02.1080p.WEB-DL"), series(), scope: :any)
      other = Assessment.assess(result("Another.Show.S02.1080p.WEB-DL"), series(), scope: :any)

      assert {pack.reasons, pack.scope} == {[], {:season, 2}}
      assert other.reasons == [:identity]
    end

    test ":run accepts a release named for the criteria's later broadcast run" do
      run = %{index: 1, first_ep: {1, 13}, last_ep: {1, 24}}
      criteria = %{series() | run: run}

      named = Assessment.assess(result("Sample Show 2nd Season 1080p WEB-DL"), criteria, scope: :run)
      first_run = Assessment.assess(result("Sample.Show.S01.1080p.WEB-DL"), criteria, scope: :run)

      assert {named.reasons, named.scope} == {[], {:episodes, 1, 13, 24}}
      assert first_run.reasons == [:coverage]
    end

    test "a movie is judged the same under every scope" do
      for scope <- [:exact, :covering, :any] do
        assert Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL"), movie(), scope: scope).scope ==
                 :movie
      end
    end
  end

  describe "accepted?/2 — a caller that shows flagged releases" do
    test "ignores the named reasons" do
      flagged = Assessment.assess(result("Sample.Movie.2010.1080p.WEB-DL", %{size_bytes: 1024}), movie())

      refute Assessment.accepted?(flagged)
      assert Assessment.accepted?(flagged, ignoring: [:red_flag])
    end
  end

  describe "assess/3 — a fansub release name on a one-season show" do
    defp one_season_series, do: %{series() | season_count: 1}
    defp one_season_episode, do: %{episode() | season_count: 1}

    test "the planner's gather takes it as the season-1 episode" do
      assessment =
        Assessment.assess(result("[Group] Sample Show - 03 [246819ED]"), one_season_series(),
          scope: :any
        )

      assert assessment.reasons == []
      assert assessment.scope == {:episode, 1, 3}
    end

    test "an automatic grab of the episode accepts it" do
      assessment = Assessment.assess(result("[Group] Sample Show - 03 [246819ED]"), one_season_episode())

      assert Assessment.accepted?(assessment)
    end

    test "another episode's number is the show, and not this episode" do
      assessment =
        Assessment.assess(result("[Group] Sample Show - 14 [246819ED]"), one_season_episode(),
          scope: :covering
        )

      assert Assessment.reason(assessment) == :coverage
    end

    test "with no season count it is not the show, as before" do
      assessment =
        Assessment.assess(result("[Group] Sample Show - 03 [246819ED]"), series(), scope: :any)

      assert Assessment.reason(assessment) == :identity
    end
  end
end
