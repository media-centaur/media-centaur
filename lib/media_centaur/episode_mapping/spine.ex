defmodule MediaCentaur.EpisodeMapping.Spine do
  @moduledoc """
  Assembles a show's **canonical episode spine** from the TMDB store — the one impure step the pure engine depends
  on. The spine is always TMDB's ordered episodes (never the library's
  possibly-incomplete season rows), so it is the same source the correct
  detail view reads; the store holds them, and asks TMDB only for a
  season it has never held (ADR-071).

  `assemble/2` reads the show's season list, then each season's episodes,
  and marks each node `present?` from a caller-supplied present-set (the
  `{season, episode}` pairs the library already has linked — see
  `Library.ExternalIds.present_episode_keys/1`). It **degrades to an empty spine** on a
  show read error and **skips** any individual season that fails,
  mirroring `Acquisition.Cours.runs_for_season/2` — a missing spine yields
  no proposals rather than a crash.
  """

  alias MediaCentaur.EpisodeMapping.SpineNode
  alias MediaCentaur.TMDB
  require MediaCentaur.Log, as: Log

  @spec assemble(integer() | String.t(), MapSet.t({integer(), integer()})) :: [SpineNode.t()]
  def assemble(tmdb_id, present_keys) do
    case TMDB.Store.ensure({tmdb_id, :tv_series}) do
      {:ok, %{payload: data}} ->
        data
        |> Map.get("seasons", [])
        |> Enum.map(& &1["season_number"])
        |> Enum.reject(&is_nil/1)
        |> Enum.sort()
        |> Enum.flat_map(&stored_season_nodes(tmdb_id, &1, present_keys))

      {:error, reason} ->
        log_tmdb_failure(reason, "show #{tmdb_id}")
        []
    end
  end

  @doc """
  One season's nodes from a TMDB season payload the caller already holds.
  Import judges a file against the season its name claims, which it has
  just fetched; `assemble/2` builds every season the same way.
  """
  @spec season_nodes(integer(), map(), MapSet.t({integer(), integer()})) :: [SpineNode.t()]
  def season_nodes(season_number, %{} = season_payload, present_keys) do
    season_payload
    |> Map.get("episodes", [])
    |> Enum.map(&node(season_number, &1, present_keys))
  end

  defp stored_season_nodes(tmdb_id, season_number, present_keys) do
    case TMDB.Store.ensure_season(tmdb_id, season_number) do
      {:ok, %{payload: season_data}} ->
        season_nodes(season_number, season_data, present_keys)

      {:error, reason} ->
        log_tmdb_failure(reason, "show #{tmdb_id} season #{season_number}")
        []
    end
  end

  # A silent `[]` here read as "no proposals" to the user; a rejected key
  # is the case that must not hide (the same routing as Discovery's).
  defp log_tmdb_failure(reason, what) do
    if TMDB.Client.auth_failure?(reason) do
      {:http_error, status, _} = reason

      Log.error(
        :pipeline,
        "TMDB API key rejected (HTTP #{status}) — episode-mapping spine for #{what} is empty; " <>
          "fix Settings → TMDB"
      )
    else
      Log.warning(:pipeline, "episode mapping — TMDB fetch failed for #{what}: #{inspect(reason)}")
    end
  end

  # TMDB dates an undated episode as "" rather than omitting it.
  defp air_date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> date
      {:error, _reason} -> nil
    end
  end

  defp air_date(nil), do: nil

  # TMDB gives a runtime in minutes, and 0 or nothing for one it lacks.
  defp runtime_seconds(minutes) when is_integer(minutes) and minutes > 0, do: minutes * 60
  defp runtime_seconds(_missing), do: nil

  defp node(season_number, episode, present_keys) do
    number = episode["episode_number"]

    %SpineNode{
      season: season_number,
      episode: number,
      title: episode["name"],
      air_date: air_date(episode["air_date"]),
      runtime_seconds: runtime_seconds(episode["runtime"]),
      present?: MapSet.member?(present_keys, {season_number, number})
    }
  end
end
