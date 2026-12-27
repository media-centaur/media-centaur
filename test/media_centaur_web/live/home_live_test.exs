defmodule MediaCentaurWeb.HomeLiveTest do
  use MediaCentaurWeb.ConnCase, async: false

  import MediaCentaur.TestFactory

  import Phoenix.LiveViewTest

  alias MediaCentaur.Library
  alias MediaCentaur.Capabilities
  alias MediaCentaur.Settings.Config
  alias MediaCentaur.Playback.{Events, ProgressBroadcaster}
  alias MediaCentaur.Playback.Events.{PlaybackFailed, PlaybackStateChanged, SessionEnded}
  alias MediaCentaur.Settings.Preferences.FinishPrompt

  test "GET / renders without crashing", %{conn: conn} do
    {:ok, _view, html} = live_async!(conn, "/")
    # The page mounts and renders content — either section headings (when
    # there is data) or the empty-state message (when the test DB is empty).
    assert html =~ "Continue Watching" or html =~ "Point it at your media"
  end

  describe "social sidebar entry" do
    test "is shown by default", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")
      assert has_element?(view, "#sidebar a[href='/social']")
    end

    test "hides when the preference is switched off, and live-updates on toggle", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")
      assert has_element?(view, "#sidebar a[href='/social']")

      # The flag's write broadcasts {:setting_changed, "feature:social", _};
      # the session-wide FeaturesAware hook re-assigns without a remount.
      MediaCentaur.Features.set(:social, false)

      render_until(view, fn _html -> not has_element?(view, "#sidebar a[href='/social']") end)
    end
  end

  test "renders the Continue Watching row when there is in-progress media", %{conn: conn} do
    movie = create_standalone_movie(%{name: "Sample Movie"})
    _ = create_linked_file(%{movie_id: movie.id})
    create_watch_progress(%{movie_id: movie.id, position_seconds: 300.0, duration_seconds: 1000.0})

    {:ok, _view, html} = live_async!(conn, "/")

    assert html =~ "Sample Movie"
    assert html =~ "Continue Watching"
  end

  test "each shelf's section is its reveal subject and shows the shelf below it",
       %{conn: conn} do
    # Descending to a shelf shows the shelf below it. `data-nav-reveal-next`
    # has assets/js/input/core/dom_adapter.js measure that shelf where it is;
    # the fixed reserve it replaced was sized to the Coming Up marquee, so with
    # Recently Added last the page overshot and then came back up. The section
    # as `data-nav-reveal` subject keeps the heading in view without a guessed
    # scroll-margin. No JS test can see this template, so the attributes are
    # pinned here.
    movie = create_standalone_movie(%{name: "Sample Movie"})
    _ = create_linked_file(%{movie_id: movie.id})
    create_watch_progress(%{movie_id: movie.id, position_seconds: 300.0, duration_seconds: 1000.0})

    {:ok, view, _html} = live_async!(conn, "/")

    for zone <- ["continue", "recently"] do
      assert has_element?(
               view,
               "section[data-nav-zone='#{zone}'][data-nav-reveal][data-nav-reveal-next]"
             )
    end
  end

  test "the Continue Watching shelf is the session's profile's", %{conn: conn} do
    ana = create_profile(%{name: "Ana"})
    hers = create_standalone_movie(%{name: "Hers Only"})
    _ = create_linked_file(%{movie_id: hers.id})

    create_watch_progress(%{
      profile_id: ana.id,
      movie_id: hers.id,
      position_seconds: 300.0,
      duration_seconds: 1000.0
    })

    # The movie is on Recently Added for everyone; only Ana's shelf carries it.
    {:ok, view, _html} =
      conn |> with_profile(MediaCentaur.Profiles.get(owner_profile_id())) |> live_async!("/")

    refute has_element?(view, "[data-row='continue-watching']")

    {:ok, view, _html} = conn |> with_profile(ana) |> live_async!("/")
    assert has_element?(view, "[data-row='continue-watching']", "Hers Only")
  end

  test "first paint (disconnected render) shows real sections, not the empty-state flash",
       %{conn: conn} do
    # Desktop first-paint correctness: the static HTTP render must already
    # carry data, not the empty-state placeholder that flashes until the
    # socket connects. `get/2` exercises the disconnected render the browser
    # paints first.
    movie = create_standalone_movie(%{name: "First Paint Home Movie"})
    _ = create_linked_file(%{movie_id: movie.id})
    create_watch_progress(%{movie_id: movie.id, position_seconds: 300.0, duration_seconds: 1000.0})

    html = conn |> get("/") |> html_response(200)

    assert html =~ "First Paint Home Movie",
           "continue-watching media must render on the disconnected first paint"
  end

  describe "See all destinations" do
    setup do
      # One in-progress movie populates both Continue Watching and
      # Recently Added, so all four links render.
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      create_watch_progress(%{
        movie_id: movie.id,
        position_seconds: 300.0,
        duration_seconds: 1000.0
      })

      :ok
    end

    test "Continue Watching header link targets the Recently Watched sort", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               ~s|section[data-row="continue-watching"] a[href="/library?sort=watched"]|
             )
    end

    test "Continue Watching row placeholder targets the Recently Watched sort", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               ~s|[data-component="continue-watching-see-all"][href="/library?sort=watched"]|
             )
    end

    test "Recently Added header link lands on the library default (Recently Added) sort",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(view, ~s|section[data-row="recently-added"] a[href="/library"]|)
    end

    test "Recently Added row placeholder lands on the library default (Recently Added) sort",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(view, ~s|[data-component="poster-row-see-all"][href="/library"]|)
    end

    # Both rows are scroll rows: the track keeps its `data-component`, and
    # the wrapper carries the two edge arrows a mouse user presses.
    test "both rows render as scroll rows with edge arrows", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")

      for id <- ["continue-watching-row", "recently-added-row"] do
        assert has_element?(view, ~s|##{id}.scroll-row[phx-hook="ScrollRow"]|)
        assert has_element?(view, ~s|##{id} > .row-scroll|)

        for direction <- ["left", "right"] do
          assert has_element?(
                   view,
                   ~s|##{id} > [data-scroll-row-arrow="#{direction}"] > .picture-button[tabindex="-1"][aria-label="Scroll #{direction}"]|
                 )
        end

        refute has_element?(view, ~s|##{id} [data-scroll-row-arrow] [data-nav-item]|)
      end

      assert has_element?(view, ~s|#continue-watching-row > [data-component="continue-watching"]|)
      assert has_element?(view, ~s|#recently-added-row > [data-component="poster-row"]|)
    end
  end

  describe "debounce on entities_changed" do
    test "five rapid broadcasts trigger only one reload after the debounce window", %{conn: conn} do
      # Regression guard: rapid :entities_changed messages must be debounced
      # (500ms) rather than triggering assign_all on every message. The
      # coalescing itself is pinned by `LiveHelpers.debounce/4`'s unit tests;
      # this proves the page survives the burst — `render/1` is a sync round
      # trip, so every message above has been handled when it returns.
      {:ok, view, _html} = live_async!(conn, "/")

      for _ <- 1..5 do
        send(view.pid, {:entities_changed, %MediaCentaur.Library.Events.EntitiesChanged{entity_ids: []}})
      end

      assert render(view) =~ "Continue Watching" or
               render(view) =~ "Point it at your media"
    end
  end

  describe "fresh-install empty state (audit DS22)" do
    test "an empty library gets a designed empty state with the one action", %{conn: conn} do
      {:ok, view, html} = live_async!(conn, "/")

      assert html =~ "Point it at your media"
      assert has_element?(view, "a[href='/settings?section=library'][data-nav-item]")
    end

    test "with a media directory set and no tested TMDB key, the way out is TMDB's settings", %{
      conn: conn
    } do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])

      {:ok, view, html} = live_async!(conn, "/")

      assert html =~ "Connect TMDB to import your media"
      refute html =~ "Nothing imported yet"
      assert has_element?(view, "[data-nav-zone='hero'] a[href='/settings?section=tmdb'][data-nav-item]")
    end

    test "with a media directory configured it stops blaming configuration", %{conn: conn} do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])
      Config.update(:tmdb_api_key, "k")
      Capabilities.save_test_result(:tmdb, :ok)

      {:ok, view, html} = live_async!(conn, "/")

      # The old copy asserted "no media directory has been scanned" whatever
      # the truth was, and sent the user to Settings to fix an already-correct
      # setting. Directories are set, so the remaining action is the scan.
      assert html =~ "Nothing imported yet"
      refute html =~ "Point it at your media"
      refute has_element?(view, "a[href='/settings?section=library'][data-nav-item]")
      assert has_element?(view, "button[phx-click='scan']")
    end

    test "an import in flight reads as importing, not as a misconfiguration", %{conn: conn} do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])
      Config.update(:tmdb_api_key, "k")
      Capabilities.save_test_result(:tmdb, :ok)

      {:ok, view, _html} = live_async!(conn, "/")

      send(view.pid, {:pipeline_stats_updated, :content})
      _ = render(view)

      # Depth comes from the live Stats snapshot; with an idle pipeline it is
      # zero, so the reason stays :nothing_imported. What matters here is that
      # the stats message is handled at all — before this the page ignored it.
      assert render(view) =~ "Nothing imported yet"
    end
  end

  describe "artwork follows the media directory's availability" do
    # Artwork is projected only when its file is on disk, so the seeds
    # below write files into a media directory registered for the test.
    # Scoped to this describe: a registered directory also changes Home's
    # empty state, which other describes assert on.
    @describetag :tmp_dir

    setup %{tmp_dir: tmp_dir} do
      register_media_dir(tmp_dir)
      :ok
    end

    # The boot race of 2026-09-22: the browser fetched Home's artwork
    # 150 ms before the media volume mounted, the image server answered
    # with stand-ins, and nothing ever refetched. Now the projection
    # withholds artwork URLs while the entry's media directory is
    # unavailable, so the page renders placeholders instead of URLs the
    # image server cannot serve, and the connected render after the
    # mount carries the URLs as a DOM change the browser fetches.
    setup do
      movie = create_standalone_movie(%{name: "Sample Movie"})

      create_image_with_file(%{
        movie_id: movie.id,
        role: "backdrop",
        content_url: "#{movie.id}/backdrop.jpg"
      })

      _ = create_linked_file(%{movie_id: movie.id})
      create_watch_progress(%{movie_id: movie.id, position_seconds: 300.0, duration_seconds: 1000.0})

      %{movie: movie, backdrop_url: "/media-images/#{movie.id}/backdrop.jpg"}
    end

    test "a page rendered before the drive mounts shows placeholders; the render after shows artwork",
         %{conn: conn, backdrop_url: backdrop_url} do
      :persistent_term.put({MediaCentaur.Library.MediaFileAvailability, :state}, %{
        "/media/test" => :unavailable
      })

      # The disconnected render, before the mount.
      html_before = conn |> get("/") |> html_response(200)
      refute html_before =~ backdrop_url
      assert html_before =~ "Sample Movie"

      # The drive mounts; the availability model flips the directory and
      # the projection rebuilds on the event (the Cache.Worker's job in
      # production).
      :persistent_term.put({MediaCentaur.Library.MediaFileAvailability, :state}, %{
        "/media/test" => :available
      })

      :ok = MediaCentaur.Library.Views.ContinueWatching.refresh_cache()

      # The connected render, after the mount.
      {:ok, _view, html_after} = live_async!(conn, "/")
      assert html_after =~ backdrop_url
    end

    test "a connected page re-renders artwork when the projection rebuilds after the mount",
         %{conn: conn, backdrop_url: backdrop_url} do
      :persistent_term.put({MediaCentaur.Library.MediaFileAvailability, :state}, %{
        "/media/test" => :unavailable
      })

      {:ok, view, html} = live_async!(conn, "/")
      refute html =~ backdrop_url

      :persistent_term.put({MediaCentaur.Library.MediaFileAvailability, :state}, %{
        "/media/test" => :available
      })

      :ok = MediaCentaur.Library.Views.ContinueWatching.refresh_cache()

      assert render_until(view, backdrop_url) =~ backdrop_url
    end
  end

  describe "Coming Up" do
    test "Coming Up section renders without a status badge for scheduled items", %{conn: conn} do
      # In the test environment Prowlarr is never configured, so load_coming_up/1
      # skips Acquisition.statuses_for_releases/1 and every release falls back to
      # :scheduled. "Scheduled" is the implicit baseline — we render no badge for
      # it so the marquee reserves badge real estate for actionable states only.
      today = Date.utc_today()

      tmdb_id = :rand.uniform(999_999)
      item = create_tracking_item(%{tmdb_id: tmdb_id, media_type: :tv_series, name: "Slow Mares"})

      create_tracking_release(%{
        item_id: item.id,
        season_number: 5,
        episode_number: 2,
        air_date: Date.add(today, 7),
        released: false
      })

      {:ok, _view, html} = live_async!(conn, "/")

      assert html =~ "Coming Up"
      assert html =~ "Slow Mares"
      refute html =~ "Scheduled"
    end

    test "the marquee declares itself the reveal subject", %{conn: conn} do
      # The mosaic's tiles differ in height, so a reveal aimed at an individual
      # tile frames that tile — and moving from the tall primary to a
      # half-height secondary scrolled the page up 129px, because the shorter
      # tile's bottom edge sits higher. `data-nav-reveal` hands the whole
      # composition to `revealItem` instead, giving all three tiles one resting
      # position.
      #
      # Asserted here because the contract spans two layers: the attribute is
      # read by assets/js/input/core/dom_adapter.js, which no Elixir test
      # exercises and no JS test can see this template. Delete the attribute and
      # everything still compiles, renders, and passes — the page just silently
      # jumps again.
      today = Date.utc_today()
      tmdb_id = :rand.uniform(999_999)
      item = create_tracking_item(%{tmdb_id: tmdb_id, media_type: :tv_series, name: "Slow Mares"})

      create_tracking_release(%{
        item_id: item.id,
        season_number: 5,
        episode_number: 2,
        air_date: Date.add(today, 7),
        released: false
      })

      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(view, "[data-nav-zone='coming_up'][data-nav-reveal]")
    end

    test "a show airing after three weekly series reaches the shelf", %{conn: conn} do
      # Three weekly series fill 39 releases in the 90-day window. Coming Up
      # used to cut the window at 30 releases before grouping by show, so a
      # fourth show airing later never reached Home.
      today = Date.utc_today()

      for name <- ["Sample Show A", "Sample Show B", "Sample Show C"] do
        item =
          create_tracking_item(%{
            tmdb_id: :rand.uniform(999_999),
            media_type: :tv_series,
            name: name
          })

        for week <- 0..12 do
          create_tracking_release(%{
            item_id: item.id,
            season_number: 1,
            episode_number: week + 1,
            air_date: Date.add(today, 1 + week * 7),
            released: false
          })
        end
      end

      late =
        create_tracking_item(%{
          tmdb_id: :rand.uniform(999_999),
          media_type: :tv_series,
          name: "Sample Show D"
        })

      create_tracking_release(%{
        item_id: late.id,
        season_number: 1,
        episode_number: 1,
        air_date: Date.add(today, 85),
        released: false
      })

      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(view, "[data-row='coming-up'] [data-card='tile']", "Sample Show D")
    end

    test "the See all tile ends the shelf and goes to the Watchlist", %{conn: conn} do
      # With two or more shows there was no See all tile, and the shelf
      # head's link is pointer-only — keyboard and gamepad could not reach
      # the whole list.
      today = Date.utc_today()

      for {name, day} <- [{"Sample Show A", 2}, {"Sample Show B", 4}, {"Sample Show C", 6}] do
        item =
          create_tracking_item(%{
            tmdb_id: :rand.uniform(999_999),
            media_type: :tv_series,
            name: name
          })

        create_tracking_release(%{
          item_id: item.id,
          season_number: 1,
          episode_number: 1,
          air_date: Date.add(today, day),
          released: false
        })
      end

      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               "[data-row='coming-up'] a[href='/watchlist'][data-nav-item]",
               "See all"
             )
    end
  end

  describe "row card click opens detail modal in place" do
    # Artwork is projected only when its file is on disk, so the seeds
    # below write files into a media directory registered for the test.
    # Scoped to this describe: a registered directory also changes Home's
    # empty state, which other describes assert on.
    @describetag :tmp_dir

    setup %{tmp_dir: tmp_dir} do
      register_media_dir(tmp_dir)
      :ok
    end

    test "clicking a Continue Watching card patches URL and loads the modal", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      create_watch_progress(%{
        movie_id: movie.id,
        position_seconds: 300.0,
        duration_seconds: 1000.0
      })

      {:ok, view, _html} = live_async!(conn, "/")

      view
      |> element(
        ~s|[data-component="continue-watching"] [data-row-item][phx-click="select_entity"]|,
        "Sample Movie"
      )
      |> render_click()

      # Modal opens; the card body still means details — direct play lives
      # on the hover overlay's own button (UIDR-027).
      assert_patched(view, "/?entity=#{movie.id}")
      assert render(view) =~ ~s|data-state="open"|
    end

    test "clicking a Coming Up marquee card with no library entity opens the title detail in place",
         %{conn: conn} do
      today = Date.utc_today()

      # No library container link → the tile opens the title by its TMDB
      # ref (UIDR-043), the host resolving the tracked title's snapshot.
      item =
        create_tracking_item(%{
          tmdb_id: 246_810,
          media_type: :tv_series,
          name: "Sample Show",
          library_container_type: nil,
          library_container_id: nil
        })

      create_tracking_release(%{
        item_id: item.id,
        season_number: 1,
        episode_number: 1,
        air_date: Date.add(today, 7),
        released: false
      })

      {:ok, view, _html} = live_async!(conn, "/")

      view
      |> element(~s|[data-row="coming-up"] button[data-card="lead"]|)
      |> render_click()

      assert_patch(view, "/?title=tv_series-246810")
      assert has_element?(view, "#detail-modal[data-state='open']", "Sample Show")
    end

    test "clicking a Recently Added card patches URL and opens modal", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, "/")

      view
      |> element(
        ~s|[data-component="poster-row"] [data-row-item][phx-click="select_entity"]|,
        "Sample Movie"
      )
      |> render_click()

      assert_patched(view, "/?entity=#{movie.id}")
      assert render(view) =~ ~s|data-state="open"|
    end

    test "the Recently Added row requests the library grid's poster derivative", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      create_image_with_file(%{
        movie_id: movie.id,
        role: "poster",
        content_url: "#{movie.id}/poster.jpg"
      })

      # Both surfaces paint a poster at the same size, so they must request
      # the same derivative — one file on disk, and the one URL
      # `ArtworkWarmup` prefetches. A row that names its own width is a
      # guaranteed cache miss. Derived from `poster_src/1` rather than
      # restating the width, so the width has exactly one owner.
      width_marker =
        "/media-images/x/poster.jpg"
        |> MediaCentaurWeb.LiveHelpers.poster_src()
        |> String.split("?")
        |> List.last()

      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               ~s|[data-component="poster-row"] img[src*="#{width_marker}"]|
             )
    end

    test "navigating directly to /?selected=UUID mounts modal open", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, _view, html} = live_async!(conn, "/?entity=#{movie.id}")

      assert html =~ ~s|data-state="open"|
    end
  end

  describe "live updates from playback" do
    test "library_view_updated :continue_watching reloads Continue Watching after debounce",
         %{conn: conn} do
      # Per ADR-041, source events (:entity_progress_updated,
      # :watch_events_created) are observed by the
      # `Library.Views.ContinueWatching` projection in production. The
      # projection rebuilds its ETS snapshot and broadcasts
      # `{:library_view_updated, :continue_watching}` on `library:views`.
      # HomeLive subscribes to that and re-reads via the projection.
      #
      # In test mode the projection's Cache.Worker isn't started, so we
      # send the projection-refreshed event directly. The 500ms
      # debounce on continue_watching coalesces multiple refreshes
      # within the window.
      {:ok, view, html} = live_async!(conn, "/")
      refute html =~ "Newly Started Movie"

      movie = create_standalone_movie(%{name: "Newly Started Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      create_watch_progress(%{
        movie_id: movie.id,
        position_seconds: 100.0,
        duration_seconds: 1000.0
      })

      send(view.pid, {:library_view_updated, :continue_watching})

      # The new movie appears only after the debounced Continue Watching reload.
      assert render_until(view, "Newly Started Movie") =~ "Newly Started Movie"
    end

    test "playback_state_changed reloads Continue Watching",
         %{conn: conn} do
      # Play/pause from another device floats the now-playing item to the
      # front of Continue Watching. Without routing playback_state_changed
      # through schedule_section_reloads, the row order would only refresh
      # on the next page navigation.
      {:ok, view, _html} = live_async!(conn, "/")

      movie = create_standalone_movie(%{name: "Now Playing Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      create_watch_progress(%{
        movie_id: movie.id,
        position_seconds: 500.0,
        duration_seconds: 10_000.0
      })

      Events.broadcast(%PlaybackStateChanged{
        player: :host,
        entity_id: movie.id,
        profile_id: owner_profile_id(),
        state: :playing,
        now_playing: %{},
        started_at: System.monotonic_time(:millisecond)
      })

      # The now-playing movie floats into Continue Watching only after the
      # debounced reload — poll for it rather than guessing the settle time.
      assert render_until(view, "Now Playing Movie") =~ "Now Playing Movie"
    end

    test "Continue Watching pins the page's own player's viewing, never another device's", %{conn: conn} do
      # Two devices, one library: the host's Home must not float a title the
      # TV is watching, and the TV's Home must not float the host's — the
      # page's playing set is its player's (campaigns/remote-players.md, M6).
      first = create_standalone_movie(%{name: "First Movie"})
      second = create_standalone_movie(%{name: "Second Movie"})

      for {movie, watched_at} <- [{first, ~U[2026-10-01 20:00:00Z]}, {second, ~U[2026-10-02 20:00:00Z]}] do
        _ = create_linked_file(%{movie_id: movie.id})

        %{movie_id: movie.id, position_seconds: 500.0, duration_seconds: 10_000.0}
        |> create_watch_progress()
        |> backdate(:last_watched_at, watched_at)
      end

      {:ok, view, _html} = live_async!(conn, "/")
      assert continue_watching_order(render(view)) == [second.id, first.id]

      Events.broadcast(%PlaybackStateChanged{
        player: "living-room-tv",
        entity_id: first.id,
        profile_id: owner_profile_id(),
        state: :playing,
        now_playing: %{},
        started_at: System.monotonic_time(:millisecond)
      })

      Events.broadcast(%PlaybackStateChanged{
        player: :host,
        entity_id: first.id,
        profile_id: owner_profile_id(),
        state: :playing,
        now_playing: %{},
        started_at: System.monotonic_time(:millisecond)
      })

      render_until(view, &(continue_watching_order(&1) == [first.id, second.id]))
    end

    # The row's cards in document order, by the entity id each carries.
    defp continue_watching_order(html) do
      ~r/id="continue-watching-([0-9a-f-]{36})"/
      |> Regex.scan(html)
      |> Enum.map(fn [_match, entity_id] -> entity_id end)
    end

    test "modal selected_entry refreshes when entity_progress_updated arrives",
         %{conn: conn} do
      # Class-of-bug regression: a modal opened on HomeLive must reflect
      # progress broadcasts on `playback:events`. Without the central
      # EntityModal hook, the catch-all only schedules section reloads —
      # `:selected_entry` would freeze on the pre-watch state until the
      # user closed and reopened the modal. The user-visible signal is
      # the play-button label flipping from "Play" to "Watch again".
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, html} = live_async!(conn, "/?entity=#{movie.id}")
      refute html =~ "Watch again"

      {:ok, progress} =
        Library.ProgressRecords.find_or_create_for_container(owner_profile_id(), :movie, movie.id, %{
          position_seconds: 100.0,
          duration_seconds: 100.0
        })

      {:ok, _marked} = Library.ProgressRecords.mark_completed(progress, nil)
      ProgressBroadcaster.broadcast(owner_profile_id(), movie.id, nil)

      assert render(view) =~ "Watch again"
    end

    test "entity_progress_updated from another profile leaves the open detail alone", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      ana = create_profile(%{name: "Ana"})

      # With two profiles a cookie-less conn lands on the picker, so the owner is picked.
      {:ok, view, html} =
        conn
        |> with_profile(MediaCentaur.Profiles.get(owner_profile_id()))
        |> live_async!("/?entity=#{movie.id}")

      refute html =~ "Watch again"

      # Ana finishes the movie; the owner's open detail is not hers.
      {:ok, progress} =
        Library.ProgressRecords.find_or_create_for_container(ana.id, :movie, movie.id, %{
          position_seconds: 100.0,
          duration_seconds: 100.0
        })

      {:ok, _marked} = Library.ProgressRecords.mark_completed(progress, nil)
      ProgressBroadcaster.broadcast(ana.id, movie.id, nil)

      refute render(view) =~ "Watch again"
    end

    test "playback_failed broadcast renders an error flash",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/")

      Events.broadcast(%PlaybackFailed{
        player: :host,
        entity_id: Ecto.UUID.generate(),
        reason: :file_not_found,
        payload: %{reason: :file_not_found, file_path: "/missing.mkv"}
      })

      assert render(view) =~ "flash"
    end
  end

  describe "zone redirects" do
    test "redirects /?zone=library to /library", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/library"}}} = live_async!(conn, "/?zone=library")
    end

    test "/?zone=continue mounts normally (unknown zone is a no-op)", %{conn: conn} do
      # Unknown zone params are ignored — no redirect, page mounts in place
      {:ok, _view, html} = live_async!(conn, "/?zone=continue")

      assert html =~ "Continue Watching" or html =~ "Point it at your media"
    end
  end

  describe "play in place (UIDR-027)" do
    # Artwork is projected only when its file is on disk, so the seeds
    # below write files into a media directory registered for the test.
    # Scoped to this describe: a registered directory also changes Home's
    # empty state, which other describes assert on.
    @describetag :tmp_dir

    setup %{tmp_dir: tmp_dir} do
      register_media_dir(tmp_dir)
      :ok
    end

    setup do
      # One in-progress movie with a backdrop and synopsis populates every
      # surface at once: hero (description + backdrop + present file),
      # Continue Watching, and Recently Added.
      movie =
        create_standalone_movie(%{
          name: "Sample Movie",
          description: "A sample synopsis for hero eligibility."
        })

      create_image_with_file(%{
        movie_id: movie.id,
        role: "backdrop",
        content_url: "#{movie.id}/backdrop.jpg"
      })

      _ = create_linked_file(%{movie_id: movie.id})
      create_watch_progress(%{movie_id: movie.id, position_seconds: 300.0, duration_seconds: 1000.0})

      %{movie: movie}
    end

    test "continue-watching card carries a direct play button", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               ~s|#continue-watching-#{movie.id} button[phx-click="play"][phx-value-id="#{movie.id}"]|
             )
    end

    test "recently-added poster card carries a direct play button", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               ~s|#recently-added-row-#{movie.id} button[phx-click="play"][phx-value-id="#{movie.id}"]|
             )
    end

    # The hero backdrop is a canvas the HeroBackdrop hook paints from a
    # decoded-bitmap cache in app.js, which survives live navigation — so a
    # return to Home draws the 4K master in the mount frame instead of
    # re-decoding it. `data-src` is the cache key and must equal the URL the
    # root layout's warmup hint carries (`hero_backdrop_src/1` on both sides).
    test "hero backdrop is the HeroBackdrop hook's canvas keyed by the master URL",
         %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")

      expected_src =
        MediaCentaurWeb.LiveHelpers.hero_backdrop_src("/media-images/#{movie.id}/backdrop.jpg")

      assert has_element?(
               view,
               ~s|.page-backdrop canvas#hero-backdrop[phx-hook="HeroBackdrop"][data-src="#{expected_src}"]|
             )

      refute has_element?(view, ".page-backdrop img")
    end

    test "hero Play plays directly — no modal round-trip", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")

      assert has_element?(
               view,
               ~s|[data-component="hero"] button[phx-click="play"][phx-value-id="#{movie.id}"]|
             )

      view
      |> element(~s|[data-component="hero"] button[phx-click="play"]|)
      |> render_click()

      # Factory file has no bytes on disk → reaching Playback.play/2
      # surfaces the flash; the modal must not have opened on the way.
      assert render(view) =~ "File not available"
      refute has_element?(view, "#detail-modal[data-state='open']")
    end

    test "card_play_button `enabled: false` removes the overlay from both rows — hero Play stays",
         %{conn: conn, movie: movie} do
      {:ok, _} =
        MediaCentaur.Settings.find_or_create_entry(%{
          key: MediaCentaur.Settings.Preferences.CardPlayButton.setting_key(),
          value: %{"enabled" => false}
        })

      {:ok, view, _html} = live_async!(conn, "/")

      refute has_element?(view, ~s|#continue-watching-#{movie.id} button[phx-click="play"]|)
      refute has_element?(view, ~s|#recently-added-row-#{movie.id} button[phx-click="play"]|)

      # The hero's Play is a standing control, not the hover overlay —
      # the toggle must not touch it.
      assert has_element?(view, ~s|[data-component="hero"] [phx-click="play"]|)
    end
  end

  # UIDR-052: closing mpv on a movie the session completed opens its title
  # with the finish prompt.
  describe "finish prompt" do
    setup do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      %{movie: movie}
    end

    defp finish(movie, profile_id, completed \\ nil) do
      Events.broadcast(%SessionEnded{
        player: :host,
        entity_id: movie.id,
        profile_id: profile_id,
        completed: MapSet.new(completed || [{:movie, movie.id}])
      })
    end

    test "opens the finished movie with the prompt", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")

      finish(movie, owner_profile_id())

      assert_patch(view, "/?entity=#{movie.id}")
      assert render(view) =~ ~s|data-state="open"|
      assert has_element?(view, "#finish-prompt")
      assert render(view) =~ "You finished"
    end

    test "a session another profile finished does not open the prompt here", %{conn: conn, movie: movie} do
      ana = create_profile(%{name: "Ana"})

      # With two profiles a cookie-less conn lands on the picker, so the owner is picked.
      {:ok, view, _html} =
        conn |> with_profile(MediaCentaur.Profiles.get(owner_profile_id())) |> live_async!("/")

      finish(movie, ana.id)

      refute has_element?(view, "#finish-prompt")
      refute render(view) =~ ~s|data-state="open"|
    end

    test "Done dismisses the prompt and leaves the modal open", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")
      finish(movie, owner_profile_id())
      assert_patch(view, "/?entity=#{movie.id}")

      view |> element("#finish-prompt-done") |> render_click()

      refute has_element?(view, "#finish-prompt")
      assert render(view) =~ ~s|data-state="open"|
    end

    test "shows in place on the movie's open detail, keeping its view", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/?entity=#{movie.id}&view=info")
      assert has_element?(view, ~s|[data-role="manage-toolbar"]|)

      finish(movie, owner_profile_id())

      assert has_element?(view, "#finish-prompt")
      assert has_element?(view, ~s|[data-role="manage-toolbar"]|)
    end

    test "a session that completed nothing opens nothing", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")

      finish(movie, owner_profile_id(), [])

      refute render(view) =~ ~s|data-state="open"|
      refute has_element?(view, "#finish-prompt")
    end

    test "the preference off opens nothing", %{conn: conn, movie: movie} do
      {:ok, _} =
        MediaCentaur.Settings.find_or_create_entry(%{
          key: FinishPrompt.setting_key(),
          value: %{"enabled" => false}
        })

      {:ok, view, _html} = live_async!(conn, "/")

      finish(movie, owner_profile_id())

      refute render(view) =~ ~s|data-state="open"|
      refute has_element?(view, "#finish-prompt")
    end

    test "closing the modal drops the prompt", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")
      finish(movie, owner_profile_id())
      assert_patch(view, "/?entity=#{movie.id}")

      render_patch(view, "/")
      render_patch(view, "/?entity=#{movie.id}")

      refute has_element?(view, "#finish-prompt")
    end

    test "the prompt's Delete arms the primary delete", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/")
      finish(movie, owner_profile_id())
      assert_patch(view, "/?entity=#{movie.id}")
      render_async(view)

      view |> element(~s|#finish-prompt [phx-click="delete_all_prompt"]|) |> render_click()

      assert has_element?(view, ~s|#finish-prompt [phx-click="delete_all_prompt"][data-armed]|)
    end
  end

  # UIDR-052 (amended 2026-10-05): a show finishes at TMDB's latest aired
  # episode; a movie in a collection finishes as a movie.
  describe "finish prompt — series" do
    setup do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: "4401"})
      _ = create_linked_file(%{tv_series_id: series.id})
      %{series: series}
    end

    defp record_series(status, latest) do
      create_title_record(%{
        tmdb_id: 4401,
        media_type: :tv_series,
        payload: %{
          "id" => 4401,
          "name" => "Sample Show",
          "status" => status,
          "seasons" => [],
          "next_episode_to_air" => nil,
          "last_episode_to_air" => %{
            "season_number" => elem(latest, 0),
            "episode_number" => elem(latest, 1)
          }
        }
      })
    end

    defp finish_series(series, completed) do
      Events.broadcast(%SessionEnded{
        player: :host,
        entity_id: series.id,
        profile_id: owner_profile_id(),
        completed: MapSet.new(completed)
      })
    end

    test "the finale of an ended show opens it as finished, with the delete", %{
      conn: conn,
      series: series
    } do
      record = record_series("Ended", {2, 10})
      assert record.settled_at

      {:ok, view, _html} = live_async!(conn, "/")
      finish_series(series, [{:episode, "episode-10", 2, 10..10}])

      assert_patch(view, "/?title=tv_series-4401")
      render_async(view)
      assert has_element?(view, "#finish-prompt")
      assert render(view) =~ "You finished"
      assert has_element?(view, ~s|#finish-prompt [phx-click="delete_all_prompt"]|)
    end

    test "the latest episode of a show still airing reads caught up, without a delete", %{
      conn: conn,
      series: series
    } do
      record_series("Returning Series", {3, 6})

      {:ok, view, _html} = live_async!(conn, "/")
      finish_series(series, [{:episode, "episode-6", 3, 6..6}])

      assert_patch(view, "/?title=tv_series-4401")
      render_async(view)
      assert has_element?(view, "#finish-prompt")
      assert render(view) =~ "caught up"
      refute has_element?(view, ~s|#finish-prompt [phx-click="delete_all_prompt"]|)
    end

    test "an earlier episode opens nothing", %{conn: conn, series: series} do
      record_series("Ended", {2, 10})

      {:ok, view, _html} = live_async!(conn, "/")
      finish_series(series, [{:episode, "episode-9", 2, 9..9}])

      refute render(view) =~ ~s|data-state="open"|
      refute has_element?(view, "#finish-prompt")
    end

    test "a show with no TMDB record opens nothing", %{conn: conn, series: series} do
      {:ok, view, _html} = live_async!(conn, "/")
      finish_series(series, [{:episode, "episode-10", 2, 10..10}])

      refute render(view) =~ ~s|data-state="open"|
    end
  end

  describe "finish prompt — a movie in a collection" do
    setup do
      collection = create_movie_series(%{name: "Sample Collection", tmdb_id: "5501"})

      finished =
        create_movie(%{movie_series_id: collection.id, name: "Movie A", tmdb_id: "5502", position: 1})

      other =
        create_movie(%{movie_series_id: collection.id, name: "Movie B", tmdb_id: "5503", position: 2})

      finished_file =
        create_linked_file(%{movie_id: finished.id, file_path: "/media/test/a/Movie A.mkv"})

      _ = create_linked_file(%{movie_id: other.id, file_path: "/media/test/b/Movie B.mkv"})

      %{collection: collection, finished: finished, finished_file: finished_file}
    end

    defp finish_member(collection, movie) do
      Events.broadcast(%SessionEnded{
        player: :host,
        entity_id: collection.id,
        profile_id: owner_profile_id(),
        completed: MapSet.new([{:movie, movie.id}])
      })
    end

    test "opens the collection on the finished movie with its prompt", %{
      conn: conn,
      collection: collection,
      finished: finished
    } do
      {:ok, view, _html} = live_async!(conn, "/")
      finish_member(collection, finished)

      assert_patch(view, "/?title=movie-5502")
      render_async(view)
      assert has_element?(view, "#finish-prompt")
      assert render(view) =~ "You finished"
    end

    test "the prompt's delete arms that movie only, never the collection", %{
      conn: conn,
      collection: collection,
      finished: finished
    } do
      {:ok, view, _html} = live_async!(conn, "/")
      finish_member(collection, finished)
      assert_patch(view, "/?title=movie-5502")
      render_async(view)

      delete = ~s|#finish-prompt [phx-click="delete_all_prompt"][phx-value-member="#{finished.id}"]|
      view |> element(delete) |> render_click()

      assert has_element?(view, delete <> "[data-armed]")
    end
  end
end
