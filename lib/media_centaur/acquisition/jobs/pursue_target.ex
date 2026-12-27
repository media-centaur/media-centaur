defmodule MediaCentaur.Acquisition.Jobs.PursueTarget do
  @moduledoc """
  Oban worker that finds the next release for units whose release failed,
  or whose question a person withdrew. A pursuit's first release is the
  plan's (`Jobs.RunPlan`); every `seeking` target is a unit without a
  release, and this is its search.

  ## A title's download: the same choice, for the units without a release

  A replacement is chosen by the rules a first release is
  (`Acquisition.Choosing`). The job of any `seeking` target chooses for
  **every searching unit of its pursuit together** (`Units.searching/1`):
  the units of a failed season pack are given another season pack when one
  fits them, not a single episode each. The other units' jobs then find
  their target gone or grabbed and end.

  What is wanted (`Acquisition.ChoiceParameters`): the pursuit's title,
  the searching units, the pursuit's quality bounds, and the releases left
  out — those any of the units tried, and those that did not work for its
  episode in any other pursuit of the title (`Units.excluded_releases/2`).

  Each unit then gets what the choice holds for it, on its own target:

      a release was taken     ─► grabbing (`Targets.choose/2`)
      only a pack has it      ─► the unit awaits a pick (the pack question)
      nothing                 ─► failed; the unit gives up (`Commands.Exhaust`),
                                 `outside_quality` when releases exist below
                                 the quality floor, else `no_release_left`

  A search that failed says nothing about what exists, so with any failed
  search the run concludes nothing: it is recorded on the target for the
  status line and snoozed at the probe cadence.

  A unit does not wait for new releases to be posted. Release tracking
  plans an open want again on its own schedule, and a person has Search
  again.

  ## A typed query

  The person typed the query they trust, so nothing is judged: any result
  goes to the decision card, and none ends the unit.

  ## Held work

  Before the search the worker asks `MediaCentaur.IntegrationAvailability`
  whether Prowlarr is up. A known-down Prowlarr holds the work — no request
  — and snoozes at `MediaCentaur.Search.ProbeJob.cadence_seconds/0`, so the
  pursuit resumes within a minute of recovery. An *unconfigured* Prowlarr is
  not an outage: nothing can change until Settings do, so that is a long
  snooze instead. The hand-off to the download client is the grab's to hold
  (`Jobs.GrabTarget`).

  ## Cancellation

  The worker reads its target row on every wake and acts only while it is
  `seeking` and has not stopped to ask. This is how
  `Targets.cancel_target/2` cuts a waiting job short — it flips the row, the
  next wake sees it — and how the jobs of a pursuit's other searching units
  end once one of them has chosen for all.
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

  alias MediaCentaur.Acquisition.{CancelReasons, ChoiceParameters, Choosing, Corpus, Target, Targets}
  alias MediaCentaur.Acquisition.Choosing.Choice
  alias MediaCentaur.Acquisition.Plans.MatchCriteria
  alias MediaCentaur.Acquisition.Pursuits.{Commands, Pursuit, Recipe, State, Unit, UnitState, Units}
  alias MediaCentaur.Acquisition.Readiness
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.Repo
  alias MediaCentaur.Search.{ProbeJob, QueryBuilder}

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

      target.status != "seeking" or Target.stopped_to_ask?(target) ->
        {:ok, :not_searching}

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

  defp search_and_act(%Target{} = target, %Pursuit{recipe_type: "prowlarr_query"} = pursuit, unit) do
    Log.info(:acquisition, "acquisition search — #{target.title}")

    queries = pursuit |> Recipe.for_unit(unit) |> Recipe.to_criteria() |> QueryBuilder.build()

    case search_until_any_result(queries) do
      :found -> ask(target, pursuit, [unit], @needs_decision_prompt, "needs_decision")
      :nothing -> give_up(target, unit, :no_release_left)
      {:error, reason} -> hold(target, reason)
    end
  end

  defp search_and_act(%Target{} = target, %Pursuit{recipe_type: "tmdb"} = pursuit, _unit) do
    Log.info(:acquisition, "acquisition search — #{target.title}")

    searching = Units.searching(pursuit.id)
    units = Enum.map(searching, &elem(&1, 0))

    parameters =
      pursuit
      |> Pursuit.identity()
      |> MatchCriteria.from()
      |> ChoiceParameters.build(Enum.map(units, &unit_key/1), excluded(pursuit, units), pursuit.criteria)

    case Choosing.choose(parameters,
           force: false,
           report: fn _event -> :ok end,
           continue?: fn -> still_active?(pursuit) end
         ) do
      :stopped -> {:ok, :pursuit_terminal}
      {:ok, %Choice{failed_searches: [_ | _] = failed}} -> hold(target, {:search_failed, failed})
      {:ok, %Choice{} = choice} -> act(pursuit, searching, choice)
    end
  end

  defp unit_key(%Unit{} = unit), do: ChoiceParameters.unit(unit.season_number, unit.episode_number)

  # Left out for all of them, as a plan does: a release that did not work
  # for one episode is almost never wanted for another.
  defp excluded(pursuit, units) do
    Enum.reduce(units, MapSet.new(), &MapSet.union(&2, Units.excluded_releases(pursuit, &1)))
  end

  defp still_active?(%Pursuit{id: id}) do
    case Repo.get(Pursuit, id) do
      %Pursuit{state: state} -> not State.terminal?(state)
      nil -> false
    end
  end

  # Each unit gets what the choice holds for it, on its own target.
  defp act(%Pursuit{} = pursuit, searching, %Choice{} = choice) do
    {taken, not_taken} =
      Enum.split_with(searching, fn {unit, _target} -> is_map_key(choice.taken, unit_key(unit)) end)

    {offered, unfound} =
      Enum.split_with(not_taken, fn {unit, _target} -> is_map_key(choice.offers, unit_key(unit)) end)

    taken
    |> Enum.group_by(fn {unit, _target} -> choice.taken[unit_key(unit)].result.guid end, &elem(&1, 0))
    |> Enum.each(fn {_guid, [first | _] = units} ->
      release = choice.taken[unit_key(first)].result
      {:ok, _chosen_or_nil} = Targets.choose(units, release)
      Log.info(:acquisition, "acquisition chose #{release.title} — #{pursuit.title}")
    end)

    Enum.each(unfound, fn {unit, target} ->
      give_up(target, unit, give_up_reason(choice, unit))
    end)

    ask_about_packs(pursuit, offered)
  end

  defp give_up_reason(%Choice{below_floor: below_floor}, unit) do
    if Map.get(below_floor, unit_key(unit), 0) > 0, do: :outside_quality, else: :no_release_left
  end

  defp ask_about_packs(_pursuit, []), do: :ok

  defp ask_about_packs(pursuit, [{_unit, target} | _] = offered) do
    Enum.each(offered, fn {_unit, own} ->
      {:ok, _updated} = Repo.update(Target.outcome_changeset(own, "pack_offered"))
    end)

    ask(target, pursuit, Enum.map(offered, &elem(&1, 0)), @pack_prompt, nil)
  end

  defp search_until_any_result(queries) do
    Enum.reduce_while(queries, :nothing, fn {query, opts}, :nothing ->
      case Corpus.search(query, opts) do
        {:ok, []} -> {:cont, :nothing}
        {:ok, _results} -> {:halt, :found}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  # The decision card lists what there is to pick from when it is opened.
  defp ask(target, pursuit, units, prompt, outcome) do
    if outcome, do: {:ok, _updated} = Repo.update(Target.outcome_changeset(target, outcome))

    case Commands.RequestDecision.execute(%{
           pursuit_id: pursuit.id,
           unit_ids: Enum.map(units, & &1.id),
           prompt: prompt
         }) do
      {:ok, _pursuit} ->
        Log.info(:acquisition, "acquisition asks — #{target.title} — #{prompt}")
        {:ok, :needs_decision}

      {:error, reason} ->
        Log.warning(:acquisition, "request_decision failed — #{inspect(reason)}")
        {:ok, :needs_decision_failed}
    end
  end

  # A target another search has already ended is not this one's to end.
  defp give_up(target, unit, reason) do
    case Commands.Exhaust.execute(%{unit_id: unit.id, target_id: target.id, reason: reason}) do
      {:ok, _pursuit} -> :ok
      {:error, :not_eligible} -> :ok
    end
  end

  # The search could not reach Prowlarr. Recorded on the target for the
  # status line and snoozed: the next run searches again.
  defp hold(target, reason) do
    Log.warning(:acquisition, "acquisition prowlarr error — #{inspect(reason)}")
    cadence = ProbeJob.cadence_seconds()
    {:ok, _held} = Targets.record_hold(target, "prowlarr_error", cadence)
    {:snooze, cadence}
  end
end
