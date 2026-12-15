defmodule MediaCentaur.EpisodeMapping.RuntimeTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.EpisodeMapping.Runtime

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
end
