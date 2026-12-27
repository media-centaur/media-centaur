# POLICY: NEVER delete or remove tests from this file. Every test case represents
# a real filename pattern observed in the wild. Removing a test risks silently
# reintroducing a regression for that pattern. If a parser change causes an
# existing test to fail, fix the parser — do not delete or weaken the test.
# Tests may only be added, never removed.

defmodule MediaCentaur.ParserTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Parser

  # ─── Movies: dot-separated ────────────────────────────────────────────────

  describe "movie — dot-separated filename" do
    test "simple title + year + quality tags" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Movie.Two.1991.BluRay.Remux.1080p.AVC.DTS-HD.MA.5.1-HiFi.mkv"
        )

      assert result.title == "Sample Movie Two"
      assert result.year == 1991
      assert result.type == :movie
    end

    test "multi-word title with Part" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Movie.Two.Part.Deux.1993.BluRay.Remux.1080p.AVC.DTS-HD.MA.4.0-HiFi.mkv"
        )

      assert result.title == "Sample Movie Two Part Deux"
      assert result.year == 1993
      assert result.type == :movie
    end

    test "Slay Foe Vol. 1 — number after word is part of title not year" do
      result =
        Parser.parse("/mnt/videos/Videos/Slay.Foe.Vol.1.2003.4K.HDR.DV.2160p.BDRemux Ita Eng x265-NAHOM")

      assert result.title == "Slay Foe Vol 1"
      assert result.year == 2003
      assert result.type == :movie
    end

    test "long title with many quality tokens" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Movie.of.the.Distant.Field.2023.iTA-ENG.WEBDL.2160p.HDR.x265-CYBER.mkv"
        )

      assert result.title == "Sample Movie Of The Distant Field"
      assert result.year == 2023
      assert result.type == :movie
    end

    test "non-English title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Io.Marinaio.2023.Blu-ray.2160p.UHD.HDR10.DTS.5.1.x265.iTA.ENG-Peppe.mkv"
        )

      assert result.title == "Io Marinaio"
      assert result.year == 2023
      assert result.type == :movie
    end

    test "single word title" do
      result =
        Parser.parse("/mnt/videos/Videos/Cloudlet.2024.1080p.WEB-DL.x264.AC3.HORiZON-ArtSubs.mkv")

      assert result.title == "Cloudlet"
      assert result.year == 2024
      assert result.type == :movie
    end

    test "Brightly We Stroll Onward" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Brightly.We.Stroll.Onward.2025.1080p.WEBRip.10Bit.DDP.5.1.x265-NeoNoir.mkv"
        )

      assert result.title == "Brightly We Stroll Onward"
      assert result.year == 2025
      assert result.type == :movie
    end

    test "Sample Movie One as directory name (no extension)" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie One.1967.Criterion.1080p.BluRay.x265.HEVC.EAC3-SARTRE"
        )

      assert result.title == "Sample Movie One"
      assert result.year == 1967
      assert result.type == :movie
    end
  end

  # ─── Movies: space-separated ──────────────────────────────────────────────

  describe "movie — space-separated filename" do
    test "title then year then quality" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Grimy Labor 1998 REMASTERED DIRTIER CUT 1080p BluRay HEVC x265 BONE.mkv"
        )

      assert result.title == "Grimy Labor"
      assert result.year == 1998
      assert result.type == :movie
    end

    test "single word title spaces" do
      result =
        Parser.parse("/mnt/videos/Videos/Little Trouble Makers.2025.1080p.WEB-DL.AAC.x264-skyflickz.mp4")

      assert result.title == "Little Trouble Makers"
      assert result.year == 2025
      assert result.type == :movie
    end

    test "Sample Movie Twelve 2 — sequel number not confused for year" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Movie.Twelve.2.2024.4K.HDR.DV.2160p.WEBDL Ita Eng x265-NAHOM"
        )

      assert result.title == "Sample Movie Twelve 2"
      assert result.year == 2024
      assert result.type == :movie
    end

    test "Sample Title Ap — year at end of basename with no trailing tokens" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Title Ap 2025 UHD BluRay 2160p HDR10 DV HEVC TrueHD Atmos 7.1 x265-E/Sample Title Ap 2025.mkv"
        )

      assert result.title == "Sample Title Ap"
      assert result.year == 2025
      assert result.type == :movie
    end
  end

  # ─── Movies: year in parens or brackets ───────────────────────────────────

  describe "movie — year in parens/brackets" do
    test "year in parentheses, minimal filename" do
      result = Parser.parse("/mnt/videos/Videos/Sample Hero And Sidekick Vs Foe (2010).mkv")
      assert result.title == "Sample Hero And Sidekick Vs Foe"
      assert result.year == 2010
      assert result.type == :movie
    end

    test "year in brackets with extra quality brackets" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie Twelve [2022] 2160p UHD BDRip DV HDR10 x265 TrueHD Atmos 7.1 Kira [SEV].mkv"
        )

      assert result.title == "Sample Movie Twelve"
      assert result.year == 2022
      assert result.type == :movie
    end

    test "year in parens with square bracket junk after" do
      result =
        Parser.parse("/mnt/videos/Videos/Ma Vie De Petit Legume (2016) [BluRay] [720p] [YTS.AM]")

      assert result.title == "Ma Vie De Petit Legume"
      assert result.year == 2016
      assert result.type == :movie
    end

    test "Sample Title Ej — dash in title, year in parens, quality in parens" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie Three - A Winter Story (2010) (1080p BluRay x265 HEVC 10bit AAC 5.1 Finnish Tigole)"
        )

      assert result.title == "Sample Movie Three - A Winter Story"
      assert result.year == 2010
      assert result.type == :movie
    end

    test "Sample Movie Four — parens but no quality junk" do
      result = Parser.parse("/mnt/videos/Videos/Sample Movie Four (1993).mkv")
      assert result.title == "Sample Movie Four"
      assert result.year == 1993
      assert result.type == :movie
    end
  end

  # ─── Movies: directory name as source ─────────────────────────────────────

  describe "movie — directory name as source" do
    test "title then year in parens, clean directory" do
      result = Parser.parse("/mnt/videos/Videos/84 Years Later (2025)")
      assert result.title == "84 Years Later"
      assert result.year == 2025
      assert result.type == :movie
    end

    test "Sample Movie Seven — simple directory" do
      result = Parser.parse("/mnt/videos/Videos/Sample Movie Seven (2010)")
      assert result.title == "Sample Movie Seven"
      assert result.year == 2010
      assert result.type == :movie
    end

    test "Sample Movie Five" do
      result = Parser.parse("/mnt/videos/Videos/Sample Movie Five (2004)")
      assert result.title == "Sample Movie Five"
      assert result.year == 2004
      assert result.type == :movie
    end

    test "Sample Movie Six 2 — sequel number in title" do
      result = Parser.parse("/mnt/videos/Videos/Sample Movie Six 2 (2016) [YTS.AG]")
      assert result.title == "Sample Movie Six 2"
      assert result.year == 2016
      assert result.type == :movie
    end
  end

  # ─── TV: direct episode files ─────────────────────────────────────────────

  describe "tv — episode file at top level" do
    test "dot-separated SxxExx with episode title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Show.Two.S02E01.Sample.Episode.Two.2160p.ATVP.WEB-DL.DD5.1.DV.HDR10+.H265-G66.mkv"
        )

      assert result.title == "Sample Show Two"
      assert result.season == 2
      assert result.episode == 1
      assert result.episode_title == "Sample Episode Two"
      assert result.type == :tv
    end

    test "dot-separated SxxExx no episode title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Show.Two.S02E02.Penance.2160p.ATVP.WEB-DL.DD5.1.DV.HDR10+.H265-G66.mkv"
        )

      assert result.title == "Sample Show Two"
      assert result.season == 2
      assert result.episode == 2
      assert result.type == :tv
    end

    test "an episode range gives its last episode; a single episode gives none" do
      assert Parser.parse("/media/Sample.Show.S07E12-E13.1080p.WEB-DL.mkv").last_episode == 13
      assert Parser.parse("/media/Sample.Show.S02E06-08.2160p.WEB-DL.mkv").last_episode == 8
      assert Parser.parse("/media/Sample.Show.S07E12.1080p.WEB-DL.mkv").last_episode == nil
      assert Parser.parse("/media/Sample.Show.S07E12-720p.WEB-DL.mkv").last_episode == nil
    end

    test "every way a name writes a range of one season's episodes" do
      for shape <- [
            "S01E05-06",
            "S01E05-E06",
            "S01E05E06",
            "S01E05–E06",
            "S01E05 - E06",
            "S01E05-S01E06",
            "S01E05+E06",
            "S01E05 & E06",
            "1x05-06",
            "1x05-1x06"
          ] do
        result = Parser.parse("/tv/Sample Show/Season 1/Sample.Show.#{shape}.The.Title.1080p.WEB-DL.mkv")

        assert %{type: :tv, title: "Sample Show", season: 1, episode: 5, last_episode: 6} = result, shape
        assert result.episode_title == "The Title", shape
        assert result.file_path =~ shape
      end

      for shape <- ["S01E05E06E07", "S01E05-E06-E07", "S01E05-E07"] do
        assert %{episode: 5, last_episode: 7} = Parser.parse("/tv/Sample.Show.#{shape}.1080p.mkv"), shape
      end
    end

    test "a range in a bare episode name, the show named by its folder" do
      assert %{type: :tv, title: "Sample Show", season: 1, episode: 5, last_episode: 6} =
               Parser.parse("/tv/Sample Show/Season 1/S01E05E06.mkv")
    end

    test "numbers that are no range leave the name as it read before" do
      assert %{episode: 5, last_episode: nil} = Parser.parse("/tv/Sample.Show.S01E05-E03.1080p.mkv")
      assert %{episode: 5, last_episode: nil} = Parser.parse("/tv/Sample.Show.S01E05-10bit.mkv")
      assert %{episode: 5, last_episode: nil} = Parser.parse("/tv/Sample.Show.S01E05 - 24 Hours.mkv")
      assert %{episode: 5, last_episode: nil} = Parser.parse("/tv/Sample.Show.S01E05-720.mkv")
      # Joined numbers that skip one are not a run of episodes.
      assert %{type: :unknown} = Parser.parse("/tv/Sample.Show.S01E05E07.1080p.mkv")
    end

    test "multi-episode range — take first episode" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Show.Two.S02E06-08.2160p.ATVP.WEB-DL.ITA-ENG.DD5.1.DV.HDR10plus.H265-G66"
        )

      assert result.title == "Sample Show Two"
      assert result.season == 2
      assert result.episode == 6
      assert result.type == :tv
    end

    test "year before SxxExx marker" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Fourteen.2024.S01E06.2160p.WEB.H265-SuccessfulCrab[TGx]"
        )

      assert result.title == "Sample Show Fourteen"
      assert result.year == 2024
      assert result.season == 1
      assert result.episode == 6
      assert result.type == :tv
    end

    test "all lowercase filename" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/A.Thousand.Hits.S01.2160p.WEB.H265-SuccessfulCrab [iCMAL]/A.Thousand.Hits.S01E01.2160p.WEB.H265-SuccessfulCrab/a.thousand.hits.s01e01.2160p.web.h265-successfulcrab.mkv"
        )

      assert result.title == "A Thousand Hits"
      assert result.season == 1
      assert result.episode == 1
      assert result.type == :tv
    end

    test "Sample Show Five with episode title and REPACK tag" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Five.S02E01.The.Pioneer.REPACK.2160p.AMZN.WEB-DL.DDP5.1.Atmos.H.265-Draken02.mkv"
        )

      assert result.title == "Sample Show Five"
      assert result.season == 2
      assert result.episode == 1
      assert result.episode_title == "The Pioneer"
      assert result.type == :tv
    end

    test "simple format no quality tags" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Three Season 1 Mp4 1080p/Sample Show Three S01E01.mp4"
        )

      assert result.title == "Sample Show Three"
      assert result.season == 1
      assert result.episode == 1
      assert result.type == :tv
    end

    test "URL junk prefix stripped before show name" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/www.UIndex.org    -    Sample Show Four S05E01 Keep It Plain 2160p CRAV WEB-DL DDP5 1 H 265-Kitsune"
        )

      assert result.title == "Sample Show Four"
      assert result.season == 5
      assert result.episode == 1
      assert result.episode_title == "Keep It Plain"
      assert result.type == :tv
    end

    test "Sample Show Four dot-separated no ep title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Four.S05E04.Sample.Episode.How.You.Go.720p.H.264.mp4"
        )

      assert result.title == "Sample Show Four"
      assert result.season == 5
      assert result.episode == 4
      assert result.episode_title == "Sample Episode How You Go"
      assert result.type == :tv
    end
  end

  # ─── TV: episode files inside season directories ──────────────────────────

  describe "tv — episode file inside named season directory" do
    test "Sample Show One: generic SxxExx filename inside Season N directory" do
      result =
        Parser.parse("/mnt/videos/Videos/Sample Show One/Season 1/S01E01 - Sample Episode One.avi")

      assert result.title == "Sample Show One"
      assert result.season == 1
      assert result.episode == 1
      assert result.episode_title == "Sample Episode One"
      assert result.type == :tv
    end

    test "Sample Show One season 3" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show One/Season 3/S03E05 - Sample Episode, Sample Keeper.avi"
        )

      assert result.title == "Sample Show One"
      assert result.season == 3
      assert result.episode == 5
      assert result.type == :tv
    end

    test "Sample Show One: NxNN format (7x02) inside Season directory" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Show One/Season 7/Sample Show One 7x02 - Sample Episode Toil.avi"
        )

      assert result.title == "Sample Show One"
      assert result.season == 7
      assert result.episode == 2
      assert result.episode_title == "Sample Episode Toil"
      assert result.type == :tv
    end

    test "Sample Show One: compact 3-digit season+episode (501) inside Season directory" do
      result =
        Parser.parse("/mnt/media/library/Sample Show One/Season 5/501- Sample Intern's Eyes.avi")

      assert result.title == "Sample Show One"
      assert result.season == 5
      assert result.episode == 1
      assert result.episode_title == "Sample Intern's Eyes"
      assert result.type == :tv
    end
  end

  describe "tv — episode file inside show+season directory (show name in file)" do
    test "Sample Title Fs 5 with episode title, case-insensitive e" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Title Fs 5 S01-05 1080p ( 2021 Remaster ) DD51 x265/B5 S01 1080p x265/Sample.Title.Fs.5.S01e01.Sample.Episode.On.The.Distant.Line.1080P.DD.5.1.X256.mkv"
        )

      assert result.title == "Sample Title Fs 5"
      assert result.season == 1
      assert result.episode == 1
      assert result.episode_title == "Sample Episode On The Distant Line"
      assert result.type == :tv
    end

    test "Sample Show Eleven: show(year) - SxxExx - Episode Title format" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Eleven (2019) Season 4 S04 (1080p ATVP WEB-DL x265 HEVC 10bit EAC3 5.1 Silence)/Sample Show Eleven (2019) - S04E01 - Openness (1080p ATVP WEB-DL x265 Silence).mkv"
        )

      assert result.title == "Sample Show Eleven"
      assert result.year == 2019
      assert result.season == 4
      assert result.episode == 1
      assert result.episode_title == "Openness"
      assert result.type == :tv
    end

    test "Sample Show Six: show(year) - SxxExx - Episode Title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Six (2020) Season 1 S01 (1080p ATVP WEB-DL x265 HEVC 10bit EAC3 Atmos 5.1 t3nzin)/Sample Show Six (2020) - S01E01 - Pilot (1080p ATVP WEB-DL x265 t3nzin).mkv"
        )

      assert result.title == "Sample Show Six"
      assert result.year == 2020
      assert result.season == 1
      assert result.episode == 1
      assert result.episode_title == "Pilot"
      assert result.type == :tv
    end

    test "Sample Show Seven: dot-separated with episode title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Seven (2019) Season 2 S02 (2160p ATVP WEB-DL x265 HEVC 10bit DDP 5.1 Vyndros)/Sample.Show.Seven.S02E01.Sample.Least.Favorite.Year.2160p.10bit.ATVP.WEB-DL.DDP5.1.HEVC-Vyndros.mkv"
        )

      assert result.title == "Sample Show Seven"
      assert result.year == 2019
      assert result.season == 2
      assert result.episode == 1
      assert result.episode_title == "Sample Least Favorite Year"
      assert result.type == :tv
    end

    test "Sample Title Fs 5: remaster year in grandparent directory is not the premiere year" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Title Fs 5 S01-05 1080p ( 2021 Remaster ) DD51 x265/B5 S01 1080p x265/Sample.Title.Fs.5.S01e01.Sample.Episode.On.The.Distant.Line.1080P.DD.5.1.X256.mkv"
        )

      assert result.title == "Sample Title Fs 5"
      assert result.year == nil
      assert result.season == 1
      assert result.episode == 1
      assert result.episode_title == "Sample Episode On The Distant Line"
      assert result.type == :tv
    end

    test "Nettare della Notte: non-English title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Nettare.della.Notte.S02E01.Il.regalo.ITA.FRE.1080p.ATVP.WEB-DL.DUAL.DDP5.1.H.264-MeM.GP.mkv"
        )

      assert result.title == "Nettare Della Notte"
      assert result.season == 2
      assert result.episode == 1
      assert result.type == :tv
    end

    test "Sample Show Pack: multi-season pack folder + Season N subdir does not leak pack descriptor into title" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Show Pack (2006) Season 1-7 S01-S07 (1080p AMZN WEBRip x265 HEVC 10bit AAC 5.1 Group)/Season 1/Sample Show Pack (2006) - S01E13 - Sample Episode (1080p AMZN WEBRip x265 Group).mkv"
        )

      assert result.title == "Sample Show Pack"
      assert result.year == 2006
      assert result.season == 1
      assert result.episode == 13
      assert result.episode_title == "Sample Episode"
      assert result.type == :tv
    end

    test "Sample Show Four: spelled-out Season N Episode N with year and episode title" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Show Four S05E01-02 - Primewire/Sample Show Four (2022) Season 5 Episode 1- Keep It Plain - PrimeWire.mp4"
        )

      assert result.title == "Sample Show Four"
      assert result.year == 2022
      assert result.season == 5
      assert result.episode == 1
      assert result.episode_title == "Keep It Plain"
      assert result.type == :tv
    end
  end

  # ─── TV: bare episode file with show name in ancestor directory ───────

  describe "tv — bare episode file with show name in ancestor directory" do
    test "S01E03 inside S01 dir with show name and year in grandparent pack directory" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Fifteen.2025.S01.Hybrid.MULTI.2160p.WEB-DL.DV.HDR.H265-AOC/S01/S01E03.mkv"
        )

      assert result.title == "Sample Show Fifteen"
      assert result.year == 2025
      assert result.season == 1
      assert result.episode == 3
      assert result.type == :tv
    end
  end

  # ─── Scene release: group-prefixed filename inside the release directory ──

  describe "scene release — filename prefixed with the directory's release group" do
    test "lowercase group-prefixed episode file takes its title from the release directory" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Show.US.S01.1080p.BluRay.x264-SAMPLEGRP/samplegrp-sample.show.us.s01e05.mkv"
        )

      assert result.title == "Sample Show US"
      assert result.year == nil
      assert result.season == 1
      assert result.episode == 5
      assert result.type == :tv
    end

    test "group-prefixed movie file with no episode marker takes the release directory" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample.Movie.2019.1080p.BluRay.x264-GRP/grp-samplemovie-1080p.mkv"
        )

      assert result.title == "Sample Movie"
      assert result.year == 2019
      assert result.type == :movie
    end

    test "hyphenated title whose first word is not the directory's release group keeps its own title" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample-Show.Two.S01.1080p.WEB-DL-GRP/sample-show.two.s01e02.1080p.web-dl-grp.mkv"
        )

      assert result.title == "Sample-show Two"
      assert result.season == 1
      assert result.episode == 2
      assert result.type == :tv
    end
  end

  # ─── Hyphenated titles: a hyphen inside the title is not a release group ──

  describe "hyphenated title — the hyphen belongs to the title, not a release group" do
    test "hyphenated TV title directly before the episode marker" do
      result = Parser.parse("/mnt/videos/Videos/Sample-Show.S01E02.1080p.WEB-DL-GRP.mkv")

      assert result.title == "Sample-Show"
      assert result.season == 1
      assert result.episode == 2
      assert result.type == :tv
    end

    test "hyphenated TV title, space-separated with an episode title" do
      result = Parser.parse("/mnt/videos/Videos/Sample-Show - S01E02 - Episode Title.mkv")

      assert result.title == "Sample-Show"
      assert result.season == 1
      assert result.episode == 2
      assert result.episode_title == "Episode Title"
      assert result.type == :tv
    end

    test "hyphenated season pack title" do
      result = Parser.parse("/mnt/videos/Videos/Sample-Show.S01.1080p.WEB-DL-GRP.mkv")

      assert result.title == "Sample-Show"
      assert result.season == 1
      assert result.type == :tv
    end

    test "hyphenated movie title directly before the year" do
      result = Parser.parse("/mnt/videos/Videos/Sample-Movie.2002.1080p.BluRay.x264-GRP.mkv")

      assert result.title == "Sample-Movie"
      assert result.year == 2002
      assert result.type == :movie
    end

    test "a release directory's group is still dropped when its name is prepended to a bare episode" do
      result = Parser.parse("/mnt/videos/Videos/Sample.Show.S01-GRP/S01E03.mkv")

      assert result.title == "Sample Show"
      assert result.season == 1
      assert result.episode == 3
      assert result.type == :tv
    end
  end

  # ─── TV: "Episode NN" word marker with season only in pack directory ──────

  describe "tv — Episode NN filename with season in parent pack directory" do
    test "Sample Title Gm: show - Episode NN - title with quality junk, Season NN only in folder" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Title Gm - Sample Title Bl - Season 01 [2023-2024] COMPLETE 1080p BDRip x265 FLAC 2.0 Kira [SEV]/Sample Title Gm - Sample Title Bl - Episode 01 - The Journey's End 1080p BDRip x265 FLAC 2.0 Kira [SEV].mkv"
        )

      assert result.title == "Sample Title Gm - Sample Title Bl"
      assert result.season == 1
      assert result.episode == 1
      assert result.episode_title == "The Journey's End"
      assert result.type == :tv
    end

    test "Sample Title Gm: episode title with ellipsis and stop-words" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Title Gm - Sample Title Bl - Season 01 [2023-2024] COMPLETE 1080p BDRip x265 FLAC 2.0 Kira [SEV]/Sample Title Gm - Sample Title Bl - Episode 02 - It Didn't Have to Be Magic… 1080p BDRip x265 FLAC 2.0 Kira [SEV].mkv"
        )

      assert result.title == "Sample Title Gm - Sample Title Bl"
      assert result.season == 1
      assert result.episode == 2
      assert result.episode_title == "It Didn't Have To Be Magic…"
      assert result.type == :tv
    end

    test "Sample Title Gm: two-digit episode number" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Title Gm - Sample Title Bl - Season 01 [2023-2024] COMPLETE 1080p BDRip x265 FLAC 2.0 Kira [SEV]/Sample Title Gm - Sample Title Bl - Episode 28 - It Would Be Embarrassing When We Met Again 1080p BDRip x265 FLAC 2.0 Kira [SEV].mkv"
        )

      assert result.title == "Sample Title Gm - Sample Title Bl"
      assert result.season == 1
      assert result.episode == 28
      assert result.episode_title == "It Would Be Embarrassing When We Met Again"
      assert result.type == :tv
    end
  end

  # ─── TV: season pack directory names ──────────────────────────────────────

  describe "tv — season pack directory (no episode)" do
    test "dot-separated season pack" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Four.S01.COMPLETE.720p.HULU.WEBRip.x264-GalaxyTV[TGx]"
        )

      assert result.title == "Sample Show Four"
      assert result.season == 1
      assert result.episode == nil
      assert result.type == :tv
    end

    test "Sample Show Ten season pack" do
      result =
        Parser.parse("/mnt/videos/Videos/Sample.Show.Ten.S01.COMPLETE.720p.BluRay.x264-GalaxyTV[TGx]")

      assert result.title == "Sample Show Ten"
      assert result.season == 1
      assert result.type == :tv
    end
  end

  # ─── Extra: file inside extras directory ──────────────────────────────────

  describe "extra — file inside extras directory" do
    test "Criterion release Extras/ subdirectory" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie One.1967.Criterion.1080p.BluRay.x265.HEVC.EAC3-SARTRE/Extras/Like Home.mkv"
        )

      assert result.title == "Like Home"
      assert result.type == :extra
      assert result.parent_title == "Sample Movie One"
      assert result.parent_year == 1967
    end

    test "Special Features directory with no year in parent" do
      result =
        Parser.parse("/mnt/videos/Videos/Some Movie Collection/Special Features/Making Of.mkv")

      assert result.title == "Making Of"
      assert result.type == :extra
      assert result.parent_title == "Some Movie Collection"
      assert result.parent_year == nil
    end

    test "Behind The Scenes directory" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie.1979.Directors.Cut.1080p.BluRay-FGT/Behind The Scenes/Production Gallery.mkv"
        )

      assert result.title == "Production Gallery"
      assert result.type == :extra
      assert result.parent_title == "Sample Movie"
      assert result.parent_year == 1979
    end

    test "case-insensitive extras directory matching" do
      result =
        Parser.parse("/mnt/videos/Videos/Sample Movie.1979.UHD.BluRay/extras/Final Cut.mkv")

      assert result.title == "Final Cut"
      assert result.type == :extra
      assert result.parent_title == "Sample Movie"
      assert result.parent_year == 1979
    end

    test "custom extras_dirs option" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Some.Movie.2020.BluRay/supplements/Interview.mkv",
          extras_dirs: ["supplements"]
        )

      assert result.title == "Interview"
      assert result.type == :extra
      assert result.parent_title == "Some Movie"
      assert result.parent_year == 2020
    end

    test "nested subdirectory under Featurettes — subdirectory name prepended to title" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Title Cw (2013) (1080p BluRay x265 HEVC 10bit AAC 5.1 Silence)/Featurettes/Sample Featurette Subdir/Sample Clip.mkv"
        )

      assert result.type == :extra

      assert result.title ==
               "Sample Featurette Subdir - Sample Clip"

      assert result.parent_title == "Sample Title Cw"
      assert result.parent_year == 2013
    end

    test "extras parent title preserves hyphenated suffix (Sample Title Ec)" do
      result =
        Parser.parse("/mnt/media/library/Sample Title Ec/Featurettes/The Found CD-ROM Video Disc.mkv")

      assert result.type == :extra
      assert result.parent_title == "Sample Title Ec"
      assert result.parent_year == nil
      assert result.title == "The Found CD-ROM Video Disc"
    end

    test "extras title preserves hyphenated suffix in filename (Music of Sample Title Ec)" do
      result =
        Parser.parse("/mnt/media/library/Sample Title Ec/Featurettes/Music of Sample Title Ec.mkv")

      assert result.type == :extra
      assert result.title == "Music Of Sample Title Ec"
      assert result.parent_title == "Sample Title Ec"
    end

    test "non-extras directory is not detected as extra" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie One.1967.Criterion.1080p.BluRay.x265.HEVC.EAC3-SARTRE/Sample Movie One.1967.Criterion.1080p.BluRay.x265.HEVC.EAC3-SARTRE.mkv"
        )

      assert result.type == :movie
      refute result.type == :extra
    end
  end

  # ─── Extra: TV season extras ─────────────────────────────────────────────

  describe "extra — TV season extras" do
    test "Featurettes dir with season marker in release-style grandparent (Layout B)" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Saga of Creatures (2023) Season 1 S01 REPACK (1080p ATVP WEB-DL x265 HEVC 10bit EAC3 Atmos 5.1 Ghost)/Featurettes/Season 1 - Sample Interview with Cast - Sample Talk Show.mkv"
        )

      assert result.type == :extra
      assert result.season == 1
      assert result.parent_title == "Sample Saga Of Creatures"
      assert result.parent_year == 2023
    end

    test "Layout A: Show/Season 3/Extras/file.mkv — grandparent is pure season dir" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Show Eight/Season 3/Extras/Deleted Scene - Sample Person at the Place.mkv"
        )

      assert result.type == :extra
      assert result.season == 3
      assert result.parent_title == "Sample Show Eight"
      assert result.parent_year == nil
    end

    test "Layout A with S-prefix: Show (2022)/S02/Extras/file.mkv" do
      result =
        Parser.parse("/mnt/videos/Videos/Sample Show Nine (2022)/S02/Extras/Inside the Segment.mkv")

      assert result.type == :extra
      assert result.season == 2
      assert result.parent_title == "Sample Show Nine"
      assert result.parent_year == 2022
    end

    test "regression: movie extra remains season nil" do
      result =
        Parser.parse(
          "/mnt/videos/Videos/Sample Movie One.1967.Criterion.1080p.BluRay.x265.HEVC.EAC3-SARTRE/Extras/Like Home.mkv"
        )

      assert result.type == :extra
      assert result.season == nil
      assert result.parent_title == "Sample Movie One"
      assert result.parent_year == 1967
    end

    # The "Web Previews" subfolder and "[Web Preview]" filename prefix both begin
    # with the word "Web", which the scene-release quality stripper treats as the
    # WEB(-DL) source tag and greedily consumes to end-of-string — leaving extras
    # with empty titles. Curated extra labels are not scene releases, so quality
    # stripping must not flatten them. (Sample Title Gm "Web Previews", observed in the wild.)
    test "Web Previews extra keeps its title (WEB source token does not eat the label)" do
      result =
        Parser.parse(
          "/mnt/media/library/Sample Title Gm - Sample Title Bl - Season 01 [2023-2024] COMPLETE 1080p BDRip x265 FLAC 2.0 Kira [SEV]/Extras/Web Previews/[Web Preview] Sample Title Gm - Sample Title Bl - Episode 16.mkv"
        )

      assert result.type == :extra
      assert result.season == 1

      assert result.title ==
               "Web Previews - [Web Preview] Sample Title Gm - Sample Title Bl - Episode 16"
    end
  end

  # ─── Extra: sample files ────────────────────────────────────────────────

  describe "extra — sample files" do
    test "file in Sample/ subdirectory of movie release directory" do
      result =
        Parser.parse(
          "/mnt/videos/Sample.Mascot.Cosmos.2024.1080p.BluRay/Sample/super.mario.galaxy.2024-sample.mkv"
        )

      assert result.type == :extra
      assert result.parent_title == "Sample Mascot Cosmos"
      assert result.parent_year == 2024
    end

    test "file with -SAMPLE suffix alongside movie in release directory" do
      result =
        Parser.parse(
          "/mnt/videos/Sample Mascot Cosmos (2024)/Sample.Mascot.Cosmos.2024.1080p.BluRay-SAMPLE.mkv"
        )

      assert result.type == :extra
      assert result.parent_title == "Sample Mascot Cosmos"
      assert result.parent_year == 2024
    end

    test "Samples/ directory variant" do
      result =
        Parser.parse("/mnt/videos/Sample Movie.1979.UHD.BluRay/Samples/Sample Movie.1979-sample.mkv")

      assert result.type == :extra
      assert result.parent_title == "Sample Movie"
      assert result.parent_year == 1979
    end
  end

  # ─── Unknown fallback ─────────────────────────────────────────────────────

  describe "sign-language tag — Signed after the title marks an interpreted broadcast, not part of the title" do
    test "tv release with Signed between the show name and SxxExx" do
      result =
        Parser.parse(
          "/media/Sample.Show.Signed.S01E01.Sample.Episode.1080p.ALL4.WEB-DL.AAC2.0.H.264-GROUP/Sample.Show.Signed.S01E01.Sample.Episode.1080p.ALL4.WEB-DL.AAC2.0.H.264-GROUP.mkv"
        )

      assert result.title == "Sample Show"
      assert result.year == nil
      assert result.type == :tv
      assert result.season == 1
      assert result.episode == 1
      assert result.episode_title == "Sample Episode"
    end

    test "movie release with Signed between the title and the year" do
      result = Parser.parse("/media/Movie.A.Signed.1999.1080p.WEB-DL.H.264-GROUP.mkv")

      assert result.title == "Movie A"
      assert result.year == 1999
      assert result.type == :movie
    end

    test "Signed at the start of a title stays part of the title" do
      result = Parser.parse("/media/Signed.Sample.Show.S01E02.1080p.WEB-DL-GROUP.mkv")

      assert result.title == "Signed Sample Show"
      assert result.season == 1
      assert result.episode == 2
    end
  end

  describe "unknown fallback" do
    test "completely unrecognised filename" do
      result = Parser.parse("/mnt/videos/Videos/logitech-support-video-312.mp4")
      assert result.type == :unknown
    end

    test "desktop.ini and other junk files" do
      result = Parser.parse("/mnt/videos/Videos/desktop.ini")
      assert result.type == :unknown
    end
  end

  # ─── Byte safety — output must always be valid UTF-8 ─────────────────────

  describe "byte safety" do
    # Real Prowlarr release title observed 2026-06-12: a mojibake Chinese
    # prefix (UTF-8 read as Latin-1 and re-encoded) ahead of the English
    # movie name. Valid UTF-8 on input, but it contains a „ (U+201E,
    # bytes E2 80 9E) whose 0x9E byte the non-unicode [._꞉] class in
    # clean_title byte-matched and replaced with a space — producing
    # invalid UTF-8 that crashed TitleMatcher's /u regex downstream and
    # left the acquisition plan stuck in "planning" forever.
    @mojibake_release_title <<195, 169, 203, 156, 194, 191, 195, 166, 226, 128, 185, 226, 128, 176, 195,
                              164, 194, 188, 194, 175, 195, 167, 197, 161, 226, 128, 158, 195, 165, 197,
                              160, 194, 179, 195, 164, 194, 188, 194, 166, 195, 166, 226, 128, 147, 194,
                              175, 40, 195, 168, 226, 128, 156, 194, 157, 195, 165, 226, 128, 166, 226,
                              128, 176, 195, 165, 226, 128, 186, 194, 189, 195, 168, 226, 128, 185, 194,
                              177, 195, 165, 194, 143, 197, 146, 195, 169, 197, 184, 194, 179, 195, 168,
                              194, 189, 194, 168, 195, 164, 194, 184, 194, 173, 195, 168, 226, 128, 185,
                              194, 177, 195, 165, 194, 143, 197, 146, 195, 165, 194, 173, 226, 128, 148,
                              195, 165, 194, 185, 226, 128, 162>> <>
                              ") Lawrence of Arabia 1962 4K Remastered BD-1080p X264 AAC 2AUDIOS CHS ENG-UUMp4"

    test "valid multibyte release title is never corrupted into invalid UTF-8" do
      assert String.valid?(@mojibake_release_title)

      result = Parser.parse(@mojibake_release_title)

      assert String.valid?(result.title)
      assert result.title =~ "Lawrence Of Arabia"
    end

    test "invalid UTF-8 in a file path is scrubbed, not propagated or raised" do
      invalid_path =
        "/mnt/videos/Sample Movie " <> <<0xE2, 0x80, 0x20>> <> " (2024)/Sample.Movie.2024.1080p.mkv"

      refute String.valid?(invalid_path)

      result = Parser.parse(invalid_path)

      assert String.valid?(result.title)
    end
  end

  describe "search_params/1" do
    test "a movie or episode searches under its own title and year" do
      parsed = Parser.parse("/media/movies/Sample Movie (2010)/Sample.Movie.2010.1080p.mkv")
      assert Parser.search_params(parsed) == {"Sample Movie", 2010}
    end

    test "an extra searches under its parent's title and year" do
      parsed = Parser.parse("/media/movies/Sample Movie (2010)/Featurettes/Making Of.mkv")
      assert parsed.type == :extra
      assert Parser.search_params(parsed) == {"Sample Movie", 2010}
    end
  end

  # ─── Fansub release names ─────────────────────────────────────────────────
  # `[Group] Title - NN [CRC]`: a group tag, the title, an absolute episode
  # number and bracketed blocks. The name states no season, so none is
  # parsed; `with_implied_season/2` fills it for a one-season show.

  describe "tv — fansub release name (group tag, absolute episode number)" do
    test "group tag, title, episode and checksum tag" do
      result = Parser.parse("/downloads/[Group] Sample Show! - 05 [246819ED].mkv")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.season == nil
      assert result.episode == 5
    end

    test "the same name as a release title, with no file extension" do
      result = Parser.parse("[Group] Sample Show! - 11 [97E57A8F]")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.season == nil
      assert result.episode == 11
    end

    test "dot-separated, the episode joined to the title by a bare hyphen" do
      result = Parser.parse("[GroupSubs].Sample.Show!-10.[BD.1920x1080.x265.10Bit.AAC]")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.season == nil
      assert result.episode == 10
    end

    test "no spaces round the hyphen, a bracketed quality block" do
      result = Parser.parse("/downloads/[Group2] Sample Show-07 [BD 1920x1080 x.264 FLACx2].mkv")

      assert result.type == :tv
      assert result.title == "Sample Show"
      assert result.episode == 7
    end

    test "a parenthesised quality block" do
      result = Parser.parse("[Group2] Sample Show - 09 (BD 1920x1080 x.264 FLACx2)")

      assert result.type == :tv
      assert result.title == "Sample Show"
      assert result.episode == 9
    end

    test "a version suffix on the episode number" do
      result = Parser.parse("[Group] Sample Show! - 03v2 [21C87935]")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.episode == 3
    end

    test "a final-episode marker after the number" do
      for name <- [
            "[Group] Sample Show! - 13 FINAL [98092FFB]",
            "[Group2] Sample Show! - 16 END (BD 1920x1080 x.264 FLACx2)",
            "[Group2] Sample Show-16 END [BD 1920x1080 x.264 FLACx2]"
          ] do
        result = Parser.parse(name)

        assert result.type == :tv, name
        assert result.title in ["Sample Show!", "Sample Show"], name
        assert result.episode in [13, 16], name
        assert result.season == nil, name
      end
    end

    test "two bracketed blocks after the number" do
      result = Parser.parse("[Group] Sample Show! - 04 [1093909D][500th Release]")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.episode == 4
    end

    test "a special's label in parentheses after the number" do
      result = Parser.parse("[Group3] Sample Show! - 15 (OVA02) (540p AV1 Opus)")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.episode == 15
    end

    test "inside the release's own folder, the file's name is read, not the folder's" do
      result =
        Parser.parse(
          "/downloads/[Group2] Sample Show (BD 1920x1080 x.264 FLACx2)/[Group2] Sample Show - 02 (BD 1920x1080 x.264 FLACx2).mkv"
        )

      assert result.type == :tv
      assert result.title == "Sample Show"
      assert result.season == nil
      assert result.episode == 2
    end

    test "inside a season directory the season is the directory's" do
      result = Parser.parse("/media/tv/Sample Show/Season 1/[Group] Sample Show! - 05 [246819ED].mkv")

      assert result.type == :tv
      assert result.title == "Sample Show!"
      assert result.season == 1
      assert result.episode == 5
    end

    test "a whole-series pack name has no episode and stays unknown" do
      for name <- [
            "[Group4] Sample Show! (BD 540p Hi10 FLAC) [Dual-Audio]",
            "[Group2] Sample Show-TV + SP",
            "[GroupSubs] Sample Show! + Specials [BD 1920x1080 x265 10Bit AAC]"
          ] do
        assert Parser.parse(name).type == :unknown, name
      end
    end

    test "a name with no group tag is not read as a fansub episode" do
      assert Parser.parse("/downloads/Sample Show - 05.mkv").type == :unknown
    end
  end

  describe "implied_season/1 and with_implied_season/2 — the one-season rule" do
    test "a one-season show implies season 1; any other count implies none" do
      assert Parser.implied_season(1) == 1
      assert Parser.implied_season(2) == nil
      assert Parser.implied_season(0) == nil
      assert Parser.implied_season(nil) == nil
    end

    test "an episode with no season takes season 1 on a one-season show" do
      parsed = Parser.parse("[Group] Sample Show! - 05 [246819ED]")

      assert %{season: 1, episode: 5} = Parser.with_implied_season(parsed, 1)
    end

    test "the season stays empty on a show with more seasons, or an unknown count" do
      parsed = Parser.parse("[Group] Sample Show! - 05 [246819ED]")

      assert Parser.with_implied_season(parsed, 3).season == nil
      assert Parser.with_implied_season(parsed, nil).season == nil
    end

    test "a season the name states is never replaced" do
      parsed = Parser.parse("/media/tv/Sample.Show.S02E05.1080p.WEB-DL.mkv")

      assert Parser.with_implied_season(parsed, 1).season == 2
    end

    test "a result that is not an episode is returned as it is" do
      movie = Parser.parse("/media/movies/Sample.Movie.2010.1080p.mkv")
      unknown = Parser.parse("[Group4] Sample Show! (BD 540p Hi10 FLAC) [Dual-Audio]")

      assert Parser.with_implied_season(movie, 1) == movie
      assert Parser.with_implied_season(unknown, 1) == unknown
    end
  end

  describe "parse/1 — season wording followed by an episode number" do
    test "the spaced dash form is one episode of the named season" do
      result = Parser.parse("[Group] Sample Show Season 2 - 05 [1080p][Multiple Subtitle][1A2B3C4D]")

      assert result.type == :tv
      assert result.title == "Sample Show"
      assert result.season == 2
      assert result.episode == 5
      assert result.episode_title == nil
    end

    test "the tight dash form" do
      result =
        Parser.parse("[Group] Sample Show Season 2-05 [1080p CR WEB-DL AVC AAC][MultiSub][1A2B3C4D]")

      assert %{type: :tv, title: "Sample Show", season: 2, episode: 5} = result
    end

    test "the dotted form" do
      for name <- [
            "[Group] Sample Show Season.3-12.[1080p][Multiple.Subtitle][1A2B3C4D]",
            "[Group].Sample.Show.Season.3-12.[1080p.CR.WEB-DL.AVC.AAC][MultiSub][1A2B3C4D]",
            "[Group].Sample.Show.Season.3-12.1080p.AV1.10Bit.OPUS.[Dual.Audio]"
          ] do
        assert %{type: :tv, title: "Sample Show", season: 3, episode: 12} = Parser.parse(name), name
      end
    end

    test "a version after the episode number" do
      result =
        Parser.parse("[Group] Sample Show Season 2-05v2 [1080p CR WEB-DL AVC AAC][MultiSub][1A2B3C4D]")

      assert %{type: :tv, season: 2, episode: 5} = result
    end

    test "an episode title after a second dash" do
      result =
        Parser.parse(
          "[Group].Sample.Show.Season.2-05-An.Episode.Title.1080p.AV1.10Bit.OPUS.[Dual.Audio]"
        )

      assert %{type: :tv, title: "Sample Show", season: 2, episode: 5} = result
      assert result.episode_title == "An Episode Title"
    end

    test "a file of that name in a season directory" do
      result =
        Parser.parse("/media/tv/Sample Show/Season 2/[Group] Sample Show Season 2 - 05 [1A2B3C4D].mkv")

      assert %{type: :tv, title: "Sample Show", season: 2, episode: 5} = result
    end

    test "a single digit after the dash is not an episode" do
      refute match?(
               %{type: :tv, episode: episode} when is_integer(episode),
               Parser.parse("Sample Show Season 1-3 1080p WEB-DL")
             )
    end

    test "season wording with no number after it names no episode" do
      assert Parser.parse("Sample Show Season 2 1080p WEB-DL").episode == nil
    end
  end
end
