defmodule MediaCentaurWeb.DownloadsLivePursuitModalTest do
  @moduledoc """
  Covers the pursuit detail modal on `/downloads`. The detail used to be
  a separate LiveView at `/download/:pursuit_id`; it is now opened in
  place via the `?selected=<pursuit_id>` URL param and rendered by the
  modal `MediaCentaurWeb.Components.Acquisition.PursuitModal`.

  Three groups:

  - rendering across pursuit states (deep-link via `?selected=`),
  - manual triggers fired from inside the modal,
  - open/close round-trips that preserve the surrounding `?search=` /
    `?filter=` activity-zone params.
  """

  use MediaCentaurWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits.Events.SearchStarted
  alias MediaCentaur.Capabilities
  alias MediaCentaur.Repo
  alias MediaCentaur.Secret
  alias MediaCentaur.Acquisition.Pursuits.Units
  alias MediaCentaur.Acquisition.Target

  setup do
    # The Downloads page reads Prowlarr's indexer roster when it mounts.
    Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

    config = :persistent_term.get({MediaCentaur.Settings.Config, :config})

    :persistent_term.put(
      {MediaCentaur.Settings.Config, :config},
      Map.merge(config, %{
        prowlarr_url: "http://prowlarr.test",
        prowlarr_api_key: Secret.wrap("test-key")
      })
    )

    Capabilities.save_test_result(:prowlarr, :ok)
    :ok
  end

  describe "rendering across pursuit states" do
    test "renders an Active pursuit with a seeking target in an open modal", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      # Modal is open
      assert has_element?(view, "#pursuit-modal[data-state='open']")
      # CurrentAction.verb for a seeking active target reads "Searching".
      assert html =~ "Searching"
    end

    test "renders Done for a satisfied pursuit, no cancel-pursuit affordance", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "satisfied", title: "Sample Movie", status: "acquired"})

      {:ok, view, html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      assert has_element?(view, "#pursuit-modal[data-state='open']")
      assert html =~ "Done"
      refute html =~ "Cancel download"
    end

    test "the activity card draws the paired job with the download strip", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          tmdb_id: "tmdb-modal-strip",
          tmdb_type: "movie",
          title: "Sample Movie 2010",
          origin: "auto",
          release_title: "Sample.Movie.2010.1080p.WEB-DL",
          status: "acquired"
        })

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      item = %MediaCentaur.Downloads.QueueItem{
        id: "nzo-modal",
        title: "sample movie 2010 1080p web dl",
        state: :verifying,
        status: "Verifying",
        protocol: :usenet,
        download_client: "SABnzbd",
        stage_line: "Verifying: 14/56"
      }

      send(view.pid, {:queue_state, %MediaCentaur.Downloads.QueueState{items: [item]}})

      # The pursuit row behind the modal composes the same strip, so
      # every assertion is scoped to the modal.
      ladder = ~s|#pursuit-modal [data-step="verify"][data-step-state="underway"]|
      render_until(view, fn _html -> has_element?(view, ladder) end)

      modal = view |> element("#pursuit-modal") |> render()
      assert modal =~ "Verifying"
      assert modal =~ "25%"
      refute modal =~ "transition-all"
    end

    test "renders not-found inside the modal for an unknown id", %{conn: conn} do
      {:ok, view, html} = live_async!(conn, "/downloads?selected=#{Ecto.UUID.generate()}")

      assert has_element?(view, "#pursuit-modal[data-state='open']")
      assert html =~ "Download not found"
    end

    test "unit board rolls multi-season units into collapsible season groups", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          state: "active",
          title: "Sample Show",
          status: "seeking",
          tmdb_type: "tv",
          tmdb_id: "55555"
        })

      # Make the factory's single unit S01E01 (satisfied), then grow a
      # multi-season composite: season 1 homogeneous (collapses by
      # default), season 2 containing an exhausted unit (expands by
      # default).
      season_one_unit =
        MediaCentaur.TestFactory.force_attrs(Units.single!(pursuit.id),
          season_number: 1,
          episode_number: 1,
          label: "Sample Show S01E01",
          state: "satisfied"
        )

      create_pursuit_unit(pursuit, %{
        season_number: 1,
        episode_number: 2,
        label: "Sample Show S01E02",
        state: "satisfied"
      })

      season_two_unit =
        create_pursuit_unit(pursuit, %{
          season_number: 2,
          episode_number: 1,
          label: "Sample Show S02E01",
          state: "exhausted"
        })

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      # Both season headers render; the homogeneous season 1 is
      # collapsed (rows out of the DOM), the exceptional season 2 is
      # expanded by default.
      assert has_element?(view, "#unit-board-#{pursuit.id}-1-head")
      assert has_element?(view, "#unit-board-#{pursuit.id}-2-head")
      refute has_element?(view, "#unit-board-row-#{season_one_unit.id}")
      assert has_element?(view, "#unit-board-row-#{season_two_unit.id}")

      # Toggling season 1 reveals its rows; toggling again hides them.
      view |> element("#unit-board-#{pursuit.id}-1-head") |> render_click()
      assert has_element?(view, "#unit-board-row-#{season_one_unit.id}")

      view |> element("#unit-board-#{pursuit.id}-1-head") |> render_click()
      refute has_element?(view, "#unit-board-row-#{season_one_unit.id}")
    end

    test "clicking a pursuit-group header expands the per-episode rows", %{conn: conn} do
      # Regression: Phase 3 of pursuits-maturation re-keyed group buckets
      # on `{title, state, awaiting?}` (so awaiting-decision pursuits
      # bucket separately), but the `PursuitGroup` component and the
      # `toggle_pursuit_group` handler still only carried `{title, state}`
      # — `MapSet.member?(expanded, {title, state, awaiting?})` never
      # matched what the handler stored, so clicking the header silently
      # toggled the MapSet without ever flipping `expanded?: true` on
      # render. End-to-end click pins the wire contract.
      now = DateTime.utc_now(:second)

      Enum.each(1..2, fn episode ->
        {:ok, pursuit} =
          %MediaCentaur.Acquisition.Pursuits.Pursuit{}
          |> Ecto.Changeset.change(%{
            recipe_type: "tmdb",
            tmdb_id: "group-#{episode}",
            tmdb_type: "tv",
            title: "Sample Show",
            season_number: 1,
            episode_number: episode,
            origin: "auto",
            state: "active",
            inserted_at: now,
            updated_at: now
          })
          |> Repo.insert()

        {:ok, _target} =
          %Target{}
          |> Ecto.Changeset.change(%{
            pursuit_id: pursuit.id,
            title: pursuit.title,
            status: "seeking",
            origin: pursuit.origin,
            inserted_at: now,
            updated_at: now
          })
          |> Repo.insert()
      end)

      {:ok, view, _html} = live_async!(conn, "/downloads")

      # `DownloadsLive.ensure_loaded/1` defers `pursuit_rows` to an owned
      # `start_async(:acquisition_load, …)`; `live_async!` already drained it
      # at mount, so `render/1` reflects the loaded state.
      html = render(view)

      # The group renders collapsed by default — header visible, no
      # child rows yet. (The chevron is the only signal in the
      # snapshot; expanded? false means hero-chevron-right-mini.)
      # Scoped to the pursuits zone: the merged page's shelf header
      # also renders a hero-chevron-down-mini (the Calendar toggle),
      # so a whole-page substring probe would false-positive.
      assert html =~ "Sample Show"
      assert html =~ "2 episodes"
      head = "section[data-nav-zone='pursuits'] [data-nav-group] > .disclosure-head"
      assert has_element?(view, head <> "[aria-expanded='false']")

      # Click the actual rendered header — this exercises whatever
      # `phx-value-*` attrs the component emits, not a hand-crafted
      # event payload.
      view
      |> element(head)
      |> render_click()

      assert has_element?(view, head <> "[aria-expanded='true']")
    end

    test "awaiting-decision modal opens without blocking on Prowlarr (ADR-044)", %{conn: conn} do
      # Regression: before ADR-044, the modal-open path issued a
      # synchronous Prowlarr search to populate the decision card —
      # ~500 ms in production, with the LV process blocked on the
      # WebSocket message handler the entire time. The fix renders a
      # `loading?: true` card immediately and dispatches the Prowlarr
      # fetch to a Task.Supervisor child. We pin the contract by
      # giving the Prowlarr stub an 800 ms delay: a regression to
      # synchronous behaviour would push the mount latency past the
      # 500 ms ceiling.
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Show", status: "seeking"})

      pursuit.id
      |> Units.single!()
      |> MediaCentaur.TestFactory.force_attrs(awaiting_decision_at: DateTime.utc_now(:second))

      # The 800 ms delay applies to the search fetch this test pins; the
      # IndexerHealth snapshot endpoints (UIDR-016, mount async) answer
      # instantly so they don't eat the post-assertion drain budget.
      Req.Test.stub(:prowlarr, fn conn ->
        if conn.request_path == "/api/v1/search", do: Process.sleep(800)
        Req.Test.json(conn, [])
      end)

      start_ms = System.monotonic_time(:millisecond)
      # Intentionally NOT live_async! — this test asserts the mount returns
      # without blocking on the (deliberately slow) Prowlarr fetch and shows
      # the loading state, so it must observe the un-drained mount.
      {:ok, view, html} = live(conn, "/downloads?selected=#{pursuit.id}")
      open_ms = System.monotonic_time(:millisecond) - start_ms

      # The failure mode this guards is a SYNCHRONOUS Prowlarr fetch, which
      # would add the stub's full 800 ms on top of the mount (~1000 ms+). The
      # async path is a DB-only mount (170–200 ms on a loaded dev box). The
      # 500 ms ceiling sits far below the blocked case and ~300 ms above the
      # async baseline — wide enough that full-suite scheduler jitter can't
      # trip it (the earlier 250 ms ceiling flaked at 254–299 ms under load).
      # The `data-state='open'` + loading-copy assertions below are the
      # deterministic backstop; this timing check adds the anti-blocking guard.
      assert open_ms < 500,
             "modal open took #{open_ms} ms — should not block on Prowlarr (ADR-044)"

      assert has_element?(view, "#pursuit-modal[data-state='open']")
      assert html =~ "Searching for alternatives"

      # The un-drained mount is the assertion; the drain happens AFTER
      # so the 800 ms-sleeping fetch task can't outlive the test and
      # race the next test's teardown (ADR-049).
      render_async(view, 1500)
    end

    test "a lifecycle event during the alternatives fetch does not start a second search",
         %{conn: conn} do
      # Regression: opening the modal on an awaiting-decision pursuit
      # dispatches the alternatives fetch (one full Prowlarr search set).
      # A pursuit lifecycle event arriving while that fetch is still in
      # flight reloaded the modal, saw no cached card, and started a
      # SECOND `{:alternatives_fetch, pursuit_id}`. LiveView does not
      # cancel the first on a duplicate name — both tasks run, both
      # search — so every indexer in the set was queried twice.
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      pursuit.id
      |> Units.single!()
      |> MediaCentaur.TestFactory.force_attrs(awaiting_decision_at: DateTime.utc_now(:second))

      test_pid = self()

      # Per-test unique tag: the mailbox is this test's own, but the tag
      # keeps the assertion readable and immune to a stray message.
      tag = "alternatives-coalesce"

      Req.Test.stub(:prowlarr, fn conn ->
        if conn.request_path == "/api/v1/search" do
          send(test_pid, {:prowlarr_search, tag, self()})

          # The first fetch stays in flight until the test releases it,
          # so the lifecycle event below always lands while it is
          # running — no timing window.
          receive do
            :release -> :ok
          after
            5_000 -> :ok
          end
        end

        Req.Test.json(conn, [])
      end)

      # Intentionally NOT live_async! — the fetch must still be in flight.
      {:ok, view, _html} = live(conn, "/downloads?selected=#{pursuit.id}")

      assert_receive {:prowlarr_search, ^tag, stub_pid}, 1_000

      send(view.pid, %SearchStarted{
        pursuit_id: pursuit.id,
        pursuit_title: "Sample Movie",
        occurred_at: DateTime.utc_now(:second)
      })

      # The modal reload runs inside the event's `handle_info`, so this
      # synchronous render proves it has run — and asked for its fetch —
      # before the first fetch is allowed to finish.
      render(view)
      send(stub_pid, :release)

      # Drives the in-flight fetch to completion (ADR-049); a second
      # search, had one started, would already be in the mailbox.
      render_async(view, 2_000)

      refute_receive {:prowlarr_search, ^tag, _}, 100
    end

    test "no `?selected=` param leaves the modal closed", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/downloads")

      assert has_element?(view, "#pursuit-modal[data-state='closed']")
    end
  end

  describe "manual triggers fired from inside the modal" do
    test "Cancel pursuit transitions the pursuit to cancelled", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      # Cancel is a two-click control (MC0027 tier 2): the first click arms
      # it and changes nothing; the second fires.
      render_click(view, "cancel_pursuit", %{})
      assert Repo.reload(pursuit).state == "active"
      render_click(view, "cancel_pursuit", %{})

      # The command's PubSub broadcasts trigger handle_info DB work in
      # the LV — a render call queues behind those messages, so the LV
      # is settled before the test exits (ADR-049: tests drive async
      # to completion; an LV killed mid-query poisons the pool).
      _ = render(view)

      reloaded = Repo.reload(pursuit)
      assert reloaded.state == "cancelled"
    end

    test "Search again on a given-up pursuit plans its episodes anew", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1,
          state: "exhausted",
          status: "cancelled"
        })

      force_attrs(Units.single!(pursuit.id), state: "exhausted")

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")
      assert has_element?(view, "#pursuit-modal button", "Search again")

      render_click(view, "search_again", %{})
      _ = render(view)

      assert [%{tmdb_id: "246810", title: "Sample Show"}] =
               Repo.all(MediaCentaur.Acquisition.Plans.Plan)
    end

    test "Request decision sets awaiting_decision_at on the pursuit's unit", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")
      render_click(view, "request_decision", %{})

      # The click flips the unit to awaiting, which spawns the owned
      # alternatives fetch — drive it to completion before the test
      # ends so the task can't race teardown (ADR-049).
      render_async(view)

      reloaded = Repo.reload(pursuit)
      assert reloaded.state == "active"

      unit = Units.single!(pursuit.id)
      assert %DateTime{} = unit.awaiting_decision_at
    end

    test "the question can be withdrawn, and the download goes on", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "acquired"})

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")
      render_click(view, "request_decision", %{})
      render_async(view)

      view |> element("#pursuit-modal button", "Keep this release") |> render_click()

      refute Units.single!(pursuit.id).awaiting_decision_at
      refute has_element?(view, "[data-nav-zone='pursuit_decision']")
    end
  end

  describe "composite drill-down — the unit board (ADR-055)" do
    test "multi-unit pursuit renders one board row per unit; the unit swap opens the per-unit picker",
         %{conn: conn} do
      {pursuit, _first_target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          manual_query: "Sample Show S01E{01-02}",
          title: "Sample Show S01E{01-02}",
          label: "Sample Show S01E01",
          query: "Sample Show S01E01",
          status: "acquired"
        })

      second_unit =
        create_pursuit_unit(pursuit, %{
          label: "Sample Show S01E02",
          query: "Sample Show S01E02",
          position: 1
        })

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      first_unit = pursuit.id |> Units.for_pursuit() |> hd()
      assert has_element?(view, "#unit-board-row-#{first_unit.id}")
      assert has_element?(view, "#unit-board-row-#{second_unit.id}")

      # The swap is a PICKER, never a die roll (user control): clicking it
      # marks that unit awaiting-decision and surfaces the decision card —
      # nothing pivots until the user picks.
      view
      |> element("#unit-board-row-#{second_unit.id} button[phx-click='request_decision']")
      |> render_click()

      html = render_async(view)
      assert html =~ "Reviewed" or html =~ "The search found no releases."

      awaiting = Repo.reload(second_unit)
      refute is_nil(awaiting.awaiting_decision_at)
      # The unit's thread is untouched — no auto-pivot happened.
      assert awaiting.current_target_id == second_unit.current_target_id

      # The sibling unit is not awaiting.
      untouched = Repo.reload(first_unit)
      assert is_nil(untouched.awaiting_decision_at)
      assert untouched.current_target_id == first_unit.current_target_id
    end

    test "a single-unit pursuit renders its one thread row, without the Coverage count", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")

      unit = Units.single!(pursuit.id)
      assert has_element?(view, "#unit-board-row-#{unit.id}")
      refute html =~ "of 1 landed"
    end
  end

  describe "open / close round-trips via push_patch" do
    test "select_pursuit pushes a patch that opens the modal", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, _html} = live_async!(conn, "/downloads")
      assert has_element?(view, "#pursuit-modal[data-state='closed']")

      render_click(view, "select_pursuit", %{"id" => pursuit.id})

      assert has_element?(view, "#pursuit-modal[data-state='open']")
      # URL was patched to include the selection.
      assert assert_patch(view) =~ "selected=#{pursuit.id}"
    end

    test "close_pursuit pushes a patch that closes the modal", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, _html} = live_async!(conn, "/downloads?selected=#{pursuit.id}")
      assert has_element?(view, "#pursuit-modal[data-state='open']")

      render_click(view, "close_pursuit", %{})

      assert has_element?(view, "#pursuit-modal[data-state='closed']")
      # URL was patched back to /downloads (with the default filter still
      # serialised — see build_pursuit_modal_path).
      patched = assert_patch(view)
      refute patched =~ "selected="
    end

    test "opening the modal preserves the surrounding ?search= and ?filter= params",
         %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{state: "active", title: "Sample Movie", status: "seeking"})

      {:ok, view, _html} = live_async!(conn, "/downloads?filter=all&search=Sample")

      render_click(view, "select_pursuit", %{"id" => pursuit.id})
      patched = assert_patch(view)

      assert patched =~ "filter=all"
      assert patched =~ "search=Sample"
      assert patched =~ "selected=#{pursuit.id}"
    end
  end

  describe "History — runs, the full log and Show more" do
    test "repeated events fold into one counted row; the log opens a page at a time", %{conn: conn} do
      {pursuit, _target} =
        create_pursuit_with_target(%{status: "acquired", release_title: "Sample.Show.S01E01.1080p"})

      base = DateTime.utc_now(:second)
      failed = %{"reason" => "download_failed", "detail" => "Aborted, cannot be completed"}

      for i <- 1..3 do
        create_pursuit_event(pursuit, "auto_cancelled", %{
          payload: failed,
          occurred_at: DateTime.add(base, -i, :second)
        })
      end

      # Sixty alternating pairs: no two neighbours read the same, so 120 rows.
      for i <- 1..60 do
        create_pursuit_event(pursuit, "download_started", %{
          payload: %{"client" => "sabnzbd"},
          occurred_at: DateTime.add(base, -60 - i * 60, :second)
        })

        create_pursuit_event(pursuit, "health_changed", %{
          payload: %{"from_state" => "downloading", "to_state" => "error"},
          occurred_at: DateTime.add(base, -90 - i * 60, :second)
        })
      end

      {:ok, view, html} = live(conn, "/downloads?selected=#{pursuit.id}")

      # 123 events, 121 rows: the three abandonments are one row with its count.
      assert html =~ "Release abandoned — download failed"
      assert html =~ "×3"
      assert html =~ "123 events in 121 rows"

      # Closed, the log holds no rows — the DOM stays bounded.
      refute has_element?(view, "#history-log-#{pursuit.id}-body li")

      # Open: the first fifty older rows, then Show more with the rest.
      view |> element("#history-log-#{pursuit.id}-head") |> render_click()
      assert has_element?(view, "#history-log-#{pursuit.id}-body li")
      assert has_element?(view, "button", "Show more (65 more)")

      view |> element("button", "Show more") |> render_click()
      assert has_element?(view, "button", "Show more (15 more)")
    end
  end
end
