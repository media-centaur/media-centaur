defmodule MediaCentaur.EpisodeMapping.Models.GapFill do
  @moduledoc """
  The reliable floor: align the unplaced artifacts, in order, onto the
  contiguous **missing** spine nodes, in order — ignoring the artifacts'
  claimed numbering entirely (it's used only to sort the batch). Needs no
  metadata, so it always proposes when there's both a gap and a batch. Confidence is shaped by how the batch size
  fits the gap; the title/absolute models corroborate or correct it.

  **Season 0 (specials/OVAs) is excluded** — TMDB special ordering is
  unreliable, so ordinal fill would misplace; specials reconcile by title
  or land unplaced for manual assignment.
  """

  @behaviour MediaCentaur.EpisodeMapping.Model

  alias MediaCentaur.EpisodeMapping.{Artifact, Interpretation, Placement}

  # Provisional confidence bands (the campaign flags the auto/proposed
  # threshold as an open question — these are starting values, not final):
  # exact fit reads strongest, a partial fill is plausible, an overflow
  # (more files than the gap can hold) signals the alignment is probably
  # wrong.
  @exact 0.85
  @partial 0.7
  @overflow 0.4

  @impl true
  def propose(spine, artifacts) when is_list(spine) and is_list(artifacts) do
    # Season 0 (specials/OVAs) is excluded: TMDB special ordering is
    # unreliable, so ordinal fill would misplace. Specials reconcile by
    # title (`Models.TitleMatch`) or land unplaced for manual assignment.
    missing =
      spine
      |> Enum.filter(&(not &1.present? and &1.season != 0))
      |> Enum.sort_by(&{&1.season, &1.episode})

    # Order is gap-fill's only evidence; a file whose name numbers no
    # episode has none, so it is left to the models that read other claims.
    ordered =
      artifacts
      |> Enum.reject(&is_nil(&1.claimed_episode))
      |> Enum.sort_by(&{&1.claimed_season, &1.claimed_episode})

    case {missing, ordered} do
      {[], _} -> []
      {_, []} -> []
      {missing, ordered} -> ordered |> fill(missing) |> interpretation(missing, ordered)
    end
  end

  defp interpretation([], _missing, _ordered), do: []

  defp interpretation(placements, missing, ordered) do
    claimed = ordered |> Enum.map(&Artifact.episode_count/1) |> Enum.sum()

    [
      %Interpretation{
        model: :gap_fill,
        placements: placements,
        confidence: confidence(claimed, length(missing)),
        rationale: rationale(missing, placements)
      }
    ]
  end

  # Each file takes the next missing episodes, as many as its name says it
  # holds. A range the next ones cannot hold in a row is left unplaced.
  defp fill(ordered, missing) do
    {placements, _left} =
      Enum.flat_map_reduce(ordered, missing, fn artifact, left ->
        count = Artifact.episode_count(artifact)
        {taken, rest} = Enum.split(left, count)

        if run?(taken, count),
          do: {[Placement.new(artifact.id, {hd(taken).season, hd(taken).episode, count})], rest},
          else: {[], left}
      end)

    placements
  end

  defp run?([%{season: season, episode: first} | _] = taken, count),
    do: Enum.map(taken, &{&1.season, &1.episode}) == Placement.covered({season, first, count})

  defp run?([], _count), do: false

  # Both in episodes: what the files say they hold against what is missing.
  defp confidence(claimed, gap) when claimed == gap, do: @exact
  defp confidence(claimed, gap) when claimed < gap, do: @partial
  defp confidence(_claimed, _gap), do: @overflow

  defp rationale(missing, placements) do
    first = List.first(placements)
    last = List.last(placements)
    span = "E#{first.episode}–E#{last.episode + last.episode_count - 1}"
    placed = placements |> Enum.map(& &1.episode_count) |> Enum.sum()
    "Fills the missing #{span}, in order (#{placed} of #{length(missing)})."
  end
end
