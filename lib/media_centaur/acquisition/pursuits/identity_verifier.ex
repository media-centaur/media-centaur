defmodule MediaCentaur.Acquisition.Pursuits.IdentityVerifier do
  @moduledoc """
  Post-ingest landing satisfier for TMDB-recipe pursuits.

  Triggered by `Pursuits.InboundListener` when the pipeline publishes
  an entity for an active pursuit. Identity is already settled by the
  time this worker runs: the listener only dispatches when the
  published entity's TMDB id matches the pursuit's recipe, and the job
  args carry what landed: for TV the season and the episode range the
  file covers. **Provenance over filenames** (campaign:
  pursuit-identity-and-lifecycle) — this worker never re-derives
  identity from the release name; the filename-matching gate that once lived here cancelled a whole
  composite pursuit because a non-lead unit landed first.

  Behaviour per landing, for the units the file covers:

    * **Wanted and open** → record `:identity_verified` once for the file
      and dispatch `Commands.Satisfy` for those units and no others. A
      season pack's file concludes the episodes it holds; the pack's other
      episodes wait for their own files. The pursuit folds terminal only
      when every unit has concluded (`Refold`).
    * **None wanted, or all already terminal** → no-op. A landing for an
      episode the plan never asked for is library content, not a
      pursuit signal; a duplicate landing changes nothing.
    * **No unit identity in args** (legacy queued job, season-only
      publish) → no-op; `LibraryReconciler` owns the catch-up per tick.

  The worker exits silently when the pursuit no longer exists or is
  already terminal. Mismatch-style cancellation is retired here;
  `prowlarr_query` pursuits never reach this worker (the listener keys
  on TMDB identity) and are reconciled by `LibraryReconciler`'s
  release-name fallback.
  """

  # One verification per file event: repeat events for the same file
  # within a minute — a finished verification included — are dropped.
  use Oban.Worker,
    queue: :acquisition,
    unique: [period: 60, keys: [:pursuit_id, :file_path], states: :successful]

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.{Events, Pursuit, State, Unit, UnitState, Units}
  alias MediaCentaur.Acquisition.Pursuits.Commands.Satisfy
  alias MediaCentaur.Acquisition.Pursuits.Events.IdentityVerified
  alias MediaCentaur.Format

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"pursuit_id" => pursuit_id, "file_path" => file_path} = args}) do
    with {:ok, pursuit} <- load_active_pursuit(pursuit_id),
         [_ | _] = units <- landed_units(pursuit, args) do
      satisfy_units(pursuit, units, file_path)
    end

    :ok
  end

  defp load_active_pursuit(pursuit_id) do
    case Pursuits.fetch(pursuit_id) do
      {:ok, %Pursuit{state: state} = pursuit} ->
        if State.terminal?(state), do: :skip, else: {:ok, pursuit}

      {:error, :not_found} ->
        :skip
    end
  end

  # The open units this landing concludes. A TV landing carries the
  # season and the episode range of the file; a movie has a single unit.
  # Anything unresolvable is left to the LibraryReconciler safety net
  # rather than guessed.
  defp landed_units(%Pursuit{tmdb_type: "tv"} = pursuit, %{
         "season_number" => season,
         "episode_number" => first,
         "episode_count" => count
       }) do
    episodes = Pursuits.landed_episodes(%{episode_number: first, episode_count: count})

    pursuit.id
    |> Units.for_pursuit()
    |> Enum.filter(&(&1.season_number == season and &1.episode_number in episodes))
    |> case do
      [] ->
        Log.info(
          :acquisition,
          "landing ignored — #{pursuit.title} has no unit for " <>
            Format.episode_range_label(season, first, count)
        )

        []

      units ->
        open(units)
    end
  end

  defp landed_units(%Pursuit{tmdb_type: "tv"} = pursuit, _args) do
    Log.info(
      :acquisition,
      "landing without unit identity — deferring #{pursuit.title} to the library reconciler"
    )

    []
  end

  defp landed_units(%Pursuit{} = pursuit, _args), do: pursuit.id |> Units.lead() |> List.wrap() |> open()

  defp open(units), do: Enum.reject(units, &UnitState.terminal?(&1.state))

  defp satisfy_units(pursuit, units, file_path) do
    Log.info(
      :acquisition,
      "landing verified — #{pursuit.title} #{Enum.map_join(units, ", ", &unit_label/1)} " <>
        "(#{Path.basename(file_path)})"
    )

    {:ok, _event} =
      Events.record(%IdentityVerified{
        pursuit_id: pursuit.id,
        pursuit_title: pursuit.title,
        occurred_at: DateTime.utc_now(:second),
        file_path: file_path
      })

    Satisfy.execute(%{
      pursuit_id: pursuit.id,
      unit_ids: Enum.map(units, & &1.id),
      final_release_title: Path.basename(file_path)
    })
  end

  defp unit_label(%Unit{season_number: season, episode_number: episode})
       when is_integer(season) and is_integer(episode) do
    Format.episode_label(season, episode)
  end

  defp unit_label(_unit), do: ""
end
