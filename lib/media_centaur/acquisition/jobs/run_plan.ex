defmodule MediaCentaur.Acquisition.Jobs.RunPlan do
  @moduledoc """
  Oban worker that runs a draft plan's autonomous search-and-solve
  phase: it builds the plan's choice parameters (`Acquisition.ChoiceParameters`), has
  `Acquisition.Choosing` choose releases for it, and writes the choice
  onto the plan units (found, or unfound with an offer and the count of
  lower-quality releases). The plan then turns `ready` for the user's
  steering pass, and a gated plan's gate is owed from that moment
  (`Jobs.GatePlan`).

  What is searched, in what order, and which release is taken are
  `Choosing`'s; this module is the job around it.

  The run is **held** while Prowlarr is unavailable
  (`MediaCentaur.IntegrationAvailability`): no search is spent, the plan
  stays `planning` — the board keeps its searching verdict — and the job
  snoozes at the probe cadence, so it resumes within a minute of Prowlarr
  answering again. A Prowlarr nobody configured is a setup state rather
  than an outage, and nothing probes it, so that one waits an hour.

  Plan status is the cancellation channel (ADR-063 §3): `Choosing` asks
  between searches whether the plan is still `planning`, so a Stop lands
  within one search, and a stopped run writes nothing. A user-initiated
  re-search runs with `force` and searches live.

  Broadcasts `PlanEvents.SearchActivity` per term (the live activity
  feed), `PlanEvents.SearchProgress` per step (the board's expectation
  panel), and `PlanEvents.Changed` when the rows move. A failed search
  marks the plan's `error`, and a crash does too; both still transition
  to `ready` — a reported gap, not a stuck spinner.
  """

  # Unique among runs that have not started (ADR-077, rule 6): a second
  # request while one waits collapses into it, and the waiting run reads
  # the latest state when it starts. A finished or running job never
  # absorbs a new request — that would drop a decision made after it read.
  use Oban.Worker,
    queue: :acquisition,
    unique: [period: :infinity, keys: [:plan_id], states: [:available, :scheduled, :retryable]]

  # Matches `Jobs.PursueTarget`: an unconfigured Prowlarr fails every
  # request instantly and no probe watches it, so asking again soon is
  # noise.
  @unconfigured_snooze_seconds 60 * 60

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition.{Choosing, PlanEvents, Plans, Readiness, ChoiceParameters}
  alias MediaCentaur.Acquisition.Choosing.Choice
  alias MediaCentaur.Acquisition.Jobs.GatePlan
  alias MediaCentaur.Acquisition.Planner
  alias MediaCentaur.Acquisition.Plans.{Gate, MatchCriteria, Plan, PlanUnit}
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.Repo
  alias MediaCentaur.Search.{ProbeJob, Quality, ReleaseCoverage, SearchTerms}
  alias MediaCentaur.Topics

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"plan_id" => plan_id} = args}) do
    cond do
      not Readiness.ready?() ->
        {:snooze, @unconfigured_snooze_seconds}

      not IntegrationAvailability.up?(:prowlarr) ->
        # Held: no search, no error on the plan. A snooze is a database
        # write, free, and it bounds resumption to one probe cadence.
        {:snooze, ProbeJob.cadence_seconds()}

      true ->
        run_fetched(plan_id, Map.get(args, "force", false))
    end
  end

  defp run_fetched(plan_id, force?) do
    case Plans.fetch(plan_id) do
      {:ok, %Plan{status: "planning"} = plan} ->
        run(plan, force?)

      {:ok, %Plan{}} ->
        {:ok, :not_planning}

      {:error, :not_found} ->
        {:ok, :not_found}
    end
  end

  defp run(plan, force?) do
    units = plan.id |> Plans.units_for() |> Enum.reject(&(&1.status == "excluded"))

    choose_and_write(plan, units, force?)

    plan
    |> Repo.reload!()
    |> Plan.transition_changeset("ready", ["planning"])
    |> become_ready()
    |> case do
      {:ok, ready} ->
        Plans.broadcast_changed(ready)
        Log.info(:acquisition, "plan ready — #{plan.title}")
        :ok

      {:error, _changeset} ->
        # The plan left `planning` while we were running it — almost always a
        # concurrent discard (user walked away). That is a normal race, not a
        # fault: the plan is already in its terminal state, so finish quietly
        # rather than crashing the job (which would mint a spurious `plan run
        # crashed` error incident for an ordinary cancellation).
        Log.info(
          :acquisition,
          "plan left planning mid-run — skipping ready transition — #{plan.title}"
        )

        :ok
    end
  rescue
    exception ->
      # The moduledoc contract — a reported gap, never a stuck spinner —
      # must hold for unexpected raises too, not just handled search
      # errors: an Oban crash loop retries the same deterministic
      # failure while the plan sits in `planning` forever.
      Log.error(
        :acquisition,
        "plan run crashed — #{plan.title} — #{Exception.message(exception)}"
      )

      plan
      |> Repo.reload!()
      |> Plan.failed_changeset("planning crashed: #{Exception.message(exception)}")
      |> become_ready()
      |> case do
        {:ok, failed} -> Plans.broadcast_changed(failed)
        {:error, _already_left_planning} -> :ok
      end

      # Reported above and recorded on the plan; a retry could only find the
      # plan no longer planning, so the job ends here.
      {:cancel, :crashed}
  end

  # The plan turns `ready` — solved, or failed with its error — and a gated
  # plan's gate is owed from that moment, so `GatePlan` commits with the
  # transition (ADR-077, rule 1).
  defp become_ready(changeset) do
    Repo.transaction(fn ->
      with {:ok, ready} <- Repo.update(changeset),
           :ok <- owe_gate(ready) do
        ready
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp owe_gate(plan) do
    if Gate.needed?(plan) do
      with {:ok, _job} <- Oban.insert(GatePlan.new(%{"plan_id" => plan.id})), do: :ok
    else
      :ok
    end
  end

  # A stopped run belongs to a plan the user already discarded: nothing
  # is written (ADR-063 §3).
  defp choose_and_write(plan, units, force?) do
    wanted = Enum.map(units, &unit_key/1)
    excluded = units |> Enum.flat_map(& &1.excluded_release_guids) |> MapSet.new()
    parameters = plan |> MatchCriteria.from() |> ChoiceParameters.build(wanted, excluded, plan.criteria)

    case Choosing.choose(parameters,
           force: force?,
           report: &report(plan, length(wanted), &1),
           continue?: fn -> still_planning?(plan) end
         ) do
      {:ok, %Choice{} = choice} -> Enum.each(units, &write_unit(&1, choice))
      :stopped -> :ok
    end
  end

  defp unit_key(%PlanUnit{} = unit), do: ChoiceParameters.unit(unit.season_number, unit.episode_number)

  defp write_unit(%PlanUnit{} = unit, %Choice{} = choice) do
    key = unit_key(unit)

    changeset =
      case Map.get(choice.taken, key) do
        nil ->
          offer = offer_attrs(Map.get(choice.offers, key))
          PlanUnit.unfound_changeset(unit, offer, Map.get(choice.below_floor, key, 0))

        taken ->
          PlanUnit.assign_changeset(unit, assignment_attrs(taken))
      end

    {:ok, _unit} = Repo.update(changeset)
  end

  defp assignment_attrs(%{result: result, scope: scope, term: term}) do
    %{
      assigned_guid: result.guid,
      assigned_title: result.title,
      assigned_term: term,
      assigned_quality: Quality.display_label(result.title),
      assigned_seeders: result.seeders,
      assigned_indexer_id: result.indexer_id,
      assigned_size_bytes: result.size_bytes,
      assigned_scope: scope && ReleaseCoverage.scope_label(scope)
    }
  end

  defp offer_attrs(nil), do: nil

  defp offer_attrs(%Planner.Option{result: result, scope: scope}) do
    %{
      offered_guid: result.guid,
      offered_title: result.title,
      offered_scope: ReleaseCoverage.scope_label(scope),
      offered_size_bytes: result.size_bytes
    }
  end

  # What `Choosing` reports, put where a plan shows it: the activity
  # feed, the expectation panel, and the plan's `error` for a failed
  # search.
  defp report(plan, _wanted_count, {:searched, term, served_from, result_count}) do
    Topics.publish(Topics.acquisition_updates(), %PlanEvents.SearchActivity{
      plan_id: plan.id,
      term: term,
      outcome: served_from,
      result_count: result_count
    })
  end

  defp report(plan, _wanted_count, {:search_failed, term, reason}) do
    Topics.publish(Topics.acquisition_updates(), %PlanEvents.SearchActivity{
      plan_id: plan.id,
      term: term,
      outcome: :error
    })

    # The plan's own `error` field (set just below, shown on the board) is
    # the canonical surface for a failed search — usually a transient indexer
    # timeout that retries next cycle. The parallel `Log.warning` would mint a
    # duplicate `:log` incident, so skip it; the plan board is where this
    # belongs.
    Log.warning(:acquisition, "plan search failed — #{term} — #{inspect(reason)}", mc_incident: :skip)

    {:ok, _} =
      Repo.update(Plan.error_changeset(Repo.reload!(plan), "search failed: #{SearchTerms.label(term)}"))
  end

  defp report(plan, wanted_count, {:steps, steps}) do
    Topics.publish(Topics.acquisition_updates(), %PlanEvents.SearchProgress{
      plan_id: plan.id,
      wanted: wanted_count,
      steps: steps
    })
  end

  # ADR-063 §3: plan status is the cancellation channel.
  defp still_planning?(plan) do
    match?(%Plan{status: "planning"}, Repo.reload(plan))
  end
end
