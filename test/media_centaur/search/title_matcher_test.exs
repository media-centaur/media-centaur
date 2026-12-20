defmodule MediaCentaur.Search.TitleMatcherTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Search.{Criteria, SearchResult, TitleMatcher}

  defp result(title, attrs \\ %{}) do
    struct(%SearchResult{title: title, guid: "g", indexer_id: 1}, attrs)
  end

  defp tv_criteria(attrs) do
    Map.merge(%Criteria{type: :tmdb, title: "n/a", tmdb_type: :tv}, attrs)
  end

  defp movie_criteria(attrs) do
    Map.merge(%Criteria{type: :tmdb, title: "n/a", tmdb_type: :movie}, attrs)
  end

  describe "matches?/2 — TV episode" do
    test "exact title and S/E match" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1})

      assert TitleMatcher.matches?(result("Sample.Show.S01E01.1080p.WEB-DL.x264-GROUP"), criteria)
      assert TitleMatcher.matches?(result("Sample Show S01E01 1080p WEB-DL"), criteria)
      assert TitleMatcher.matches?(result("Sample.Show.2025.S01E01.1080p.WEB-DL"), criteria)
    end

    test "rejects when parsed show name differs" do
      criteria = tv_criteria(%{title: "Sample Show Fifteen", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(result("Sample Show Fifteen.PD.S01E01.1080p.WEB-DL"), criteria)
      refute TitleMatcher.matches?(result("Sample Show Fifteen.Run.S01E01.1080p.WEB-DL"), criteria)
      refute TitleMatcher.matches?(result("Sample Show Fifteen.Falls.S01E01.1080p.WEB-DL"), criteria)
    end

    test "rejects when show name appears as the episode title (the Sample Show Fifteen bug)" do
      criteria = tv_criteria(%{title: "Sample Show Fifteen", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(
               result("Sample.Show.S01E05.Sample Show Fifteen.1080p.WEB-DL.x264-GROUP"),
               criteria
             )

      refute TitleMatcher.matches?(
               result("Another.Series.S02E03.Sample Show Fifteen.Lost.1080p.WEB-DL"),
               criteria
             )
    end

    test "rejects wrong season" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(result("Sample.Show.S02E01.1080p.WEB-DL"), criteria)
    end

    test "rejects wrong episode" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(result("Sample.Show.S01E05.1080p.WEB-DL"), criteria)
    end

    test "rejects movie release for TV criteria" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(result("Sample.Show.2025.1080p.WEB-DL.x264-GROUP"), criteria)
    end

    test "rejects unparseable release" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(result("totally.unrelated.gibberish"), criteria)
      refute TitleMatcher.matches?(result(""), criteria)
    end

    test "normalises punctuation when comparing titles" do
      criteria = tv_criteria(%{title: "Samples Show Twelve", season_number: 1, episode_number: 1})

      assert TitleMatcher.matches?(result("Sample's.Show.Twelve.S01E01.1080p.WEB-DL"), criteria)
    end

    test "case insensitive" do
      criteria = tv_criteria(%{title: "sample show", season_number: 1, episode_number: 1})

      assert TitleMatcher.matches?(result("SAMPLE.SHOW.S01E01.1080p.WEB-DL"), criteria)
    end
  end

  describe "matches?/2 — TV season pack (episode_number nil)" do
    test "season-pack release matches season-pack criteria" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 2, episode_number: nil})

      assert TitleMatcher.matches?(result("Sample.Show.S02.Complete.1080p.WEB-DL"), criteria)
    end

    test "individual episode release does NOT match season-pack criteria" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 2, episode_number: nil})

      refute TitleMatcher.matches?(result("Sample.Show.S02E01.1080p.WEB-DL"), criteria)
    end

    test "wrong season pack rejected" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 2, episode_number: nil})

      refute TitleMatcher.matches?(result("Sample.Show.S03.Complete.1080p.WEB-DL"), criteria)
    end
  end

  describe "matches?/2 — movie" do
    test "matches title and year" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2024})

      assert TitleMatcher.matches?(
               result("Sample.Movie.2024.2160p.UHD.BluRay.REMUX-FGT"),
               criteria
             )

      assert TitleMatcher.matches?(result("Sample.Movie.2024.1080p.WEB-DL.H264-NTG"), criteria)
    end

    test "rejects when year differs" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2024})

      refute TitleMatcher.matches?(result("Sample.Movie.1995.1080p.BluRay.x264"), criteria)
    end

    test "tolerates an off-by-one release year (festival premiere vs theatrical)" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2000})

      assert TitleMatcher.matches?(result("Sample.Movie.1999.1080p.BluRay.x264"), criteria)
      assert TitleMatcher.matches?(result("Sample.Movie.2001.1080p.WEB-DL.H264"), criteria)
      refute TitleMatcher.matches?(result("Sample.Movie.1998.1080p.BluRay.x264"), criteria)
    end

    test "rejects when title differs" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2024})

      refute TitleMatcher.matches?(result("Different.Movie.2024.1080p.WEB-DL"), criteria)
    end

    test "rejects TV release for movie criteria" do
      criteria = movie_criteria(%{title: "Sample Show", year: 2024})

      refute TitleMatcher.matches?(result("Sample.Show.S01E01.1080p.WEB-DL"), criteria)
    end

    test "permissive when criteria has no year" do
      criteria = movie_criteria(%{title: "Sample Movie", year: nil})

      assert TitleMatcher.matches?(result("Sample.Movie.2024.1080p.WEB-DL"), criteria)
    end
  end

  describe "coverage/2 — identity + scope for the coverage ladder (ADR-055 Phase 2)" do
    test "an exact-episode release for the right show reads as its episode scope" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 3})

      assert {:ok, {:episode, 1, 3}} =
               TitleMatcher.coverage(result("Sample.Show.S01E03.1080p.WEB-DL.x264-GROUP"), criteria)
    end

    test "a season pack for the right show reads as its season scope" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 2})

      assert {:ok, {:season, 2}} =
               TitleMatcher.coverage(result("Sample.Show.S02.COMPLETE.1080p.WEB-DL"), criteria)
    end

    test "a multi-season range and a complete series read as their scopes" do
      criteria = tv_criteria(%{title: "Sample Show"})

      assert {:ok, {:seasons, 1, 5}} =
               TitleMatcher.coverage(result("Sample.Show.S01-S05.1080p.WEB-DL.x264"), criteria)

      assert {:ok, :series} =
               TitleMatcher.coverage(result("Sample.Show.COMPLETE.1080p.WEB-DL"), criteria)
    end

    test "the wrong show never matches, whatever its scope" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 2})

      assert :no_match = TitleMatcher.coverage(result("Other.Show.S02.COMPLETE.1080p"), criteria)
      assert :no_match = TitleMatcher.coverage(result("Other.Show.S02E01.1080p"), criteria)
      assert :no_match = TitleMatcher.coverage(result("Sample.Show.Fifteen.S02.1080p"), criteria)
    end

    test "a year token in the release title is tolerated for identity" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 2})

      assert {:ok, {:season, 2}} =
               TitleMatcher.coverage(result("Sample.Show.2025.S02.COMPLETE.1080p"), criteria)
    end

    test "movie criteria and unclassifiable titles read as no_match" do
      movie = movie_criteria(%{title: "Sample Movie"})
      assert :no_match = TitleMatcher.coverage(result("Sample.Movie.2010.1080p.BluRay"), movie)

      tv = tv_criteria(%{title: "Sample Show"})
      assert :no_match = TitleMatcher.coverage(result("Sample Show behind the scenes featurette"), tv)
    end

    test "prowlarr_query criteria never coverage-match (no canonical title to verify)" do
      criteria = %Criteria{type: :prowlarr_query, title: "n/a"}
      assert :no_match = TitleMatcher.coverage(result("Sample.Show.S01.COMPLETE.1080p"), criteria)
    end
  end

  describe "accented titles" do
    test "an accented TMDB title matches the ASCII name the scene uses" do
      criteria = movie_criteria(%{title: "Noémie", year: 2001})

      assert TitleMatcher.matches?(result("Noemie.2001.1080p.BluRay.x264-GROUP"), criteria)
    end

    test "a series with an accented title matches its episodes and packs" do
      episode = tv_criteria(%{title: "Mélodie", season_number: 1, episode_number: 2})
      assert TitleMatcher.matches?(result("Melodie.S01E02.1080p.WEB-DL"), episode)

      pack = tv_criteria(%{title: "Mélodie"})

      assert {:ok, {:season, 1}} =
               TitleMatcher.coverage(result("Melodie.S01.COMPLETE.1080p"), pack)
    end

    test "folding does not collapse two genuinely different titles" do
      criteria = movie_criteria(%{title: "Noémie", year: 2001})

      refute TitleMatcher.matches?(result("Amigo.2001.1080p.BluRay-GROUP"), criteria)
    end
  end

  describe "the original title as an alternate name" do
    test "a release named with the film's original title matches" do
      criteria =
        movie_criteria(%{
          title: "Sample Movie",
          year: 2001,
          original_title: "Le Fabuleux Destin de Sample"
        })

      assert TitleMatcher.matches?(result("Le.Fabuleux.Destin.de.Sample.2001.1080p.BluRay"), criteria)
      # The canonical title still matches — the alternate is additional.
      assert TitleMatcher.matches?(result("Sample.Movie.2001.1080p.BluRay"), criteria)
    end

    test "a series pack and episode named with the original title match" do
      criteria = tv_criteria(%{title: "Sample Show", original_title: "Beispielserie"})

      assert {:ok, {:season, 1}} =
               TitleMatcher.coverage(result("Beispielserie.S01.COMPLETE.1080p"), criteria)

      assert {:ok, {:episode, 1, 2}} =
               TitleMatcher.coverage(result("Beispielserie.S01E02.1080p.WEB-DL"), criteria)
    end

    test "an unrelated title is still rejected" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2001, original_title: "Beispielfilm"})

      refute TitleMatcher.matches?(result("Other.Movie.2001.1080p.BluRay"), criteria)
    end
  end

  describe "a title with no Latin spelling" do
    # Both sides fold to nothing, and nothing is not a name: two
    # different films written in other scripts are not the same film.
    test "a non-Latin original title does not match a release named in another script" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2001, original_title: "サンプル映画"})

      refute TitleMatcher.matches?(result("別の映画.2001.1080p.BluRay"), criteria)
      assert TitleMatcher.matches?(result("Sample.Movie.2001.1080p.BluRay"), criteria)
    end
  end

  describe "external ids — identity by id rather than by parsing" do
    test "a matching IMDb id carries a release whose name parsing cannot" do
      # Tracker-prefixed name plus a year three off the canonical one:
      # both the title check and the ±1-year tolerance would reject it.
      criteria = movie_criteria(%{title: "Sample Movie", year: 2010, imdb_id: "tt1727587"})

      assert TitleMatcher.matches?(
               result("www.Sample-Tracker.org - Smpl.Mv.2013.1080p.BluRay-GRP", %{imdb_id: "tt1727587"}),
               criteria
             )
    end

    test "a mismatching IMDb id rejects what the title alone would accept" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2010, imdb_id: "tt1727587"})

      refute TitleMatcher.matches?(
               result("Sample.Movie.2010.1080p.BluRay.x264-GROUP", %{imdb_id: "tt0133093"}),
               criteria
             )
    end

    test "one id agreeing outweighs another disagreeing" do
      criteria =
        movie_criteria(%{title: "Sample Movie", year: 2010, imdb_id: "tt1727587", tmdb_id: "45745"})

      assert TitleMatcher.matches?(
               result("Whatever.2013.1080p-GRP", %{imdb_id: "tt1727587", tmdb_id: "999999"}),
               criteria
             )
    end

    test "an id-less result keeps the title and ±1-year treatment" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2010, imdb_id: "tt1727587"})

      assert TitleMatcher.matches?(result("Sample.Movie.2011.1080p.BluRay-GRP"), criteria)
      refute TitleMatcher.matches?(result("Other.Movie.2010.1080p.BluRay-GRP"), criteria)
    end

    test "criteria carrying no id fall back to the title, whatever the result declares" do
      criteria = movie_criteria(%{title: "Sample Movie", year: 2010})

      assert TitleMatcher.matches?(
               result("Sample.Movie.2010.1080p.BluRay-GRP", %{imdb_id: "tt0133093"}),
               criteria
             )
    end

    test "a matching id still does not excuse the wrong episode — identity is not scope" do
      criteria =
        tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1, tvdb_id: "121361"})

      assert TitleMatcher.matches?(
               result("www.Tracker.org - Smpl.Shw.S01E01.1080p.WEB-DL", %{tvdb_id: "121361"}),
               criteria
             )

      refute TitleMatcher.matches?(
               result("www.Tracker.org - Smpl.Shw.S01E05.1080p.WEB-DL", %{tvdb_id: "121361"}),
               criteria
             )
    end

    test "a mismatching TVDB id rejects an otherwise perfect episode match" do
      criteria =
        tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1, tvdb_id: "121361"})

      refute TitleMatcher.matches?(
               result("Sample.Show.S01E01.1080p.WEB-DL.x264-GROUP", %{tvdb_id: "999999"}),
               criteria
             )
    end

    test "a matching id does not turn an episode release into a movie" do
      criteria = movie_criteria(%{title: "Sample Movie", imdb_id: "tt1727587"})

      refute TitleMatcher.matches?(
               result("Sample.Movie.S01E01.1080p.WEB-DL", %{imdb_id: "tt1727587"}),
               criteria
             )
    end

    test "coverage/2 verifies a pack by id when its prefix would not match" do
      criteria = tv_criteria(%{title: "Sample Show", tvdb_id: "121361"})

      assert {:ok, {:season, 2}} =
               TitleMatcher.coverage(
                 result("Smpl.Shw.S02.COMPLETE.1080p.WEB-DL", %{tvdb_id: "121361"}),
                 criteria
               )

      assert {:ok, {:episode, 2, 3}} =
               TitleMatcher.coverage(
                 result("Smpl.Shw.S02E03.1080p.WEB-DL", %{tvdb_id: "121361"}),
                 criteria
               )
    end

    test "coverage/2 rejects a mismatching id whatever the prefix says" do
      criteria = tv_criteria(%{title: "Sample Show", tvdb_id: "121361"})

      assert :no_match =
               TitleMatcher.coverage(
                 result("Sample.Show.S02.COMPLETE.1080p.WEB-DL", %{tvdb_id: "999999"}),
                 criteria
               )
    end
  end

  describe "coverage/2 — scene country tags (remake disambiguation)" do
    test "a season pack tagged with the show's origin country matches" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["US"]})

      assert {:ok, {:season, 1}} =
               TitleMatcher.coverage(result("Sample.Show.US.S01.1080p.BluRay.x264-GROUP"), criteria)
    end

    test "a complete-series release tagged with the origin country matches" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["US"]})

      assert {:ok, :series} =
               TitleMatcher.coverage(result("Sample.Show.US.COMPLETE.1080p.WEB-DL"), criteria)
    end

    test "an episode tagged with the origin country matches" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["US"]})

      assert {:ok, {:episode, 1, 3}} =
               TitleMatcher.coverage(result("Sample.Show.US.S01E03.720p.BluRay.x264-GROUP"), criteria)
    end

    test "a country tag outside the show's origin countries is rejected" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["AU"]})

      assert :no_match =
               TitleMatcher.coverage(result("Sample.Show.US.S01.1080p.BluRay.x264-GROUP"), criteria)

      assert :no_match =
               TitleMatcher.coverage(result("Sample.Show.US.S01E03.720p.BluRay.x264-GROUP"), criteria)
    end

    test "a country tag is rejected when the criteria carry no origin countries" do
      criteria = tv_criteria(%{title: "Sample Show"})

      assert :no_match =
               TitleMatcher.coverage(result("Sample.Show.US.S01.1080p.BluRay.x264-GROUP"), criteria)
    end

    test "the scene UK tag maps to TMDB's GB origin code" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["GB"]})

      assert {:ok, {:season, 2}} =
               TitleMatcher.coverage(result("Sample.Show.UK.S02.COMPLETE.1080p.WEB-DL"), criteria)
    end

    test "a country tag combined with a year token is tolerated" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["US"]})

      assert {:ok, {:season, 1}} =
               TitleMatcher.coverage(result("Sample.Show.US.2011.S01.1080p.BluRay"), criteria)
    end

    test "an untagged release still matches regardless of origin countries" do
      criteria = tv_criteria(%{title: "Sample Show", origin_country: ["US"]})

      assert {:ok, {:season, 1}} =
               TitleMatcher.coverage(result("Sample.Show.S01.1080p.BluRay.x264-GROUP"), criteria)
    end

    test "matches?/2 accepts an origin-tagged episode for the auto-grab gate" do
      criteria =
        tv_criteria(%{
          title: "Sample Show",
          season_number: 1,
          episode_number: 1,
          origin_country: ["US"]
        })

      assert TitleMatcher.matches?(result("Sample.Show.US.S01E01.1080p.WEB-DL.x264-GROUP"), criteria)
    end

    test "matches?/2 rejects an origin-tagged episode when origins are unknown" do
      criteria = tv_criteria(%{title: "Sample Show", season_number: 1, episode_number: 1})

      refute TitleMatcher.matches?(result("Sample.Show.US.S01E01.1080p.WEB-DL.x264-GROUP"), criteria)
    end
  end

  describe "a fansub release name — no season marker, read by the show's season count" do
    defp one_season(attrs \\ %{}),
      do: tv_criteria(Map.merge(%{title: "Sample Show!", season_count: 1}, attrs))

    test "matches?/2 takes the absolute episode as season 1 of a one-season show" do
      criteria = one_season(%{season_number: 1, episode_number: 5})

      assert TitleMatcher.matches?(result("[Group] Sample Show! - 05 [246819ED]"), criteria)

      assert TitleMatcher.matches?(
               result("[GroupSubs].Sample.Show!-05.[BD.1920x1080.x265.10Bit.AAC]"),
               criteria
             )

      refute TitleMatcher.matches?(result("[Group] Sample Show! - 06 [246819ED]"), criteria)
      refute TitleMatcher.matches?(result("[Group] Another Show - 05 [246819ED]"), criteria)
    end

    test "matches?/2 reads nothing from it on a show with several seasons, or an unknown count" do
      name = result("[Group] Sample Show! - 05 [246819ED]")

      refute TitleMatcher.matches?(
               name,
               one_season(%{season_count: 3, season_number: 1, episode_number: 5})
             )

      refute TitleMatcher.matches?(
               name,
               one_season(%{season_count: nil, season_number: 1, episode_number: 5})
             )
    end

    test "coverage/2 is the season-1 episode" do
      assert TitleMatcher.coverage(result("[Group] Sample Show! - 05 [246819ED]"), one_season()) ==
               {:ok, {:episode, 1, 5}}

      assert TitleMatcher.coverage(
               result("[Group2] Sample Show-16 END [BD 1920x1080 x.264 FLACx2]"),
               one_season()
             ) ==
               {:ok, {:episode, 1, 16}}
    end

    test "coverage/2 is no match on any other show" do
      name = result("[Group] Sample Show! - 05 [246819ED]")

      assert TitleMatcher.coverage(name, one_season(%{season_count: 2})) == :no_match
      assert TitleMatcher.coverage(name, one_season(%{season_count: nil})) == :no_match
      assert TitleMatcher.coverage(name, one_season(%{title: "Another Show"})) == :no_match
    end

    test "a whole-series pack is the complete series of a one-season show" do
      for name <- [
            "[Group4] Sample Show! (BD 540p Hi10 FLAC) [Dual-Audio]",
            "[Group5] (Sharpened) Sample Show! [BD 720p Hi10 FLAC]",
            "[Group2] Sample Show-TV + SP",
            "[GroupSubs] Sample Show! + Specials [BD 1920x1080 x265 10Bit AAC]"
          ] do
        assert TitleMatcher.coverage(result(name), one_season()) == {:ok, :series}, name
      end
    end

    test "a pack whose name is not the title alone is no match" do
      for name <- [
            "[Group4] Sample Show! Soundtrack (FLAC)",
            "[Group4] Sample Show! 2 (BD 1080p)",
            "[Group4] Another Show (BD 1080p)"
          ] do
        assert TitleMatcher.coverage(result(name), one_season()) == :no_match, name
      end
    end

    test "a whole-series pack is no match on a show with several seasons" do
      pack = result("[Group4] Sample Show! (BD 540p Hi10 FLAC) [Dual-Audio]")

      assert TitleMatcher.coverage(pack, one_season(%{season_count: 12})) == :no_match
    end

    test "covers?/2 — a number past the wanted episode is another episode, a pack contains it" do
      wanted = one_season(%{season_number: 1, episode_number: 5})

      assert TitleMatcher.covers?(result("[Group] Sample Show! - 05 [246819ED]"), wanted)
      refute TitleMatcher.covers?(result("[Group3] Sample Show! - 14 (OVA01) (540p AV1 Opus)"), wanted)

      assert TitleMatcher.covers?(
               result("[Group4] Sample Show! (BD 540p Hi10 FLAC) [Dual-Audio]"),
               wanted
             )
    end
  end
end
