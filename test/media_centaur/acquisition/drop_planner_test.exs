defmodule MediaCentaur.Acquisition.DropPlannerTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.{DropPlanner, Plans}
  alias MediaCentaur.Acquisition.Pursuits.Commands.{Cancel, FailTarget}
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Units}
  alias MediaCentaur.Acquisition.Reactor.Handlers
  alias MediaCentaur.Capabilities
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.ProwlarrStubs
  alias MediaCentaur.ReleaseTracking
  alias MediaCentaur.Settings.Preferences.PlanningMode

  @last_month Date.add(Date.utc_today(), -30)

  setup do
    Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

    # A re-search of a TV pursuit consults cour segmentation (a TMDB season
    # fetch); an empty season degrades it to the regular queries.
    MediaCentaur.TmdbStubs.setup_tmdb_client()
    Req.Test.stub(:tmdb, fn conn -> Req.Test.json(conn, %{"episodes" => []}) end)

    :ok = ProwlarrStubs.mark_ready!()
    # Tracking plans are stamped with the person's planning mode; the
    # built-in default asks first, and most of this file is about the
    # unattended posture.
    PlanningMode.set(:auto_select_best_release)

    :ok
  end

  # Season sizes and identity come from the stored title, not from
  # columns (ADR-071): `season_sizes`, `imdb_id`, `tvdb_id` and
  # `original_title` here become that payload.
  defp create_tracked_show(attrs \\ %{}) do
    {season_sizes, attrs} = Map.pop(attrs, :season_sizes)
    {imdb_id, attrs} = Map.pop(attrs, :imdb_id, "tt0903747")
    {tvdb_id, attrs} = Map.pop(attrs, :tvdb_id, 81_189)
    {original_title, attrs} = Map.pop(attrs, :original_title, "Sample Show")

    payload =
      MediaCentaur.TmdbStubs.tv_detail(%{
        "id" => 246_810,
        "name" => "Sample Show",
        "original_name" => original_title,
        "status" => "Returning Series",
        "external_ids" => %{"imdb_id" => imdb_id, "tvdb_id" => tvdb_id},
        "seasons" =>
          Enum.map(season_sizes || %{}, fn {number, count} ->
            %{"season_number" => String.to_integer(number), "episode_count" => count}
          end)
      })

    create_tracking_item(
      Map.merge(
        %{tmdb_id: 246_810, media_type: :tv_series, name: "Sample Show", payload: payload},
        attrs
      )
    )
  end

  defp create_aired_release(item, season, episode, air_date) do
    ReleaseTracking.create_release!(%{
      item_id: item.id,
      air_date: air_date,
      title: "Episode #{episode}",
      season_number: season,
      episode_number: episode,
      released: true
    })
  end

  defp release(title, guid, attrs) do
    Map.merge(
      %{
        "title" => title,
        "guid" => guid,
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "seeders" => Map.get(attrs, :seeders, 10)
      },
      Map.new(Map.delete(attrs, :seeders), fn {k, v} -> {to_string(k), v} end)
    )
  end

  defp stub_results(results_by_query) do
    Req.Test.stub(:prowlarr, fn conn ->
      case {conn.method, conn.request_path} do
        # IndexerHealth snapshot (UIDR-016): an empty roster classifies as
        # :unconfigured — not blind — so corpus recording behaves as before.
        {"GET", "/api/v1/indexer"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/indexerstatus"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/search"} ->
          %{"query" => query} = URI.decode_query(conn.query_string)
          Req.Test.json(conn, Map.get(results_by_query, query, []))

        {"POST", "/api/v1/search"} ->
          Req.Test.json(conn, %{"approved" => true})

        _other ->
          Req.Test.json(conn, %{})
      end
    end)
  end

  # The tick creates plans; running what it enqueued solves each one and
  # then runs the gate each solve owed (`Jobs.GatePlan`).
  defp tick_and_gate do
    DropPlanner.run_tick()
    MediaCentaur.JobRuns.run_enqueued_jobs()
  end

  defp sole_pursuit do
    [pursuit] = Repo.all(Pursuit)
    pursuit
  end

  describe "run_tick/0 — auto mode end-to-end" do
    test "due wants become one tracking plan per title, auto-committed as one pursuit" do
      stub_results(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      item =
        create_tracked_show(%{
          imdb_id: "tt0903747",
          tvdb_id: "81189",
          original_title: "Beispielserie"
        })

      create_aired_release(item, 1, 1, @last_month)
      create_aired_release(item, 1, 2, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      pursuit = sole_pursuit()
      assert pursuit.origin == "auto"
      assert pursuit.tmdb_id == "246810"

      # The automated path carries the title's identity too, so an
      # unattended grab can be verified against the ids indexers declare.
      assert pursuit.imdb_id == "tt0903747"
      assert pursuit.tvdb_id == "81189"
      assert pursuit.original_title == "Beispielserie"
      assert length(Units.for_pursuit(pursuit.id)) == 2

      # Plan provenance: origin + back-pointer to the tracking item.
      [plan] = Repo.all(Plans.Plan)
      assert plan.status == "committed"
      assert plan.origin == "tracking"
      assert plan.approval_policy == "automatic"
      assert plan.tracking_item_id == item.id
      assert plan.pursuit_id == pursuit.id

      # Included wants were stamped searched (back-off anchor).
      open_wants = ReleaseTracking.open_wants_for_item(item.id)
      assert Enum.all?(open_wants, & &1.last_searched_at)
    end

    test "Downloads off: wants wait and nothing is planned (ADR-081)" do
      stub_results(%{})
      item = create_tracked_show(%{})
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      MediaCentaur.Features.set(:acquisition, false)
      tick_and_gate()

      assert Repo.all(Plans.Plan) == []
      assert Repo.all(Pursuit) == []
      assert ReleaseTracking.open_wants_for_item(item.id) != []
    end

    test "a movie want becomes a single-unit tracking movie plan keyed by the part id" do
      year = @last_month.year

      stub_results(%{
        "Sample Saga Part II #{year}" => [
          release("Sample.Saga.Part.II.#{year}.1080p.WEB-DL", "saga-2", %{seeders: 25})
        ]
      })

      item =
        create_tracking_item(%{
          tmdb_id: 1000,
          media_type: :movie,
          name: "Sample Saga",
          imdb_id: "tt0137523"
        })

      ReleaseTracking.create_release!(%{
        item_id: item.id,
        air_date: @last_month,
        title: "Sample Saga Part II",
        part_tmdb_id: 2002,
        released: true
      })

      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      pursuit = sole_pursuit()
      assert pursuit.tmdb_type == "movie"
      assert pursuit.tmdb_id == "2002"
      assert pursuit.title == "Sample Saga Part II"

      # A collection part is a different film from the item, so the
      # item's own IMDb id would be the wrong identity to claim.
      assert pursuit.imdb_id == nil
    end

    test "a solo movie want carries the tracked film's own identity" do
      # The unattended movie door, on the branch where the want IS the
      # tracked film (part id == item id). Regression: it built its plan
      # from title alone, so a different film sharing the folded name
      # passed the matcher and was grabbed once a day until noticed.
      stub_results(%{
        "Sample Solo Film" => [
          release("Sample.Solo.Film.2026.1080p.WEB-DL", "solo-1", %{seeders: 25})
        ]
      })

      item =
        create_tracking_item(%{
          tmdb_id: 3003,
          media_type: :movie,
          name: "Sample Solo Film",
          payload:
            MediaCentaur.TmdbStubs.movie_detail(%{
              "id" => 3003,
              "title" => "Sample Solo Film",
              "imdb_id" => "tt5550001",
              "original_title" => "Beispielfilm",
              # The stored year is the matcher's year gate; the stubbed
              # release above is a 2026 film.
              "release_date" => "2026-01-15"
            })
        })

      ReleaseTracking.create_release!(%{
        item_id: item.id,
        air_date: @last_month,
        title: "Sample Solo Film",
        part_tmdb_id: 3003,
        released: true
      })

      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      pursuit = sole_pursuit()
      assert pursuit.tmdb_type == "movie"
      assert pursuit.tmdb_id == "3003"

      # The want is the tracked film itself, so its identity is the
      # item's — and an unattended grab is verifiable against it.
      assert pursuit.imdb_id == "tt5550001"
      assert pursuit.original_title == "Beispielfilm"
    end
  end

  describe "run_tick/0 — fit gating for tracked shows (season sizes)" do
    # A drop plan used to carry no span sizes, so the planner never
    # judged a pack's fit and a season pack could be auto-grabbed for one
    # new episode (spec 2026-09-17, F4). The item now carries the show's
    # season sizes and hands them to every drop plan.

    test "a drop plan carries the item's season sizes as its span sizes" do
      item = create_tracked_show(%{season_sizes: %{"1" => 22}})
      create_aired_release(item, 1, 13, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      # Read at creation: the solve and the gate are not run, since the
      # gate deletes a tracking draft that found nothing.
      DropPlanner.run_tick()

      [plan] = Repo.all(Plans.Plan)
      assert plan.span_sizes == %{"1" => 22}
    end

    test "one new episode takes its single, never the season pack" do
      stub_results(%{
        "Sample Show S01E13" => [
          release("Sample.Show.S01E13.1080p.WEB-DL", "single-13", %{seeders: 30})
        ],
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show S01" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      item = create_tracked_show(%{season_sizes: %{"1" => 22}})
      create_aired_release(item, 1, 13, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      pursuit = sole_pursuit()
      [unit] = Units.for_pursuit(pursuit.id)
      assert Units.current_target(unit).release_title == "Sample.Show.S01E13.1080p.WEB-DL"
    end

    test "when only a season pack has the episode, the plan offers the pack instead of grabbing it" do
      stub_results(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show S01" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      item = create_tracked_show(%{season_sizes: %{"1" => 22}})
      create_aired_release(item, 1, 13, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      DropPlanner.run_tick()
      MediaCentaur.JobRuns.run_enqueued_jobs()

      [plan] = Repo.all(Plans.Plan)
      assert plan.status == "ready"

      [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.offered_guid == "pack-s1"

      # An offer needs a person (spec 2026-09-17 decision 7): the gate
      # kept the draft on the board instead of deleting it, grabbed
      # nothing, and the want stays open behind the one-active-draft
      # rule until someone acts.
      assert Repo.all(Pursuit) == []
      assert {:ok, %Plans.Plan{status: "ready"}} = Plans.fetch(plan.id)
      assert [%{offered_guid: "pack-s1"}] = Plans.units_for(plan.id)
      assert ReleaseTracking.open_wants_for_item(item.id) != []
      assert Plans.active_tracking_draft?(to_string(item.tmdb_id), "tv")
    end
  end

  describe "run_tick/0 — no patience window" do
    test "a day-of want takes the best release available now, like an aged one" do
      stub_results(%{
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL", "e1-hd", %{seeders: 20})
        ],
        "Sample Show S09E01" => [
          release("Sample.Show.S09E01.1080p.WEB-DL", "e901-hd", %{seeders: 20})
        ]
      })

      item = create_tracked_show()

      # An aged want and a day-of want: nothing holds the young one out
      # for 4K (UIDR-041 §6), so both commit at the 1080p on offer.
      create_aired_release(item, 1, 1, @last_month)
      create_aired_release(item, 9, 1, Date.utc_today())
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      pursuit = sole_pursuit()
      units = Units.for_pursuit(pursuit.id)
      assert Enum.sort(Enum.map(units, &{&1.season_number, &1.episode_number})) == [{1, 1}, {9, 1}]

      # No unit carries a floor of its own — the plan's floor is the
      # constant, and only a title's lower-quality acceptance would
      # override it.
      [plan] = Repo.all(Plans.Plan)
      assert Enum.all?(Plans.units_for(plan.id), &is_nil(&1.min_quality))
    end
  end

  describe "run_tick/0 — modes" do
    test "under manual planning the solved plan parks ready, and a second tick does not duplicate it" do
      stub_results(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      PlanningMode.set(:manually_select_release)
      item = create_tracked_show()
      create_intent_for(item, :grab)
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      assert [] = Repo.all(Pursuit)
      [plan] = Plans.list_drafts()
      assert plan.status == "ready"
      assert plan.origin == "tracking"
      assert plan.approval_policy == "review"

      tick_and_gate()

      assert [_still_just_one] = Plans.list_drafts()
    end

    test "a title at Follow plans nothing" do
      item = create_tracked_show()
      create_intent_for(item, :follow)
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      assert Repo.all(Plans.Plan) == []
    end

    test "a plan that solves to zero found units is deleted; the wants stay open, stamped" do
      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      # An automated tick that found nothing leaves no plan rows behind
      # — the want IS the durable intent, stamped for back-off.
      assert Repo.all(Plans.Plan) == []
      assert [want] = ReleaseTracking.open_wants_for_item(item.id)
      assert want.last_searched_at
    end
  end

  describe "run_tick/0 — held work" do
    test "a known-down Prowlarr plans nothing and leaves the wants unstamped" do
      stub_results(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      item = create_tracked_show()
      create_intent_for(item, :grab)
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      {:changed, _state} = IntegrationAvailability.report(:prowlarr, {:down, :unreachable})

      assert :ok = DropPlanner.run_tick()
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert Repo.all(Plans.Plan) == []
      assert [want] = ReleaseTracking.open_wants_for_item(item.id)
      refute want.last_searched_at
    end
  end

  describe "run_for/2 — one title, now" do
    test "plans the open wants of the one title, and no other" do
      stub_results(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      other = create_tracking_item(%{tmdb_id: 246_811, name: "Sample Show B"})
      create_aired_release(other, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(other)

      assert :ok = DropPlanner.run_for(item.tmdb_id, item.media_type)

      assert [plan] = Repo.all(Plans.Plan)
      assert plan.tracking_item_id == item.id
      assert [other_want] = ReleaseTracking.open_wants_for_item(other.id)
      refute other_want.last_searched_at
    end

    test "a title below Grab plans nothing — a raise undone inside the window" do
      item = create_tracked_show(%{rung: :follow})
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      assert :ok = DropPlanner.run_for(item.tmdb_id, item.media_type)

      assert Repo.all(Plans.Plan) == []
    end

    test "a known-down Prowlarr plans nothing" do
      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      {:changed, _state} = IntegrationAvailability.report(:prowlarr, {:down, :unreachable})

      assert :ok = DropPlanner.run_for(item.tmdb_id, item.media_type)

      assert Repo.all(Plans.Plan) == []
    end

    test "an untracked title plans nothing" do
      assert :ok = DropPlanner.run_for(246_899, :tv_series)
      assert Repo.all(Plans.Plan) == []
    end
  end

  describe "sweep tick — mode-off reconciliation (Q11)" do
    # Use-case 11: flipping an item to `off` mid-flight. Entry point is
    # the real one — `Handlers.tracking_sweep_completed/0`, which runs
    # the reconciliation pass before the drop planner tick.

    defp episode_stub do
      stub_results(%{
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL", "e1-hd", %{seeders: 20})
        ]
      })
    end

    test "a parked review draft is discarded on the tick after auto-grab goes off; wants stay open" do
      episode_stub()

      PlanningMode.set(:manually_select_release)
      item = create_tracked_show()
      create_intent_for(item, :grab)
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()
      [parked] = Plans.list_drafts()
      assert parked.status == "ready"

      create_intent_for(item, :follow)
      Handlers.tracking_sweep_completed()

      assert Plans.list_drafts() == []
      {:ok, discarded} = Plans.fetch(parked.id)
      assert discarded.status == "discarded"

      # Mode off ≠ stop wanting — media search remains the expected
      # path (Q3), so the ledger keeps the intent.
      assert [_want] = ReleaseTracking.open_wants_for_item(item.id)
    end

    test "a still-seeking tracking pursuit is system-cancelled; wants stay open" do
      episode_stub()

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()
      pursuit = sole_pursuit()

      # Degrade the grab the way production does: the safe-case pivot
      # cancels the dead release and re-arms a seeking target (the
      # worker snoozes against the now-empty stub).
      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

      {:ok, _pivoted} =
        FailTarget.execute(%{target_id: pursuit_unit(pursuit).current_target_id, reason: :zero_seeders})

      create_intent_for(item, :follow)
      Handlers.tracking_sweep_completed()

      assert Repo.get!(Pursuit, pursuit.id).state == "cancelled"
      assert [want] = ReleaseTracking.open_wants_for_item(item.id)
      assert want.season_number == 1
    end

    # Regression (campaign durable-work, F5): removing a tracked item
    # cancelled its searches only through an `item_removed` message to the
    # Reactor; a lost message left the app searching for, and grabbing, a
    # title the person had removed. The sweep's reconciliation now treats a
    # tracking pursuit whose item is gone as one to cancel.
    test "a still-seeking tracking pursuit whose tracked item is gone is cancelled on the tick" do
      episode_stub()

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()
      pursuit = sole_pursuit()

      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

      {:ok, _pivoted} =
        FailTarget.execute(%{target_id: pursuit_unit(pursuit).current_target_id, reason: :zero_seeders})

      # The item goes; nothing hears its `item_removed` (no Reactor here).
      {:ok, _deleted} = ReleaseTracking.delete_item(item)
      Handlers.tracking_sweep_completed()

      assert Repo.get!(Pursuit, pursuit.id).state == "cancelled"
    end

    test "a tracking pursuit with a live download is left alone" do
      episode_stub()

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()
      pursuit = sole_pursuit()

      create_intent_for(item, :follow)
      Handlers.tracking_sweep_completed()

      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end

    test "a title moved from Grab to List is reconciled too — the calendar goes with the draft" do
      episode_stub()

      PlanningMode.set(:manually_select_release)
      item = create_tracked_show()
      create_intent_for(item, :grab)
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()
      assert [_parked] = Plans.list_drafts()

      create_intent_for(item, :list)

      Handlers.tracking_sweep_completed()

      assert Plans.list_drafts() == []
    end
  end

  describe "run_tick/0 — claims and gating" do
    test "wants claimed by an active pursuit are skipped" do
      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      {_pursuit, _target} =
        create_pursuit_with_target(%{
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1
        })

      tick_and_gate()

      assert Repo.all(Plans.Plan) == []
    end

    test "wants searched recently are not due" do
      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()
      [want] = ReleaseTracking.open_wants_for_item(item.id)
      first_stamp = want.last_searched_at
      assert first_stamp

      # The want was just searched; an immediate second tick is not due,
      # so the stamp must not move.
      tick_and_gate()

      [want] = ReleaseTracking.open_wants_for_item(item.id)
      assert want.last_searched_at == first_stamp
    end

    test "without prowlarr the tick is inert" do
      Capabilities.save_test_result(:prowlarr, :error)

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      assert Repo.all(Plans.Plan) == []
    end
  end

  describe "tried-and-failed exclusion (Q5 loop-breaker)" do
    test "a release that already failed for the unit is never re-assigned" do
      # A prior pursuit for S01E01 exhausted itself on "dead-1".
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1,
          origin: "auto",
          status: "failed"
        })

      [unit] = Units.for_pursuit(pursuit.id)

      _ = force_attrs(unit, state: "exhausted", tried_release_guids: ["dead-1"])

      _ = force_state(Repo.get!(Pursuit, pursuit.id), "exhausted")

      # The indexer still only offers the dead release.
      stub_results(%{
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL", "dead-1", %{seeders: 20})
        ]
      })

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      # The dead release is excluded at plan time: nothing assignable,
      # no pursuit, the want stays open for a genuinely new release.
      assert Enum.filter(Repo.all(Pursuit), &(&1.state == "active")) == []
      assert [%{status: :open}] = ReleaseTracking.open_wants_for_item(item.id)
    end

    test "a release already grabbed for a want that is still open is not grabbed again" do
      # The Sample Title Fj loop. A prior pursuit *succeeded* on "grabbed-1",
      # but the file it brought back was a different film, so the want
      # never closed. The old guard excluded only terminally-failed
      # units — a succeeded one left no exclusion, so the next sweep
      # grabbed the very same release, once a day, indefinitely.
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1,
          origin: "auto",
          status: "succeeded"
        })

      [unit] = Units.for_pursuit(pursuit.id)
      _ = force_attrs(unit, state: "satisfied", tried_release_guids: ["grabbed-1"])
      _ = force_state(Repo.get!(Pursuit, pursuit.id), "satisfied")

      stub_results(%{
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL", "grabbed-1", %{seeders: 20})
        ]
      })

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      # Still-open want plus already-grabbed release means the grab did
      # not work. Repeating it cannot help; a new release might.
      assert Enum.filter(Repo.all(Pursuit), &(&1.state == "active")) == []
      assert [%{status: :open}] = ReleaseTracking.open_wants_for_item(item.id)
    end
  end

  describe "cancellation semantics (Q5)" do
    setup do
      stub_results(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      item = create_tracked_show()
      create_aired_release(item, 1, 1, @last_month)
      create_aired_release(item, 1, 2, @last_month)
      :ok = ReleaseTracking.sync_wants(item)

      tick_and_gate()

      {:ok, item: item, pursuit: sole_pursuit()}
    end

    test "user cancel of a tracking pursuit dismisses its wants", %{item: item, pursuit: pursuit} do
      {:ok, _} =
        Cancel.execute(%{pursuit_id: pursuit.id, cancelled_by: :user, reason: "user_request"})

      assert ReleaseTracking.open_wants_for_item(item.id) == []

      dismissed =
        Repo.all(
          from(w in ReleaseTracking.Want,
            where: w.item_id == ^item.id and w.status == :dismissed
          )
        )

      assert length(dismissed) == 2
    end

    test "system cancel leaves the wants open for the next cadence", %{
      item: item,
      pursuit: pursuit
    } do
      {:ok, _} =
        Cancel.execute(%{pursuit_id: pursuit.id, cancelled_by: :system, reason: "stall"})

      assert length(ReleaseTracking.open_wants_for_item(item.id)) == 2
    end
  end
end
