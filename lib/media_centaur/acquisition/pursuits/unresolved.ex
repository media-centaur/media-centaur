defmodule MediaCentaur.Acquisition.Pursuits.Unresolved do
  @moduledoc """
  The pursuits that gave up on something a person has not dealt with yet: the
  Activity tab's Failed group. A download that fails must not leave the page
  with the record of what was tried.

  A pursuit is unresolved while it has a unit that gave up and is still
  **open**. A given-up unit is closed by any of:

    * the person dismissing the pursuit (`Commands.Dismiss`,
      `Pursuit.dismissed_at`);
    * a later pursuit of the same title starting for the same episode or
      film: Search again, the Download button, Auto-grab. That pursuit is
      then the one to look at, and is listed itself if it gives up;
    * the episode or film being in the library, however it arrived.

  The last two are read, not stored: they are facts about other records, and
  a stored copy would go stale. A typed search has no title to read them by,
  so only a dismissal closes it.

  A cancelled unit is the person's own act and is never listed.
  """

  import Ecto.Query

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Unit}
  alias MediaCentaur.Library
  alias MediaCentaur.Repo

  # The two pursuit states that can hold a unit that gave up.
  @gave_up_states ~w(exhausted partial)

  @doc "The unresolved pursuits, most recently ended first."
  @spec pursuits() :: [Pursuit.t()]
  def pursuits do
    candidates =
      Pursuit
      |> where([p], p.state in ^@gave_up_states and is_nil(p.dismissed_at))
      |> order_by([p], desc: p.updated_at)
      |> Repo.all()

    open(candidates)
  end

  # Nothing gave up: nothing more to read. The sidebar's count asks on
  # every refresh, and this is the usual answer.
  defp open([]), do: []

  defp open(candidates) do
    gave_up = gave_up_units(candidates)
    starts = starts_by_unit(candidates)

    Enum.filter(candidates, fn pursuit ->
      gave_up
      |> Map.get(pursuit.id, [])
      |> Enum.any?(&open?(pursuit, &1, starts))
    end)
  end

  defp gave_up_units(pursuits) do
    ids = Enum.map(pursuits, & &1.id)

    Unit
    |> where([u], u.pursuit_id in ^ids and u.state == "exhausted")
    |> Repo.all()
    |> Enum.group_by(& &1.pursuit_id)
  end

  # Every pursuit of the candidates' titles, by the unit it was started for:
  # `{tmdb_id, tmdb_type, season, episode} => [{pursuit_id, inserted_at}]`.
  defp starts_by_unit(pursuits) do
    tmdb_ids = pursuits |> Enum.map(& &1.tmdb_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    Unit
    |> join(:inner, [u], p in Pursuit, on: p.id == u.pursuit_id)
    |> where([_u, p], p.recipe_type == "tmdb" and p.tmdb_id in ^tmdb_ids)
    |> select(
      [u, p],
      {{p.tmdb_id, p.tmdb_type, u.season_number, u.episode_number}, {p.id, p.inserted_at}}
    )
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp open?(%Pursuit{recipe_type: "tmdb"} = pursuit, %Unit{} = unit, starts),
    do: not started_again?(pursuit, unit, starts) and not in_library?(pursuit, unit)

  defp open?(%Pursuit{}, %Unit{}, _starts), do: true

  defp started_again?(%Pursuit{} = pursuit, %Unit{} = unit, starts) do
    starts
    |> Map.get({pursuit.tmdb_id, pursuit.tmdb_type, unit.season_number, unit.episode_number}, [])
    |> Enum.any?(fn {id, started_at} ->
      id != pursuit.id and DateTime.after?(started_at, pursuit.inserted_at)
    end)
  end

  defp in_library?(%Pursuit{tmdb_type: "tv", tmdb_id: tmdb_id}, %Unit{
         season_number: season,
         episode_number: episode
       })
       when is_integer(season) and is_integer(episode),
       do: match?({:ok, _path}, Library.ExternalIds.find_present_episode(tmdb_id, season, episode))

  defp in_library?(%Pursuit{tmdb_type: "movie", tmdb_id: tmdb_id}, %Unit{}),
    do: match?({:ok, _path}, Library.ExternalIds.find_present_movie(tmdb_id))

  defp in_library?(%Pursuit{}, %Unit{}), do: false
end
