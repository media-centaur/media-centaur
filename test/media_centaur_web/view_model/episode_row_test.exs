defmodule MediaCentaurWeb.ViewModel.EpisodeRowTest do
  use MediaCentaur.Case, async: true

  import MediaCentaur.TestFactory

  alias MediaCentaurWeb.ViewModel.EpisodeRow

  defp row(durations) do
    [first | later] =
      for {duration, number} <- Enum.with_index(durations, 6),
          do: build_episode(%{episode_number: number, duration_seconds: duration})

    %EpisodeRow.Library{
      episode: first,
      later_episodes: later,
      episode_count: length(durations),
      season_number: 6,
      is_resume_target: false
    }
  end

  describe "Library.duration_seconds/1" do
    test "is the length of every covered episode together" do
      assert EpisodeRow.Library.duration_seconds(row([1260])) == 1260
      assert EpisodeRow.Library.duration_seconds(row([1260, 1320])) == 2580
    end

    test "is unknown when one of them is" do
      assert EpisodeRow.Library.duration_seconds(row([1260, nil])) == nil
    end
  end
end
