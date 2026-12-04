defmodule MediaCentaur.Search.QualityTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Search.Quality

  describe "parse/1" do
    test "detects 2160p marker" do
      title = "Sample.Movie.2023.2160p.UHD.BluRay.REMUX.HDR10.HEVC.TrueHD.7.1.Atmos-FGT"
      assert Quality.parse(title) == :uhd_4k
    end

    test "detects 4K marker" do
      title = "Sample.Movie.2024.4K.BluRay.REMUX.HDR10.HEVC.TrueHD"
      assert Quality.parse(title) == :uhd_4k
    end

    test "detects UHD marker without resolution number" do
      title = "Other.Sample.Movie.2022.UHD.BluRay.TrueHD.Atmos.7.1-FGT"
      assert Quality.parse(title) == :uhd_4k
    end

    test "detects 2160p case-insensitively" do
      title = "Some.Movie.2023.2160P.WEB-DL"
      assert Quality.parse(title) == :uhd_4k
    end

    test "detects 1080p marker" do
      title = "Sample.Movie.2023.1080p.BluRay.x264-SPARKS"
      assert Quality.parse(title) == :hd_1080p
    end

    test "detects 1080p WEB-DL release" do
      title = "Sample.Movie.2024.1080p.WEB-DL.DDP5.1.H264-NTG"
      assert Quality.parse(title) == :hd_1080p
    end

    test "detects 1080p case-insensitively" do
      title = "Some.Show.S01E01.1080P.HDTV"
      assert Quality.parse(title) == :hd_1080p
    end

    test "returns nil for 720p" do
      title = "Sample.Movie.2023.720p.BluRay.x264-GROUP"
      assert Quality.parse(title) == nil
    end

    test "returns nil for 480p SD release" do
      title = "Some.Old.Movie.1999.480p.DVDRip.XviD"
      assert Quality.parse(title) == nil
    end

    test "returns nil when no resolution marker present" do
      title = "Some.Movie.BluRay.x264-GROUP"
      assert Quality.parse(title) == nil
    end
  end

  describe "rank/1" do
    test "4K ranks higher than 1080p" do
      assert Quality.rank(:uhd_4k) > Quality.rank(:hd_1080p)
    end

    test "nil (unknown) has lowest rank" do
      assert Quality.rank(nil) == 0
    end

    test "1080p has positive rank" do
      assert Quality.rank(:hd_1080p) > 0
    end

    test "4K has highest rank" do
      assert Quality.rank(:uhd_4k) > Quality.rank(:hd_1080p)
    end
  end

  describe "acceptable?/1" do
    test "4K is acceptable" do
      assert Quality.acceptable?(:uhd_4k)
    end

    test "1080p is acceptable" do
      assert Quality.acceptable?(:hd_1080p)
    end

    test "nil (unknown/lower quality) is not acceptable" do
      refute Quality.acceptable?(nil)
    end
  end

  describe "acceptable?/3 — bounded" do
    test "1080p is acceptable when bounds are 1080p..4K" do
      assert Quality.acceptable?(:hd_1080p, "hd_1080p", "uhd_4k")
    end

    test "4K is acceptable when bounds are 1080p..4K" do
      assert Quality.acceptable?(:uhd_4k, "hd_1080p", "uhd_4k")
    end

    test "1080p is NOT acceptable when min is 4K (4K-only)" do
      refute Quality.acceptable?(:hd_1080p, "uhd_4k", "uhd_4k")
    end

    test "4K is NOT acceptable when max is 1080p (1080p-only)" do
      refute Quality.acceptable?(:uhd_4k, "hd_1080p", "hd_1080p")
    end

    test "nil quality is never acceptable (unknown tier)" do
      refute Quality.acceptable?(nil, "hd_1080p", "uhd_4k")
    end
  end

  describe "display_label/1 — presentation-only parse from the release title" do
    test "labels the ranked tiers like label/1" do
      assert Quality.display_label("Sample.Movie.2023.2160p.UHD.BluRay.REMUX") == "4K"
      assert Quality.display_label("Sample.Movie.2023.1080p.BluRay.x264-GROUP") == "1080p"
    end

    test "labels lower resolutions the ladder does not rank" do
      assert Quality.display_label("Sample.Movie.2005.720p.WEBRip.x264") == "720p"
      assert Quality.display_label("Sample.Show.S01E01.576p.DVDRip") == "576p"
      assert Quality.display_label("Some.Old.Movie.1999.480p.DVDRip.XviD") == "480p"
    end

    test "labels a DVD rip with no resolution token as DVD" do
      assert Quality.display_label("Sample.Movie.2005.DVDRip.x264-GROUP") == "DVD"
    end

    test "a resolution token wins over the DVD source token" do
      assert Quality.display_label("Some.Old.Movie.1999.480p.DVDRip.XviD") == "480p"
    end

    test "returns nil when the title carries no quality signal" do
      assert Quality.display_label("Sample.Movie.2005.AMZN.WEB-DL.DDP2.0.H.264") == nil
    end
  end

  describe "source/1 — source classification from the release title" do
    test "remux — including when a bluray token co-occurs" do
      assert Quality.source("Sample.Movie.1998.BluRay.1080p.REMUX.VC-1.DTS-HD.MA.5.1-GRP") == :remux
      assert Quality.source("Sample.Movie.2023.2160p.UHD.BluRay.Remux.HDR10-GRP") == :remux
    end

    test "web-dl variants" do
      assert Quality.source("Sample.Movie.1998.1080p.NF.WEB-DL.DDP.5.1.H.264-GRP") == :web_dl
      assert Quality.source("Sample.Movie.2024.1080p.AMZN.WEBDL.DDP5.1.H.264-GRP") == :web_dl
      assert Quality.source("Sample.Movie.2024.1080p.WEB.DL.H264-GRP") == :web_dl
    end

    test "bluray encode — bluray/blu-ray/bdrip/brrip without remux" do
      assert Quality.source("Sample.Movie.1998.1080p.BluRay.x265") == :bluray_encode
      assert Quality.source("Sample.Movie.1998.1080p.Blu-Ray.x264-GRP") == :bluray_encode
      assert Quality.source("Sample.Movie.1998.1080p.BDRip.x264-GRP") == :bluray_encode
      assert Quality.source("Sample.Movie.1998.1080p.BRRip.x264-GRP") == :bluray_encode
    end

    test "webrip" do
      assert Quality.source("Sample.Movie.2005.1080p.WEBRip.x264") == :webrip
      assert Quality.source("Sample.Movie.2005.1080p.WEB-Rip.x264") == :webrip
    end

    test "hdtv" do
      assert Quality.source("Sample.Show.S01E01.1080p.HDTV.x264-GRP") == :hdtv
    end

    test "unknown — no source token; bare WEB is deliberately unclassified" do
      assert Quality.source("Sample.Movie.1998.1080p.x264-GRP") == :unknown
      assert Quality.source("Sample.Movie.2020.1080p.WEB.H264-GRP") == :unknown
    end

    test "a title word containing 'web' does not read as a web source" do
      assert Quality.source("Sample.Web.2006.1080p.BluRay.x264-GRP") == :bluray_encode
    end
  end

  describe "source_rank/2 — fixed ladders selected by size preference" do
    test "fidelity: remux > web-dl > bluray encode > webrip/hdtv > unknown" do
      ranks =
        for source <- [:remux, :web_dl, :bluray_encode, :webrip, :unknown],
            do: Quality.source_rank(source, "fidelity")

      assert ranks == Enum.sort(ranks, :desc)
      assert Quality.source_rank(:hdtv, "fidelity") == Quality.source_rank(:webrip, "fidelity")
    end

    test "space: bluray encode > web-dl > webrip/hdtv > remux > unknown" do
      ranks =
        for source <- [:bluray_encode, :web_dl, :webrip, :remux, :unknown],
            do: Quality.source_rank(source, "space")

      assert ranks == Enum.sort(ranks, :desc)
      assert Quality.source_rank(:hdtv, "space") == Quality.source_rank(:webrip, "space")
    end

    test "space keeps remux rankable — above unknown, never excluded" do
      assert Quality.source_rank(:remux, "space") > Quality.source_rank(:unknown, "space")
    end
  end

  describe "source_label/1 — presentation-only source from the release title" do
    test "labels each classified source" do
      assert Quality.source_label("Sample.Movie.1998.BluRay.1080p.REMUX.VC-1-GRP") == "Remux"
      assert Quality.source_label("Sample.Movie.1998.1080p.NF.WEB-DL.DDP.5.1-GRP") == "WEB-DL"
      assert Quality.source_label("Sample.Movie.1998.1080p.BluRay.x265") == "BluRay"
      assert Quality.source_label("Sample.Movie.2005.1080p.WEBRip.x264") == "WEBRip"
      assert Quality.source_label("Sample.Show.S01E01.1080p.HDTV.x264-GRP") == "HDTV"
    end

    test "returns nil when the title carries no source signal" do
      assert Quality.source_label("Sample.Movie.1998.1080p.x264-GRP") == nil
    end
  end

  describe "label/1" do
    test "returns human-readable label for 4K" do
      assert Quality.label(:uhd_4k) == "4K"
    end

    test "returns human-readable label for 1080p" do
      assert Quality.label(:hd_1080p) == "1080p"
    end

    test "returns unknown for nil" do
      assert Quality.label(nil) == "Unknown"
    end
  end

  describe "acceptable?/3 — the \"any\" minimum (best available)" do
    test "an unranked (below-1080p) release passes when the minimum is any" do
      assert Quality.acceptable?(nil, "any", "uhd_4k")
    end

    test "ranked releases still pass under an any minimum" do
      assert Quality.acceptable?(:hd_1080p, "any", "uhd_4k")
      assert Quality.acceptable?(:uhd_4k, "any", "uhd_4k")
    end

    test "the maximum still caps under an any minimum" do
      refute Quality.acceptable?(:uhd_4k, "any", "hd_1080p")
    end

    test "an unranked release stays unacceptable under a ranked minimum" do
      refute Quality.acceptable?(nil, "hd_1080p", "uhd_4k")
    end
  end

  describe "dvdrip source tier (plan-board-diagnosis campaign)" do
    test "dvd rips classify as their own source" do
      assert Quality.source("Sample.Show.S01E09.DVDRip.AAC.x264-GROUP") == :dvdrip
      assert Quality.source("Sample.Show.S01E09.DVD-Rip.x264") == :dvdrip
    end

    test "a disc encode outranks broadcast and web rips on the fidelity ladder" do
      assert Quality.source_rank(:dvdrip, "fidelity") > Quality.source_rank(:hdtv, "fidelity")
      assert Quality.source_rank(:dvdrip, "fidelity") > Quality.source_rank(:webrip, "fidelity")
      assert Quality.source_rank(:dvdrip, "fidelity") > Quality.source_rank(:unknown, "fidelity")
      assert Quality.source_rank(:remux, "fidelity") > Quality.source_rank(:dvdrip, "fidelity")
    end

    test "the space ladder ranks dvdrip with the disc encodes" do
      assert Quality.source_rank(:dvdrip, "space") == Quality.source_rank(:bluray_encode, "space")
    end

    test "bluray tokens still win over the dvd classification when both appear" do
      assert Quality.source("Sample.Movie.BluRay.DVDRip.x264") == :bluray_encode
    end

    test "dvd rips get no second label — the quality chip already reads DVD" do
      assert Quality.source_label("Sample.Show.S01E09.DVDRip.x264") == nil
    end
  end

  describe "pre-release sources — cam, telesync, telecine, screener" do
    # A cinema recording or pre-retail copy carries a resolution token
    # it does not deliver ("CAM-Rip ... 1080p"). It parses to its own
    # tier, never acceptable to an automated grab — not even under a
    # title's "any" minimum.

    @pre_release_titles [
      "Sample.Movie.2026.CAM-Rip-GROUP.1080p-Korean",
      "Sample.Movie.2026.1080p.HDCAM.x264-GROUP",
      "Sample.Movie.2026.HD-CAM.x264",
      "Sample Movie 2026 CAMRip 720p",
      "Sample.Movie.2026.1080p.TS.x264-GROUP",
      "Sample.Movie.2026.HDTS.1080p",
      "Sample.Movie.2026.HD-TS.x264",
      "Sample.Movie.2026.TELESYNC.1080p",
      "Sample.Movie.2026.1080p.TC.x264",
      "Sample.Movie.2026.HDTC.x264",
      "Sample.Movie.2026.TELECINE.x264",
      "Sample.Movie.2026.DVDSCR.x264",
      "Sample.Movie.2026.1080p.SCR.x264",
      "Sample.Movie.2026.SCREENER.1080p",
      "Sample.Movie.2026.PDVD.x264",
      "Sample.Movie.2026.PreDVD.x264",
      "Sample.Movie.2026.2160p.WORKPRINT.x265",
      "Sample Movie (2026) [CAM]"
    ]

    test "a pre-release source outranks any resolution token" do
      for title <- @pre_release_titles do
        assert Quality.parse(title) == :pre_release, title
      end
    end

    test "is never acceptable, under any bounds" do
      refute Quality.acceptable?(:pre_release)
      refute Quality.acceptable?(:pre_release, "hd_1080p", "uhd_4k")
      refute Quality.acceptable?(:pre_release, "any", "uhd_4k")
    end

    test "ranks with the unranked tier, below the floor" do
      assert Quality.rank(:pre_release) == 0
      assert Quality.rank(:pre_release) < Quality.label_rank("hd_1080p")
    end

    test "labels name the copy for what it is" do
      assert Quality.label(:pre_release) == "Cam"
      assert Quality.display_label("Sample.Movie.2026.CAM-Rip-GROUP.1080p-Korean") == "Cam"
      assert Quality.display_label("Sample.Movie.2026.HDTS.1080p") == "Telesync"
      assert Quality.display_label("Sample.Movie.2026.HDTC.x264") == "Telecine"
      assert Quality.display_label("Sample.Movie.2026.DVDSCR.x264") == "Screener"
      assert Quality.display_label("Sample.Movie.2026.2160p.WORKPRINT.x265") == "Workprint"
    end

    test "words that merely contain a pre-release token are not pre-release" do
      for title <- [
            "Sample.Camera.Movie.2026.1080p.WEB-DL.H.264",
            "Sample.Title.Dv.2026.1080p.BluRay.x264",
            "Sample.Movie.2026.1080p.WEB-DL.DDP5.1.H.264-TSX",
            "Sample.Scream.2026.1080p.BluRay.x264",
            "Sample.Movie.2026.1080p.BluRay.DTS-HD.MA.5.1.x264"
          ] do
        refute Quality.parse(title) == :pre_release, title
      end
    end
  end

  describe "a resolution written as width x height" do
    test "1920x1080 is 1080p" do
      title = "[Group2] Sample Show - 09 (BD 1920x1080 x.264 FLACx2)"

      assert Quality.parse(title) == :hd_1080p
      assert Quality.display_label(title) == "1080p"
    end

    test "3840x2160 is 4K" do
      title = "[Group2] Sample Show - 09 (BD 3840x2160 x265 FLAC)"

      assert Quality.parse(title) == :uhd_4k
      assert Quality.display_label(title) == "4K"
    end

    test "1280x720 is below the ladder and reads 720p" do
      title = "[Group2] Sample Show - 09 [BD 1280x720 x264 AAC]"

      assert Quality.parse(title) == nil
      assert Quality.display_label(title) == "720p"
    end
  end
end
