defmodule MediaCentaur.Acquisition.StoredFactsTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.StoredFacts
  alias MediaCentaur.Search.Criteria

  defp tv_criteria(tmdb_id),
    do: %Criteria{type: :tmdb, tmdb_type: :tv, title: "Sample Show", tmdb_id: tmdb_id}

  defp store_show(tmdb_id, number_of_seasons) do
    create_title_record(%{
      tmdb_id: tmdb_id,
      media_type: :tv_series,
      payload: %{"id" => tmdb_id, "name" => "Sample Show", "number_of_seasons" => number_of_seasons}
    })
  end

  describe "season_count/1" do
    test "is the stored show's count of regular seasons" do
      store_show(4101, 1)
      store_show(4102, 7)

      assert StoredFacts.season_count("4101") == 1
      assert StoredFacts.season_count("4102") == 7
    end

    test "is nil for a show the store does not hold, and for no id" do
      assert StoredFacts.season_count("4199") == nil
      assert StoredFacts.season_count(nil) == nil
    end
  end

  describe "stamp/1" do
    test "stamps TV criteria with the stored season count" do
      store_show(4103, 1)

      assert StoredFacts.stamp(tv_criteria("4103")).season_count == 1
    end

    test "stamps TV criteria with the stored seasons' episode list" do
      store_show(4105, 1)

      {:ok, _season} =
        MediaCentaur.TMDB.Store.record_season_fetched(
          4105,
          1,
          MediaCentaur.TmdbStubs.season_detail(%{
            "season_number" => 1,
            "episodes" => [
              %{"episode_number" => 1, "name" => "The Arrival"},
              %{"episode_number" => 2, "name" => "The Second One"}
            ]
          }),
          nil
        )

      spine = StoredFacts.stamp(tv_criteria("4105")).spine

      assert Enum.map(spine, &{&1.season, &1.episode, &1.title}) ==
               [{1, 1, "The Arrival"}, {1, 2, "The Second One"}]

      assert StoredFacts.stamp(tv_criteria("4198")).spine == []
    end

    test "leaves the count empty when the store does not hold the show" do
      assert StoredFacts.stamp(tv_criteria("4198")).season_count == nil
    end

    test "a movie's criteria carry no season count" do
      store_show(4104, 1)

      criteria = %Criteria{type: :tmdb, tmdb_type: :movie, title: "Sample Movie", tmdb_id: "4104"}

      assert StoredFacts.stamp(criteria).season_count == nil
    end

    test "typed-query criteria are returned as they are" do
      criteria = %Criteria{type: :prowlarr_query, title: "sample query", manual_query: "sample query"}

      assert StoredFacts.stamp(criteria) == criteria
    end
  end
end
