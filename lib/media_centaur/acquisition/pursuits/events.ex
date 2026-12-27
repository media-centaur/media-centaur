defmodule MediaCentaur.Acquisition.Pursuits.Events do
  @moduledoc """
  Persistence + broadcast chokepoint for typed pursuit events.

  Subscribers always receive the typed struct, never a map; cold replays
  from the DB also rebuild the struct. The kind ↔ struct module mapping
  is exhaustive (asserted by `EventsTest`) — every entry in
  `Event.kinds/0` has exactly one struct module here.
  """

  alias MediaCentaur.Acquisition.Pursuits.Event

  alias MediaCentaur.Acquisition.Pursuits.Events.{
    AutoCancelled,
    DownloadStarted,
    FallbackInitiated,
    HealthChanged,
    IdentityMismatch,
    IdentityVerified,
    PursuitCancelled,
    PursuitDismissed,
    PursuitExhausted,
    PursuitSatisfied,
    PursuitStarted,
    ReleaseNoMatch,
    ReleasePicked,
    SearchStarted,
    StallConfirmed,
    TargetChanged,
    UserDecisionRecorded,
    UserDecisionRequested,
    UserDecisionWithdrawn,
    ZeroSeedersConfirmed
  }

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Repo

  @kind_modules %{
    "pursuit_started" => PursuitStarted,
    "search_started" => SearchStarted,
    "release_picked" => ReleasePicked,
    "release_no_match" => ReleaseNoMatch,
    "download_started" => DownloadStarted,
    "health_changed" => HealthChanged,
    "stall_confirmed" => StallConfirmed,
    "zero_seeders_confirmed" => ZeroSeedersConfirmed,
    "auto_cancelled" => AutoCancelled,
    "fallback_initiated" => FallbackInitiated,
    "user_decision_requested" => UserDecisionRequested,
    "user_decision_recorded" => UserDecisionRecorded,
    "user_decision_withdrawn" => UserDecisionWithdrawn,
    "identity_mismatch" => IdentityMismatch,
    "identity_verified" => IdentityVerified,
    "pursuit_satisfied" => PursuitSatisfied,
    "pursuit_exhausted" => PursuitExhausted,
    "pursuit_cancelled" => PursuitCancelled,
    "pursuit_dismissed" => PursuitDismissed,
    "target_changed" => TargetChanged
  }

  @doc """
  Persists the event row and broadcasts the struct on `acquisition:updates`.
  Returns `{:ok, struct}` on success, `{:error, changeset}` on validation
  failure. The struct is broadcast unchanged so subscribers can pattern-match
  by module.
  """
  @spec record(struct()) :: {:ok, struct()} | {:error, Ecto.Changeset.t()}
  def record(%mod{} = event) do
    kind = mod.kind()
    payload = mod.to_payload(event)

    attrs = %{
      pursuit_id: event.pursuit_id,
      denormalized_pursuit_title: event.pursuit_title,
      kind: kind,
      payload: payload,
      occurred_at: event.occurred_at
    }

    case Repo.insert(Event.create_changeset(attrs)) do
      {:ok, _row} ->
        Acquisition.broadcast_update(event)
        {:ok, event}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @doc "Rebuilds a typed event struct from a persisted row."
  @spec deserialize(Event.t()) :: struct()
  def deserialize(%Event{} = row) do
    module = module_for_kind!(row.kind)

    base = %{
      pursuit_id: row.pursuit_id,
      pursuit_title: row.denormalized_pursuit_title,
      occurred_at: row.occurred_at
    }

    payload_struct = module.from_payload(row.payload || %{})
    struct(payload_struct, base)
  end

  @doc "Returns the struct module that owns the given kind, raising on unknown."
  @spec module_for_kind!(String.t()) :: module()
  def module_for_kind!(kind) do
    case Map.fetch(@kind_modules, kind) do
      {:ok, module} -> module
      :error -> raise ArgumentError, "no struct module registered for kind: #{inspect(kind)}"
    end
  end

  @doc "Lists every kind that has a registered struct module."
  @spec all_kinds() :: [String.t()]
  def all_kinds, do: Map.keys(@kind_modules)

  @event_modules Map.values(@kind_modules)

  @doc """
  True when `module` is one of the registered pursuit event struct modules.
  Written as a guard so a subscriber identifies an event broadcast in a
  `handle_info(%struct{}, _) when is_event(struct)` head, without
  string-matching on `Atom.to_string(module)`.
  """
  defguard is_event(module) when module in @event_modules

  @doc """
  Deletes pursuit events that occurred before `cutoff`. Returns the number
  of rows removed. Used by the retention sweep — the pursuit ledger itself
  is kept; only its per-transition event log is bounded.
  """
  @spec prune(DateTime.t()) :: non_neg_integer()
  def prune(%DateTime{} = cutoff) do
    import Ecto.Query, only: [where: 3]

    {count, _} =
      Event
      |> where([event], event.occurred_at < ^cutoff)
      |> Repo.delete_all()

    count
  end
end
