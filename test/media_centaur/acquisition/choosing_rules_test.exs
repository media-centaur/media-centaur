defmodule MediaCentaur.Acquisition.ChoosingRulesTest do
  @moduledoc """
  Every rule an automatic choice of a release keeps, on every path that
  makes one. A path is a way a search for a title's release starts:

  | | Path |
  |---|---|
  | `:title_page` | a person asks for episodes (`Plans.create_series_plan/2`) |
  | `:search_again` | a person presses Search again on a download that gave up |
  | `:auto_grab` | release tracking plans an open want (`DropPlanner`) |
  | `:replacement` | a download's release failed (`FailTarget`, `Jobs.PursueTarget`) |

  All four choose through `Acquisition.Choosing`, so a rule holds on all of
  them or on none. A new path adds an entry to `@paths` and a `choose/2`
  clause, and every rule here is then asked of it.

  A person picking sees a list instead, built by `Acquisition.PickList` on
  both surfaces, and its rules differ on purpose: a person may take a pack,
  go outside the quality bounds, or retry what failed.

  | | Surface |
  |---|---|
  | `:plan_board` | the swap list of a plan (`Plans.Alternatives`) |
  | `:download_card` | a download's decision card (`Acquisition.assess_alternatives_for/2`) |

  The scene is the same throughout: one episode, S01E04, wanted from a
  ten-episode season that aired a year ago.
  """
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.{DropPlanner, Plans, Targeting}
  alias MediaCentaur.Acquisition.Plans.Plan
  alias MediaCentaur.Acquisition.Pursuits.Commands.FailTarget
  alias MediaCentaur.Acquisition.Pursuits.Units
  alias MediaCentaur.JobRuns
  alias MediaCentaur.ProwlarrStubs
  alias MediaCentaur.ReleaseTracking
  alias MediaCentaur.Settings.Preferences.PlanningMode

  @paths [:title_page, :search_again, :auto_grab, :replacement]
  @surfaces [:plan_board, :download_card]
  @tmdb_id "246810"

  setup do
    MediaCentaur.TmdbStubs.setup_tmdb_client()
    :ok = ProwlarrStubs.mark_ready!()
    :ok
  end

  defp single(guid, attrs \\ %{}) do
    Map.merge(
      %{
        "title" => "Sample.Show.S01E04.1080p.WEB-DL-#{guid}",
        "guid" => guid,
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "size" => 2_000_000_000,
        "seeders" => 20
      },
      attrs
    )
  end

  defp season_pack do
    %{
      "title" => "Sample.Show.S01.1080p.WEB-DL",
      "guid" => "season-pack",
      "indexerId" => 1,
      "indexer" => "indexer-a",
      "size" => 20_000_000_000,
      "seeders" => 90
    }
  end

  defp stub_indexer(results_by_query) do
    Req.Test.stub(:prowlarr, fn conn ->
      case {conn.method, conn.request_path} do
        {"GET", "/api/v1/search"} ->
          %{"query" => query} = URI.decode_query(conn.query_string)
          Req.Test.json(conn, Map.get(results_by_query, query, []))

        {"POST", "/api/v1/search"} ->
          Req.Test.json(conn, %{"approved" => true})

        _other ->
          Req.Test.json(conn, [])
      end
    end)
  end

  # An earlier download of the episode that gave up after trying the
  # release `failed-before`. `origin` decides whose want it was.
  defp gave_up_before(origin) do
    {pursuit, _target} =
      create_pursuit_with_target(%{
        recipe_type: "tmdb",
        tmdb_id: @tmdb_id,
        tmdb_type: "tv",
        title: "Sample Show",
        origin: origin,
        season_number: 1,
        episode_number: 4,
        state: "exhausted",
        status: "cancelled"
      })

    [unit] = Units.for_pursuit(pursuit.id)
    force_attrs(unit, state: "exhausted", tried_release_guids: ["failed-before"])
    pursuit
  end

  defp selection do
    store_selection(%Targeting.Selection{
      tmdb_id: @tmdb_id,
      title: "Sample Show",
      tracked?: false,
      seasons: [
        %Targeting.Season{
          season_number: 1,
          episodes:
            for episode <- 1..10 do
              %Targeting.Episode{
                season_number: 1,
                episode_number: episode,
                label: "Episode #{episode}",
                aired?: true,
                in_library?: false
              }
            end
        }
      ]
    })
  end

  # What a plan's solve left on its one unit. An Auto-grab plan that found
  # nothing to take or to ask about is discarded, so no plan is `:none`.
  defp plan_outcome do
    case Repo.all(Plan) do
      [] -> :none
      [plan] -> unit_outcome(Plans.units_for(plan.id))
    end
  end

  defp unit_outcome([%{status: "found", assigned_guid: guid}]), do: {:taken, guid}
  defp unit_outcome([%{status: "unfound", offered_guid: guid}]) when is_binary(guid), do: :offered
  defp unit_outcome([%{status: "unfound"}]), do: :none

  # Each path asks for S01E04 with `failed-before` already tried for it,
  # and answers what was chosen: `{:taken, guid}`, `:offered` (a person is
  # asked about a pack) or `:none`.
  defp choose(:title_page, results) do
    gave_up_before("manual")
    stub_indexer(results)

    {:ok, _plan} = Plans.create_series_plan(selection(), [{1, 4}])
    JobRuns.run_enqueued_jobs()
    plan_outcome()
  end

  defp choose(:search_again, results) do
    :ok = create_stored_series(@tmdb_id, %{1 => 10})
    pursuit = gave_up_before("manual")
    stub_indexer(results)

    {:ok, _plan} = Plans.search_again(pursuit.id, approval_policy: "review")
    JobRuns.run_enqueued_jobs()
    plan_outcome()
  end

  defp choose(:auto_grab, results) do
    PlanningMode.set(:auto_select_best_release)

    item =
      create_tracking_item(%{
        tmdb_id: String.to_integer(@tmdb_id),
        media_type: :tv_series,
        name: "Sample Show",
        payload:
          MediaCentaur.TmdbStubs.tv_detail(%{
            "id" => String.to_integer(@tmdb_id),
            "name" => "Sample Show",
            "seasons" => [%{"season_number" => 1, "episode_count" => 10}]
          })
      })

    :ok = create_stored_seasons(item.tmdb_id, %{1 => 10})

    ReleaseTracking.create_release!(%{
      item_id: item.id,
      air_date: Date.add(Date.utc_today(), -365),
      title: "Episode 4",
      season_number: 1,
      episode_number: 4,
      released: true
    })

    :ok = ReleaseTracking.sync_wants(item)
    gave_up_before("auto")
    stub_indexer(results)

    DropPlanner.run_tick()
    JobRuns.run_enqueued_jobs()
    plan_outcome()
  end

  defp choose(:replacement, results) do
    :ok = create_stored_series(@tmdb_id, %{1 => 10})
    gave_up_before("manual")

    {pursuit, target} =
      create_pursuit_with_target(%{
        recipe_type: "tmdb",
        tmdb_id: @tmdb_id,
        tmdb_type: "tv",
        title: "Sample Show",
        origin: "manual",
        season_number: 1,
        episode_number: 4,
        status: "acquired",
        prowlarr_guid: "just-failed",
        tried_release_guids: ["just-failed"]
      })

    stub_indexer(results)

    {:ok, _pursuit} = FailTarget.execute(%{target_id: target.id, reason: :download_failed})
    JobRuns.run_enqueued_jobs()

    [unit] = Units.for_pursuit(pursuit.id)

    case {unit, Units.current_target(unit)} do
      {%{awaiting_decision_at: %DateTime{}}, %{status: "seeking"}} ->
        :offered

      {_unit, %{status: status, prowlarr_guid: guid}} when status in ~w(grabbing acquired) ->
        {:taken, guid}

      {%{state: "exhausted"}, %{status: "failed"}} ->
        :none
    end
  end

  for path <- @paths do
    describe "on the #{path} path" do
      @describetag path: path

      test "an acceptable single episode is taken", %{path: path} do
        assert choose(path, %{"Sample Show S01E04" => [single("good")]}) == {:taken, "good"}
      end

      # Fit: one episode of ten is not most of the season.
      test "a season pack is never taken for one episode; a person is asked", %{path: path} do
        assert choose(path, %{"Sample Show S01" => [season_pack()]}) == :offered
      end

      test "a release that failed before for the episode is left out, however good", %{path: path} do
        results = %{
          "Sample Show S01E04" => [single("failed-before", %{"seeders" => 900}), single("fresh")]
        }

        assert choose(path, results) == {:taken, "fresh"}
      end

      test "a release posted before the episode aired is not taken", %{path: path} do
        early = single("early", %{"publishDate" => "2015-01-01T00:00:00Z"})

        assert choose(path, %{"Sample Show S01E04" => [early]}) == :none
      end

      test "a release below the quality floor is not taken", %{path: path} do
        low = single("low", %{"title" => "Sample.Show.S01E04.480p.WEB-DL"})

        assert choose(path, %{"Sample Show S01E04" => [low]}) == :none
      end

      test "a release too small to be the episode is not taken", %{path: path} do
        assert choose(path, %{"Sample Show S01E04" => [single("bait", %{"size" => 1024})]}) == :none
      end

      test "a release of another title is not taken", %{path: path} do
        other = single("other", %{"title" => "Another.Show.S01E04.1080p.WEB-DL"})

        assert choose(path, %{"Sample Show S01E04" => [other]}) == :none
      end
    end
  end

  # The releases a person is shown for S01E04, in order, each with its
  # marks. `failed-before` was tried for the episode in an earlier download.
  defp listed(:plan_board, results) do
    gave_up_before("manual")
    stub_indexer(results)

    {:ok, plan} = Plans.create_series_plan(selection(), [{1, 4}])
    JobRuns.run_enqueued_jobs()
    [unit] = Plans.units_for(plan.id)

    # "Find more": the run stops at the first term that covers the episode.
    {:ok, alternatives} = Plans.Alternatives.search(unit.id)
    Enum.map(alternatives, &{&1.guid, marks(&1)})
  end

  defp listed(:download_card, results) do
    :ok = create_stored_series(@tmdb_id, %{1 => 10})
    gave_up_before("manual")

    pursuit =
      create_pursuit(%{
        tmdb_id: @tmdb_id,
        tmdb_type: "tv",
        title: "Sample Show",
        origin: "manual",
        season_number: 1,
        episode_number: 4
      })

    stub_indexer(results)

    Enum.map(Acquisition.assess_alternatives_for(pursuit).offered, fn entry ->
      suspicious? = :red_flag in entry.assessment.reasons
      {entry.result.guid, marks(%{failed_before?: entry.failed_before?, suspicious?: suspicious?})}
    end)
  end

  defp marks(%{failed_before?: failed_before?, suspicious?: suspicious?}),
    do: for({true, mark} <- [{failed_before?, :failed_before}, {suspicious?, :suspicious}], do: mark)

  # Every scene holds `taken`, which a plan's run takes, so the plan board
  # lists the other releases as what one could swap to.
  defp with_taken(results),
    do:
      Map.update(
        results,
        "Sample Show S01E04",
        [single("taken")],
        &[single("taken", %{"seeders" => 500}) | &1]
      )

  for surface <- @surfaces do
    describe "what a person is shown on the #{surface}" do
      @describetag surface: surface

      test "another release of the episode", %{surface: surface} do
        list = listed(surface, with_taken(%{"Sample Show S01E04" => [single("other")]}))

        assert {"other", []} in list
      end

      test "a season pack, which a person may take", %{surface: surface} do
        list = listed(surface, with_taken(%{"Sample Show S01" => [season_pack()]}))

        assert {"season-pack", []} in list
      end

      test "a release that failed before, last and marked", %{surface: surface} do
        results = %{
          "Sample Show S01E04" => [single("failed-before", %{"seeders" => 900}), single("other")]
        }

        assert {"failed-before", [:failed_before]} ==
                 surface |> listed(with_taken(results)) |> List.last()
      end

      test "a release below the quality floor, which a person may take", %{surface: surface} do
        low = single("low", %{"title" => "Sample.Show.S01E04.480p.WEB-DL"})

        assert {"low", []} in listed(surface, with_taken(%{"Sample Show S01E04" => [low]}))
      end

      test "a release too small to be the episode, marked", %{surface: surface} do
        bait = single("bait", %{"size" => 1024})

        assert {"bait", [:suspicious]} in listed(surface, with_taken(%{"Sample Show S01E04" => [bait]}))
      end

      test "not a release posted before the episode aired", %{surface: surface} do
        early = single("early", %{"publishDate" => "2015-01-01T00:00:00Z"})
        list = listed(surface, with_taken(%{"Sample Show S01E04" => [early]}))

        refute Enum.any?(list, &match?({"early", _marks}, &1))
      end

      test "not a release of another title", %{surface: surface} do
        other = single("other-title", %{"title" => "Another.Show.S01E04.1080p.WEB-DL"})
        list = listed(surface, with_taken(%{"Sample Show S01E04" => [other]}))

        refute Enum.any?(list, &match?({"other-title", _marks}, &1))
      end
    end
  end
end
