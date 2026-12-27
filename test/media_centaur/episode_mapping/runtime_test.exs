defmodule MediaCentaur.EpisodeMapping.RuntimeTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.{Runtime, SpineNode}

  describe "verdict/2" do
    test "a file near the runtime says nothing" do
      assert Runtime.verdict(1250, 1260) == :silent
    end

    test "a file that runs 22 minutes in a 30-minute broadcast slot says nothing" do
      assert Runtime.verdict(1320, 1800) == :silent
    end

    test "a file twice the runtime contradicts" do
      assert Runtime.verdict(2496, 1260) == :contradicts
    end

    test "a file a quarter of the runtime contradicts" do
      assert Runtime.verdict(1276, 5040) == :contradicts
    end

    test "an unknown duration or runtime says nothing" do
      assert Runtime.verdict(nil, 1260) == :silent
      assert Runtime.verdict(1260, nil) == :silent
      assert Runtime.verdict(1260, 0) == :silent
    end
  end

  describe "expected/2" do
    setup do
      %{
        spine: [
          %SpineNode{season: 1, episode: 1, runtime_seconds: 1260},
          %SpineNode{season: 1, episode: 2, runtime_seconds: 1320},
          %SpineNode{season: 1, episode: 3, runtime_seconds: nil}
        ]
      }
    end

    test "one episode's runtime is its node's", %{spine: spine} do
      assert Runtime.expected(spine, {1, 2, 1}) == 1320
    end

    test "an episode range's is its nodes' together", %{spine: spine} do
      assert Runtime.expected(spine, {1, 1, 2}) == 2580
    end

    test "nothing to judge against when a covered node is missing or has no runtime", %{spine: spine} do
      assert Runtime.expected(spine, {1, 2, 2}) == nil
      assert Runtime.expected(spine, {1, 3, 2}) == nil
    end
  end
end
