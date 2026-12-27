defmodule MediaCentaur.Acquisition.StoredFacts do
  @moduledoc """
  The facts about the wanted title that choosing a release needs and
  identity does not carry, read from the TMDB store. No door passes one
  in and no plan or pursuit stores one, so a fact reaches every path that
  chooses or none.

  `stamp/1` puts the facts matching needs on criteria, wherever criteria
  are built. `season_sizes/1` and `air_dates/2` are the facts the solve
  needs. All three read without a request; `ensure_stored/2` is the one
  place that asks TMDB, once, for a title or season the store has never
  held, and a planning run calls it before it reads.

  ## Season count (TV)

  A show's count of regular seasons (`number_of_seasons`, specials not
  counted) decides how a release name with no season marker is read
  (`Parser.implied_season/1`, `Search.ReleaseCoverage.classify/2`). It is
  not identity and it changes when a show is renewed, so it is read here
  and not stored on a plan or a pursuit. `season_count/1` is the same
  read for a caller that has no criteria.

  ## Episode list (TV)

  The stored seasons as the episode-mapping spine, so `Search.Assessment`
  can refuse a single-episode release whose name carries another
  episode's title (`:numbering`). Seasons the store does not hold are
  not on it, and a release of one is not judged.

  ## Season sizes (TV)

  How many episodes of each season have aired
  (`ReleaseTracking.Calendar.season_sizes/3`): the denominator of
  `Plans.Fit`, which decides whether a pack is taken or offered. A
  season the store has no size for is absent or 0, and `Fit` then
  answers no: a pack whose size nobody knows is offered, never taken.

  ## Air dates (TV)

  Each wanted episode's air date, for `CoverageGuard`: a release cannot
  contain an episode that aired after it was published.

  ## First release date

  The date before which no release of the wanted unit can exist, so
  `Search.Assessment` rejects a candidate posted earlier
  (`:published_early`) — the fake uploaded under a film's name before the
  film is out, the pack encoded before the episode aired.

  A movie's date is the earliest TMDB knows for the film, of any kind
  (`TMDB.ReleaseWindow.first_release/1`): a festival premiere counts,
  because a genuine copy can follow one. An episode's date is its air
  date in the stored season.

  ## Retail release date (movie)

  Between a film's first release and its home release the only genuine
  copies are ones made in a theater. `retail_from` is the day a web or
  disc copy can first exist (`TMDB.ReleaseWindow.retail_from/1`), so
  `Search.Assessment` rejects a retail-quality candidate posted during
  the theatrical run under the same reason — the fake uploaded under a
  film's name the day after it opens.

  A title or season the store does not hold, or one TMDB has no date
  for, is left unstamped: nothing is rejected on a date nobody knows, and
  a show with no known season count is read as it was before the count
  existed. Criteria that already carry a date keep it.
  """

  alias MediaCentaur.EpisodeMapping.Spine
  alias MediaCentaur.ReleaseTracking.Calendar
  alias MediaCentaur.Search.Criteria
  alias MediaCentaur.TMDB.{Mapper, ReleaseWindow, Store}

  @spec stamp(Criteria.t()) :: Criteria.t()
  def stamp(%Criteria{type: :tmdb, tmdb_type: :tv, tmdb_id: tmdb_id} = criteria),
    do: first_release(%{criteria | season_count: season_count(tmdb_id), spine: spine(tmdb_id)})

  def stamp(%Criteria{} = criteria), do: first_release(criteria)

  defp spine(tmdb_id) when is_binary(tmdb_id) do
    Enum.flat_map(
      Store.seasons(tmdb_id),
      &Spine.season_nodes(&1.season_number, &1.payload, MapSet.new())
    )
  end

  defp spine(nil), do: []

  @doc "The stored show's count of regular seasons, or `nil` when the store does not hold it."
  @spec season_count(String.t() | nil) :: pos_integer() | nil
  def season_count(tmdb_id) when is_binary(tmdb_id) do
    case Store.get({tmdb_id, :tv_series}) do
      %{payload: %{"number_of_seasons" => count}} when is_integer(count) -> count
      _not_stored -> nil
    end
  end

  def season_count(nil), do: nil

  @doc """
  First contact for a series and the given seasons: each is fetched once
  when the store has never held it. A failed fetch leaves the fact
  unknown, which every reader here answers for.
  """
  @spec ensure_stored(String.t(), [pos_integer()]) :: :ok
  def ensure_stored(tmdb_id, seasons) when is_binary(tmdb_id) do
    with {:ok, _record} <- Store.ensure({tmdb_id, :tv_series}) do
      Enum.each(seasons, &Store.ensure_season(tmdb_id, &1))
    end

    :ok
  end

  @doc "Aired episodes per season of the stored show, keyed by season-number string; empty when the store does not hold it."
  @spec season_sizes(String.t() | nil) :: %{String.t() => non_neg_integer()}
  def season_sizes(tmdb_id) when is_binary(tmdb_id) do
    case Store.get({tmdb_id, :tv_series}) do
      %{payload: payload} when is_map(payload) ->
        season_payloads = tmdb_id |> Store.seasons() |> Enum.map(& &1.payload)
        Calendar.season_sizes(payload, season_payloads, Date.utc_today())

      _not_stored ->
        %{}
    end
  end

  def season_sizes(nil), do: %{}

  @doc "Each `{season, episode}`'s air date from the stored seasons; `nil` where the store has none."
  @spec air_dates(String.t() | nil, [{pos_integer(), pos_integer()}]) ::
          %{{pos_integer(), pos_integer()} => Date.t() | nil}
  def air_dates(tmdb_id, units) when is_binary(tmdb_id) do
    stored =
      for %{season_number: season, payload: %{"episodes" => episodes}} <- Store.seasons(tmdb_id),
          %{"episode_number" => episode, "air_date" => air_date} <- episodes,
          into: %{},
          do: {{season, episode}, Mapper.parse_date(air_date)}

    Map.new(units, &{&1, Map.get(stored, &1)})
  end

  def air_dates(nil, units), do: Map.new(units, &{&1, nil})

  defp first_release(
         %Criteria{type: :tmdb, tmdb_type: :movie, tmdb_id: tmdb_id, available_from: nil} = criteria
       )
       when is_binary(tmdb_id) do
    case Store.get({tmdb_id, :movie}) do
      %{payload: payload} when is_map(payload) ->
        window = ReleaseWindow.from_payload(payload, Date.utc_today())

        %{
          criteria
          | available_from: ReleaseWindow.first_release(window),
            retail_from: ReleaseWindow.retail_from(window)
        }

      _not_stored ->
        criteria
    end
  end

  defp first_release(
         %Criteria{
           type: :tmdb,
           tmdb_type: :tv,
           tmdb_id: tmdb_id,
           season_number: season,
           episode_number: episode,
           available_from: nil
         } = criteria
       )
       when is_binary(tmdb_id) and is_integer(season) and is_integer(episode) do
    with %{payload: %{"episodes" => episodes}} <- Store.get_season(tmdb_id, season),
         %{"air_date" => air_date} <- Enum.find(episodes, &(&1["episode_number"] == episode)) do
      %{criteria | available_from: Mapper.parse_date(air_date)}
    else
      _not_stored -> criteria
    end
  end

  defp first_release(%Criteria{} = criteria), do: criteria
end
