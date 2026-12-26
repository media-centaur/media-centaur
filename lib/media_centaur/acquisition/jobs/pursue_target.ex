defmodule MediaCentaur.Acquisition.Jobs.PursueTarget do
  @moduledoc """
  Oban worker that searches for the next release of a unit whose release
  failed, or whose question a person withdrew. A pursuit's first release is
  the plan's (`Jobs.RunPlan`); every `seeking` target is a replacement.

  The search runs once and ends one of four ways:

      seeking ─► (an acceptable release not tried)   ─► grabbing (`Targets.choose/3`)
              ─► (a typed query with any result)     ─► the unit awaits a pick
              ─► (nothing, but a pack has the unit)  ─► the unit awaits a pick
              ─► (nothing)                           ─► failed; the unit gives up
              ─► (Prowlarr not configured)           ─► snoozed 1h, no request
              ─► (Prowlarr known down)               ─► held, no request
              ─► (Prowlarr error mid-search)         ─► snoozed at the cadence

  So a unit is given one release after another for as long as an acceptable
  one is left, and gives up when none is (`Commands.Exhaust`), with the
  search's verdict as the reason: nothing left untried, or only releases
  outside the quality bounds. It does not wait for new releases to be
  posted. Release tracking plans an open want again on its own schedule, and
  a person has Search again.

  ## What is left out

  Releases the unit tried, and those that did not work for its episode in
  any other pursuit of the title (`Units.excluded_releases/2`): the same
  reading the plan uses, so a second download of an episode does not start
  over on the releases that failed in the first.

  ## Recipes

  - **TMDB recipe** — results are judged by `Search.Assessment` and bounded
    by the pursuit's quality (`criteria`, else the Auto-grab settings).
    Among acceptable results `Search.ReleasePreference` orders.
  - **Prowlarr-query recipe** — the user typed the query they trust, so any
    non-empty result set goes to the decision card.

  ## Held work

  Before the search the worker asks `MediaCentaur.IntegrationAvailability`
  whether Prowlarr is up. A known-down Prowlarr holds the work — no request
  — and snoozes at `MediaCentaur.Search.ProbeJob.cadence_seconds/0`, so the
  pursuit resumes within a minute of recovery. An *unconfigured* Prowlarr is
  not an outage: nothing can change until Settings do, so that is a long
  snooze instead. The hand-off to the download client is the grab's to hold
  (`Jobs.GrabTarget`).

  ## Cancellation

  The worker reads its target row on every wake. Terminal-state targets
  cause an immediate `:ok` early-exit with no Prowlarr call. This is how
  `Targets.cancel_target/2` cuts a waiting job short — it flips the row, the
  next wake sees it.
  """
  # Unique among runs that have not started (ADR-077, rule 6): a second
  # request while one waits collapses into it, and the waiting run reads
  # the latest state when it starts. A finished or running job never
  # absorbs a new request — that would drop a decision made after it read.
  use Oban.Worker,
    queue: :acquisition,
    unique: [period: :infinity, keys: [:target_id], states: [:available, :scheduled, :retryable]]

  import Ecto.Query

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition.{
    AutoGrabSettings,
    CancelReasons,
    Corpus,
    Cours,
    StoredFacts,
    Target,
    Targets,
    TargetStatus
  }

  alias MediaCentaur.Acquisition.Pursuits.{Commands, Pursuit, Recipe, State, Unit, UnitState, Units}
  alias MediaCentaur.Acquisition.Readiness
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.Repo

  alias MediaCentaur.Search.{
    Assessment,
    Criteria,
    ProbeJob,
    QueryBuilder,
    ReleasePreference,
    SearchResult
  }

  # An unconfigured Prowlarr fails every request instantly; nothing to
  # do until Settings change. Not availability's business.
  @unconfigured_snooze_seconds 60 * 60
  @needs_decision_prompt "Pick a release."
  @pack_prompt "Only a pack has this episode. Picking it downloads the whole pack."

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"target_id" => target_id}}) do
    case load_target_with_pursuit(target_id) do
      {nil, _} ->
        {:ok, :not_found}

      {%Target{} = target, nil} ->
        Log.warning(:acquisition, "pursue_target: target #{target.id} has no pursuit; failing")
        {:ok, _failed} = Repo.update(Target.failed_changeset(target, CancelReasons.orphan_target()))
        {:ok, :no_pursuit}

      {%Target{} = target, %Pursuit{} = pursuit} ->
        dispatch(target, pursuit, covered_unit(target, pursuit))
    end
  end

  # Pursuit and unit state are checked before target status: the
  # aggregate is the authority. Never pursue on a terminal pursuit or a
  # terminal unit, even if the target row somehow survived as
  # `seeking`. Defense in depth — the terminal commands already cancel
  # in-flight targets, which the target-status guard below also
  # catches. This branch closes any remaining race window and any
  # future code path that creates a target on an already-closed goal.
  defp dispatch(%Target{} = target, %Pursuit{state: state} = pursuit, unit) do
    cond do
      State.terminal?(state) ->
        {:ok, :pursuit_terminal}

      match?(%Unit{}, unit) and UnitState.terminal?(unit.state) ->
        {:ok, :unit_terminal}

      TargetStatus.terminal?(target.status) ->
        {:ok, String.to_existing_atom(target.status)}

      true ->
        pursue(target, pursuit, unit)
    end
  end

  # One DB round-trip for both rows. Returns `{target_or_nil, pursuit_or_nil}`.
  defp load_target_with_pursuit(target_id) do
    query =
      from(t in Target,
        left_join: p in Pursuit,
        on: p.id == t.pursuit_id,
        where: t.id == ^target_id,
        select: {t, p}
      )

    case Repo.one(query) do
      nil -> {nil, nil}
      pair -> pair
    end
  end

  # The unit this target covers (exactly one until packs land —
  # ADR-055). Falls back to the pursuit's sole unit for legacy targets
  # without coverage rows.
  defp covered_unit(%Target{} = target, %Pursuit{} = pursuit) do
    case Units.covered_by(target.id) do
      [unit | _] -> unit
      [] -> Units.single!(pursuit.id)
    end
  end

  defp pursue(%Target{} = target, %Pursuit{} = pursuit, %Unit{} = unit) do
    cond do
      not Readiness.ready?() ->
        Log.info(
          :acquisition,
          "acquisition waiting — #{target.title} (downloads are off, or Prowlarr is not configured)"
        )

        {:snooze, @unconfigured_snooze_seconds}

      not IntegrationAvailability.up?(:prowlarr) ->
        # Held: no request. A Prowlarr hold is global — nothing about this
        # target says it — so there is nothing to record; a snooze is a
        # database write, free.
        Log.info(:acquisition, "acquisition held — #{target.title} (Prowlarr is unreachable)")
        {:snooze, ProbeJob.cadence_seconds()}

      true ->
        search_and_act(target, pursuit, unit)
    end
  end

  defp search_and_act(%Target{} = target, %Pursuit{} = pursuit, %Unit{} = unit) do
    Log.info(:acquisition, "acquisition search — #{target.title}")

    prefs = effective_prefs(pursuit)
    excluded = Units.excluded_releases(pursuit, unit)

    # Cour-aware: a unit in a later broadcast run searches run-shaped
    # queries (`Cours.with_run/2`), or a committed later-cour release
    # can't be re-found on retry.
    criteria =
      pursuit
      |> Recipe.for_unit(unit)
      |> Recipe.to_criteria()
      |> Cours.with_run(pursuit.tmdb_id)
      |> StoredFacts.stamp()

    case search_until_match(excluded, criteria, QueryBuilder.build(criteria), prefs) do
      {:ok, best} -> handle_found(target, unit, best)
      {:needs_decision, _results} -> handle_needs_decision(target, pursuit, unit)
      {:no_match, outcome} -> handle_no_results(target, pursuit, unit, criteria, excluded, outcome)
      {:error, reason} -> handle_prowlarr_error(target, reason)
    end
  end

  # Quality bounds live on the pursuit's `criteria` map, read as-is; a
  # `min_quality` there is the title's lower-quality acceptance (ADR-063
  # §2). Nothing else sets one — there is no patience window (UIDR-041
  # §6).
  defp effective_prefs(%Pursuit{} = pursuit) do
    settings = AutoGrabSettings.load()
    criteria = pursuit.criteria || %{}

    %{
      min_quality: Map.get(criteria, "min_quality") || AutoGrabSettings.floor(),
      max_quality: Map.get(criteria, "max_quality") || settings.default_max_quality,
      size_preference: settings.size_preference
    }
  end

  @outcome_rank %{
    "no_results" => 0,
    "no_title_match" => 1,
    "no_acceptable_quality" => 2
  }

  # Movie queries are alternate phrasings of ONE want; TV queries are a
  # narrowing sequence of scopes over a unit that is either covered or not. So movies
  # exhaust every query and keep the best, while TV still stops at the
  # first query that satisfies the unit. The two function names carry the
  # difference.
  defp search_until_match(excluded, criteria, queries, prefs) do
    case {criteria.type, criteria.tmdb_type} do
      {:prowlarr_query, _tmdb_type} -> search_until_any_result(queries)
      {:tmdb, :movie} -> search_best_tmdb_match(excluded, criteria, queries, prefs)
      {:tmdb, _tmdb_type} -> search_until_tmdb_match(excluded, criteria, queries, prefs)
    end
  end

  # Searches go through the corpus (consult-first, ADR-055): a term
  # searched within the freshness window serves from durable knowledge
  # with zero indexer traffic — a run of replacements is exactly the
  # automated caller the citizenship gate exists for.
  defp search_until_tmdb_match(excluded, criteria, queries, prefs) do
    Enum.reduce_while(queries, {:no_match, "no_results"}, fn {query, opts}, acc ->
      case Corpus.search(query, opts) do
        {:ok, []} ->
          {:cont, acc}

        {:ok, results} ->
          case best_match(results, excluded, criteria, prefs) do
            {:found, best} -> {:halt, {:ok, best}}
            {:none, outcome} -> {:cont, keep_more_informative(acc, outcome)}
          end

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  # A movie's queries are `Title year` then the bare `Title`: release
  # groups tag a film with whichever year their source used, so the year
  # query routinely matches a handful of releases while every better copy
  # sits behind the year-less one. Halting on the first query that hit let
  # the year decide the quality ceiling — and nobody clicks "Find more" on
  # an unattended search, so the worse copy stuck permanently. Ties
  # keep the earlier query's candidate (`ReleasePreference.better_of/3`),
  # so the year-matched term still wins against an equal candidate from
  # the broader one.
  defp search_best_tmdb_match(excluded, criteria, queries, prefs) do
    queries
    |> Enum.reduce_while({{:no_match, "no_results"}, nil}, fn {query, opts}, {outcome, best} ->
      case Corpus.search(query, opts) do
        {:ok, []} ->
          {:cont, {outcome, best}}

        {:ok, results} ->
          case best_match(results, excluded, criteria, prefs) do
            {:found, candidate} ->
              {:cont, {outcome, ReleasePreference.better_of(best, candidate, prefs.size_preference)}}

            {:none, degraded} ->
              {:cont, {keep_more_informative(outcome, degraded), best}}
          end

        {:error, reason} ->
          {:halt, {{:error, reason}, best}}
      end
    end)
    |> case do
      {{:error, _reason} = error, _best} -> error
      {_outcome, %SearchResult{} = best} -> {:ok, best}
      {outcome, nil} -> outcome
    end
  end

  defp search_until_any_result(queries) do
    Enum.reduce_while(queries, {:no_match, "no_results"}, fn {query, opts}, acc ->
      case Corpus.search(query, opts) do
        {:ok, []} -> {:cont, acc}
        {:ok, results} -> {:halt, {:needs_decision, results}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp keep_more_informative({:no_match, current} = acc, candidate) do
    if rank(candidate) > rank(current), do: {:no_match, candidate}, else: acc
  end

  defp rank(outcome), do: Map.get(@outcome_rank, outcome, 0)

  # Single-pass classifier over Prowlarr results. The outcome distinction
  # "no_title_match" vs "no_acceptable_quality" is kept by upgrading the
  # outcome the first time a result is rejected for its quality alone: it is
  # the unit's reason for giving up when nothing is found.
  defp best_match(results, excluded, criteria, prefs) do
    quality = {prefs.min_quality, prefs.max_quality}

    results
    |> Enum.reduce({nil, "no_title_match"}, fn result, {best, outcome} = acc ->
      case Assessment.assess(result, criteria, excluded: excluded, quality: quality).reasons do
        [] -> {ReleasePreference.better_of(best, result, prefs.size_preference), outcome}
        [:quality] -> {best, "no_acceptable_quality"}
        _rejected -> acc
      end
    end)
    |> case do
      {nil, outcome} -> {:none, outcome}
      {%SearchResult{} = result, _outcome} -> {:found, result}
    end
  end

  # The grab is `Jobs.GrabTarget`'s, as for a release a plan or a person
  # chose: one place holds for an outage and fails a refused release.
  defp handle_found(target, unit, %SearchResult{} = result) do
    {:ok, _chosen} = Targets.choose(target, unit, result)
    Log.info(:acquisition, "acquisition chose #{result.title} — #{target.title}")
    :ok
  end

  defp handle_needs_decision(target, pursuit, unit) do
    {:ok, _updated} = Repo.update(Target.outcome_changeset(target, "needs_decision"))

    case Commands.RequestDecision.execute(%{
           pursuit_id: pursuit.id,
           unit_id: unit.id,
           prompt: @needs_decision_prompt
         }) do
      {:ok, _pursuit} ->
        Log.info(
          :acquisition,
          "acquisition surfaced results — #{target.title} (Prowlarr query, awaiting pick)"
        )

        {:ok, :needs_decision}

      {:error, reason} ->
        Log.warning(:acquisition, "request_decision failed — #{inspect(reason)}")
        {:ok, :needs_decision_failed}
    end
  end

  # The unit's own terms have nothing left. Before giving up, look wider
  # once: a season or series pack the unit never asked for may still
  # contain it, and asking beats giving up.
  defp handle_no_results(target, pursuit, unit, criteria, excluded, outcome) do
    if pack_covers_unit?(criteria, excluded) do
      offer_pack(target, pursuit, unit)
    else
      give_up(target, unit, outcome)
    end
  end

  defp give_up(target, unit, outcome) do
    {:ok, _pursuit} =
      Commands.Exhaust.execute(%{
        unit_id: unit.id,
        target_id: target.id,
        reason: give_up_reason(outcome)
      })

    :ok
  end

  defp give_up_reason("no_acceptable_quality"), do: :outside_quality
  defp give_up_reason(_nothing_untried), do: :no_release_left

  # Only a TV episode has anything wider to look at; the corpus keeps this
  # to one live search per term.
  defp pack_covers_unit?(%Criteria{type: :tmdb, tmdb_type: :tv} = criteria, excluded) do
    criteria
    |> QueryBuilder.fallback()
    |> Enum.flat_map(fn {query, opts} ->
      case Corpus.search(query, opts) do
        {:ok, results} -> results
        {:error, _reason} -> []
      end
    end)
    |> Enum.uniq_by(& &1.guid)
    |> Enum.any?(fn result ->
      result
      |> Assessment.assess(criteria, excluded: excluded, scope: :covering)
      |> Assessment.accepted?()
    end)
  end

  defp pack_covers_unit?(%Criteria{}, _excluded), do: false

  # The decision card lists the pack; the user decides whether the whole
  # thing is worth the one episode.
  defp offer_pack(target, pursuit, unit) do
    {:ok, _updated} = Repo.update(Target.outcome_changeset(target, "pack_offered"))

    case Commands.RequestDecision.execute(%{
           pursuit_id: pursuit.id,
           unit_id: unit.id,
           prompt: @pack_prompt
         }) do
      {:ok, _pursuit} ->
        Log.info(:acquisition, "acquisition offers a pack — #{target.title} (awaiting pick)")
        {:ok, :needs_decision}

      {:error, reason} ->
        Log.warning(:acquisition, "request_decision failed — #{inspect(reason)}")
        {:ok, :needs_decision_failed}
    end
  end

  # The search could not reach Prowlarr. Recorded on the target for the
  # status line and snoozed: the next run searches again.
  defp handle_prowlarr_error(target, reason) do
    Log.warning(:acquisition, "acquisition prowlarr error — #{inspect(reason)}")
    cadence = ProbeJob.cadence_seconds()
    {:ok, _held} = Targets.record_hold(target, "prowlarr_error", cadence)
    {:snooze, cadence}
  end
end
