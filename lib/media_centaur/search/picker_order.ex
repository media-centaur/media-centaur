defmodule MediaCentaur.Search.PickerOrder do
  @moduledoc """
  The order in which a **person** is shown releases to choose from
  (`Acquisition.PickList`, which builds the plan board's swap list and the
  decision card's, and lists releases that failed before after these).

      clean -> what it brings -> how little else -> resolution
            -> source ladder -> popularity

  So for a whole season a pack comes before its episodes and before the
  complete series, and for one episode the single comes before the pack.

  It differs from the automatic order (`Search.ReleasePreference`) on purpose.
  Flagged releases are listed, last, where an automatic grab never takes one;
  and the resolutions below the quality floor, which that order treats as
  equal, are told apart (ADR-061).

  Pure module — no I/O, no DB.
  """

  alias MediaCentaur.Search.{Assessment, Quality, ReleaseCoverage, ReleasePreference, SearchResult}

  @type key :: {boolean(), boolean(), integer(), integer(), integer(), integer(), integer()}

  @doc """
  The comparison key for one release and its assessment, lowest first.
  `wanted` are the `{season, episode}` pairs the choice is for.
  """
  @spec key(SearchResult.t(), Assessment.t(), [ReleaseCoverage.unit()], Quality.size_preference()) ::
          key()
  def key(%SearchResult{} = result, %Assessment{reasons: reasons, scope: scope}, wanted, size_preference) do
    {brings, breadth} = coverage(scope, wanted)

    {:red_flag in reasons, :numbering in reasons, -brings, breadth,
     -resolution_rank(Quality.display_label(result.title)),
     -Quality.source_rank(Quality.source(result.title), size_preference),
     -ReleasePreference.popularity(result)}
  end

  # A film, or a release judged against no show, is the one thing asked for.
  defp coverage(scope, _wanted) when scope in [nil, :movie], do: {1, 0}

  defp coverage(scope, wanted),
    do: {length(ReleaseCoverage.covered_units(scope, wanted)), ReleaseCoverage.breadth(scope)}

  defp resolution_rank("4K"), do: 5
  defp resolution_rank("1080p"), do: 4
  defp resolution_rank("720p"), do: 3
  defp resolution_rank("576p"), do: 2
  defp resolution_rank("480p"), do: 1
  defp resolution_rank("DVD"), do: 1
  defp resolution_rank(_no_signal), do: 0
end
