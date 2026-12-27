defmodule MediaCentaur.Acquisition.Choosing do
  @moduledoc """
  Chooses releases for what is wanted (`Acquisition.ChoiceParameters`):
  searches what the indexers offer, judges each release, and solves
  which to take. A choice is a function of its parameters and what is on
  offer; who asked, and
  whether this is a title's first release or a later one, is not an
  input. The only caller of `Planner.solve/3`.

  ## Episodes: a residual-driven search

  The walk follows the steps `Plans.SearchOrder` lays out for the wanted
  units:
  the scopes whose pack could fit, widest first, then the rest as
  offers. Each step is searched only for the units the earlier steps'
  solve left uncovered (the residual), and the walk ends the moment the
  residual is empty. Wanting one episode of a finished season searches
  that episode's term and, when the single exists, nothing else; wanting
  most of a season starts at the season pack. A pack only ends the
  search for the units it fits (`Planner`), so wanting a sparse slice never takes
  the whole series.

  Every result is judged by `Search.Assessment` (scope `:any`: bait, the
  excluded releases, identity, numbering, publish date) and capped to
  the episodes it can contain (`CoverageGuard`); `Planner.solve/3`
  assigns by the settled objective hierarchy and applies the quality
  bounds. A unit nothing right-sized covers comes back not taken, with
  the best pack that would bring it as its offer, and the count of
  releases below the quality floor.

  A unit left uncovered because the guard trimmed a pack that names it
  (it aired after the pack was posted) may belong to a later broadcast
  run. Those units get run-shaped searches (`Cours`,
  `Search.CourQueries`), and a pack found that way is an offer only:
  later-run naming is loose, so a person confirms.

  ## A film: the best of every term

  A film's terms are alternate phrasings of one parameters, not a narrowing
  sequence. Release groups tag a film with whichever year their source
  used, so the year term often matches a handful of releases while every
  better copy sits behind the year-less one. Every term is therefore
  searched and the best acceptable release of the union is taken
  (`Search.ReleasePreference`); on an exact tie the earlier, more
  precise term's release stays. When nothing is acceptable, the film's
  own releases below the quality floor are counted.

  ## The caller's side

  Every search goes through the corpus (`Corpus.search/2`, consult
  first; `force: true` searches live). The caller hands in two
  functions, so this module knows nothing of plans or downloads:

  - `report` receives `{:searched, term, :corpus | :live, result_count}`
    and `{:search_failed, term, reason}` per search, and
    `{:steps, steps}` with the full itinerary each time it changes. A
    failed search adds nothing to what is on offer, and the choice names
    it (`Choice.failed_searches`): a caller that would conclude "no
    release exists" from the choice must not when a search did not run.
  - `continue?` is asked before every search of the walk and once before
    answering. When it says no, the answer is `:stopped` and no choice
    is made.
  """

  alias MediaCentaur.Acquisition.{Corpus, Cours, CoverageGuard, Planner, ChoiceParameters}
  alias MediaCentaur.Acquisition.Plans.SearchOrder
  alias MediaCentaur.Search.{Assessment, CourQueries, Quality, ReleaseCoverage, ReleasePreference}
  alias MediaCentaur.Search.{SearchResult, SearchTerms}

  defmodule Choice do
    @moduledoc """
    What was chosen for a parameters, by unit: `taken` (the release, the scope
    it was read as, and the term that found it; a film has no scope),
    `offers` (the pack a person may opt into for a unit not taken) and
    `below_floor` (how many of the title's releases for a unit not taken
    sit under the quality floor). A wanted unit absent from `taken` was
    not found. `failed_searches` are the terms whose search did not run:
    with any, "not found" may only mean "not looked for".
    """

    alias MediaCentaur.Acquisition.{Planner, ChoiceParameters}
    alias MediaCentaur.Search.{ReleaseCoverage, SearchResult, SearchTerms}

    defstruct taken: %{}, offers: %{}, below_floor: %{}, failed_searches: []

    @type taken :: %{
            result: SearchResult.t(),
            scope: ReleaseCoverage.t() | nil,
            term: SearchTerms.search_term()
          }

    @type t :: %__MODULE__{
            taken: %{ChoiceParameters.unit() => taken()},
            offers: %{ChoiceParameters.unit() => Planner.Option.t()},
            below_floor: %{ChoiceParameters.unit() => pos_integer()},
            failed_searches: [SearchTerms.search_term()]
          }
  end

  @typedoc "One step of the itinerary: a scope searched for one purpose, and how far it has come."
  @type step :: %{
          scope: SearchOrder.scope(),
          kind: SearchOrder.kind(),
          state: :pending | :active | :done | :skipped,
          term_count: non_neg_integer() | nil,
          residual_after: non_neg_integer() | nil
        }

  @type event ::
          {:searched, SearchTerms.search_term(), :corpus | :live, non_neg_integer()}
          | {:search_failed, SearchTerms.search_term(), term()}
          | {:steps, [step()]}

  @type option ::
          {:force, boolean()} | {:report, (event() -> term())} | {:continue?, (-> boolean())}

  @doc "Chooses releases for the parameters. All three options are required; see the module doc."
  @spec choose(ChoiceParameters.t(), [option()]) :: {:ok, Choice.t()} | :stopped
  def choose(%ChoiceParameters{identity: identity} = parameters, opts) do
    caller = %{
      force?: Keyword.fetch!(opts, :force),
      report: Keyword.fetch!(opts, :report),
      continue?: Keyword.fetch!(opts, :continue?)
    }

    outcome =
      case identity.tmdb_type do
        :tv -> choose_episodes(parameters, caller)
        :movie -> choose_film(parameters, caller)
      end

    with %Choice{} = choice <- outcome do
      if caller.continue?.(), do: {:ok, choice}, else: :stopped
    end
  end

  # ---------------------------------------------------------------------------
  # Episodes — the search steps and the planner
  # ---------------------------------------------------------------------------

  defp choose_episodes(%ChoiceParameters{} = parameters, caller) do
    order = SearchOrder.steps(parameters.identity, parameters.units, parameters.prefs)

    # `steps` (walked, done) and `passed` (reached with nothing to
    # search for the residual) together say which of the order's steps
    # the walk has been through; the rest report as skipped at the end.
    initial = %{
      options: [],
      terms_by_guid: %{},
      assignment_by_unit: %{},
      offers_by_unit: %{},
      below_floor_by_unit: %{},
      failed_searches: [],
      stopped?: false,
      residual: parameters.units,
      steps: [],
      passed: []
    }

    state = Enum.reduce_while(order, initial, &walk_step(&1, &2, order, parameters, caller))

    if state.stopped? do
      :stopped
    else
      skipped =
        for step <- order,
            not been_through?(state, step),
            do: %{
              scope: step.scope,
              kind: step.kind,
              state: :skipped,
              term_count: nil,
              residual_after: nil
            }

      report_steps(caller, order, %{state | steps: state.steps ++ skipped}, nil)

      state = add_cour_offers(state, parameters, caller)

      %Choice{
        taken:
          Map.new(state.assignment_by_unit, fn {unit, assignment} ->
            {unit,
             %{
               result: assignment.result,
               scope: assignment.scope,
               term: Map.fetch!(state.terms_by_guid, assignment.result.guid)
             }}
          end),
        offers: state.offers_by_unit,
        below_floor: state.below_floor_by_unit,
        failed_searches: Enum.reverse(state.failed_searches)
      }
    end
  end

  defp walk_step(step, state, order, parameters, caller) do
    case step.terms.(state.residual) do
      [] ->
        {:cont, %{state | passed: [{step.scope, step.kind} | state.passed]}}

      terms ->
        active = %{
          scope: step.scope,
          kind: step.kind,
          state: :active,
          term_count: length(terms),
          residual_after: nil
        }

        report_steps(caller, order, state, active)

        state = gather_step(state, terms, parameters, caller)

        if state.stopped? do
          {:halt, state}
        else
          state = solve(state, parameters)
          done = %{active | state: :done, residual_after: length(state.residual)}
          state = %{state | steps: state.steps ++ [done]}

          if state.residual == [], do: {:halt, state}, else: {:cont, state}
        end
    end
  end

  defp been_through?(state, step) do
    key = {step.scope, step.kind}
    key in state.passed or Enum.any?(state.steps, &({&1.scope, &1.kind} == key))
  end

  # One step's searches folded into the cumulative option pool. The
  # excluded releases are dropped before solving for every unit (a
  # release rejected for one episode is almost never wanted for
  # another); guid dedup keeps the first term that surfaced a release.
  defp gather_step(state, terms, parameters, caller) do
    Enum.reduce_while(terms, state, fn term, state ->
      if caller.continue?.() do
        {:cont, gather_term(state, term, parameters, caller)}
      else
        {:halt, %{state | stopped?: true}}
      end
    end)
  end

  defp gather_term(state, term, %ChoiceParameters{} = parameters, caller) do
    # `{unit, air_date}` pairs drive the coverage guard: a release is
    # capped to the units that aired on or before its publish date.
    unit_air_dates = Map.to_list(parameters.air_dates)

    {results, state} = searched(state, parameters, term, caller)

    Enum.reduce(results, state, fn result, state ->
      with false <- Map.has_key?(state.terms_by_guid, result.guid),
           %Assessment{reasons: [], scope: scope} <-
             Assessment.assess(result, parameters.identity, excluded: parameters.excluded, scope: :any) do
        option = %Planner.Option{
          result: result,
          scope: scope,
          coverable: CoverageGuard.coverable_units(unit_air_dates, result.publish_date)
        }

        %{
          state
          | options: [option | state.options],
            terms_by_guid: Map.put(state.terms_by_guid, result.guid, term)
        }
      else
        _ -> state
      end
    end)
  end

  # One search's results, with a failed search noted on the walk's state.
  defp searched(state, parameters, term, caller) do
    case search(parameters, term, caller) do
      {:ok, results} -> {results, state}
      :failed -> {[], %{state | failed_searches: [term | state.failed_searches]}}
    end
  end

  # Re-solves the wanted units over the cumulative pool and recomputes the
  # residual. Rebuilt from scratch each step — the planner is pure and
  # cheap, and a later step's options only ever improve coverage.
  defp solve(state, %ChoiceParameters{} = parameters) do
    solution = Planner.solve(parameters.units, Enum.reverse(state.options), parameters.prefs)

    assignment_by_unit =
      for assignment <- solution.assignments, unit <- assignment.units, into: %{}, do: {unit, assignment}

    %{
      state
      | assignment_by_unit: assignment_by_unit,
        offers_by_unit: solution.offers,
        below_floor_by_unit: solution.below_floor,
        residual: Enum.reject(parameters.units, &Map.has_key?(assignment_by_unit, &1))
    }
  end

  # Full itinerary snapshot: steps already walked (done/skipped), the
  # active step if any, then the order's untouched steps as pending. A
  # step passed with nothing to search never appears.
  defp report_steps(caller, order, state, active) do
    taken =
      Enum.map(state.steps, &{&1.scope, &1.kind}) ++
        state.passed ++ if active, do: [{active.scope, active.kind}], else: []

    pending =
      for step <- order,
          {step.scope, step.kind} not in taken,
          do: %{
            scope: step.scope,
            kind: step.kind,
            state: :pending,
            term_count: nil,
            residual_after: nil
          }

    caller.report.({:steps, state.steps ++ List.wrap(active) ++ pending})
  end

  # ---------------------------------------------------------------------------
  # Episodes — later broadcast runs, as offers
  # ---------------------------------------------------------------------------

  # The trim signal gates the season read, so a plain dry show never
  # pays for it.
  defp add_cour_offers(state, %ChoiceParameters{} = parameters, caller) do
    unfound = Enum.reject(parameters.units, &Map.has_key?(state.assignment_by_unit, &1))

    case later_run_units(parameters, trimmed_units(state.options, unfound)) do
      [] ->
        state

      later ->
        {options, state} = cour_options(state, parameters, later, caller)
        solution = Planner.solve(Enum.map(later, &elem(&1, 0)), options, parameters.prefs)
        %{state | offers_by_unit: Map.merge(state.offers_by_unit, solution.offers)}
    end
  end

  # Unfound units that some gathered option's *scope* covers but its
  # `coverable` cap trimmed — a pack that should hold them but cannot
  # (it predates their air date). That is the later-run tell, and the
  # only case worth a season read.
  defp trimmed_units(options, unfound) do
    Enum.filter(unfound, fn {season, episode} ->
      Enum.any?(options, fn option ->
        ReleaseCoverage.covers?(option.scope, season, episode) and
          option.coverable != :all and
          not MapSet.member?(option.coverable, {season, episode})
      end)
    end)
  end

  # Pairs each candidate unit with the later run it belongs to (one
  # season read per distinct season; units not in a later run are dropped).
  defp later_run_units(_parameters, []), do: []

  defp later_run_units(%ChoiceParameters{identity: identity}, candidates) do
    candidates
    |> Enum.group_by(fn {season, _episode} -> season end)
    |> Enum.flat_map(fn {season, units} ->
      runs = Cours.runs_for_season(identity.tmdb_id, season)
      Enum.map(units, fn unit -> {unit, Cours.later_run(runs, unit)} end)
    end)
    |> Enum.reject(fn {_unit, run} -> is_nil(run) end)
  end

  # Searches the run-shaped queries for each distinct later run and
  # judges results against that run. Matches are offer-only options, so
  # the planner only ever surfaces them as offers.
  defp cour_options(state, %ChoiceParameters{identity: identity} = parameters, later, caller) do
    searches =
      for run <- later |> Enum.map(fn {_unit, run} -> run end) |> Enum.uniq_by(& &1.index),
          {term, _opts} <- CourQueries.build(identity.title, run),
          do: {run, term}

    {options, state} =
      Enum.reduce(searches, {[], state}, fn {run, term}, {options, state} ->
        {results, state} = searched(state, parameters, term, caller)

        found = Enum.flat_map(results, &cour_option(&1, %{identity | run: run}, parameters.excluded))
        {options ++ found, state}
      end)

    {Enum.uniq_by(options, & &1.result.guid), state}
  end

  defp cour_option(result, criteria, excluded) do
    case Assessment.assess(result, criteria, excluded: excluded, scope: :run) do
      %Assessment{reasons: [], scope: scope} ->
        [%Planner.Option{result: result, scope: scope, offer_only: true}]

      %Assessment{} ->
        []
    end
  end

  # ---------------------------------------------------------------------------
  # A film — every term, best acceptable release
  # ---------------------------------------------------------------------------

  # Alongside the pick, every term adds the film's own releases below
  # the floor (by guid — terms overlap): when nothing acceptable exists,
  # that count is what the film carries in place of a bare "not found".
  defp choose_film(%ChoiceParameters{} = parameters, caller) do
    initial = %{best: nil, below_floor_guids: MapSet.new(), failed_searches: []}

    parameters.identity
    |> SearchOrder.terms([], parameters.prefs)
    |> Enum.reduce_while(initial, fn term, state ->
      if caller.continue?.() do
        {:cont, film_term(state, parameters, term, caller)}
      else
        {:halt, :stopped}
      end
    end)
    |> case do
      :stopped -> :stopped
      state -> %{film_choice(state) | failed_searches: Enum.reverse(state.failed_searches)}
    end
  end

  defp film_choice(%{best: {%SearchResult{} = result, term}}),
    do: %Choice{taken: %{film: %{result: result, scope: nil, term: term}}}

  defp film_choice(%{best: nil, below_floor_guids: guids}) do
    case MapSet.size(guids) do
      0 -> %Choice{}
      count -> %Choice{below_floor: %{film: count}}
    end
  end

  # Folds one term's results into the running best and below-floor guids.
  # `ReleasePreference.better_of/3` keeps the incumbent on an exact tie,
  # so walking the terms precise-before-broad makes the year-matched
  # release win ties against an equal one from the bare title.
  defp film_term(state, %ChoiceParameters{prefs: prefs} = parameters, term, caller) do
    {results, state} = searched(state, parameters, term, caller)

    assessed =
      Enum.map(results, fn result ->
        {result,
         Assessment.assess(result, parameters.identity,
           excluded: parameters.excluded,
           quality: {prefs.min_quality, prefs.max_quality}
         )}
      end)

    pick =
      ReleasePreference.best(
        for({result, %Assessment{reasons: []}} <- assessed, do: result),
        prefs.size_preference
      )

    # The title's own releases that only the quality gate rejected, and
    # that sit under the floor rather than over the ceiling.
    below_floor_guids =
      for {result, %Assessment{reasons: [:quality]}} <- assessed,
          Quality.rank(result.quality) < Quality.label_rank(prefs.min_quality),
          into: state.below_floor_guids,
          do: result.guid

    %{
      state
      | best: best_of_terms(state.best, pick, term, prefs.size_preference),
        below_floor_guids: below_floor_guids
    }
  end

  defp best_of_terms(best, nil, _term, _size_preference), do: best
  defp best_of_terms(nil, pick, term, _size_preference), do: {pick, term}

  defp best_of_terms({incumbent, incumbent_term}, pick, term, size_preference) do
    case ReleasePreference.better_of(incumbent, pick, size_preference) do
      ^incumbent -> {incumbent, incumbent_term}
      winner -> {winner, term}
    end
  end

  # ---------------------------------------------------------------------------

  defp search(%ChoiceParameters{identity: identity}, term, caller) do
    opts = SearchTerms.search_opts(identity)
    served_from = if not caller.force? and Corpus.fresh?(term, opts), do: :corpus, else: :live

    case Corpus.search(term, Keyword.put(opts, :force, caller.force?)) do
      {:ok, results} ->
        caller.report.({:searched, term, served_from, length(results)})
        {:ok, results}

      {:error, reason} ->
        caller.report.({:search_failed, term, reason})
        :failed
    end
  end
end
