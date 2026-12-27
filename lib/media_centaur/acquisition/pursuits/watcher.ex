defmodule MediaCentaur.Acquisition.Pursuits.Watcher do
  @moduledoc """
  Periodic orchestrator driving Policy for every active unit (ADR-055).

  Each tick:

    1. For each active unit, builds a `Snapshot` and runs `Policy`, then
       dispatches the resulting `Action` to the corresponding command. A
       failed or stalled release is one decision about one target,
       dispatched once however many units share it.
    2. Reconciles pursuits whose file already landed, and prunes the corpus.

  A job carrying a `pursuit_id` is the pass that one pursuit is owed
  outside the schedule: step 1 for its units alone. `save_owing_pass/2`
  enqueues it with a fact that has no window to wait out: the release has
  failed (`Observations`, `LibraryReconciler`), and waiting for the next
  scheduled tick would only delay its replacement.

  It *decides*; it does not *observe*. Observation runs on the download
  client's clock in `Pursuits.QueueListener` — every 10–30 s rather than every
  15 minutes, because a download can start and finish between two ticks of
  this worker. `Policy`'s own windows are measured in hours, so this cadence
  is right for deciding and wrong for seeing.

  The Watcher contains zero domain logic — every action is exercised by
  either a `Policy` test (deciding) or a `Commands.*Test` (executing);
  `WatcherTest` asserts dispatch wiring only.
  """

  use Oban.Worker, queue: :acquisition

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition.Corpus
  alias MediaCentaur.Acquisition.Pursuits

  alias MediaCentaur.Acquisition.Pursuits.{LibraryReconciler, Policy, Snapshots}

  alias MediaCentaur.Acquisition.Pursuits.Commands.{
    FailTarget,
    RequestDecision
  }

  alias MediaCentaur.Acquisition.Target
  alias MediaCentaur.Features
  alias MediaCentaur.Repo

  @doc """
  Saves a fact about a target that has no window to wait out, together
  with the pass its pursuit is owed for it (ADR-077): the scheduled tick is
  up to 15 minutes away. Returns the saved target.
  """
  @spec save_owing_pass(Ecto.Changeset.t(), Ecto.UUID.t()) :: Target.t()
  def save_owing_pass(%Ecto.Changeset{} = changeset, pursuit_id) when is_binary(pursuit_id) do
    {:ok, target} =
      Repo.transaction(fn ->
        target = Repo.update!(changeset)
        {:ok, _job} = Oban.insert(new(%{"pursuit_id" => pursuit_id}))
        target
      end)

    target
  end

  # Cron is fixed at boot, so the job asks the flag (ADR-081): while the
  # downloads feature is off the queue is not polled, and a policy pass
  # over stale observations would cancel downloads that are fine.
  @impl Oban.Worker
  def perform(job) do
    if Features.enabled?(:acquisition), do: watch(job), else: :ok
  end

  # The pass one pursuit is owed: Policy for its units and nothing else.
  defp watch(%Oban.Job{args: %{"pursuit_id" => pursuit_id}}) do
    Pursuits.list_active_units_with_context()
    |> Enum.filter(fn {pursuit, _unit, _target} -> pursuit.id == pursuit_id end)
    |> decide()
  end

  defp watch(_job) do
    # Batch-fetch the three things every active unit needs:
    # (1) the pursuit + unit + its current_target, (2) the latest
    # release_title per pursuit. Reduces the per-tick DB cost to a
    # constant handful of queries regardless of how many units are in
    # flight.
    decide(Pursuits.list_active_units_with_context())

    # Safety-net for the PubSub-driven completion path — closes
    # pursuits whose file is already in the library but never got
    # picked up by `InboundListener` → `IdentityVerifier` → `Satisfy`.
    LibraryReconciler.reconcile_active()

    # Corpus retention (ADR-033 — delete over hide): searches and
    # candidates beyond the retention window are deleted each tick.
    Corpus.prune_stale!()

    :ok
  end

  # Every action is about the release a unit is waiting on.
  defp decide(triples) do
    triples
    |> Enum.map(fn {pursuit, unit, target} ->
      {Policy.evaluate(Snapshots.build(pursuit, unit, target)), pursuit, target}
    end)
    |> Enum.reject(fn {action, _pursuit, _target} -> action == :no_action end)
    |> Enum.uniq_by(fn {action, _pursuit, target} -> {action, target.id} end)
    |> Enum.each(&dispatch/1)
  end

  defp dispatch({{:fail_target, reason}, pursuit, target}) do
    Log.info(:acquisition, "pursuit watcher dispatch — fail_target (#{reason}) — #{pursuit.title}")
    FailTarget.execute(%{target_id: target.id, reason: reason})
  end

  defp dispatch({{:request_decision, prompt}, pursuit, target}) do
    Log.info(:acquisition, "pursuit watcher dispatch — request_decision — #{pursuit.title}")
    RequestDecision.execute(%{pursuit_id: pursuit.id, target_id: target.id, prompt: prompt})
  end
end
