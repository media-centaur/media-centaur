defmodule MediaCentaur.Acquisition.Pursuits do
  @moduledoc """
  Read-side queries over the pursuit aggregate.

  Write-side operations live in `Acquisition.Pursuits.Commands.*`. This
  module is intentionally read-only — it never mutates state, never
  broadcasts, never enqueues jobs. Callers that want to change the
  world go through a command. ViewModel assemblers also live here
  because shaping rows for the UI is a read concern.
  """

  import Ecto.Query

  alias MediaCentaur.Acquisition.Pursuits.{
    Event,
    Identity,
    Pursuit,
    State,
    StatusContext,
    Unit,
    UnitState,
    Units,
    Unresolved
  }

  alias MediaCentaur.Acquisition.Pursuits.Recipe, as: PursuitRecipe
  alias MediaCentaur.Acquisition.{CancelReasons, QueueMatcher, Target}
  alias MediaCentaur.Search.QueryBuilder

  alias MediaCentaur.Acquisition.ViewModels.Timeline.Resolver

  alias MediaCentaur.Acquisition.ViewModels.{
    PursuitHeader,
    PursuitRow,
    PursuitStatus,
    Timeline,
    UnitBoard
  }

  alias MediaCentaur.Downloads.QueueState
  alias MediaCentaur.Repo

  @spec fetch(String.t()) :: {:ok, Pursuit.t()} | {:error, :not_found}
  def fetch(id) do
    with {:ok, uuid} <- cast_id(id),
         %Pursuit{} = pursuit <- Repo.get(Pursuit, uuid) do
      {:ok, pursuit}
    else
      _absent_or_malformed -> {:error, :not_found}
    end
  end

  defp cast_id(id), do: Ecto.UUID.cast(id)

  @doc "Lists every in-flight (`active`) pursuit, newest-updated first."
  @spec list_active() :: [Pursuit.t()]
  def list_active do
    Pursuit
    |> where([p], p.state in ^State.in_flight())
    |> order_by([p], desc: p.updated_at)
    |> Repo.all()
  end

  @doc """
  Every `active` unit of every in-flight pursuit, paired with its parent
  pursuit and its current target, as `[{pursuit, unit, target_or_nil}]`
  in three batched queries total. Used by `Pursuits.Watcher` so its
  per-tick pass cost is constant in the unit count (ADR-055 — the
  watcher loop runs per unit, not per pursuit).
  """
  @spec list_active_units_with_context() :: [{Pursuit.t(), Unit.t(), Target.t() | nil}]
  def list_active_units_with_context do
    pursuits = list_active()
    units_by_pursuit = Units.for_pursuits(Enum.map(pursuits, & &1.id))

    active_units =
      Enum.flat_map(pursuits, fn pursuit ->
        units_by_pursuit
        |> Map.get(pursuit.id, [])
        |> Enum.filter(&UnitState.in_flight?(&1.state))
        |> Enum.map(&{pursuit, &1})
      end)

    targets =
      active_units
      |> Enum.map(fn {_pursuit, unit} -> unit.current_target_id end)
      |> Enum.reject(&is_nil/1)
      |> fetch_targets_by_id()

    Enum.map(active_units, fn {pursuit, unit} ->
      {pursuit, unit, Map.get(targets, unit.current_target_id)}
    end)
  end

  @typedoc """
  TMDB release identity: `{tmdb_id, tmdb_type, season_number,
  episode_number}`. The title half names the pursuit; the scope half
  names one of its units (ADR-055 — a pursuit row carries no scope of
  its own).
  """
  @type release_key :: {String.t(), String.t(), integer() | nil, integer() | nil}

  @doc """
  Batch lookup: given a list of `(tmdb_id, tmdb_type, season_number,
  episode_number)` keys, returns a map keyed by the same tuple →
  `{pursuit, that unit's current target | nil}`.

  A key can match several pursuits — an active one and the cancelled
  attempts before it. An active pursuit wins; among the rest, the most
  recently updated. Used by the upcoming-zone renderer to decorate each
  release card with its acquisition status without N+1ing the DB.
  """
  @spec statuses_for_releases([release_key()]) :: %{release_key() => {Pursuit.t(), Target.t() | nil}}
  def statuses_for_releases([]), do: %{}

  def statuses_for_releases(keys) when is_list(keys) do
    # SQL-side tuple filter: an OR-chain of exact-tuple matches over the
    # pursuit ⨝ unit join, so the DB returns only the requested units
    # rather than every unit of every pursuit of the series.
    predicate =
      Enum.reduce(keys, dynamic(false), fn key, acc ->
        dynamic([p, u], ^acc or ^key_predicate(key))
      end)

    rows =
      Pursuit
      |> join(:inner, [p], u in Unit, on: u.pursuit_id == p.id)
      |> where([p, u], p.recipe_type == "tmdb")
      |> where(^predicate)
      |> select([p, u], {p, u})
      |> Repo.all()

    targets_by_id =
      rows
      |> Enum.map(fn {_pursuit, unit} -> unit.current_target_id end)
      |> Enum.reject(&is_nil/1)
      |> fetch_targets_by_id()

    Enum.reduce(rows, %{}, fn {pursuit, unit}, acc ->
      key = {pursuit.tmdb_id, pursuit.tmdb_type, unit.season_number, unit.episode_number}
      value = {pursuit, Map.get(targets_by_id, unit.current_target_id)}

      Map.update(acc, key, value, fn {current, _target} = existing ->
        if outranks?(pursuit, current), do: value, else: existing
      end)
    end)
  end

  defp outranks?(%Pursuit{state: "active"}, %Pursuit{state: state}) when state != "active", do: true
  defp outranks?(%Pursuit{state: state}, %Pursuit{state: "active"}) when state != "active", do: false

  defp outranks?(%Pursuit{} = candidate, %Pursuit{} = current),
    do: DateTime.after?(candidate.updated_at, current.updated_at)

  # One dynamic per nil/non-nil shape so Ecto sees only top-level
  # `^interpolation`s in the outer `dynamic`.
  defp key_predicate({id, type, nil, nil}) do
    dynamic(
      [p, u],
      p.tmdb_id == ^id and p.tmdb_type == ^type and
        is_nil(u.season_number) and is_nil(u.episode_number)
    )
  end

  defp key_predicate({id, type, season, nil}) do
    dynamic(
      [p, u],
      p.tmdb_id == ^id and p.tmdb_type == ^type and
        u.season_number == ^season and is_nil(u.episode_number)
    )
  end

  defp key_predicate({id, type, nil, episode}) do
    dynamic(
      [p, u],
      p.tmdb_id == ^id and p.tmdb_type == ^type and
        is_nil(u.season_number) and u.episode_number == ^episode
    )
  end

  defp key_predicate({id, type, season, episode}) do
    dynamic(
      [p, u],
      p.tmdb_id == ^id and p.tmdb_type == ^type and
        u.season_number == ^season and u.episode_number == ^episode
    )
  end

  @doc "Lists active pursuits as `PursuitRow` view-models for the Downloads index."
  @spec list_active_rows() :: [PursuitRow.t()]
  def list_active_rows, do: list_rows(:active)

  @doc """
  Lists pursuits as `PursuitRow` view-models, filtered by lifecycle bucket.

  - `:active`       — `state == :active` (in-flight; may or may not be awaiting decision)
  - `:failed`       — `state == :exhausted`
  - `:cancelled`    — `state == :cancelled`
  - `:succeeded`    — `state == :satisfied`
  - `:all_terminal` — every non-in-flight state (satisfied + exhausted + cancelled)

  Ordered newest-updated first. Each row pairs the pursuit with its
  `current_target` via `fetch_targets_by_id/1`, so `release_title` and
  `target_status` come from the most recent attempt.

  `limit:` caps the read (newest first) — the History window and the
  Downloads ledger glimpse only ever show a slice, so neither pays for
  the whole terminal table.

  `search:` narrows in SQL by case-insensitive substring (SQLite `LIKE`
  semantics — ASCII case folding) against the pursuit title or any of
  the pursuit's targets' `release_title`. LIKE wildcards in the needle
  are treated as literals. Searching the query keeps a bounded `limit:`
  window honest — the needle is matched against the whole archive, not
  the loaded slice.
  """
  @spec list_rows(:active | :failed | :cancelled | :succeeded | :all_terminal,
          limit: pos_integer(),
          search: String.t()
        ) :: [PursuitRow.t()]
  def list_rows(filter, opts \\ []) do
    states = states_for_filter(filter)

    pursuits =
      from(p in Pursuit, as: :pursuit)
      |> where([p], p.state in ^states)
      |> apply_search(opts[:search])
      |> order_by([p], desc: p.updated_at)
      |> maybe_limit(opts[:limit])
      |> Repo.all()

    rows_for(pursuits)
  end

  @doc """
  The downloads that gave up on something nobody has dealt with yet
  (`Pursuits.Unresolved`), as rows for the Activity tab's Failed group.
  """
  @spec list_unresolved_rows() :: [PursuitRow.t()]
  def list_unresolved_rows, do: rows_for(Unresolved.pursuits())

  defp rows_for(pursuits) do
    units_by_pursuit = Units.for_pursuits(Enum.map(pursuits, & &1.id))

    current_targets =
      units_by_pursuit
      |> Map.values()
      |> List.flatten()
      |> Enum.map(& &1.current_target_id)
      |> Enum.reject(&is_nil/1)
      |> fetch_targets_by_id()

    # Read once for the whole page: the clock, the hand-off window, the hold
    # and the client's reachability are properties of the system, not of a row.
    context = StatusContext.load()

    Enum.map(pursuits, fn pursuit ->
      units = Map.get(units_by_pursuit, pursuit.id, [])
      # The row renders the lead thread (Units.lead_of/1); per-unit
      # drill-down lands with campaign Phase 1c.
      lead_unit = Units.lead_of(units)
      target = lead_unit && Map.get(current_targets, lead_unit.current_target_id)

      build_row(pursuit, units, lead_unit, target, current_targets, context)
    end)
  end

  # Resolves the post-download lifecycle location of a target's file as a
  # batched membership test (no per-pursuit query). `:in_review` when the
  # captured `content_path` is sitting in the review queue, else `:none`.
  # Library-landing isn't checked here — the reconciler satisfies a landed
  # pursuit, so it leaves the active list rather than rendering a stage.
  defp download_location(%Target{content_path: content_path}, pending_paths)
       when is_binary(content_path) do
    if MapSet.member?(pending_paths, content_path), do: :in_review, else: :none
  end

  defp download_location(_target, _pending_paths), do: :none

  defp maybe_limit(query, nil), do: query
  defp maybe_limit(query, cap), do: limit(query, ^cap)

  defp apply_search(query, search) when search in [nil, ""], do: query

  defp apply_search(query, search) when is_binary(search) do
    pattern = "%" <> escape_like(search) <> "%"

    release_match =
      from(t in Target,
        where:
          t.pursuit_id == parent_as(:pursuit).id and
            fragment("? LIKE ? ESCAPE '\\'", t.release_title, ^pattern)
      )

    where(
      query,
      [p],
      fragment("? LIKE ? ESCAPE '\\'", p.title, ^pattern) or exists(release_match)
    )
  end

  # LIKE metacharacters in the user's needle are literals, not wildcards.
  defp escape_like(needle) do
    String.replace(needle, ["\\", "%", "_"], fn char -> "\\" <> char end)
  end

  defp states_for_filter(:active), do: State.in_flight()
  defp states_for_filter(:failed), do: ["exhausted"]
  defp states_for_filter(:cancelled), do: ["cancelled"]
  defp states_for_filter(:succeeded), do: ["satisfied"]
  defp states_for_filter(:all_terminal), do: State.terminal()

  @doc "Returns a `PursuitHeader` view-model for the detail page."
  @spec header_for(Ecto.UUID.t()) :: {:ok, PursuitHeader.t()} | {:error, :not_found}
  def header_for(id) do
    case fetch(id) do
      {:ok, pursuit} -> {:ok, header_from(pursuit)}
      {:error, :not_found} = error -> error
    end
  end

  @doc """
  Like `header_for/1` but skips the DB read — for callers that already
  hold the `%Pursuit{}`. Used by `load_pursuit_detail/1` to assemble all
  three view-models from one fetch instead of three.
  """
  @spec header_from(Pursuit.t()) :: PursuitHeader.t()
  def header_from(%Pursuit{} = pursuit) do
    units = Units.for_pursuit(pursuit.id)
    build_header(pursuit, units, covering_targets(units))
  end

  @doc """
  Refreshes only the queue-derived fields of an existing `PursuitStatus`
  view-model against a fresh queue snapshot, without re-reading the
  pursuit, target, or last-event row from the DB.

  Used on the LiveView's queue-tick path (1.5 s when subscribed) so the
  modal's download progress updates without firing three Repo queries on
  every snapshot. The static block (state, recipe, staleness, last
  activity) is unchanged — pursuit-lifecycle events still trigger a
  full reload via `status_from/2`.
  """
  @spec refresh_status_download(PursuitStatus.t(), QueueState.t()) :: PursuitStatus.t()
  def refresh_status_download(%PursuitStatus{pursuit: nil} = status, _queue_state), do: status

  # Same rule as the clause above: the memoisation handles are what this path
  # re-derives against, and a status built by hand carries none.
  def refresh_status_download(%PursuitStatus{context: nil} = status, _queue_state), do: status

  def refresh_status_download(%PursuitStatus{} = status, %QueueState{} = queue_state) do
    queue_items = queue_state.items
    queue_item = find_queue_match(status.target, queue_items)
    download = QueueMatcher.to_download(queue_item)

    # Reuse the stashed context's expensive reads (Settings, the review queue)
    # and refresh only what this tick actually changes: the queue, the client's
    # grade — which this very snapshot carries — and the clock, so a modal left
    # open still crosses the hand-off window.
    context = %{
      status.context
      | now: DateTime.utc_now(:second),
        client_reachable?: QueueState.answering?(queue_state),
        queue_items: queue_items
    }

    {current_action, next_step, actions} =
      PursuitStatus.derive(
        status.pursuit,
        status.unit,
        status.target,
        queue_item,
        download_location(status.target, context.pending_file_paths),
        context,
        status.fold
      )

    {current_action, downloads} =
      PursuitStatus.compose_downloads(
        current_action,
        all_downloads(status.units, status.targets, status.target, queue_items)
      )

    if status.download == download and status.downloads == downloads do
      status
    else
      %{
        status
        | context: context,
          current_action: current_action,
          next_step: next_step,
          available_actions: actions,
          download: download,
          downloads: downloads
      }
    end
  end

  @doc """
  Builds the full `PursuitStatus` view-model — identity, current activity,
  available manual triggers, staleness — from a `%Pursuit{}` the caller
  already holds, so there is no DB read. Uses the cached `QueueMonitor`
  snapshot for the live download field; pass a queue items list as the
  second argument to reuse a snapshot the caller already has (saves an
  ETS read on the LiveView's queue-tick path).

  The returned struct stashes the loaded pursuit + target so
  `refresh_status_download/2` can re-derive the dynamic fields without
  a second DB round-trip when a queue snapshot ticks in.
  """
  @spec status_from(Pursuit.t()) :: PursuitStatus.t()
  def status_from(%Pursuit{} = pursuit), do: status_from(pursuit, StatusContext.load())

  @doc """
  Variant taking a `StatusContext` the caller already holds — the queue tick,
  or a test that wants a known queue and clock.
  """
  @spec status_from(Pursuit.t(), StatusContext.t()) :: PursuitStatus.t()
  def status_from(%Pursuit{} = pursuit, %StatusContext{} = context) do
    units = Units.for_pursuit(pursuit.id)
    covering = covering_targets(units)
    build_status(pursuit, context, units, covering, build_unit_board(pursuit, units, covering))
  end

  # The status over the loaded units and covering targets: the lead unit's
  # thread for the current action, every unit's current job for the strips,
  # and the board's fold for the terminal copy.
  defp build_status(
         %Pursuit{} = pursuit,
         %StatusContext{} = context,
         units,
         covering,
         %UnitBoard{} = board
       ) do
    queue_items = context.queue_items
    targets_by_id = Map.new(covering, fn {target, _units} -> {target.id, target} end)
    unit = Units.lead_of(units)
    target = unit && Map.get(targets_by_id, unit.current_target_id)
    queue_item = find_queue_match(target, queue_items)
    location = download_location(target, context.pending_file_paths)
    fold = UnitBoard.fold(board)

    {current_action, next_step, actions} =
      PursuitStatus.derive(pursuit, unit, target, queue_item, location, context, fold)

    {current_action, downloads} =
      PursuitStatus.compose_downloads(
        current_action,
        all_downloads(units, targets_by_id, target, queue_items)
      )

    last_activity_at = latest_event_at(pursuit.id)
    state = String.to_existing_atom(pursuit.state)

    %PursuitStatus{
      pursuit_id: pursuit.id,
      state: state,
      origin: String.to_existing_atom(pursuit.origin),
      search_queries: search_queries_for(PursuitRecipe.for_unit(pursuit, unit)),
      current_action: current_action,
      next_step: next_step,
      download: QueueMatcher.to_download(queue_item),
      downloads: downloads,
      staleness: staleness_for(state, last_activity_at),
      last_activity_at: last_activity_at,
      available_actions: actions,
      pursuit: pursuit,
      unit: unit,
      target: target,
      units: units,
      targets: targets_by_id,
      fold: fold,
      context: context
    }
  end

  # The thread the detail modal renders — Units.lead_of/1 is the single
  # definition of "which unit a pursuit-scoped surface acts on" (ADR-055).
  defp lead_unit(%Pursuit{} = pursuit), do: Units.lead(pursuit.id)

  # Every distinct current target's live queue match, lead target first —
  # a composite pursuit has several torrents in flight at once and the
  # modal must show them all (same plural rule as the index pairing).
  defp all_downloads(units, targets_by_id, lead_target, queue_items) do
    units
    |> Enum.map(&Map.get(targets_by_id, &1.current_target_id))
    |> Enum.reject(&is_nil/1)
    |> then(fn list -> if lead_target, do: [lead_target | list], else: list end)
    |> Enum.uniq_by(& &1.id)
    |> Enum.flat_map(fn %Target{} = t ->
      case find_queue_match(t, queue_items) do
        nil ->
          []

        item ->
          [%{item_id: item.id, download: QueueMatcher.to_download(item), release_title: t.release_title}]
      end
    end)
    # Several targets can resolve to ONE torrent (a re-pick keeps the
    # durable infohash, so the old seeking target still matches) — one
    # bar per torrent, preferring the entry that knows its release name.
    |> Enum.sort_by(&is_nil(&1.release_title))
    |> Enum.uniq_by(& &1.item_id)
    |> Enum.map(&Map.delete(&1, :item_id))
  end

  @doc """
  Everything the pursuit window draws, from one read.

  Loads the pursuit's units once, every target covering them once (through
  the coverage join), and its events, and builds the header, the status,
  History and the coverage board from them. The `Timeline.Resolver` the
  events are read through comes from the same units and targets the board
  draws, so an event's episode and release are the board's; the header's
  scope and facts and the status's fold read the same rows.
  """
  @spec detail_for(Pursuit.t()) :: %{
          header: PursuitHeader.t(),
          status: PursuitStatus.t(),
          timeline: Timeline.t(),
          unit_board: UnitBoard.t()
        }
  def detail_for(%Pursuit{} = pursuit) do
    units = Units.for_pursuit(pursuit.id)
    covering = covering_targets(units)
    board = build_unit_board(pursuit, units, covering)

    %{
      header: build_header(pursuit, units, covering),
      status: build_status(pursuit, StatusContext.load(), units, covering, board),
      timeline: Timeline.build(pursuit.id, events_for(pursuit.id), Resolver.new(covering)),
      unit_board: board
    }
  end

  # Every target covering one of the units, each with the units it covers
  # (in position order) — one query through `acquisition_target_units`.
  defp covering_targets([]), do: []

  defp covering_targets(units) do
    units_by_id = Map.new(units, &{&1.id, &1})
    unit_ids = Map.keys(units_by_id)

    from(tu in MediaCentaur.Acquisition.Pursuits.TargetUnit,
      join: t in Target,
      on: t.id == tu.target_id,
      where: tu.unit_id in ^unit_ids,
      select: {t, tu.unit_id}
    )
    |> Repo.all()
    |> Enum.reduce(%{}, fn {target, unit_id}, acc ->
      Map.update(acc, target.id, {target, [unit_id]}, fn {t, ids} -> {t, [unit_id | ids]} end)
    end)
    |> Map.values()
    |> Enum.sort_by(fn {target, _ids} -> target.inserted_at end, {:asc, DateTime})
    |> Enum.map(fn {target, ids} ->
      {target, ids |> Enum.map(&Map.fetch!(units_by_id, &1)) |> Enum.sort_by(& &1.position)}
    end)
  end

  # The per-unit coverage board (ADR-055): one row per unit with its
  # current release; the modal renders it for multi-unit pursuits.
  defp build_unit_board(%Pursuit{} = pursuit, units, covering) do
    targets_by_id = Map.new(covering, fn {target, _units} -> {target.id, target} end)

    rows =
      Enum.map(units, fn unit ->
        target = Map.get(targets_by_id, unit.current_target_id)
        awaiting? = UnitState.awaiting_decision?(unit)
        attempts = attempts_for(unit, covering)

        %UnitBoard.Row{
          id: unit.id,
          label: unit.label || unit.query || pursuit.title,
          state: unit_state_to_atom(unit.state),
          season_number: unit.season_number,
          release_title: target && target.release_title,
          awaiting_decision?: awaiting?,
          # Awaiting units pivot through the decision card, not the
          # board — offering both would race the user against themselves.
          actionable?: unit.state == "active" and not awaiting?,
          attempts: attempts,
          attempt_count: length(attempts)
        }
      end)

    %UnitBoard{
      pursuit_id: pursuit.id,
      wanted: max(length(units), 1),
      satisfied: Enum.count(units, &(&1.state == "satisfied")),
      units: rows,
      groups: UnitBoard.group_rows(rows)
    }
  end

  # Every release tried for the unit, newest first, read off the targets
  # covering it. A satisfied unit's current target is its landing whatever
  # the target row says (cancelling the download marks every target).
  defp attempts_for(%Unit{} = unit, covering) do
    covering
    |> Enum.filter(fn {_target, units} -> Enum.any?(units, &(&1.id == unit.id)) end)
    |> Enum.map(fn {target, _units} -> attempt(unit, target) end)
    |> Enum.sort_by(& &1.started_at, {:desc, DateTime})
  end

  defp attempt(%Unit{} = unit, %Target{} = target) do
    %UnitBoard.Attempt{
      target_id: target.id,
      release_title: target.release_title || target.title,
      quality: target.quality,
      size_bytes: release_value(target.release, :size_bytes),
      indexer: release_value(target.release, :indexer_name),
      started_at: target.inserted_at,
      ended_at: target.cancelled_at || target.acquired_at,
      detail: target.failure_reason,
      outcome: attempt_outcome(unit, target)
    }
  end

  defp attempt_outcome(%Unit{state: "satisfied", current_target_id: id}, %Target{id: id}), do: :landed
  defp attempt_outcome(_unit, %Target{status: "succeeded"}), do: :landed
  defp attempt_outcome(_unit, %Target{status: "failed"}), do: :failed

  defp attempt_outcome(_unit, %Target{status: "cancelled", cancelled_reason: reason}),
    do: if(reason == CancelReasons.pursuit_cancelled(), do: :abandoned, else: :stopped)

  # Still downloading, for the units that did not move to another release.
  defp attempt_outcome(%Unit{current_target_id: id}, %Target{id: id}), do: :trying
  defp attempt_outcome(_unit, _target), do: :stopped

  # The indexer's release map, when the target kept one (string or atom keys).
  defp release_value(%{} = release, key),
    do: Map.get(release, key) || Map.get(release, Atom.to_string(key))

  defp release_value(_release, _key), do: nil

  defp unit_state_to_atom("active"), do: :active
  defp unit_state_to_atom("satisfied"), do: :satisfied
  defp unit_state_to_atom("exhausted"), do: :exhausted
  defp unit_state_to_atom("cancelled"), do: :cancelled

  @doc "What withdrawing the open question leads to (`Units.withdrawal/1`)."
  @spec withdrawal(Pursuit.t()) :: :keep | :skip | :search | nil
  defdelegate withdrawal(pursuit), to: Units

  @doc """
  The prompt of the pursuit's most recent `user_decision_requested`
  event — what the worker said when it handed the decision over — or
  nil when nobody has asked yet.
  """
  @spec latest_decision_prompt(Ecto.UUID.t()) :: String.t() | nil
  def latest_decision_prompt(pursuit_id) do
    Event
    |> where([e], e.pursuit_id == ^pursuit_id and e.kind == "user_decision_requested")
    |> order_by([e], desc: e.occurred_at)
    |> limit(1)
    |> select([e], e.payload["prompt"])
    |> Repo.one()
  end

  @doc """
  Returns events for a pursuit, newest first. Empty list for unknown
  pursuit_id — events with nilified `pursuit_id` are not surfaced here.
  """
  @spec events_for(Ecto.UUID.t()) :: [Event.t()]
  def events_for(pursuit_id) do
    Event
    |> where([e], e.pursuit_id == ^pursuit_id)
    |> order_by([e], desc: e.occurred_at)
    |> Repo.all()
  end

  @doc """
  Returns active pursuits with a unit covering the given landing.

  Accepts `%{tmdb_id, tmdb_type}`, optionally with `:season_number`, and
  with the episode range the landed file covers as `:episode_number` (its
  first) and `:episode_count`. A TV pursuit matches when one of its units
  names an episode of the range, or has no scope of its own (a
  series-level unit stands
  for every episode; a season-level unit for every episode of its
  season). A nil part on the landing is a wildcard. Movie pursuits match
  by `tmdb_id` alone.

  Only matches pursuits with `recipe_type = "tmdb"` — query-recipe
  pursuits have no TMDB metadata to match against. Used by
  `Pursuits.InboundListener` to dispatch identity verification when a
  file lands for a tracked target.
  """
  @spec find_active_for_target(map()) :: [Pursuit.t()]
  def find_active_for_target(%{tmdb_id: tmdb_id, tmdb_type: "movie"}) when is_binary(tmdb_id) do
    Pursuit
    |> where([p], p.state == "active" and p.recipe_type == "tmdb")
    |> where([p], p.tmdb_id == ^tmdb_id and p.tmdb_type == "movie")
    |> Repo.all()
  end

  def find_active_for_target(%{tmdb_id: tmdb_id, tmdb_type: "tv"} = target) when is_binary(tmdb_id) do
    season = Map.get(target, :season_number)
    episodes = landed_episodes(target)

    Pursuit
    |> join(:inner, [p], u in Unit, on: u.pursuit_id == p.id)
    |> where([p, u], p.state == "active" and p.recipe_type == "tmdb")
    |> where([p, u], p.tmdb_id == ^tmdb_id and p.tmdb_type == "tv")
    |> where([p, u], ^unit_covers(season, episodes))
    |> distinct(true)
    |> Repo.all()
  end

  def find_active_for_target(_), do: []

  # A nil part on either side is a wildcard: a unit without a season
  # stands for the series, one without an episode for its season.
  defp unit_covers(season, episodes) do
    dynamic(
      [p, u],
      is_nil(u.season_number) or
        (^season_part(season) and (is_nil(u.episode_number) or ^episode_part(episodes)))
    )
  end

  defp season_part(nil), do: dynamic(true)
  defp season_part(season), do: dynamic([p, u], u.season_number == ^season)

  defp episode_part(nil), do: dynamic(true)

  defp episode_part(first..last//1),
    do: dynamic([p, u], u.episode_number >= ^first and u.episode_number <= ^last)

  @doc """
  The episode numbers a landing names, as a range, or `nil` when it names
  none (a season-only landing). A landing that names an episode always
  states the count.
  """
  @spec landed_episodes(map()) :: Range.t() | nil
  def landed_episodes(%{episode_number: first, episode_count: count})
      when is_integer(first) and is_integer(count), do: first..(first + count - 1)//1

  def landed_episodes(landing) when not is_map_key(landing, :episode_number), do: nil

  @doc """
  Returns the target the pursuit's lead unit is currently chasing, if
  any (ADR-055 — targets are unit-scoped; this is the pursuit-level
  convenience used by detail assembly).
  """
  @spec current_target(Pursuit.t()) :: Target.t() | nil
  def current_target(%Pursuit{} = pursuit) do
    case lead_unit(pursuit) do
      nil -> nil
      %Unit{} = unit -> Units.current_target(unit)
    end
  end

  @doc """
  Returns the most recently inserted target linked to a pursuit
  (regardless of which is the pursuit's `current_target_id` — useful
  for history queries that want "the latest attempt").
  """
  @spec latest_target(Ecto.UUID.t()) :: {:ok, Target.t()} | {:error, :not_found}
  def latest_target(pursuit_id) do
    target =
      Target
      |> where([t], t.pursuit_id == ^pursuit_id)
      |> order_by([t], desc: t.inserted_at)
      |> limit(1)
      |> Repo.one()

    case target do
      nil -> {:error, :not_found}
      %Target{} = target -> {:ok, target}
    end
  end

  # --- ViewModel assembly ----------------------------------------------------

  defp fetch_targets_by_id([]), do: %{}

  defp fetch_targets_by_id(ids) do
    Target
    |> where([t], t.id in ^ids)
    |> Repo.all()
    |> Map.new(fn target -> {target.id, target} end)
  end

  defp build_row(%Pursuit{} = pursuit, units, lead_unit, target, current_targets, context) do
    {release_title, target_status, torrent_hash} =
      case target do
        %Target{release_title: rt, status: status, torrent_hash: hash} ->
          {rt, status_to_atom(status), hash}

        nil ->
          {nil, nil, nil}
      end

    # Status line for the index card. Queue-state-aware status takes
    # over at render time inside the row component when a download
    # footer is paired — derive here without a queue item so the row
    # is independent of QueueMonitor cadence.
    {status, _next_step, _actions} =
      PursuitStatus.derive(
        pursuit,
        lead_unit,
        target,
        nil,
        download_location(target, context.pending_file_paths),
        context,
        UnitBoard.Fold.from_states(
          Enum.map(units, &{unit_state_to_atom(&1.state), UnitState.awaiting_decision?(&1)})
        )
      )

    {season_number, episode_number} = row_scope(units, lead_unit)

    %PursuitRow{
      id: pursuit.id,
      title: pursuit.title,
      state: state_to_atom(pursuit.state),
      updated_at: pursuit.updated_at,
      awaiting_decision?: Enum.any?(units, &UnitState.awaiting_decision?/1),
      season_number: season_number,
      episode_number: episode_number,
      release_title: release_title,
      target_status: target_status,
      status: status,
      normalized_release_title: release_title && Identity.normalize_title(release_title),
      torrent_hash: torrent_hash,
      pairing_keys: pairing_keys(units, target, current_targets),
      units_wanted: max(length(units), 1),
      units_satisfied: Enum.count(units, &(&1.state == "satisfied")),
      door: if(pursuit.recipe_type == "tmdb", do: :media, else: :query),
      unit_states: Enum.map(units, & &1.state)
    }
  end

  # A single-unit pursuit is labelled with its unit's episode; a
  # composite shows unit counts instead, so the label stays unscoped.
  defp row_scope([_single], %Unit{season_number: season, episode_number: episode}), do: {season, episode}

  defp row_scope(_units, _lead_unit), do: {nil, nil}

  # One pairing identity per distinct current target across the units,
  # lead target first — a composite pursuit has several grabs in the
  # client at once and the queue matcher must claim them all.
  defp pairing_keys(units, lead_target, current_targets) do
    units
    |> Enum.map(&Map.get(current_targets, &1.current_target_id))
    |> Enum.reject(&is_nil/1)
    |> then(fn targets -> if lead_target, do: [lead_target | targets], else: targets end)
    |> Enum.uniq_by(& &1.id)
    |> Enum.map(fn %Target{} = t -> {t.torrent_hash, t.release_title} end)
    |> Enum.reject(fn {hash, title} -> is_nil(hash) and is_nil(title) end)
  end

  # Explicit string→atom mapping for the row VM so the function doesn't
  # depend on atom-loading side effects from other modules being
  # compiled into the same release. The pursuit `state` column is
  # constrained by `Pursuits.State` to these five values.
  defp state_to_atom("active"), do: :active
  defp state_to_atom("satisfied"), do: :satisfied
  defp state_to_atom("partial"), do: :partial
  defp state_to_atom("exhausted"), do: :exhausted
  defp state_to_atom("cancelled"), do: :cancelled

  defp status_to_atom(nil), do: nil
  defp status_to_atom("seeking"), do: :seeking
  defp status_to_atom("grabbing"), do: :grabbing
  defp status_to_atom("acquired"), do: :acquired
  defp status_to_atom("succeeded"), do: :succeeded
  defp status_to_atom("failed"), do: :failed
  defp status_to_atom("cancelled"), do: :cancelled

  # The recipe is the lead unit's (ADR-055): the pursuit row names the
  # title, the unit names the episode, and the modal acts on the lead.
  defp build_header(%Pursuit{} = pursuit, units, covering) do
    artwork = header_artwork(pursuit)

    %PursuitHeader{
      id: pursuit.id,
      title: pursuit.title,
      state: String.to_existing_atom(pursuit.state),
      awaiting_decision?: Enum.any?(units, &UnitState.awaiting_decision?/1),
      recipe: PursuitRecipe.for_unit(pursuit, Units.lead_of(units)),
      scope_label: PursuitHeader.scope_label(pursuit, units),
      facts: PursuitHeader.facts(pursuit, length(covering), DateTime.utc_now(:second)),
      criteria_summary: summarize_criteria(pursuit.criteria),
      backdrop_url: artwork.backdrop_url,
      logo_url: artwork.logo_url
    }
  end

  # Local-only (disk) — the modal kicks the network `TmdbArtwork.ensure/2`
  # async when this comes back empty for a TMDB pursuit.
  defp header_artwork(%Pursuit{recipe_type: "tmdb", tmdb_id: tmdb_id} = pursuit)
       when not is_nil(tmdb_id) do
    pursuit.tmdb_type |> MediaCentaur.TmdbArtwork.urls(tmdb_id) |> Map.take([:backdrop_url, :logo_url])
  end

  defp header_artwork(_pursuit), do: %{backdrop_url: nil, logo_url: nil}

  # User-facing copy lives with the view model (`PursuitStatus.criteria_summary/1`).
  defp summarize_criteria(map), do: PursuitStatus.criteria_summary(map)

  # --- status_from helpers ---------------------------------------------------

  # `QueryBuilder.build/1` returns `[{query, opts}]` ordered best-to-worst.
  # The UI only needs the query strings, so we strip the opts here. Kept
  # pure (no DB, no Prowlarr) — the same list the worker iterates over
  # for that unit (`Jobs.PursueTarget` builds its criteria from the same
  # `Recipe.for_unit/2`).
  defp search_queries_for(%PursuitRecipe{} = recipe) do
    recipe
    |> PursuitRecipe.to_criteria()
    |> QueryBuilder.build()
    |> Enum.map(fn {query, _opts} -> query end)
  end

  defp find_queue_match(nil, _items), do: nil

  defp find_queue_match(%Target{} = target, items) when is_list(items),
    do: QueueMatcher.find_item(items, target.torrent_hash, target.release_title)

  defp latest_event_at(pursuit_id) do
    Event
    |> where([e], e.pursuit_id == ^pursuit_id)
    |> order_by([e], desc: e.occurred_at)
    |> limit(1)
    |> select([e], e.occurred_at)
    |> Repo.one()
  end

  # Graded for an active pursuit only: on a finished one, "last activity
  # 11 days ago" is the date it finished, not a warning.
  defp staleness_for(state, _ts) when state != :active, do: :fresh
  defp staleness_for(:active, nil), do: :very_stale

  defp staleness_for(:active, %DateTime{} = ts) do
    diff_seconds = DateTime.diff(DateTime.utc_now(:second), ts)

    cond do
      diff_seconds < 3600 -> :fresh
      diff_seconds < 86_400 -> :stale
      true -> :very_stale
    end
  end
end
