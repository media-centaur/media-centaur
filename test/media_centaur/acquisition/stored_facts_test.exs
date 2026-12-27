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

  describe "season_sizes/1" do
    test "is the aired count of each stored season, and TMDB's count of one not stored" do
      create_stored_series(4110, %{1 => 10})

      create_title_record(%{
        tmdb_id: 4110,
        media_type: :tv_series,
        payload: %{
          "id" => 4110,
          "name" => "Sample Show",
          "seasons" => [
            %{"season_number" => 0, "episode_count" => 3},
            %{"season_number" => 1, "episode_count" => 12},
            %{"season_number" => 2, "episode_count" => 8}
          ]
        }
      })

      # Season 1 is stored with ten aired episodes, whatever the show
      # payload announces; specials are not a season.
      assert StoredFacts.season_sizes("4110") == %{"1" => 10, "2" => 8}
    end

    test "is empty for a show the store does not hold, and for no id" do
      assert StoredFacts.season_sizes("4199") == %{}
      assert StoredFacts.season_sizes(nil) == %{}
    end
  end

  describe "air_dates/2" do
    test "is each episode's stored air date; nil where the store has none" do
      create_stored_series(4111, %{
        1 => [
          %{"episode_number" => 1, "air_date" => "2023-10-01", "name" => "A"},
          %{"episode_number" => 2, "air_date" => nil, "name" => "B"}
        ]
      })

      assert StoredFacts.air_dates("4111", [{1, 1}, {1, 2}, {2, 1}]) == %{
               {1, 1} => ~D[2023-10-01],
               {1, 2} => nil,
               {2, 1} => nil
             }
    end
  end

  describe "ensure_stored/2" do
    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client(self())
      :ok
    end

    test "fetches a show and a season the store has never held" do
      MediaCentaur.TmdbStubs.stub_get_tv_with_seasons(
        4112,
        MediaCentaur.TmdbStubs.tv_detail(%{
          "id" => 4112,
          "seasons" => [%{"season_number" => 1, "episode_count" => 2}]
        }),
        %{
          1 =>
            MediaCentaur.TmdbStubs.season_detail(%{
              "episodes" => [
                %{"episode_number" => 1, "air_date" => "2023-10-01", "name" => "A"},
                %{"episode_number" => 2, "air_date" => "2023-10-08", "name" => "B"}
              ]
            })
        }
      )

      assert :ok = StoredFacts.ensure_stored("4112", [1])

      assert StoredFacts.season_sizes("4112") == %{"1" => 2}
      assert StoredFacts.air_dates("4112", [{1, 2}]) == %{{1, 2} => ~D[2023-10-08]}
    end

    test "a failed fetch leaves the facts unknown" do
      MediaCentaur.TmdbStubs.stub_tmdb_error("/tv/4113", 500)

      assert :ok = StoredFacts.ensure_stored("4113", [1])

      assert StoredFacts.season_sizes("4113") == %{}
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

    test "stamps a movie's criteria with its first release and the day a retail copy can exist" do
      {:ok, _record} =
        MediaCentaur.TMDB.Store.record_fetched(
          {4106, :movie},
          %{
            "id" => 4106,
            "title" => "Sample Movie",
            "release_date" => "2026-06-01",
            "release_dates" => %{
              "results" => [
                %{
                  "iso_3166_1" => "US",
                  "release_dates" => [
                    %{"type" => 3, "release_date" => "2026-06-05T00:00:00.000Z"},
                    %{"type" => 4, "release_date" => "2026-08-01T00:00:00.000Z"}
                  ]
                }
              ]
            }
          },
          nil
        )

      criteria = %Criteria{type: :tmdb, tmdb_type: :movie, title: "Sample Movie", tmdb_id: "4106"}

      assert %{available_from: ~D[2026-06-01], retail_from: ~D[2026-08-01]} = StoredFacts.stamp(criteria)
    end

    test "typed-query criteria are returned as they are" do
      criteria = %Criteria{type: :prowlarr_query, title: "sample query", manual_query: "sample query"}

      assert StoredFacts.stamp(criteria) == criteria
    end
  end
end
