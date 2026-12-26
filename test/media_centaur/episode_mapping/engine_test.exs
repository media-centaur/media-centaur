defmodule MediaCentaur.EpisodeMapping.EngineTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.{Artifact, Engine, Placement, SpineNode}

  # Season 1 spine; each entry is `{title_or_nil}`. `present` leading episodes
  # are already placed (E1..present).
  defp titled_spine(titles, present) do
    titles
    |> Enum.with_index(1)
    |> Enum.map(fn {title, episode} ->
      %SpineNode{season: 1, episode: episode, title: title, present?: episode <= present}
    end)
  end

  defp artifact(claimed_episode, title) do
    %Artifact{
      id: "S02E#{claimed_episode}",
      claimed_season: 2,
      claimed_episode: claimed_episode,
      claimed_title: title
    }
  end

  defp targets(interpretation) do
    Map.new(interpretation.placements, &{&1.artifact_id, &1.episode})
  end

  describe "resolve/3" do
    test "two models corroborating an exact-fit batch agree on the recommendation" do
      spine = titled_spine(["A", "B", "C", "D"], 2)
      artifacts = [artifact(1, "C"), artifact(2, "D")]

      resolution = Engine.resolve(spine, artifacts)

      assert resolution.unplaced == []
      assert targets(resolution.recommended) == %{"S02E1" => 3, "S02E2" => 4}
    end

    test "title evidence disagreeing with gap-fill is proposed, and title-match wins the recommendation" do
      # Gap is E3..E6; gap-fill would head-fill (E3, E4), titles say (E4, E5).
      spine = titled_spine(["A", "B", "C", "D", "E", "F"], 2)
      artifacts = [artifact(1, "D"), artifact(2, "E")]

      resolution = Engine.resolve(spine, artifacts)

      assert targets(resolution.recommended) == %{"S02E1" => 4, "S02E2" => 5}
    end

    test "partial title coverage blends title-match with gap-fill and is not auto" do
      spine = titled_spine(["A", "B", "C", "D"], 1)
      # Gap E2..E4. Two files carry titles (B, C); the third does not.
      artifacts = [artifact(1, "B"), artifact(2, "C"), artifact(3, nil)]

      resolution = Engine.resolve(spine, artifacts)

      assert resolution.unplaced == []
      # B/C land by title; the untitled file falls to gap-fill's ordinal slot.
      assert targets(resolution.recommended) == %{"S02E1" => 2, "S02E2" => 3, "S02E3" => 4}
    end

    test "an overflow batch reports the unplaceable artifacts and is not auto" do
      spine = titled_spine(["A", "B", "C", "D"], 2)
      # Gap is E3..E4 (2 nodes); four untitled files arrive.
      artifacts = Enum.map(1..4, &artifact(&1, nil))

      resolution = Engine.resolve(spine, artifacts)

      assert resolution.unplaced == ["S02E3", "S02E4"]
      assert map_size(targets(resolution.recommended)) == 2
    end

    test "a single model (no corroboration) is proposed, never auto" do
      spine = titled_spine(["A", "B", "C", "D"], 2)
      artifacts = [artifact(1, nil), artifact(2, nil)]

      resolution = Engine.resolve(spine, artifacts)

      # Exact-fit gap-fill, but only one model spoke → proposed, not auto.
      assert targets(resolution.recommended) == %{"S02E1" => 3, "S02E2" => 4}
      assert Enum.map(resolution.alternatives, & &1.model) == [:gap_fill]
    end

    test "alternatives are the raw per-model interpretations, ranked by confidence" do
      spine = titled_spine(["A", "B", "C", "D"], 2)
      artifacts = [artifact(1, "C"), artifact(2, "D")]

      resolution = Engine.resolve(spine, artifacts)

      assert Enum.map(resolution.alternatives, & &1.model) == [:title_match, :gap_fill]
    end

    test "a pinned placement is honored and models re-propose around it" do
      spine = titled_spine([nil, nil, nil, nil, nil, nil], 2)
      pinned = [%Placement{artifact_id: "pin1", season: 1, episode: 4, episode_count: 1}]

      artifacts = [
        artifact(1, nil),
        artifact(2, nil),
        %Artifact{id: "pin1", claimed_season: 2, claimed_episode: 9, claimed_title: nil}
      ]

      resolution = Engine.resolve(spine, artifacts, pinned: pinned)

      assert resolution.pinned == pinned
      # E4 is taken by the pin; the gap is E3, E5, E6 — re-proposed around it.
      assert targets(resolution.recommended) == %{"S02E1" => 3, "S02E2" => 5}
      refute 4 in Map.values(targets(resolution.recommended))
    end

    test "an artifact no model can place is reported unplaced with no recommendation" do
      spine = titled_spine(["A", "B"], 2)

      resolution = Engine.resolve(spine, [artifact(1, "Nowhere")])

      assert resolution.recommended == nil
      assert resolution.unplaced == ["S02E1"]
    end

    test "a yearly special is recommended on the episode its year names, not on the gap" do
      spine = [
        %SpineNode{season: 1, episode: 21, title: "Sample Special 2024", present?: true},
        %SpineNode{season: 1, episode: 22, title: "Sample Special 2025", present?: false},
        %SpineNode{season: 1, episode: 23, title: "Sample Special 2026", present?: false}
      ]

      special = %Artifact{id: "special", claimed_year: 2025}

      resolution = Engine.resolve(spine, [special])

      assert targets(resolution.recommended) == %{"special" => 22}
    end

    test "an empty batch yields an empty resolution" do
      spine = titled_spine(["A", "B", "C"], 1)

      resolution = Engine.resolve(spine, [])

      assert resolution.recommended == nil
      assert resolution.alternatives == []
      assert resolution.unplaced == []
    end
  end

  describe "resolve/3 with durations" do
    test "a placement the file's length contradicts is not recommended" do
      spine = [
        %SpineNode{season: 1, episode: 1, runtime_seconds: 1260},
        %SpineNode{season: 1, episode: 2, runtime_seconds: 1260}
      ]

      long = %Artifact{id: "long", claimed_season: 1, claimed_episode: 1, duration_seconds: 2500}
      fits = %Artifact{id: "fits", claimed_season: 1, claimed_episode: 2, duration_seconds: 1250}

      resolution = Engine.resolve(spine, [long, fits])

      assert targets(resolution.recommended) == %{"fits" => 2}
      assert resolution.unplaced == ["long"]
    end
  end

  describe "resolve/3 with episode ranges" do
    test "a pinned range takes every episode it covers" do
      spine = titled_spine([nil, nil, nil, nil, nil, nil], 2)
      pinned = [%Placement{artifact_id: "pin1", season: 1, episode: 3, episode_count: 2}]

      resolution = Engine.resolve(spine, [artifact(1, nil), artifact(2, nil)], pinned: pinned)

      assert targets(resolution.recommended) == %{"S02E1" => 5, "S02E2" => 6}
    end

    test "a placement that would run past the list is not recommended" do
      spine = titled_spine(["A", "B"], 0)

      last =
        %Artifact{
          id: "x",
          claimed_season: 9,
          claimed_episode: 1,
          claimed_last_episode: 2,
          claimed_title: "B"
        }

      resolution = Engine.resolve(spine, [last])
      refute Enum.any?(resolution.alternatives, &(&1.model == :title_match))
    end
  end

  describe "place/3" do
    defp season(episodes) do
      for {episode, title, runtime} <- episodes do
        %SpineNode{season: 1, episode: episode, title: title, runtime_seconds: runtime}
      end
    end

    defp file(attrs), do: struct!(%Artifact{id: "file"}, attrs)

    setup do
      %{spine: season([{1, "First", 1260}, {2, "Second", 1260}, {3, "Finale", 5040}])}
    end

    test "links a file whose claimed episode is on the spine and nothing contradicts", %{spine: spine} do
      artifact = file(claimed_season: 1, claimed_episode: 2, duration_seconds: 1250)

      assert Engine.place(spine, artifact, 1) == {:link, {1, 2, 1}}
    end

    test "links on the name when the file has no duration or the episode no runtime", %{spine: spine} do
      assert Engine.place(spine, file(claimed_season: 1, claimed_episode: 2), 1) == {:link, {1, 2, 1}}

      no_runtime = season([{1, "First", nil}])
      artifact = file(claimed_season: 1, claimed_episode: 1, duration_seconds: 9000)
      assert Engine.place(no_runtime, artifact, 1) == {:link, {1, 1, 1}}
    end

    test "links an occupied episode's second file the same way", %{spine: spine} do
      occupied = Enum.map(spine, &%{&1 | present?: true})
      artifact = file(claimed_season: 1, claimed_episode: 2, duration_seconds: 1250)

      assert Engine.place(occupied, artifact, 1) == {:link, {1, 2, 1}}
    end

    test "queues a file whose length contradicts its claimed episode", %{spine: spine} do
      special = file(claimed_season: 1, claimed_episode: 1, duration_seconds: 2496)
      assert Engine.place(spine, special, 1) == {:queue, {:runtime, 2496, 1260}}

      short = file(claimed_season: 1, claimed_episode: 3, duration_seconds: 1276)
      assert Engine.place(spine, short, 1) == {:queue, {:runtime, 1276, 5040}}
    end

    test "a file whose name gives an episode range is judged against those episodes together", %{
      spine: spine
    } do
      double =
        file(claimed_season: 1, claimed_episode: 1, claimed_last_episode: 2, duration_seconds: 2496)

      assert Engine.place(spine, double, 1) == {:link, {1, 1, 2}}

      single_length =
        file(claimed_season: 1, claimed_episode: 1, claimed_last_episode: 2, duration_seconds: 1250)

      assert Engine.place(spine, single_length, 1) == {:queue, {:runtime, 1250, 2520}}
    end

    test "a range links whole or waits: every episode of it must be on the list", %{spine: spine} do
      past_the_end = file(claimed_season: 1, claimed_episode: 3, claimed_last_episode: 4)
      assert Engine.place(spine, past_the_end, 1) == {:queue, {:episode_not_listed, 1, 4, 3}}

      unknown = file(claimed_season: 1, claimed_episode: 5, claimed_last_episode: 7)
      assert Engine.place(:unknown, unknown, 1) == {:link, {1, 5, 3}}
    end

    test "the title of any episode in the range agrees with it", %{spine: spine} do
      range = [claimed_season: 1, claimed_episode: 1, claimed_last_episode: 2]

      assert Engine.place(spine, file(range ++ [claimed_title: "Second"]), 1) == {:link, {1, 1, 2}}
      assert Engine.place(spine, file(range ++ [claimed_title: "Finale"]), 1) == {:queue, {:title, 1, 3}}
    end

    test "queues a file whose title names a different episode", %{spine: spine} do
      artifact = file(claimed_season: 1, claimed_episode: 1, claimed_title: "Second")

      assert Engine.place(spine, artifact, 1) == {:queue, {:title, 1, 2}}
    end

    test "queues an episode number past the season's list", %{spine: spine} do
      artifact = file(claimed_season: 1, claimed_episode: 4)

      assert Engine.place(spine, artifact, 1) == {:queue, {:episode_not_listed, 1, 4, 3}}
    end

    test "queues a season the spine does not list", %{spine: spine} do
      artifact = file(claimed_season: 2, claimed_episode: 1)

      assert Engine.place(spine, artifact, 1) == {:queue, {:season_not_listed, 2}}
      assert Engine.place([], artifact, 1) == {:queue, {:season_not_listed, 2}}
    end

    test "a name with no season takes season 1 on a one-season show only", %{spine: spine} do
      artifact = file(claimed_episode: 2)

      assert Engine.place(spine, artifact, 1) == {:link, {1, 2, 1}}
      assert Engine.place(spine, artifact, 3) == {:queue, :no_season}
      assert Engine.place(spine, artifact, nil) == {:queue, :no_season}
    end

    test "queues a name with no episode number", %{spine: spine} do
      assert Engine.place(spine, file(claimed_season: 1), 1) == {:queue, :no_episode}
    end

    test "links on the name when the spine is unknown" do
      artifact = file(claimed_season: 1, claimed_episode: 9, duration_seconds: 10)

      assert Engine.place(:unknown, artifact, 1) == {:link, {1, 9, 1}}
    end
  end
end
