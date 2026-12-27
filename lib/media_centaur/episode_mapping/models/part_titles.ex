defmodule MediaCentaur.EpisodeMapping.Models.PartTitles do
  @moduledoc """
  Places a file named for one part of a multi-part episode on all the
  parts it is long enough to hold.

  The case: TMDB lists a two-parter as two episodes, `The Long Night (1)`
  and `The Long Night (2)`, and the file is both in one, named for either.
  Its length contradicts the episode its name claims and fits the two
  together.

  A longer range is proposed only on both kinds of evidence:

    * the file's length contradicts the episode its name claims and fits
      the range (`EpisodeMapping.Runtime`);
    * the list gives the range's episodes one title, marked as parts in
      order: a number in brackets, or the word part (or pt.) and a number
      in digits, Roman numerals or words.

  Length alone names no range: a file twice an episode's length can start
  at that episode or end at it. Without part marks the file waits
  unplaced, and a person says which episodes it holds. Of several ranges
  that fit, the nearest in length is taken, then the one starting at the
  episode the name claims.

  A name that gives a range itself is read as written; this model leaves
  it alone.
  """

  @behaviour MediaCentaur.EpisodeMapping.Model

  alias MediaCentaur.EpisodeMapping.{Artifact, Interpretation, Placement, Runtime}
  alias MediaCentaur.Parser

  # A shared title and a length that agrees, level with a title match.
  @confidence 0.9

  @bracketed ~r/^(.+?)\s*\((\d{1,2})\)$/u
  @worded ~r/^(.+?)[\s,:(–-]+(?:part|pt\.?)\s*(\d{1,2}|one|two|three|four|five|i{1,3}|iv|v)\)?$/iu

  @numbers %{
    "one" => 1,
    "two" => 2,
    "three" => 3,
    "four" => 4,
    "five" => 5,
    "i" => 1,
    "ii" => 2,
    "iii" => 3,
    "iv" => 4,
    "v" => 5
  }

  @impl true
  def propose(spine, artifacts) when is_list(spine) and is_list(artifacts) do
    season_count = spine |> Enum.reject(&(&1.season == 0)) |> Enum.uniq_by(& &1.season) |> length()
    implied = Parser.implied_season(season_count)

    placements =
      for %{claimed_episode: episode, duration_seconds: duration} = artifact <- artifacts,
          is_integer(episode) and is_integer(duration),
          Artifact.episode_count(artifact) == 1,
          season = artifact.claimed_season || implied,
          position = parts(spine, season, episode, duration),
          do: Placement.new(artifact.id, position)

    if placements == [],
      do: [],
      else: [
        %Interpretation{
          model: :part_titles,
          placements: placements,
          confidence: @confidence,
          rationale: rationale(length(placements))
        }
      ]
  end

  defp parts(spine, season, episode, duration) do
    if contradicts?(spine, {season, episode, 1}, duration) do
      spine
      |> marked_run(season, episode)
      |> ranges_holding(season, episode)
      |> Enum.reject(&(is_nil(Runtime.expected(spine, &1)) or contradicts?(spine, &1, duration)))
      |> Enum.min_by(
        fn {_season, first, _count} = position ->
          {abs(Runtime.expected(spine, position) - duration), first != episode}
        end,
        fn -> nil end
      )
    end
  end

  defp contradicts?(spine, position, duration),
    do: Runtime.verdict(duration, Runtime.expected(spine, position)) == :contradicts

  # The numbers around `episode` whose titles are parts of the same one,
  # in order. Empty when its own title is not marked as a part.
  defp marked_run(spine, season, episode) do
    # A part's title and its number minus its episode number are the same
    # for every part of a run.
    keys =
      for %{season: ^season} = node <- spine,
          {title, number} <- [part(node.title)],
          into: %{},
          do: {node.episode, {title, number - node.episode}}

    case keys[episode] do
      nil -> []
      key -> walk(keys, key, episode, -1) ++ [episode] ++ Enum.reverse(walk(keys, key, episode, 1))
    end
  end

  # The episodes next to `episode` in one direction with the same key, the
  # farthest first.
  defp walk(keys, key, episode, step) do
    if keys[episode + step] == key,
      do: walk(keys, key, episode + step, step) ++ [episode + step],
      else: []
  end

  defp ranges_holding(run, season, episode) do
    for first <- run,
        last <- run,
        last > first and episode in first..last//1,
        do: {season, first, last - first + 1}
  end

  defp part(title) when is_binary(title) do
    case Regex.run(@bracketed, title) || Regex.run(@worded, title) do
      [_whole, name, number] -> {normalize(name), number(String.downcase(number))}
      nil -> nil
    end
  end

  defp part(_none), do: nil

  defp number(word), do: @numbers[word] || String.to_integer(word)

  defp normalize(name),
    do: name |> String.downcase() |> String.replace(~r/[^\p{L}\p{N}]+/u, " ") |> String.trim()

  defp rationale(1), do: "This file runs as long as the parts of one episode together."
  defp rationale(count), do: "#{count} files run as long as the parts of one episode together."
end
