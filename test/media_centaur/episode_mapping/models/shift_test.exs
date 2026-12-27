defmodule MediaCentaur.EpisodeMapping.Models.ShiftTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.{Artifact, SpineNode}
  alias MediaCentaur.EpisodeMapping.Models.Shift

  # A 7-episode season: six 21-minute episodes and an 84-minute finale.
  defp spine do
    for episode <- 1..7 do
      runtime = if episode == 7, do: 5040, else: 1260
      %SpineNode{season: 1, episode: episode, runtime_seconds: runtime}
    end
  end

  defp file(episode, duration_seconds, season \\ 1) do
    %Artifact{
      id: "E#{episode}",
      claimed_season: season,
      claimed_episode: episode,
      duration_seconds: duration_seconds
    }
  end

  # The release counts a 42-minute special as episode 1, so each episode
  # is numbered one later than the spine and the finale claims episode 8.
  defp release_counting_a_special do
    [file(1, 2496)] ++ for(episode <- 2..7, do: file(episode, 1270)) ++ [file(8, 5050)]
  end

  defp targets(interpretation), do: Map.new(interpretation.placements, &{&1.artifact_id, &1.episode})

  describe "propose/2" do
    test "moves a release numbered one later than the spine back by one" do
      assert [interpretation] = Shift.propose(spine(), release_counting_a_special())

      assert interpretation.model == :shift

      assert targets(interpretation) ==
               %{"E2" => 1, "E3" => 2, "E4" => 3, "E5" => 4, "E6" => 5, "E7" => 6, "E8" => 7}

      assert interpretation.rationale ==
               "These 7 files are numbered one episode later than the episode list."
    end

    test "moves a file named for a range by the same count, range and all" do
      double = %{file(3, 2540) | claimed_last_episode: 4}
      files = Enum.reject(release_counting_a_special(), &(&1.id in ["E3", "E4"])) ++ [double]

      assert [interpretation] = Shift.propose(spine(), files)

      assert %{season: 1, episode: 2, episode_count: 2} =
               Enum.find(interpretation.placements, &(&1.artifact_id == "E3"))
    end

    test "leaves the file the shift pushes off the list unplaced" do
      assert [interpretation] = Shift.propose(spine(), release_counting_a_special())

      refute Map.has_key?(targets(interpretation), "E1")
    end

    test "moves a release numbered one earlier forward by one" do
      # The release starts at episode 0; its last file is the finale.
      files = for(episode <- 0..5, do: file(episode, 1270)) ++ [file(6, 5050)]

      assert [interpretation] = Shift.propose(spine(), files)
      assert targets(interpretation)["E6"] == 7
      assert interpretation.rationale =~ "numbered one episode earlier than the episode list"
    end

    test "proposes nothing for files that fit where their names put them" do
      files = for(episode <- 1..6, do: file(episode, 1270)) ++ [file(7, 5050)]

      assert Shift.propose(spine(), files) == []
    end

    test "proposes nothing for a new episode past the list beside files that fit" do
      # An airing show: the list has not caught up with episode 8.
      files = for(episode <- 1..6, do: file(episode, 1270)) ++ [file(7, 5050), file(8, 1270)]

      assert Shift.propose(spine(), files) == []
    end

    test "proposes nothing when the shifted reading has a contradiction of its own" do
      # A correctly numbered finale beside the shifted files: moved back by
      # one it would sit on a 21-minute episode.
      files = release_counting_a_special() ++ [%{file(7, 5050) | id: "other-E7"}]

      assert Shift.propose(spine(), files) == []
    end

    test "proposes nothing for files numbered past the end when no length says so" do
      # Specials numbered on after the last episode: 8 and 9 of 7.
      assert Shift.propose(spine(), [file(8, nil), file(9, nil)]) == []
      assert Shift.propose(spine(), [file(8, 1270), file(9, 1270)]) == []
    end

    test "proposes nothing when it would move a file onto an episode that has one" do
      held = Enum.map(spine(), &%{&1 | present?: &1.episode == 7})

      assert Shift.propose(held, release_counting_a_special()) == []
    end

    test "proposes nothing for one file" do
      assert Shift.propose(spine(), [file(8, 5050)]) == []
    end

    test "reads a name with no season as the show's only season" do
      files = Enum.map(release_counting_a_special(), &%{&1 | claimed_season: nil})

      assert [interpretation] = Shift.propose(spine(), files)
      assert targets(interpretation)["E8"] == 7
    end
  end
end
