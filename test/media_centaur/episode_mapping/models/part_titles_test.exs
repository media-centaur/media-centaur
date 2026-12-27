defmodule MediaCentaur.EpisodeMapping.Models.PartTitlesTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.{Artifact, SpineNode}
  alias MediaCentaur.EpisodeMapping.Models.PartTitles

  defp spine(titles) do
    for {title, index} <- Enum.with_index(titles, 1),
        do: %SpineNode{season: 1, episode: index, title: title, runtime_seconds: 1260}
  end

  defp file(episode, duration_seconds, attrs \\ []) do
    struct!(
      %Artifact{
        id: "file",
        claimed_season: 1,
        claimed_episode: episode,
        duration_seconds: duration_seconds
      },
      attrs
    )
  end

  defp positions(spine, file) do
    for interpretation <- PartTitles.propose(spine, [file]),
        placement <- interpretation.placements,
        do: {placement.season, placement.episode, placement.episode_count}
  end

  test "a file as long as both parts is placed on both, whichever part its name says" do
    spine = spine(["Alpha", "The Long Night (1)", "The Long Night (2)", "Delta"])

    assert positions(spine, file(2, 2537)) == [{1, 2, 2}]
    assert positions(spine, file(3, 2544)) == [{1, 2, 2}]
  end

  test "reads the ways a list marks parts" do
    for {first, second} <- [
          {"The Long Night Part 1", "The Long Night Part 2"},
          {"The Long Night, Part One", "The Long Night, Part Two"},
          {"The Long Night: Part I", "The Long Night: Part II"},
          {"The Long Night (Part 1)", "The Long Night (Part 2)"},
          {"The Long Night Pt. 1", "The Long Night Pt. 2"}
        ] do
      assert positions(spine([first, second]), file(1, 2520)) == [{1, 1, 2}], first
    end
  end

  test "takes as many parts as the file is long" do
    spine = spine(["Saga (1)", "Saga (2)", "Saga (3)"])

    assert positions(spine, file(1, 3780)) == [{1, 1, 3}]
    assert positions(spine, file(1, 2520)) == [{1, 1, 2}]
    assert positions(spine, file(2, 2520)) == [{1, 2, 2}]
    assert positions(spine, file(3, 2520)) == [{1, 2, 2}]
  end

  test "says nothing without parts, without a length, or for a file that fits its episode" do
    parts = spine(["The Long Night (1)", "The Long Night (2)"])

    assert positions(spine(["Alpha", "Beta"]), file(1, 2520)) == []
    assert positions(spine(["Alpha (1)", "Beta (2)"]), file(1, 2520)) == []
    assert positions(spine(["Area 51", "Area 52"]), file(1, 2520)) == []
    assert positions(parts, file(1, nil)) == []
    assert positions(parts, file(1, 1260)) == []
    assert positions(parts, file(1, 12_600)) == []
  end

  test "a name with no season is read on a one-season show" do
    spine = spine(["The Long Night (1)", "The Long Night (2)"])

    assert positions(spine, file(1, 2520, claimed_season: nil)) == [{1, 1, 2}]
    two_seasons = spine ++ [%SpineNode{season: 2, episode: 1}]
    assert positions(two_seasons, file(1, 2520, claimed_season: nil)) == []
  end
end
