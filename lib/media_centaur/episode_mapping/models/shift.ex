defmodule MediaCentaur.EpisodeMapping.Models.Shift do
  @moduledoc """
  Reads a season's files as one release whose numbering runs a fixed
  count ahead of or behind the spine, and places each file that count
  away from the episode its name claims.

  The case: a release whose source counts a special as episode 1. Every
  file then names the episode after its own, and the finale names an
  episode the season does not have. Each file on its own looks placed:
  the middle of the season has the right length for the wrong episode.
  Only the season read whole shows it.

  A shift is proposed for a season when all of these hold:

    * read as named, at least one file has a **problem**: its length
      contradicts its episode's runtime (`EpisodeMapping.Runtime`), or
      the season has no such episode;
    * read shifted, no file the shift places has a problem, and at least
      one file whose length contradicted the episode it names now fits
      the one it is moved to. A number past the end of the season is not
      enough on its own: files numbered on after the last episode are as
      likely specials as a shifted release;
    * no file is moved onto an episode the library already holds another
      file for;
    * a file the shift pushes off the season's list was itself a problem
      as named (the special). It is left unplaced: which special it is,
      a person says;
    * at least two files are placed. One file past the end of a season
      is a file the list has not caught up with, not a release.

  The last two conditions are what keep a new episode of an airing show
  from reading as a shift: nothing beside it has a problem, and the
  first episode would be pushed off the list without one.

  It reads every node of the season, held or not, and refuses only a
  move onto a held one. A file named for an episode range moves whole.
  Shifts of
  one and two are tried, the smaller first. A name with no season is
  read as the show's only regular season (`Parser.implied_season/1`).
  """

  @behaviour MediaCentaur.EpisodeMapping.Model

  alias MediaCentaur.EpisodeMapping.{Artifact, Interpretation, Placement, Runtime}
  alias MediaCentaur.Parser

  # Above gap-fill's ordinal guess, level with a title match: the whole
  # season's lengths agree on it.
  @confidence 0.9

  # How many episodes later (positive) or earlier (negative) than the
  # spine the release numbers its files.
  @shifts [1, -1, 2, -2]

  @impl true
  def propose(spine, artifacts) when is_list(spine) and is_list(artifacts) do
    season_count = spine |> Enum.reject(&(&1.season == 0)) |> Enum.uniq_by(& &1.season) |> length()
    implied = Parser.implied_season(season_count)

    artifacts
    |> Enum.reject(&is_nil(&1.claimed_episode))
    |> Enum.group_by(&(&1.claimed_season || implied))
    |> Enum.reject(fn {season, _files} -> is_nil(season) or season == 0 end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.flat_map(fn {season, files} -> propose_for_season(spine, season, files) end)
  end

  defp propose_for_season(spine, season, files) do
    nodes = for node <- spine, node.season == season, into: %{}, do: {node.episode, node}
    problems = files |> Enum.filter(&problem?(nodes, &1, 0)) |> MapSet.new(& &1.id)
    contradicted = files |> Enum.filter(&contradicted?(nodes, &1, 0)) |> MapSet.new(& &1.id)

    if MapSet.size(contradicted) == 0 do
      []
    else
      @shifts
      |> Enum.find_value(&shifted(nodes, season, files, {problems, contradicted}, &1))
      |> List.wrap()
    end
  end

  # The interpretation for one shift, or nil when it does not hold.
  defp shifted(nodes, season, files, {problems, contradicted}, shift) do
    {placed, off_list} = Enum.split_with(files, &listed(nodes, &1, shift))

    holds? =
      length(placed) >= 2 and
        not Enum.any?(placed, &problem?(nodes, &1, shift)) and
        not Enum.any?(placed, fn file -> nodes |> listed(file, shift) |> Enum.any?(& &1.present?) end) and
        Enum.any?(placed, &MapSet.member?(contradicted, &1.id)) and
        Enum.all?(off_list, &MapSet.member?(problems, &1.id))

    if holds? do
      %Interpretation{
        model: :shift,
        placements:
          for file <- Enum.sort_by(placed, & &1.claimed_episode) do
            Placement.new(file.id, position(season, file, shift))
          end,
        confidence: @confidence,
        rationale: rationale(length(placed), shift)
      }
    end
  end

  defp position(season, file, shift),
    do: {season, file.claimed_episode - shift, Artifact.episode_count(file)}

  # The nodes a shift puts a file on, nil when the season lacks one.
  defp listed(nodes, file, shift) do
    covered = for {_season, episode} <- Placement.covered(position(nil, file, shift)), do: nodes[episode]
    if Enum.all?(covered), do: covered
  end

  # A file has a problem at the node a shift puts it on when the season
  # has no such node, or its length contradicts the node's runtime.
  defp problem?(nodes, file, shift) do
    is_nil(listed(nodes, file, shift)) or contradicted?(nodes, file, shift)
  end

  # The file's length contradicts the runtime of the node a shift puts
  # it on. False when the season has no such node.
  defp contradicted?(nodes, file, shift) do
    case listed(nodes, file, shift) do
      nil ->
        false

      [%{season: season} | _] = covered ->
        runtime = Runtime.expected(covered, position(season, file, shift))
        Runtime.verdict(file.duration_seconds, runtime) == :contradicts
    end
  end

  defp rationale(count, shift) do
    direction = if shift > 0, do: "later", else: "earlier"

    "These #{count} files are numbered #{episodes(abs(shift))} #{direction} than the episode list."
  end

  defp episodes(1), do: "one episode"
  defp episodes(2), do: "two episodes"
end
