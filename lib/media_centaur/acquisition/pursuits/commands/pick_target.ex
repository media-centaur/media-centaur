defmodule MediaCentaur.Acquisition.Pursuits.Commands.PickTarget do
  @moduledoc """
  Records the user's chosen release as the new target — used by both
  the decision card ("Try this one") and the manual-search submit flow.

  Replaces v0.54/0.55's `RecordUserChoice` command, and unifies it
  with the manual-grab target-creation that previously lived inline
  in `Acquisition.grab/2`.

  The pick is recorded before anything is grabbed: the release becomes a
  `grabbing` target (`Targets.start_grabbing/4`) whose `Jobs.GrabTarget`
  hands it to Prowlarr (campaign durable-work, G1). Nothing here makes an
  HTTP request.

  ## What the pick covers

  The lead unit and, for a series, every other unfinished episode the picked
  release contains: a season pack brings them all, so whatever they were
  waiting on is no longer needed.

  ## Side effects

  Inside one Repo transaction:

  1. Write the picked release as a `grabbing` target covering those units,
     with its grab job (`Targets.start_grabbing/4`, which also points each
     unit at it and records the release as tried, so it is not suggested
     again).
  2. Every unit that was asked about (`Units.pick_scope/1`) stops waiting for
     a pick. One the release does not contain keeps the release or search it
     has, and searches again when it has neither.
  3. A target nothing waits on any more ends as `cancelled`
     (`"replaced_by_pick"`). A pack that other episodes still need goes on.
  4. Record `user_decision_recorded` + `fallback_initiated` events.

  After the transaction the ended targets' downloads are removed from the
  client.
  """

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.{CancelReasons, StoredFacts, Target, TargetEvents, TargetStatus}
  alias MediaCentaur.Acquisition.Pursuits.Commands.{ClientCleanup, Runner}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.Events.{FallbackInitiated, UserDecisionRecorded}
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Unit, Units, UnitState}
  alias MediaCentaur.Search.{ReleaseCoverage, SearchResult}
  alias MediaCentaur.Acquisition.Targets
  alias MediaCentaur.Repo

  @doc """
  Records the picked release on a pursuit.

  Required: `pursuit_id`, `result :: SearchResult.t()`, `choice_label :: String.t()`.
  Optional: `origin :: "auto" | "manual"` (defaults to `"manual"`).
  """
  @spec execute(map()) ::
          {:ok, Pursuit.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def execute(%{pursuit_id: id, result: %SearchResult{} = result, choice_label: label} = args)
      when is_binary(label) do
    origin = Map.get(args, :origin, "manual")

    log_label = fn pursuit ->
      "pursuit target picked — #{pursuit.title} — #{label}"
    end

    outcome =
      Runner.run(id, log_label, fn pursuit ->
        lead = Units.lead(pursuit.id)
        asked = Units.pick_scope(pursuit)
        covered = covered_units(pursuit, lead, result)

        with {:ok, _grabbing} <- Targets.start_grabbing(pursuit, result, covered, origin: origin),
             :ok <- answer(pursuit, Enum.uniq_by(covered ++ asked, & &1.id)),
             ended = end_unneeded(covered),
             {:ok, _event} <- record_events(pursuit, lead, label) do
          {:ok, {pursuit, ended}}
        end
      end)

    with {:ok, {pursuit, ended}} <- outcome do
      Enum.each(ended, &Acquisition.broadcast_update(%TargetEvents.Cancelled{target: &1}))

      ClientCleanup.stop_downloads(
        pursuit.title,
        for(%{torrent_hash: hash} when hash != nil <- ended, do: hash)
      )

      {:ok, pursuit}
    end
  end

  defp record_events(pursuit, lead, label) do
    now = DateTime.utc_now(:second)

    with {:ok, _event} <-
           Events.record(%UserDecisionRecorded{
             pursuit_id: pursuit.id,
             pursuit_title: pursuit.title,
             occurred_at: now,
             choice: label
           }) do
      Events.record(%FallbackInitiated{
        pursuit_id: pursuit.id,
        pursuit_title: pursuit.title,
        occurred_at: now,
        previous_guid: List.last(lead.tried_release_guids || []),
        reason: "user_choice"
      })
    end
  end

  defp covered_units(%Pursuit{recipe_type: "tmdb", tmdb_type: "tv"} = pursuit, %Unit{} = lead, result) do
    scope = ReleaseCoverage.classify(result.title, StoredFacts.season_count(pursuit.tmdb_id))

    others =
      pursuit.id
      |> Units.for_pursuit()
      |> Enum.filter(fn unit ->
        unit.id != lead.id and not UnitState.terminal?(unit.state) and
          is_integer(unit.season_number) and is_integer(unit.episode_number) and
          ReleaseCoverage.covers?(scope, unit.season_number, unit.episode_number)
      end)

    [lead | others]
  end

  defp covered_units(%Pursuit{}, %Unit{} = lead, _result), do: [lead]

  # The question is answered for every unit it was about. The rows are read
  # again: the covered ones now point at the pick.
  defp answer(pursuit, units) do
    answered =
      Enum.map(units, fn unit ->
        unit |> Repo.reload!() |> Unit.clear_awaiting_decision_changeset() |> Repo.update!()
      end)

    stranded = Enum.reject(answered, &TargetStatus.cancellable?(target_status(&1)))

    with {:ok, _searches} <- Targets.seek_again(pursuit, stranded), do: :ok
  end

  defp target_status(unit) do
    case Units.current_target(unit) do
      nil -> :failed
      %Target{status: status} -> status
    end
  end

  # `units` as they were before the pick: what they pointed at then.
  defp end_unneeded(units) do
    units
    |> Enum.map(& &1.current_target_id)
    |> Enum.uniq()
    |> Enum.reject(&(is_nil(&1) or Units.waiting_on(&1) != []))
    |> Enum.map(&Repo.get!(Target, &1))
    |> Enum.filter(&TargetStatus.cancellable?(&1.status))
    |> Enum.map(&Repo.update!(Target.cancelled_changeset(&1, CancelReasons.replaced_by_pick())))
  end
end
