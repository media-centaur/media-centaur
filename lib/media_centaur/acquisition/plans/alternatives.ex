defmodule MediaCentaur.Acquisition.Plans.Alternatives do
  @moduledoc """
  The swap picker (UIDR-014 follow-up) and the gap banner's evidence
  (UIDR-022): what else the search corpus holds for a plan unit, why
  the run rejected what it rejected, and the user's deliberate choice
  of one of those candidates. Reads the corpus, never the indexer,
  except `search/1`, which fills the corpus first.
  """

  alias MediaCentaur.Acquisition.AutoGrabSettings
  alias MediaCentaur.Acquisition.Corpus
  alias MediaCentaur.Acquisition.CoverageGuard
  alias MediaCentaur.Acquisition.PickList
  alias MediaCentaur.Acquisition.Pursuits.Units
  alias MediaCentaur.Acquisition.StoredFacts
  alias MediaCentaur.Acquisition.Plans
  alias MediaCentaur.Acquisition.Plans.{MatchCriteria, Plan, PlanUnit, SearchOrder}
  alias MediaCentaur.Acquisition.ViewModels.{GapEvidence, PlanBoard, Rejection}
  alias MediaCentaur.Repo
  alias MediaCentaur.Search.{Assessment, Quality, ReleaseCoverage}

  @doc """
  The choosable alternatives for one plan unit: the corpus candidates
  across the unit's search terms (zero indexer traffic), as
  `Acquisition.PickList` lists them. Hidden: the unit's current
  assignment and the releases a person removed from the plan. A release
  that failed before for the episode (`Units.failed_releases/3`) is
  listed last and marked.
  """
  @spec for_unit(Ecto.UUID.t()) ::
          {:ok, [PlanBoard.Alternative.t()]} | {:error, :not_found}
  def for_unit(plan_unit_id) do
    with {:ok, unit} <- Plans.fetch_unit(plan_unit_id),
         {:ok, plan} <- Plans.fetch(unit.plan_id) do
      failed_before = failed_before(plan, unit)

      # A unit's exclusions hold both what failed before and what a person
      # removed; only the second is hidden.
      hidden =
        unit.excluded_release_guids
        |> MapSet.new()
        |> MapSet.difference(failed_before)
        |> MapSet.union(MapSet.new(List.wrap(unit.assigned_guid)))

      %{offered: offered} =
        PickList.build(corpus_candidates(plan, unit), unit_criteria(plan, unit), swapped_with(unit),
          failed_before: failed_before,
          hidden: hidden,
          size_preference: AutoGrabSettings.load().size_preference
        )

      {:ok, Enum.map(offered, &alternative/1)}
    end
  end

  defp alternative(
         %PickList.Entry{result: result, assessment: %Assessment{scope: scope, reasons: reasons}} = entry
       ) do
    %PlanBoard.Alternative{
      guid: result.guid,
      title: result.title,
      scope_label: scope_display(scope),
      quality: Quality.display_label(result.title),
      seeders: result.seeders,
      size_bytes: result.size_bytes,
      reason: if(:numbering in reasons, do: Rejection.label(:numbering)),
      suspicious?: :red_flag in reasons,
      failed_before?: entry.failed_before?
    }
  end

  # The releases that did not work for this unit's episode or film in any
  # download of the title, read as the plan's door reads them.
  defp failed_before(%Plan{} = plan, %PlanUnit{} = unit) do
    plan.tmdb_id
    |> Units.failed_releases(plan.tmdb_type, open_want?: plan.origin == "tracking")
    |> Map.get({unit.season_number, unit.episode_number}, [])
    |> MapSet.new()
  end

  @doc """
  The swap picker's "find more" action: live-fills the corpus for the
  unit's search terms (consult-first — fresh terms cost nothing; terms
  the plan run never reached go to the indexer), then returns the
  refreshed alternatives. Individual search failures are skipped, not
  raised — the picker shows whatever the corpus knows. Blocking and
  potentially slow (live indexer fan-out per stale term) — UI callers
  run it via `start_async`.
  """
  @spec search(Ecto.UUID.t()) ::
          {:ok, [PlanBoard.Alternative.t()]} | {:error, :not_found}
  def search(plan_unit_id) do
    with {:ok, unit} <- Plans.fetch_unit(plan_unit_id),
         {:ok, plan} <- Plans.fetch(unit.plan_id) do
      opts = SearchOrder.search_opts(plan)

      plan
      |> unit_terms(unit)
      |> Enum.each(&Corpus.search(&1, opts))

      for_unit(plan_unit_id)
    end
  end

  @doc """
  The durable evidence behind the board's gap banner (UIDR-022),
  derived from the search corpus — never the transient activity
  ticker, so a re-opened board reads the same days later. Each raw
  candidate the run rejected carries the first gate it failed, in the
  run's gate order (`Search.Assessment`). Search
  terms without a corpus record (never searched, search failed, or
  pruned past retention) are absent from `searches`.
  """
  @spec gap_evidence(Plan.t()) :: GapEvidence.t()
  def gap_evidence(%Plan{} = plan) do
    gap_units =
      plan.id
      |> Plans.units_for()
      |> Enum.filter(&(&1.status == "unfound"))

    terms = evidence_terms(plan, gap_units)
    opts = SearchOrder.search_opts(plan)

    searches =
      for term <- terms,
          record = Corpus.record_for(term, opts),
          record != nil do
        %GapEvidence.Search{
          term: term,
          searched_at: record.searched_at,
          result_count: record.result_count
        }
      end

    raw =
      terms
      |> Enum.flat_map(&Corpus.candidates_for(&1, opts))
      |> Enum.uniq_by(& &1.guid)

    %GapEvidence{
      searches: searches,
      rejected: rejected_candidates(plan, gap_units, raw),
      raw_total: length(raw),
      checked_at: searches |> Enum.map(& &1.searched_at) |> Enum.max(DateTime, fn -> nil end)
    }
  end

  # The gap units' terms in the order the run searched them, so the
  # evidence reads the corpus the way it was filled.
  defp evidence_terms(%Plan{} = plan, gap_units) do
    wanted = Enum.map(gap_units, &{&1.season_number, &1.episode_number})
    plan |> MatchCriteria.from() |> SearchOrder.terms(wanted, fit_prefs(plan))
  end

  # One unit's terms in search order — the picker's term universe and
  # the corpus keys a chosen candidate is found under.
  defp unit_terms(%Plan{} = plan, %PlanUnit{} = unit),
    do: SearchOrder.terms_for_unit(plan, unit, fit_prefs(plan))

  defp fit_prefs(%Plan{} = plan),
    do: plan |> MatchCriteria.from() |> SearchOrder.fit_prefs(AutoGrabSettings.load())

  # Each raw candidate carries the FIRST gate it fails, mirroring the
  # run's order. A candidate failing no gate is one the planner had and
  # did not assign — below the floor, or a pack it only offers — the
  # below-floor banner's and the offer's territory, never listed here.
  #
  # A TV run judges a candidate against the show (any scope), then the
  # planner credits it with the wanted units its scope covers and the
  # coverage guard allows. So a release of the show is rejected here
  # when its scope covers no gap unit, or covers only gap units that
  # aired after it was posted.
  defp rejected_candidates(%Plan{tmdb_type: "tv"} = plan, gap_units, raw) do
    excluded = gap_units |> Enum.flat_map(& &1.excluded_release_guids) |> MapSet.new()
    criteria = plan |> MatchCriteria.from() |> StoredFacts.stamp()

    air_dates = air_dates(plan, gap_units)

    for result <- raw,
        reason = tv_gap_reason(result, criteria, excluded, gap_units, air_dates),
        reason != nil do
      rejected(result, reason)
    end
  end

  defp rejected_candidates(%Plan{tmdb_type: "movie"} = plan, gap_units, raw) do
    excluded = gap_units |> Enum.flat_map(& &1.excluded_release_guids) |> MapSet.new()
    criteria = plan |> MatchCriteria.from() |> StoredFacts.stamp()

    for result <- raw,
        reason = result |> Assessment.assess(criteria, excluded: excluded) |> Assessment.reason(),
        reason != nil do
      rejected(result, reason)
    end
  end

  defp tv_gap_reason(result, criteria, excluded, gap_units, air_dates) do
    case Assessment.assess(result, criteria, excluded: excluded, scope: :any) do
      %Assessment{reasons: [], scope: scope} ->
        covered =
          Enum.filter(gap_units, &ReleaseCoverage.covers?(scope, &1.season_number, &1.episode_number))

        cond do
          covered == [] -> :coverage
          Enum.any?(covered, &can_contain?(result.publish_date, &1, air_dates)) -> nil
          true -> :published_early
        end

      rejected ->
        Assessment.reason(rejected)
    end
  end

  defp rejected(result, reason) do
    %GapEvidence.Rejected{
      guid: result.guid,
      title: result.title,
      reason: reason,
      quality: Quality.display_label(result.title),
      seeders: result.seeders,
      size_bytes: result.size_bytes
    }
  end

  @doc """
  Deliberately assigns a corpus candidate the run rejected (UIDR-022) —
  the user's override for a matcher false-negative. Identity
  verification is intentionally skipped, and neither a red flag nor an
  earlier exclusion bars the pick: choosing from the rejected list IS
  the deliberate call. Movie plans only; only `ready` plans accept it.
  """
  @spec choose_rejected(Ecto.UUID.t(), String.t()) :: {:ok, Plan.t()} | {:error, term()}
  def choose_rejected(plan_unit_id, guid) when is_binary(guid) do
    with {:ok, unit} <- Plans.fetch_unit(plan_unit_id),
         {:ok, %Plan{} = plan} <- Plans.fetch(unit.plan_id),
         :ok <- rejected_choosable(plan) do
      case find_raw_candidate(plan, unit, guid) do
        nil ->
          {:error, :release_unavailable}

        {result, term} ->
          {:ok, _} =
            Repo.update(
              PlanUnit.assign_changeset(unit, %{
                assigned_guid: result.guid,
                assigned_title: result.title,
                assigned_term: term,
                assigned_quality: Quality.display_label(result.title),
                assigned_seeders: result.seeders,
                assigned_indexer_id: result.indexer_id,
                assigned_size_bytes: result.size_bytes,
                assigned_scope: nil
              })
            )

          Plans.broadcast_changed(plan)
          {:ok, plan}
      end
    end
  end

  defp rejected_choosable(%Plan{tmdb_type: "tv"}), do: {:error, :movie_only}
  defp rejected_choosable(%Plan{status: "ready"}), do: :ok
  defp rejected_choosable(%Plan{}), do: {:error, :not_ready}

  defp find_raw_candidate(plan, unit, guid) do
    opts = SearchOrder.search_opts(plan)

    plan
    |> unit_terms(unit)
    |> Enum.find_value(fn term ->
      term
      |> Corpus.candidates_for(opts)
      |> Enum.find(&(&1.guid == guid))
      |> case do
        nil -> nil
        result -> {result, term}
      end
    end)
  end

  @doc """
  Deliberately assigns a corpus candidate to a unit (the swap picker's
  choice). The candidate claims **every** non-excluded plan unit its
  scope covers — accounting stays per-unit total — and the plan
  broadcasts. Only `ready` plans accept choices.
  """
  @spec choose_release(Ecto.UUID.t(), String.t()) :: {:ok, Plan.t()} | {:error, term()}
  def choose_release(plan_unit_id, guid) when is_binary(guid) do
    with {:ok, unit} <- Plans.fetch_unit(plan_unit_id),
         {:ok, %Plan{status: "ready"} = plan} <- Plans.fetch(unit.plan_id),
         {:ok, {result, scope, term}} <- find_candidate(plan, unit, guid) do
      plan_units = Plans.units_for(plan.id)
      air_dates = air_dates(plan, plan_units)

      covered_units =
        Enum.filter(plan_units, fn candidate_unit ->
          candidate_unit.status != "excluded" and
            covers_unit?(plan, scope, candidate_unit, unit, result.publish_date, air_dates)
        end)

      attrs = %{
        assigned_guid: result.guid,
        assigned_title: result.title,
        assigned_term: term,
        assigned_quality: Quality.display_label(result.title),
        assigned_seeders: result.seeders,
        assigned_indexer_id: result.indexer_id,
        assigned_size_bytes: result.size_bytes,
        assigned_scope: scope_display(scope)
      }

      {:ok, _} =
        Repo.transaction(fn ->
          Enum.each(covered_units, fn covered ->
            {:ok, _} = Repo.update(PlanUnit.assign_changeset(covered, attrs))
          end)
        end)

      Plans.broadcast_changed(plan)
      {:ok, plan}
    else
      {:ok, %Plan{}} -> {:error, :not_ready}
      error -> error
    end
  end

  # The episodes a swap is for: those the unit's current release brings.
  defp swapped_with(%PlanUnit{assigned_guid: nil} = unit),
    do: [{unit.season_number, unit.episode_number}]

  defp swapped_with(%PlanUnit{assigned_guid: guid, plan_id: plan_id}) do
    for %{assigned_guid: ^guid} = unit <- Plans.units_for(plan_id),
        do: {unit.season_number, unit.episode_number}
  end

  # Every corpus candidate across the unit's terms, unjudged.
  defp corpus_candidates(plan, unit) do
    opts = SearchOrder.search_opts(plan)

    plan
    |> unit_terms(unit)
    |> Enum.flat_map(&Corpus.candidates_for(&1, opts))
    |> Enum.uniq_by(& &1.guid)
  end

  defp find_candidate(plan, unit, guid) do
    opts = SearchOrder.search_opts(plan)

    plan
    |> unit_terms(unit)
    |> Enum.find_value({:error, :release_unavailable}, fn term ->
      candidate =
        term
        |> Corpus.candidates_for(opts)
        |> Enum.find(&(&1.guid == guid))

      with %{} <- candidate,
           {:ok, %Assessment{scope: scope}} <- verify(plan, unit, candidate) do
        {:ok, {candidate, scope, term}}
      else
        _ -> nil
      end
    end)
  end

  # A release flagged as bait, or carrying another episode's title, stays
  # a candidate here: the picker shows it marked
  # rather than hiding it, and exclusions are the caller's to apply.
  defp verify(%Plan{} = plan, unit, result) do
    assessment = Assessment.assess(result, unit_criteria(plan, unit), scope: :covering)

    if Assessment.accepted?(assessment, ignoring: [:red_flag, :numbering]),
      do: {:ok, assessment},
      else: :no_match
  end

  # The episode's air date, or the film's first release, is stamped from
  # the stored title.
  defp unit_criteria(%Plan{} = plan, unit) do
    StoredFacts.stamp(%{
      MatchCriteria.from(plan)
      | season_number: unit.season_number,
        episode_number: unit.episode_number
    })
  end

  defp covers_unit?(
         %Plan{tmdb_type: "movie"},
         :movie,
         candidate_unit,
         chosen_unit,
         _publish_date,
         _air_dates
       ), do: candidate_unit.id == chosen_unit.id

  defp covers_unit?(_plan, scope, candidate_unit, _chosen_unit, publish_date, air_dates) do
    ReleaseCoverage.covers?(scope, candidate_unit.season_number, candidate_unit.episode_number) and
      can_contain?(publish_date, candidate_unit, air_dates)
  end

  # The units' air dates are the title's stored facts, never a plan's.
  defp air_dates(%Plan{tmdb_type: "tv", tmdb_id: tmdb_id}, units),
    do: StoredFacts.air_dates(tmdb_id, Enum.map(units, &{&1.season_number, &1.episode_number}))

  defp air_dates(%Plan{tmdb_type: "movie"}, _units), do: %{}

  defp can_contain?(publish_date, unit, air_dates) do
    CoverageGuard.can_contain?(
      publish_date,
      Map.get(air_dates, {unit.season_number, unit.episode_number})
    )
  end

  defp scope_display(:movie), do: nil
  defp scope_display(scope), do: ReleaseCoverage.scope_label(scope)
end
