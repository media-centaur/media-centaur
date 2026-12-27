defmodule MediaCentaur.EpisodeMapping.Models.GapFillTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.{Artifact, SpineNode}
  alias MediaCentaur.EpisodeMapping.Models.GapFill

  # Synthetic spine: one TMDB season of `total` episodes, `present` of them
  # already placed (E1..present). Mirrors Sample Title Gm — canonical single season,
  # the tail missing — without using a real title.
  defp spine(total, present) do
    for episode <- 1..total do
      %SpineNode{season: 1, episode: episode, title: nil, present?: episode <= present}
    end
  end

  # Artifacts claim their own (untrusted) "Season 2" numbering — the whole
  # point is gap-fill ignores the claim except for ordering.
  defp cour_artifacts(count) do
    for n <- 1..count do
      %Artifact{id: "S02E#{n}", claimed_season: 2, claimed_episode: n, claimed_title: nil}
    end
  end

  describe "propose/2" do
    test "maps the batch onto the contiguous missing tail, ignoring the claimed numbering" do
      # 38-episode season, E1–28 present → gap is E29–38; 9 cour files.
      assert [interpretation] = GapFill.propose(spine(38, 28), cour_artifacts(9))

      targets = Enum.map(interpretation.placements, &{&1.artifact_id, &1.season, &1.episode})

      assert {"S02E1", 1, 29} in targets
      assert {"S02E9", 1, 37} in targets
      assert length(interpretation.placements) == 9
      # 9 files into a 10-gap → partial fill, not full confidence.
      assert interpretation.confidence < 1.0
      assert interpretation.rationale =~ "29"
    end

    test "a file named for a range takes as many missing episodes as it holds" do
      double = %Artifact{id: "double", claimed_season: 2, claimed_episode: 1, claimed_last_episode: 2}
      single = %Artifact{id: "single", claimed_season: 2, claimed_episode: 3}

      assert [interpretation] = GapFill.propose(spine(5, 2), [single, double])

      assert Enum.map(interpretation.placements, &{&1.artifact_id, &1.episode, &1.episode_count}) ==
               [{"double", 3, 2}, {"single", 5, 1}]

      # Two files, three episodes: the gap is filled exactly.
      assert interpretation.confidence == 0.85
      assert interpretation.rationale =~ "E3–E5"
    end

    test "a range that the gap cannot hold in a row is left unplaced" do
      gap = [%SpineNode{season: 1, episode: 3}, %SpineNode{season: 1, episode: 5}]
      double = %Artifact{id: "double", claimed_season: 2, claimed_episode: 1, claimed_last_episode: 2}
      single = %Artifact{id: "single", claimed_season: 2, claimed_episode: 3}

      assert [%{placements: [%{artifact_id: "single", episode: 3}]}] =
               GapFill.propose(gap, [double, single])
    end

    test "an exact count fill reads as higher confidence than a partial one" do
      [partial] = GapFill.propose(spine(38, 28), cour_artifacts(9))
      [exact] = GapFill.propose(spine(38, 28), cour_artifacts(10))

      assert exact.confidence > partial.confidence
      assert length(exact.placements) == 10
      assert Enum.any?(exact.placements, &(&1.season == 1 and &1.episode == 38))
    end

    test "more artifacts than the gap drops confidence (overflow signals a mismatch)" do
      [partial] = GapFill.propose(spine(38, 28), cour_artifacts(9))
      [overflow] = GapFill.propose(spine(38, 28), cour_artifacts(12))

      assert overflow.confidence < partial.confidence
    end

    # 2026-09-29: gap-fill's evidence is order, and a file whose name numbers
    # no episode has none. A yearly special would otherwise be placed on the
    # first missing episode of the series.
    test "leaves a file that numbers no episode to the other models" do
      unnumbered = %Artifact{
        id: "special",
        claimed_season: nil,
        claimed_episode: nil,
        claimed_year: 2025
      }

      assert [interpretation] = GapFill.propose(spine(38, 28), [unnumbered | cour_artifacts(2)])
      refute Enum.any?(interpretation.placements, &(&1.artifact_id == "special"))
      assert GapFill.propose(spine(38, 28), [unnumbered]) == []
    end

    test "no missing spine nodes yields no interpretation" do
      assert GapFill.propose(spine(38, 38), cour_artifacts(2)) == []
    end

    test "no artifacts yields no interpretation" do
      assert GapFill.propose(spine(38, 28), []) == []
    end

    test "refuses to fill season 0 — special ordering is unreliable for ordinal fill" do
      # A missing special (season 0) alongside a missing regular-season tail.
      # Gap-fill must ignore season 0 entirely and place onto season 1 only.
      spine =
        [%SpineNode{season: 0, episode: 1, title: nil, present?: false}] ++ spine(38, 28)

      assert [interpretation] = GapFill.propose(spine, cour_artifacts(2))

      assert Enum.all?(interpretation.placements, &(&1.season == 1))
      assert {1, 29} in Enum.map(interpretation.placements, &{&1.season, &1.episode})
    end

    test "a season-0-only gap yields no interpretation" do
      spine = [%SpineNode{season: 0, episode: 1, title: nil, present?: false}]

      assert GapFill.propose(spine, cour_artifacts(2)) == []
    end
  end
end
