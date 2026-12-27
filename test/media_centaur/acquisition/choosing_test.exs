defmodule MediaCentaur.Acquisition.ChoosingTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.Choosing
  alias MediaCentaur.Acquisition.Choosing.Choice
  alias MediaCentaur.Acquisition.Plans.MatchCriteria
  alias MediaCentaur.Acquisition.ChoiceParameters
  alias MediaCentaur.ProwlarrStubs
  alias MediaCentaur.TMDB.TitleIdentity

  setup do
    :ok = ProwlarrStubs.mark_ready!()
    :ok
  end

  defp series_parameters(units) do
    :ok = create_stored_series("246810", %{1 => 3, 2 => 10})

    %{tmdb_type: :tv, tmdb_id: "246810", title: "Sample Show"}
    |> TitleIdentity.new()
    |> MatchCriteria.from()
    |> ChoiceParameters.build(units, MapSet.new(), nil)
  end

  defp film_parameters do
    %{tmdb_type: :movie, tmdb_id: "246813", title: "Sample Movie", year: 2005}
    |> TitleIdentity.new()
    |> MatchCriteria.from()
    |> ChoiceParameters.build([:film], MapSet.new(), nil)
  end

  defp release(title, guid, seeders \\ 10) do
    %{"title" => title, "guid" => guid, "indexerId" => 1, "indexer" => "indexer-a", "seeders" => seeders}
  end

  # Serves results by query and reports each live search to the test.
  defp stub_searches(results_by_query) do
    test_pid = self()

    Req.Test.stub(:prowlarr, fn conn ->
      case {conn.method, conn.request_path} do
        {"GET", "/api/v1/search"} ->
          %{"query" => query} = URI.decode_query(conn.query_string)
          send(test_pid, {:live_search, query})
          Req.Test.json(conn, Map.get(results_by_query, query, []))

        _other ->
          Req.Test.json(conn, [])
      end
    end)
  end

  # The caller's side of a choice: every report goes to the test's mailbox.
  defp opts(overrides \\ []) do
    test_pid = self()

    Keyword.merge(
      [force: false, report: &send(test_pid, {:reported, &1}), continue?: fn -> true end],
      overrides
    )
  end

  describe "choose/2 for episodes" do
    test "parameters with no plan behind them are solved: the season pack that fits is taken for its units" do
      stub_searches(%{
        "Sample Show Season 1" => [release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", 30)]
      })

      assert {:ok, %Choice{} = choice} =
               Choosing.choose(series_parameters([{1, 1}, {1, 2}, {1, 3}]), opts())

      for unit <- [{1, 1}, {1, 2}, {1, 3}] do
        assert %{result: %{guid: "pack-s1"}, scope: {:season, 1}, term: "Sample Show Season 1"} =
                 choice.taken[unit]
      end

      refute_received {:live_search, "Sample Show S01E01"}
    end

    test "a unit only a pack that does not fit covers is not taken; the pack is its offer" do
      stub_searches(%{
        "Sample Show Season 2" => [release("Sample.Show.S02.COMPLETE.1080p.WEB-DL", "pack-s2", 30)]
      })

      assert {:ok, choice} = Choosing.choose(series_parameters([{2, 4}]), opts())

      assert choice.taken == %{}
      assert %{result: %{guid: "pack-s2"}} = choice.offers[{2, 4}]
    end

    test "a caller that says stop gets no choice and no search is made" do
      stub_searches(%{})

      assert :stopped = Choosing.choose(series_parameters([{1, 1}]), opts(continue?: fn -> false end))

      refute_received {:live_search, _query}
    end

    test "every search and every change of the steps is reported to the caller" do
      stub_searches(%{"Sample Show S02E04" => [release("Sample.Show.S02E04.1080p.WEB-DL", "single")]})

      assert {:ok, _choice} = Choosing.choose(series_parameters([{2, 4}]), opts())

      assert_received {:reported, {:searched, "Sample Show S02E04", :live, 1}}
      assert_received {:reported, {:steps, [%{scope: :episode, state: :active} | _pending]}}

      # The last snapshot: the single ended the search, the wider scopes were never needed.
      assert_received {:reported,
                       {:steps,
                        [
                          %{scope: :episode, kind: :primary, state: :done, residual_after: 0},
                          %{scope: :season, kind: :fallback, state: :skipped},
                          %{scope: :series, kind: :fallback, state: :skipped}
                        ]}}
    end

    test "a search the indexer fails is reported, and the choice names it" do
      Req.Test.stub(:prowlarr, fn conn -> Plug.Conn.send_resp(conn, 500, "boom") end)

      assert {:ok, choice} = Choosing.choose(series_parameters([{2, 4}]), opts())

      assert choice.taken == %{}
      assert "Sample Show S02E04" in choice.failed_searches
      assert_received {:reported, {:search_failed, "Sample Show S02E04", _reason}}
    end
  end

  describe "choose/2 for a film" do
    test "every term is searched and the best acceptable release is taken for the film" do
      stub_searches(%{
        "Sample Movie 2005" => [release("Sample.Movie.2005.1080p.WEB-DL.H.264-GRP", "year-term", 40)],
        "Sample Movie" => [release("Sample.Movie.2005.2160p.WEB-DL.H.265-GRP", "bare-term", 40)]
      })

      assert {:ok, choice} = Choosing.choose(film_parameters(), opts())

      assert %{result: %{guid: "bare-term"}, scope: nil, term: "Sample Movie"} = choice.taken[:film]
      assert_received {:live_search, "Sample Movie 2005"}
      assert_received {:live_search, "Sample Movie"}
    end

    test "a caller that says stop gets no choice" do
      stub_searches(%{})

      assert :stopped = Choosing.choose(film_parameters(), opts(continue?: fn -> false end))
    end
  end
end
