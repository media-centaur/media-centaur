defmodule MediaCentaur.Acquisition.Pursuits.Units do
  @moduledoc """
  Read-side queries over pursuit units.

  Units carry the attempt thread of a composite pursuit (ADR-055).
  Write-side transitions live in `Pursuits.Commands.*`; this module
  never mutates state.

  ## `single!/1` — the interim resolver

  Until the media-search campaign's batch-grab collapse lands, every
  pursuit has exactly one unit, and commands that historically took a
  `pursuit_id` resolve their unit through `single!/1`. It **raises**
  on a multi-unit pursuit — deliberately, so the first multi-unit
  composite trips loudly at every call site that still needs a
  unit-scoped argument instead of silently acting on the wrong unit.
  """

  import Ecto.Query

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, TargetUnit, Unit, UnitState}
  alias MediaCentaur.Acquisition.{Target, TargetStatus}
  alias MediaCentaur.Repo

  @spec fetch(Ecto.UUID.t()) :: {:ok, Unit.t()} | {:error, :not_found}
  def fetch(id) do
    case Repo.get(Unit, id) do
      nil -> {:error, :not_found}
      %Unit{} = unit -> {:ok, unit}
    end
  end

  @doc "All units of a pursuit, in stable display order."
  @spec for_pursuit(Ecto.UUID.t()) :: [Unit.t()]
  def for_pursuit(pursuit_id) do
    Unit
    |> where([u], u.pursuit_id == ^pursuit_id)
    |> order_by([u], asc: u.position, asc: u.inserted_at)
    |> Repo.all()
  end

  @doc """
  Units of many pursuits in one query, grouped by `pursuit_id` and in
  stable display order. Batch variant of `for_pursuit/1` for row
  assembly.
  """
  @spec for_pursuits([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => [Unit.t()]}
  def for_pursuits([]), do: %{}

  def for_pursuits(pursuit_ids) when is_list(pursuit_ids) do
    Unit
    |> where([u], u.pursuit_id in ^pursuit_ids)
    |> order_by([u], asc: u.position, asc: u.inserted_at)
    |> Repo.all()
    |> Enum.group_by(& &1.pursuit_id)
  end

  @doc """
  The pursuit's only unit. Raises on zero or many — see the moduledoc
  for why a raise (and not a quiet pick) is the right interim behavior.
  """
  @spec single!(Ecto.UUID.t()) :: Unit.t()
  def single!(pursuit_id) do
    case for_pursuit(pursuit_id) do
      [%Unit{} = unit] ->
        unit

      units ->
        raise ArgumentError,
              "expected pursuit #{pursuit_id} to have exactly one unit, got #{length(units)} — " <>
                "this call site needs a unit-scoped argument (ADR-055 rollout)"
    end
  end

  @doc """
  The unit a pursuit-scoped surface (detail modal, decision card,
  pursuit-level intervention) shows or acts on, until per-unit
  drill-down lands. Preference order: the active unit awaiting a
  decision, then the first active unit with a current target, then the
  first active unit, then the first unit at all. Nil for a unitless
  list.
  """
  @spec lead_of([Unit.t()]) :: Unit.t() | nil
  def lead_of(units) when is_list(units) do
    active = Enum.filter(units, &(&1.state == "active"))

    Enum.find(active, &(&1.awaiting_decision_at != nil)) ||
      Enum.find(active, &(&1.current_target_id != nil)) ||
      List.first(active) ||
      List.first(units)
  end

  @doc "Query-backed `lead_of/1` — loads the pursuit's units in display order first."
  @spec lead(Ecto.UUID.t()) :: Unit.t() | nil
  def lead(pursuit_id), do: pursuit_id |> for_pursuit() |> lead_of()

  @doc """
  The unfinished units a pick for `pursuit` applies to, the lead unit first.

  Units already waiting for a pick are the ones that were asked about.
  Otherwise it is what a request for the whole download covers: the units
  waiting on the lead unit's release or, when a series' lead unit has no
  release in hand, every episode without one. A failed pack leaves each of
  its episodes searching alone, so there is no shared release to name them by.
  A typed query's units are different searches, each with its own question, so
  only the lead's is meant.
  """
  @spec pick_scope(Pursuit.t()) :: [Unit.t()]
  def pick_scope(%Pursuit{id: pursuit_id} = pursuit) do
    active = active_for(pursuit_id)

    case {Enum.filter(active, &UnitState.awaiting_decision?/1), pursuit.recipe_type} do
      {[], _recipe} -> active |> lead_of() |> asked_with(active, pursuit)
      {awaiting, "tmdb"} -> awaiting
      {[lead | _], _query} -> [lead]
    end
  end

  @doc """
  What withdrawing the open question leads to: `:keep` when every unit it is
  about has a release in hand; `:skip` when it asks about a pack, the only
  release that has a unit, and declining ends that unit (`pack_questions/1`);
  else `:search`. Nil when no question is open, and for a typed query
  without a release: its search asks whenever it finds anything, so it would
  only ask again.
  """
  @spec withdrawal(Pursuit.t()) :: :keep | :skip | :search | nil
  def withdrawal(%Pursuit{} = pursuit) do
    asked = pursuit |> pick_scope() |> Enum.filter(&UnitState.awaiting_decision?/1)
    in_hand = release_in_hand_ids(asked)

    cond do
      asked == [] -> nil
      Enum.all?(asked, &MapSet.member?(in_hand, &1.current_target_id)) -> :keep
      pack_questions(asked) != [] -> :skip
      pursuit.recipe_type == "tmdb" -> :search
      true -> nil
    end
  end

  @doc """
  Those of `units` whose search stopped to ask about a pack
  (`Target.pack_question?/1`), each with that search's target. Searching
  again would find the same pack and ask again, so not picking ends them.
  """
  @spec pack_questions([Unit.t()]) :: [{Unit.t(), Target.t()}]
  def pack_questions(units) do
    ids = units |> Enum.map(& &1.current_target_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    questions =
      from(t in Target, where: t.id in ^ids)
      |> Repo.all()
      |> Enum.filter(&Target.pack_question?/1)
      |> Map.new(&{&1.id, &1})

    for unit <- units, target = questions[unit.current_target_id], do: {unit, target}
  end

  defp asked_with(nil, _active, _pursuit), do: []

  defp asked_with(%Unit{} = lead, active, pursuit) do
    in_hand = release_in_hand_ids(active)

    others =
      cond do
        MapSet.member?(in_hand, lead.current_target_id) ->
          Enum.filter(active, &(&1.current_target_id == lead.current_target_id))

        pursuit.recipe_type == "tmdb" ->
          Enum.reject(active, &MapSet.member?(in_hand, &1.current_target_id))

        true ->
          []
      end

    [lead | Enum.reject(others, &(&1.id == lead.id))]
  end

  defp release_in_hand_ids(units) do
    ids = units |> Enum.map(& &1.current_target_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    from(t in Target, where: t.id in ^ids, select: {t.id, t.status})
    |> Repo.all()
    |> Enum.filter(fn {_id, status} -> TargetStatus.release_in_hand?(status) end)
    |> MapSet.new(fn {id, _status} -> id end)
  end

  @doc """
  The active units waiting on a target: those that point at it. A unit that
  landed or moved to another release no longer needs it, though the coverage
  row stays as the record that it was tried (`covered_by/1`).
  """
  @spec waiting_on(Ecto.UUID.t()) :: [Unit.t()]
  def waiting_on(target_id) do
    Unit
    |> where([u], u.current_target_id == ^target_id and u.state == "active")
    |> order_by([u], asc: u.position)
    |> Repo.all()
  end

  @doc """
  The pursuit's units that are searching, each with the `seeking` target it
  holds: active, with no release, and not waiting for a person's pick (a
  search that stopped to ask is that person's now). What a replacement
  search chooses releases for, together (`Jobs.PursueTarget`).
  """
  @spec searching(Ecto.UUID.t()) :: [{Unit.t(), Target.t()}]
  def searching(pursuit_id) do
    Unit
    |> join(:inner, [u], t in Target, on: t.id == u.current_target_id)
    |> where([u, t], u.pursuit_id == ^pursuit_id and u.state == "active" and t.status == "seeking")
    |> where([u, _t], is_nil(u.awaiting_decision_at))
    |> order_by([u], asc: u.position)
    |> select([u, t], {u, t})
    |> Repo.all()
  end

  @doc "The units a target's release was chosen for, via the coverage join."
  @spec covered_by(Ecto.UUID.t()) :: [Unit.t()]
  def covered_by(target_id) do
    Unit
    |> join(:inner, [u], tu in TargetUnit, on: tu.unit_id == u.id)
    |> where([u, tu], tu.target_id == ^target_id)
    |> order_by([u], asc: u.position)
    |> Repo.all()
  end

  @doc "The unit's current target (the row pointed at by `current_target_id`), if any."
  @spec current_target(Unit.t()) :: Target.t() | nil
  def current_target(%Unit{current_target_id: nil}), do: nil
  def current_target(%Unit{current_target_id: id}), do: Repo.get(Target, id)

  @doc "Unit state strings for a pursuit — the input to `State.fold_units/1`."
  @spec states_for(Ecto.UUID.t()) :: [String.t()]
  def states_for(pursuit_id) do
    Unit
    |> where([u], u.pursuit_id == ^pursuit_id)
    |> select([u], u.state)
    |> Repo.all()
  end

  @doc """
  The releases that did not work for a title's episodes in any pursuit of it,
  keyed by `{season_number, episode_number}`: the one reading of "did not
  work", for a new plan and for a replacement search alike.

  A unit's `tried_release_guids` holds every release it grabbed, so what
  counts depends on the want:

  * An **open** want (Auto-grab, `open_want?: true`): every earlier grab left
    the want open, satisfied units included (a release that brought back a
    different film "satisfied" its unit). All count. Without this the same
    wrong film was grabbed once a day for five days.
  * A person asking for the title: a release that is downloading or that
    landed is not a failure. Only units that ended given up or cancelled
    count, so retrying a given-up episode never offers the same dead
    releases again.
  """
  @spec failed_releases(String.t(), String.t(), keyword()) :: %{
          {integer() | nil, integer() | nil} => [String.t()]
        }
  def failed_releases(tmdb_id, tmdb_type, opts) do
    Unit
    |> join(:inner, [u], p in Pursuit, on: p.id == u.pursuit_id)
    |> where([u, p], p.recipe_type == "tmdb" and p.tmdb_id == ^tmdb_id and p.tmdb_type == ^tmdb_type)
    |> counted_states(Keyword.fetch!(opts, :open_want?))
    |> select([u, _p], {u.season_number, u.episode_number, u.tried_release_guids})
    |> Repo.all()
    |> Enum.reduce(%{}, fn {season, episode, guids}, acc ->
      Map.update(acc, {season, episode}, guids || [], &Enum.uniq(&1 ++ (guids || [])))
    end)
  end

  defp counted_states(query, true), do: query
  defp counted_states(query, false), do: where(query, [u, _p], u.state in ^UnitState.terminal_failure())

  @doc """
  The releases a search for `unit` leaves out: those the unit tried itself,
  and those that did not work for its episode in any other pursuit of the
  title (`failed_releases/3`). A typed query has no title to read by.
  """
  @spec excluded_releases(Pursuit.t(), Unit.t()) :: MapSet.t(String.t())
  def excluded_releases(%Pursuit{} = pursuit, %Unit{} = unit) do
    own = unit.tried_release_guids || []
    MapSet.new(own ++ failed_elsewhere(pursuit, unit))
  end

  defp failed_elsewhere(
         %Pursuit{recipe_type: "tmdb", tmdb_id: tmdb_id, tmdb_type: tmdb_type} = pursuit,
         unit
       )
       when is_binary(tmdb_id) and is_binary(tmdb_type) do
    tmdb_id
    |> failed_releases(tmdb_type, open_want?: pursuit.origin == "auto")
    |> Map.get({unit.season_number, unit.episode_number}, [])
  end

  defp failed_elsewhere(%Pursuit{}, %Unit{}), do: []

  @doc """
  Why the unit's most recent releases ended, newest first: the
  `cancelled_reason` of the target of each of its last two tried releases
  (`nil` for one still live). `Policy.after_failure/2` reads it.
  """
  @spec recent_outcomes(Unit.t()) :: [String.t() | nil]
  def recent_outcomes(%Unit{id: unit_id, tried_release_guids: guids}) do
    recent = (guids || []) |> Enum.reverse() |> Enum.take(2)

    reasons =
      Target
      |> join(:inner, [t], tu in TargetUnit, on: tu.target_id == t.id)
      |> where([t, tu], tu.unit_id == ^unit_id and t.prowlarr_guid in ^recent)
      |> select([t, _tu], {t.prowlarr_guid, t.cancelled_reason})
      |> Repo.all()
      |> Map.new()

    Enum.map(recent, &Map.get(reasons, &1))
  end

  @doc "Every `active` unit of a pursuit."
  @spec active_for(Ecto.UUID.t()) :: [Unit.t()]
  def active_for(pursuit_id) do
    Unit
    |> where([u], u.pursuit_id == ^pursuit_id and u.state == "active")
    |> order_by([u], asc: u.position)
    |> Repo.all()
  end
end
