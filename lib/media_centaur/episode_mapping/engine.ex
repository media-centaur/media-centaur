defmodule MediaCentaur.EpisodeMapping.Engine do
  @moduledoc """
  Runs the interpretation models over a show's spine + artifact batch and
  merges their proposals into a single `Resolution`. Pure — the caller assembles the spine (TMDB fetch + library
  present-set) and supplies any pinned overrides; the engine does no I/O.

  ## How it merges

  Every model proposes independently. The engine ranks interpretations by
  confidence (title-match's identity signal and a whole season's shift,
  0.9, outrank gap-fill's ordinal inference, 0.85) and builds a **recommended** mapping by letting
  the highest-confidence model that placed each artifact win — so title
  evidence corrects gap-fill's off-by-one, and gap-fill fills the artifacts
  no title covered. The raw per-model interpretations are kept as ranked
  `alternatives` for the review surface.

  ## What links without a person

  `place/3` is the one automatic rule, asked by import for each file as
  it arrives: the file links to the episode its name claims, or to every
  episode of the range it claims, when they are on the spine and no
  evidence contradicts it, and waits in the queue otherwise. Evidence that can contradict: the file's length
  against the episode's runtime (`EpisodeMapping.Runtime`), and an
  episode title in the name that identifies a different episode
  (`Models.TitleMatch`). `resolve/3` never links: a batch in the queue
  is a person's to confirm.

  The runtime veto applies to both. `resolve/3` drops every placement a
  file's length contradicts before it merges, so the queue never
  recommends the node that sent the file there. A placement that runs past
  the end of a season's list is dropped the same way.

  Pinned placements are honored: their nodes are marked taken and their
  artifacts are withheld from the models, so proposals form *around* the
  pin rather than overturning it.
  """

  alias MediaCentaur.EpisodeMapping.{Artifact, Interpretation, Placement, Resolution, Runtime, SpineNode}
  alias MediaCentaur.Parser
  alias MediaCentaur.EpisodeMapping.Models.{GapFill, PartTitles, Shift, TitleMatch, YearMatch}

  @default_models [TitleMatch, YearMatch, PartTitles, Shift, GapFill]

  @spec resolve([SpineNode.t()], [Artifact.t()], keyword()) :: Resolution.t()
  def resolve(spine, artifacts, opts \\ []) when is_list(spine) and is_list(artifacts) do
    models = Keyword.get(opts, :models, @default_models)
    pinned = Keyword.get(opts, :pinned, [])

    {spine_for_models, artifacts_for_models} = withhold_pinned(spine, artifacts, pinned)

    interpretations =
      models
      |> Enum.flat_map(& &1.propose(spine_for_models, artifacts_for_models))
      |> Enum.flat_map(&without_contradicted(&1, spine_for_models, artifacts_for_models))
      |> Enum.sort_by(& &1.confidence, :desc)

    recommended = merge(interpretations, artifacts_for_models)

    %Resolution{
      recommended: recommended,
      alternatives: interpretations,
      pinned: pinned,
      unplaced: unplaced(recommended, artifacts_for_models)
    }
  end

  @typedoc """
  Why a file waits instead of linking: its name gives no episode, or no
  season on a show with several; the spine has no such season, or no
  such episode in it (with the season's episode count); its duration
  contradicts the episode's runtime (both in seconds); or its title names
  another episode.
  """
  @type reason ::
          :no_episode
          | :no_season
          | {:season_not_listed, integer()}
          | {:episode_not_listed, integer(), integer(), non_neg_integer()}
          | {:runtime, integer(), integer()}
          | {:title, integer(), integer()}

  @doc """
  Decides one file against the spine: `{:link, position}`
  (`t:Placement.position/0`) or `{:queue, reason}`. A name that gives an
  episode range is linked to the whole range or not at all.

  `spine` holds at least the season the name claims; `[]` means TMDB
  lists no such season. `:unknown` means the list could not be read, and
  the file links on its name: there is nothing to judge it against.
  `season_count` is the show's count of regular seasons, for a name that
  states none (`Parser.implied_season/1`).
  """
  @spec place([SpineNode.t()] | :unknown, Artifact.t(), integer() | nil) ::
          {:link, Placement.position()} | {:queue, reason()}
  def place(_spine, %Artifact{claimed_episode: nil}, _season_count), do: {:queue, :no_episode}

  def place(spine, %Artifact{} = artifact, season_count) do
    case artifact.claimed_season || Parser.implied_season(season_count) do
      nil ->
        {:queue, :no_season}

      season ->
        place_at(spine, artifact, {season, artifact.claimed_episode, Artifact.episode_count(artifact)})
    end
  end

  @doc """
  The ids of the linked files a re-judging pass flags: each artifact is
  a file linked to the episode its name claims, and is flagged when that
  link does not hold up. Either its own evidence contradicts it (its
  length, its title, or a season that has no such episode), or the
  season read whole is a shifted release (`Models.Shift`) that moves it.

  `spine` holds the seasons that could be read; a file of a season that
  is not there is not judged. Artifacts that are not linked may be
  passed with the linked ones: a file waiting past the end of a season
  is evidence of a shift for the files beside it. The caller keeps the
  ids it asked about.
  """
  @spec flagged([SpineNode.t()], [Artifact.t()], integer() | nil) :: MapSet.t(String.t())
  def flagged(spine, artifacts, season_count) do
    contradicted =
      for artifact <- artifacts,
          {:queue, reason} <- [place(spine, artifact, season_count)],
          elem_kind(reason) in [:runtime, :title, :episode_not_listed],
          do: artifact.id

    shifted =
      for interpretation <- Shift.propose(spine, artifacts),
          placement <- interpretation.placements,
          do: placement.artifact_id

    MapSet.new(contradicted ++ shifted)
  end

  defp elem_kind(reason) when is_tuple(reason), do: elem(reason, 0)
  defp elem_kind(reason), do: reason

  defp place_at(:unknown, _artifact, position), do: {:link, position}

  defp place_at(spine, artifact, {season, _first, _count} = position) do
    listed = for %{season: ^season, episode: episode} <- spine, do: {season, episode}

    case Enum.find(Placement.covered(position), &(&1 not in listed)) do
      nil -> judge(spine, artifact, position)
      _missing when listed == [] -> {:queue, {:season_not_listed, season}}
      {_season, missing} -> {:queue, {:episode_not_listed, season, missing, length(listed)}}
    end
  end

  defp judge(spine, artifact, position) do
    cond do
      contradicted?(spine, artifact, position) ->
        {:queue, {:runtime, artifact.duration_seconds, Runtime.expected(spine, position)}}

      other = titled_elsewhere(spine, artifact, position) ->
        {:queue, {:title, other.season, other.episode}}

      true ->
        {:link, position}
    end
  end

  defp contradicted?(spine, artifact, position),
    do: Runtime.verdict(artifact.duration_seconds, Runtime.expected(spine, position)) == :contradicts

  # Where the file's title puts it, when that is not the claimed position.
  defp titled_elsewhere(spine, artifact, position) do
    with [%Interpretation{placements: [placement]}] <- TitleMatch.propose(spine, [artifact]),
         true <- Placement.position(placement) != position do
      placement
    else
      _same_or_no_title -> nil
    end
  end

  # An interpretation without the placements a file's length contradicts
  # or that run past the list; none at all when nothing is left of it.
  defp without_contradicted(interpretation, spine, artifacts) do
    artifact_by_id = Map.new(artifacts, &{&1.id, &1})

    kept =
      Enum.reject(interpretation.placements, fn placement ->
        position = Placement.position(placement)

        is_nil(Placement.nodes(spine, position)) or
          contradicted?(spine, artifact_by_id[placement.artifact_id], position)
      end)

    case kept do
      [] -> []
      kept -> [%{interpretation | placements: kept}]
    end
  end

  # Mark pinned nodes present (so models never reuse them) and drop pinned
  # artifacts from the batch (their placement is already decided).
  defp withhold_pinned(spine, artifacts, pinned) do
    pinned_nodes = pinned |> Enum.flat_map(&Placement.covered(Placement.position(&1))) |> MapSet.new()
    pinned_ids = MapSet.new(pinned, & &1.artifact_id)

    spine =
      Enum.map(spine, fn node ->
        if MapSet.member?(pinned_nodes, {node.season, node.episode}),
          do: %{node | present?: true},
          else: node
      end)

    {spine, Enum.reject(artifacts, &MapSet.member?(pinned_ids, &1.id))}
  end

  defp merge([], _artifacts), do: nil

  defp merge(interpretations, artifacts) do
    placements =
      Enum.flat_map(artifacts, fn artifact ->
        # interpretations are ranked desc, so the first that placed this
        # artifact is the highest-confidence model's choice.
        case Enum.find_value(interpretations, &find_placement(&1, artifact.id)) do
          nil -> []
          placement -> [placement]
        end
      end)

    case placements do
      [] ->
        nil

      placements ->
        %Interpretation{
          model: :recommended,
          placements: placements,
          confidence: recommended_confidence(interpretations, placements),
          rationale: recommended_rationale(interpretations, placements)
        }
    end
  end

  defp find_placement(interpretation, artifact_id) do
    Enum.find(interpretation.placements, &(&1.artifact_id == artifact_id))
  end

  defp recommended_confidence(interpretations, placements) do
    interpretations
    |> contributing(placements)
    |> Enum.map(& &1.confidence)
    |> Enum.max()
  end

  defp recommended_rationale(interpretations, placements) do
    models =
      interpretations
      |> contributing(placements)
      |> Enum.map_join(" + ", &to_string(&1.model))

    "Recommended mapping of #{length(placements)} file(s) (#{models})."
  end

  # Interpretations that supplied at least one of the recommended placements.
  defp contributing(interpretations, placements) do
    chosen = MapSet.new(placements, &placement_key/1)

    Enum.filter(interpretations, fn i ->
      Enum.any?(i.placements, &MapSet.member?(chosen, placement_key(&1)))
    end)
  end

  defp unplaced(nil, artifacts), do: Enum.map(artifacts, & &1.id)

  defp unplaced(recommended, artifacts) do
    placed = MapSet.new(recommended.placements, & &1.artifact_id)

    artifacts
    |> Enum.map(& &1.id)
    |> Enum.reject(&MapSet.member?(placed, &1))
  end

  defp placement_key(placement), do: {placement.artifact_id, Placement.position(placement)}
end
