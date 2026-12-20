defmodule MediaCentaur.Acquisition.StoredFacts do
  @moduledoc """
  Stamps criteria with the facts about the wanted title that matching
  needs and identity does not carry, read from the TMDB store without a
  request. `stamp/1` is called wherever criteria are built for matching,
  so a fact reaches every search or none.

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
  existed. Criteria that already carry a date keep it — a plan unit holds
  its episode's air date, and the caller sets `available_from` from it.
  """

  alias MediaCentaur.EpisodeMapping.Spine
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
