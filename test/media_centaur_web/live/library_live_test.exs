defmodule MediaCentaurWeb.LibraryLiveTest do
  use MediaCentaurWeb.ConnCase, async: false

  import MediaCentaur.TaskAwaits, only: [await_supervised_tasks: 0]
  import MediaCentaur.TestFactory

  # Artwork is projected only when its file is on disk, so every test that
  # expects a served URL writes the file into a media directory registered
  # for the test (`register_media_dir/1`, `create_image_with_file/2`).
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    register_media_dir(tmp_dir)
    :ok
  end

  import Phoenix.LiveViewTest

  alias MediaCentaur.Acquisition.Plans
  alias MediaCentaur.Activities
  alias MediaCentaur.Capabilities
  alias MediaCentaur.Settings.Config
  alias MediaCentaur.Social.Identity
  alias MediaCentaur.TMDB.Title
  alias MediaCentaur.Watchlist
  alias MediaCentaur.Library
  alias MediaCentaur.Settings.Preferences.PlanningMode
  alias MediaCentaur.TmdbStubs
  alias MediaCentaur.Playback.{Events, ProgressBroadcaster}
  alias MediaCentaur.Playback.Events.{PlaybackFailed, PlaybackStateChanged, PlaybackOverrideChanged}

  describe "catalog grid" do
    test "library page renders the catalog grid section", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      assert has_element?(view, "#browse")
    end

    test "catalog grid populates with entities on initial mount", %{conn: conn} do
      # Regression: zone-stripping in Phase 4.5 broke the stream-population
      # path. handle_params now must reset the stream when entries are
      # loaded for the first time, not only when tab/sort/filter change.
      movie = create_standalone_movie(%{name: "Initial Mount Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, _view, html} = live_async!(conn, "/library")

      assert html =~ "Initial Mount Fixture"
    end
  end

  describe "first paint (disconnected render) — no empty-state flash" do
    # Desktop-app rendering principle (UIDR-012): the static first render
    # served before the WebSocket connects must already carry real data.
    # Previously `ensure_loaded/1` gated `load_library/1` on
    # `connected?/1`, so the disconnected render showed the mount
    # placeholders (`counts: %{all: 0, ...}`, empty `:grid` stream) and the
    # heading flashed "0 movies · 0 shows" with an empty grid
    # until the socket connected and re-rendered. The read is a cheap local
    # build, so it must run on the first render too. `get/2` (not
    # `live_async!`) is deliberate — it exercises the static render the
    # browser actually paints first.
    test "static render shows real counts and a populated grid, not the 0 placeholder",
         %{conn: conn} do
      movie = create_standalone_movie(%{name: "First Paint Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})

      html = conn |> get("/library") |> html_response(200)

      assert html =~ "First Paint Fixture",
             "grid must be populated on the disconnected first render"

      assert html =~ "1 movie",
             "heading count must reflect real data on the disconnected first render"

      refute html =~ "0 movies",
             "must not flash the 0-count placeholder before the socket connects"
    end
  end

  describe "page artwork" do
    test "the browse page carries the scrim only — no backdrop, even with candidates",
         %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie", description: "A synopsis"})
      create_linked_file(%{movie_id: movie.id})

      create_image_with_file(%{
        movie_id: movie.id,
        role: "backdrop",
        content_url: "#{movie.id}/backdrop.jpg",
        extension: "jpg"
      })

      # hero_candidates reads a global ETS projection; refresh it from this
      # test's sandboxed rows. With the projection populated, a backdrop
      # would render if one were wired.
      MediaCentaur.Library.Views.HeroCandidates.refresh_cache()

      {:ok, view, _html} = live_async!(conn, "/library")

      assert has_element?(view, ".page-side-dim")
      refute has_element?(view, ~s|canvas[phx-hook="HeroBackdrop"]|)
    end
  end

  describe "sort=watched" do
    setup do
      # Creation order (Never → Yesterday → LastWeek) makes the default
      # :recent grid order differ from the watched order under either
      # inserted_at tie-break direction, so the assertions below can only
      # pass when the :watched sort actually applies.
      never_watched = create_standalone_movie(%{name: "Never Watched Movie"})
      _ = create_linked_file(%{movie_id: never_watched.id})

      newest_watched = create_standalone_movie(%{name: "Watched Yesterday Movie"})
      _ = create_linked_file(%{movie_id: newest_watched.id})

      backdate(
        create_watch_progress(%{
          movie_id: newest_watched.id,
          position_seconds: 100.0,
          duration_seconds: 1000.0
        }),
        :last_watched_at,
        ~U[2026-08-09 20:00:00Z]
      )

      # Completed titles still count as watched — unlike the in-progress
      # filter, the :watched sort must include them.
      older_watched = create_standalone_movie(%{name: "Watched Last Week Movie"})
      _ = create_linked_file(%{movie_id: older_watched.id})

      progress =
        create_watch_progress(%{
          movie_id: older_watched.id,
          position_seconds: 1000.0,
          duration_seconds: 1000.0
        })

      {:ok, _marked} = Library.ProgressRecords.mark_completed(progress, nil)
      backdate(progress, :last_watched_at, ~U[2026-08-03 20:00:00Z])

      :ok
    end

    test "?sort=watched orders by last watched descending, never-watched last", %{conn: conn} do
      {:ok, _view, html} = live_async!(conn, "/library?sort=watched")

      assert dom_position(html, "Watched Yesterday Movie") <
               dom_position(html, "Watched Last Week Movie")

      assert dom_position(html, "Watched Last Week Movie") <
               dom_position(html, "Never Watched Movie")
    end

    test "selecting Recently Watched in the sort dropdown patches to ?sort=watched",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      view
      |> element("[phx-click='toggle_sort']")
      |> render_click()

      view
      |> element("li[phx-value-sort='watched']")
      |> render_click()

      assert assert_patch(view) == "/library?sort=watched"
    end

    test "the sort menu is a nav zone that closes itself on BACK, with no private keyboard model",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      refute has_element?(view, "#library-sort-menu")

      view |> element("#library-sort") |> render_click()

      assert has_element?(
               view,
               "#library-sort-menu[data-nav-zone='library_sort_menu'][data-nav-dismiss-event='close_sort']"
             )

      assert has_element?(view, "#library-sort-recent.glass-menu-item-active", "Recently Added")

      render_hook(view, "close_sort", %{})
      refute has_element?(view, "#library-sort-menu")
    end
  end

  describe "type tabs" do
    test "the type tabs patch the URL and mark the chosen one pressed", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      view
      |> element("[data-nav-zone='toolbar'] [phx-click='switch_tab'][phx-value-choice='movies']")
      |> render_click()

      assert_patch(view, "/library?tab=movies")

      assert has_element?(
               view,
               "[data-nav-zone='toolbar'] [phx-value-choice='movies'][aria-pressed='true']"
             )

      refute has_element?(
               view,
               "[data-nav-zone='toolbar'] [phx-value-choice='all'][aria-pressed='true']"
             )
    end
  end

  describe "first-run empty states" do
    test "with no media directory the way out is a nav item in the grid zone", %{conn: conn} do
      Config.put_media_dirs([])

      {:ok, view, html} = live_async!(conn, "/library")

      assert html =~ "Point it at your media"

      assert has_element?(
               view,
               "[data-nav-zone='grid'] a[href='/settings?section=library'][data-nav-item][tabindex='0']"
             )
    end

    test "with a media directory set and no tested TMDB key, the way out is TMDB's settings", %{
      conn: conn
    } do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])

      {:ok, view, html} = live_async!(conn, "/library")

      assert html =~ "Connect TMDB to import your media"

      assert has_element?(
               view,
               "[data-nav-zone='grid'] a[href='/settings?section=tmdb'][data-nav-item][tabindex='0']"
             )
    end

    test "with a media directory set the scan button is a nav item in the grid zone", %{conn: conn} do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])
      Config.update(:tmdb_api_key, "k")
      Capabilities.save_test_result(:tmdb, :ok)

      {:ok, view, _html} = live_async!(conn, "/library")

      assert has_element?(
               view,
               "[data-nav-zone='grid'] [phx-click='scan'][data-nav-item][tabindex='0']",
               "Scan media directories"
             )
    end
  end

  describe "search excludes all results" do
    setup do
      movie = create_standalone_movie(%{name: "Findable Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "a filter that matches nothing shows the no-matches state, not the scan prompt",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      html =
        view
        |> element("form[phx-change='filter']")
        |> render_change(%{filter_text: "zzzznomatch"})

      assert html =~ "No titles match",
             "an empty filter result must explain the filter excluded everything"

      assert html =~ "Clear filters"

      refute html =~ "Scan media directories",
             "must not offer to scan when the library has entries that a filter is hiding"

      refute html =~ "No media yet",
             "the empty-library copy is wrong when the library is non-empty"
    end

    test "the no-matches Clear filters is a reachable nav item in the grid zone", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      view
      |> element("form[phx-change='filter']")
      |> render_change(%{filter_text: "zzzznomatch"})

      # DOWN from the toolbar crosses into the grid zone; outside it the
      # button is a wall for a keyboard or gamepad user.
      assert has_element?(
               view,
               "[data-nav-zone='grid'] [data-nav-item][tabindex='0'][phx-click='reset_filters']",
               "Clear filters"
             )
    end

    test "the filter input is named for assistive technology", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")
      assert has_element?(view, "#library-filter[aria-label]")
    end

    test "clearing the filter from the no-matches state restores the grid", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      view
      |> element("form[phx-change='filter']")
      |> render_change(%{filter_text: "zzzznomatch"})

      view
      |> element("button[phx-click='reset_filters']")
      |> render_click()

      _ = assert_patch(view)

      assert render(view) =~ "Findable Movie"
    end

    test "the search box exposes a clear control once it holds text", %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library")

      view
      |> element("form[phx-change='filter']")
      |> render_change(%{filter_text: "Findable"})

      assert has_element?(view, "[phx-click='clear_filter']"),
             "a non-empty filter must offer an inline clear (×) affordance"
    end

    test "clear_filter empties the text filter but keeps the rest of the URL state",
         %{conn: conn} do
      {:ok, view, _html} = live_async!(conn, "/library?tab=movies")

      view
      |> element("form[phx-change='filter']")
      |> render_change(%{filter_text: "Findable"})

      # Consume the patch the filter change itself pushed so assert_patch
      # below sees the clear, not the typed query.
      _ = assert_patch(view)

      view
      |> element("button[phx-click='clear_filter']")
      |> render_click()

      patched_to = assert_patch(view)

      refute patched_to =~ "filter=", "clearing the search must drop the filter param"
      assert patched_to =~ "tab=movies", "clearing the search must preserve the active tab"
    end
  end

  describe "detail modal dismissal" do
    # Regression: clicking inside a sibling overlay (e.g. Console drawer)
    # must not dismiss the detail modal. The dismiss mechanism must
    # therefore be backdrop-scoped, not document-scoped (no phx-click-away
    # on the panel). These tests pin that wiring.

    setup do
      movie = create_standalone_movie(%{name: "Dismiss Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "clicking the backdrop closes the modal", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")

      view |> element("#detail-modal") |> render_click()

      refute has_element?(view, "#detail-modal[data-state='open']")
    end

    test "the modal panel has no document-scoped dismiss handler", %{
      conn: conn,
      movie: movie
    } do
      # Structural invariant: nothing inside the detail modal may use
      # phx-click-away. That handler is document-scoped, so any sibling
      # overlay (Console drawer, future popover, toast) would dismiss
      # the modal when clicked. Dismissal lives on the backdrop instead.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      refute has_element?(view, "#detail-modal [phx-click-away]")
    end
  end

  describe "Letterboxd link" do
    defp create_letterboxd_movie(attrs) do
      movie = create_standalone_movie(attrs)
      _ = create_linked_file(%{movie_id: movie.id})
      movie
    end

    test "movie detail links to the film's Letterboxd page", %{conn: conn} do
      movie = create_letterboxd_movie(%{name: "Letterboxd Fixture", tmdb_id: "603"})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      assert has_element?(view, "#detail-modal a[href='https://letterboxd.com/tmdb/603']")
    end

    test "no link when the Letterboxd links setting is off", %{conn: conn} do
      movie = create_letterboxd_movie(%{name: "Letterboxd Fixture", tmdb_id: "603"})

      MediaCentaur.Settings.find_or_create_entry!(%{
        key: "letterboxd_links",
        value: %{"enabled" => false}
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      refute has_element?(view, "#detail-modal a[href='https://letterboxd.com/tmdb/603']")
    end

    test "no link for a TV series", %{conn: conn} do
      series = create_tv_series(%{name: "Letterboxd TV Fixture", tmdb_id: "604"})
      season = create_season(%{tv_series_id: series.id, season_number: 1})

      _ =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Episode S1E1",
          duration_seconds: 1260,
          content_url: "/tv/letterboxd-fixture/s01e01.mkv"
        })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      refute has_element?(view, "#detail-modal a[href='https://letterboxd.com/tmdb/604']")
    end

    test "no link when the movie has no TMDB id", %{conn: conn} do
      movie = create_letterboxd_movie(%{name: "Unmatched Letterboxd Fixture"})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      refute has_element?(view, "#detail-modal a[href^='https://letterboxd.com/tmdb/']")
    end
  end

  describe "watchlist toggle" do
    setup do
      TmdbStubs.setup_tmdb_client()
    end

    test "toggling adds then removes the movie from the watchlist", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Watchlist Fixture", tmdb_id: "605"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      view |> element("#detail-watchlist-toggle") |> render_click()

      assert Watchlist.listed?(605, :movie)
      assert has_element?(view, "#detail-watchlist-toggle[aria-pressed='true']")

      view |> element("#detail-watchlist-toggle") |> render_click()

      refute Watchlist.listed?(605, :movie)
      assert has_element?(view, "#detail-watchlist-toggle[aria-pressed='false']")

      await_supervised_tasks()
    end

    test "the detail page's Review control opens the modal and sends", %{conn: conn} do
      Identity.ensure()
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      view |> element("#detail-review") |> render_click()
      assert has_element?(view, "#review-modal[data-state='open']", "Sample Movie")
      # Nested in the detail's overlay, so BACK returns the cursor to the detail.
      assert has_element?(view, "#review-modal[data-detail-nested='true']")
      # Nothing is chosen at open; the three choices are the words.
      refute has_element?(view, "#review-form [aria-pressed='true']")
      assert has_element?(view, choice(:dislike), "Dislike")
      assert has_element?(view, choice(:like), "Like")
      assert has_element?(view, choice(:love), "Love")
      # The headline is blank until a choice is pressed, then names it.
      assert has_element?(view, "#review-headline #review-blank")
      assert has_element?(view, "#review-send", "Share")

      # A choice presses; pressing it again clears it; another choice replaces it.
      view |> element(choice(:like)) |> render_click()
      assert has_element?(view, choice(:like) <> "[aria-pressed='true']")
      assert has_element?(view, "#review-headline #review-verdict-like", "like")
      view |> element(choice(:like)) |> render_click()
      refute has_element?(view, "#review-form [aria-pressed='true']")
      assert has_element?(view, "#review-headline #review-blank")
      view |> element(choice(:love)) |> render_click()
      assert has_element?(view, choice(:love) <> "[aria-pressed='true']")
      refute has_element?(view, choice(:like) <> "[aria-pressed='true']")

      view |> form("#review-form", %{"text" => ""}) |> render_submit()
      assert [%{tmdb_id: 777, text: nil, sentiment: :love}] = Activities.list_sent()

      # Your own review alone draws no social capsule: nothing a friend did.
      await_supervised_tasks()
      refute has_element?(view, "#detail-social")
    end

    test "the words survive a sentiment press: the box is rendered from the held text", %{conn: conn} do
      Identity.ensure()
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")
      view |> element("#detail-review") |> render_click()

      view |> form("#review-form", %{"text" => "Typed before pressing Like"}) |> render_change()
      view |> element(choice(:like)) |> render_click()

      assert view |> element("#review-text") |> render() =~ "Typed before pressing Like"

      view |> form("#review-form", %{"text" => "Typed before pressing Like"}) |> render_submit()

      assert [%{tmdb_id: 777, sentiment: :like, text: "Typed before pressing Like"}] =
               Activities.list_sent()

      await_supervised_tasks()
    end

    test "a title the reader reviewed opens as editing: prefilled, Save replaces, Remove review withdraws",
         %{conn: conn} do
      Identity.ensure()
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})
      title = Title.new!(%{tmdb_id: 777, media_type: :movie, name: "Sample Movie"})
      {:ok, _mine} = Activities.review(title, :like, "First words", build_actor())

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")
      view |> element("#detail-review") |> render_click()

      assert has_element?(view, choice(:like) <> "[aria-pressed='true']")
      assert view |> element("#review-text") |> render() =~ "First words"
      assert view |> element("#review-modal") |> render() =~ "you reviewed it"
      assert has_element?(view, "#review-send", "Save")

      view |> element(choice(:love)) |> render_click()
      view |> form("#review-form", %{"text" => "Second words"}) |> render_submit()

      # No relay runs in the test environment: the save is kept for one.
      assert render(view) =~ "Saved — it shares when a relay connects"

      assert [%{sentiment: :love, text: "Second words"}] = Activities.list_sent()

      view |> element("#detail-review") |> render_click()
      # Remove review takes the arm gesture: the first press arms it and
      # withdraws nothing, the second fires.
      view |> element("#review-remove", "Remove review") |> render_click()
      assert [%{sentiment: :love}] = Activities.list_sent()
      view |> element("#review-remove[data-armed]", "Press again to remove") |> render_click()
      assert render(view) =~ "Review removed"
      # Back on the detail, with nothing of yours left: the pencil offers a review again.
      await_supervised_tasks()
      assert has_element?(view, "#detail-review[aria-label='Review']")
      # list_sent/0 is the live rows: a withdrawn review is a tombstone and no longer among them.
      assert Activities.list_sent() == []
      await_supervised_tasks()
    end

    test "the detail shows the reader's own review as You with its glyph and words; the pencil reads Edit your review",
         %{conn: conn} do
      Identity.ensure()
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})
      title = Title.new!(%{tmdb_id: 777, media_type: :movie, name: "Sample Movie"})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")
      assert has_element?(view, "#detail-review[aria-label='Review']")
      refute has_element?(view, "#detail-note")

      {:ok, _mine} = Activities.review(title, :like, "Practical effects hold up.", build_actor())
      await_supervised_tasks()

      assert has_element?(view, "#detail-note[data-role='own-review']", "You")
      assert has_element?(view, "#detail-note .social-glyph[data-flag='like']")
      assert has_element?(view, "#detail-note", "Practical effects hold up.")
      assert has_element?(view, "#detail-review[aria-label='Edit your review']")
      # Your own review alone still draws no social capsule.
      refute has_element?(view, "#detail-social")
    end

    test "the own review outranks the watchlist note; a friend's lead review outranks both", %{
      conn: conn
    } do
      Identity.ensure()
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})
      title = Title.new!(%{tmdb_id: 777, media_type: :movie, name: "Sample Movie"})
      # Watchlist's own write: the note applies on creation (`put_rung/3`).
      {:ok, _intent} = Watchlist.put_rung(title, :list, nil, %{note: "Saved for Sunday"})
      {:ok, _mine} = Activities.review(title, nil, "My words", build_actor())

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")
      assert has_element?(view, "#detail-note[data-role='own-review']", "My words")
      refute has_element?(view, "#detail-note", "Saved for Sunday")
      await_supervised_tasks()
    end

    test "a friend's review joins the detail hero's social capsule, live", %{conn: conn} do
      friend_secret = MediaCentaur.Secret.wrap(String.duplicate("0", 63) <> "3")
      friend_pubkey = "f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036f9"
      {:ok, _} = MediaCentaur.Social.add_friend(friend_pubkey, "Sample Friend")
      title = Title.new!(%{tmdb_id: 777, media_type: :movie, name: "Sample Movie"})

      review = fn sentiment ->
        MediaCentaur.Nostr.Event.sign(
          MediaCentaur.Activities.Translation.to_event(
            :review,
            title,
            [text: nil, sentiment: sentiment],
            friend_pubkey
          ),
          friend_secret
        )
      end

      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")
      refute has_element?(view, "#detail-social")

      {:ok, _rec} = Activities.ingest(review.(:love))

      render_until(view, fn _html ->
        has_element?(view, "#detail-social .social-glyph[data-flag='love'][data-tip*='Sample Friend']")
      end)

      await_supervised_tasks()
    end

    test "the Review modal paints the library poster", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      create_image_with_file(%{
        movie_id: movie.id,
        role: "poster",
        content_url: "#{movie.id}/poster.jpg"
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      view |> element("#detail-review") |> render_click()

      assert has_element?(view, "#review-modal img[src^='/media-images/#{movie.id}/poster.jpg']")
    end

    test "the Review modal's choices press before an identity exists", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      view |> element("#detail-review") |> render_click()
      assert has_element?(view, "#review-modal[data-state='open']", "Sample Movie")

      # No identity exists yet and every choice presses all the same.
      for sentiment <- [:dislike, :like, :love] do
        view |> element(choice(sentiment)) |> render_click()
        assert has_element?(view, choice(sentiment) <> "[aria-pressed='true']")
      end
    end

    test "the Review control is absent while Social is off", %{conn: conn} do
      MediaCentaur.Features.set(:social, false)

      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      refute has_element?(view, "#detail-review")
    end

    test "toggling adds a TV series with the :tv_series media type", %{conn: conn} do
      series = create_tv_series(%{name: "Watchlist TV Fixture", tmdb_id: "606"})
      season = create_season(%{tv_series_id: series.id, season_number: 1})

      _ =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Episode S1E1",
          content_url: "/tv/watchlist-fixture/s01e01.mkv"
        })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

      view |> element("#detail-watchlist-toggle") |> render_click()

      assert Watchlist.listed?(606, :tv_series)

      await_supervised_tasks()
    end

    test "toggling from a collection modal watchlists the shown member movie", %{conn: conn} do
      # Two parts: a singleton collection is presented as the movie itself,
      # so a one-part fixture would silently test the standalone-movie path.
      collection = create_movie_series(%{name: "Watchlist Collection Fixture"})

      for {name, position, tmdb_id} <- [{"Part 1", 0, "607"}, {"Part 2", 1, "608"}] do
        part =
          create_movie(%{
            movie_series_id: collection.id,
            name: name,
            position: position,
            tmdb_id: tmdb_id
          })

        create_linked_file(%{movie_id: part.id})
      end

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      view |> element("#detail-watchlist-toggle") |> render_click()

      # The toggle acts on the member the panel shows (the default first
      # part), not the collection or any other member — pins the
      # gate-vs-action agreement through `watchlist_subject/2`.
      assert Watchlist.listed?(607, :movie)
      refute Watchlist.listed?(608, :movie)

      await_supervised_tasks()
    end

    test "no toggle when the title has no TMDB id", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Unmatched Watchlist Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']")
      refute has_element?(view, "#detail-watchlist-toggle")
    end
  end

  describe "title addresses (UIDR-043)" do
    test "a titled card opens on its title address", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library")

      view
      |> element("#library-grid [phx-click='select_entity'][phx-value-id='#{movie.id}']")
      |> render_click()

      assert_patch(view, ~p"/library?title=movie-777")
      assert has_element?(view, "#detail-modal[data-state='open']", "Sample Movie")
      assert has_element?(view, "#detail-watchlist-toggle")
    end

    test "the residue — an entity with no TMDB identity — opens on its entity address, without a bookmark",
         %{conn: conn} do
      movie = create_standalone_movie(%{name: "Unmatched Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library")

      view
      |> element("#library-grid [phx-click='select_entity'][phx-value-id='#{movie.id}']")
      |> render_click()

      assert_patch(view, ~p"/library?entity=#{movie.id}")
      assert has_element?(view, "#detail-modal[data-state='open']", "Unmatched Movie")
      assert has_element?(view, "#detail-modal button[phx-click='play']")
      refute has_element?(view, "#detail-watchlist-toggle")
      refute has_element?(view, "#detail-tracking")
    end

    test "a deep link to a titled entity opens the title", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "#detail-modal[data-state='open']", "Sample Movie")
      assert has_element?(view, "#detail-watchlist-toggle[phx-value-ref='movie-777']")
    end

    test "a collection card opens on the resume-target member's title address; a rail tile on the member it names",
         %{conn: conn} do
      collection = create_movie_series(%{name: "Address Collection"})

      [part_1, part_2] =
        for {name, position, tmdb_id} <- [{"Part 1", 0, "607"}, {"Part 2", 1, "608"}] do
          part =
            create_movie(%{
              movie_series_id: collection.id,
              name: name,
              position: position,
              tmdb_id: tmdb_id
            })

          create_linked_file(%{movie_id: part.id})
          part
        end

      {:ok, view, _html} = live_async!(conn, ~p"/library")

      view
      |> element("#library-grid [phx-click='select_entity'][phx-value-id='#{collection.id}']")
      |> render_click()

      # Nothing watched: the first member is the resume target.
      assert_patch(view, ~p"/library?title=movie-607")
      assert has_element?(view, "#rail-tile-#{part_1.id}[data-selected]")

      view |> element("#rail-tile-#{part_2.id}") |> render_click()
      assert_patch(view, ~p"/library?title=movie-608")
      assert has_element?(view, "#rail-tile-#{part_2.id}[data-selected]")
    end

    test "a subject switch resets the per-opening state", %{conn: conn} do
      first = create_standalone_movie(%{name: "First Movie", tmdb_id: "701"})
      _ = create_linked_file(%{movie_id: first.id})
      second = create_standalone_movie(%{name: "Second Movie", tmdb_id: "702"})
      _ = create_linked_file(%{movie_id: second.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?title=movie-701")
      render_hook(view, "filter_cast", %{"cast_filter" => "someone"})
      render_hook(view, "delete_all_prompt", %{})

      view
      |> element("#library-grid [phx-click='select_entity'][phx-value-id='#{second.id}']")
      |> render_click()

      assert_patch(view, ~p"/library?title=movie-702")

      # Neither the typed filter nor the armed delete survives onto the next title.
      view |> element("[data-role='manage-toggle']") |> render_click()
      refute has_element?(view, "[phx-click='delete_all_prompt']", "Press again to confirm")
      refute has_element?(view, "input[name='cast_filter'][value='someone']")
    end

    # The tracking card is the unowned title's (UIDR-042, amended
    # 2026-11-08): a listed title the library holds shows Play and its
    # content, and its switches live on the Watchlist page.
    test "a listed series or film the library holds carries no tracking card",
         %{conn: conn} do
      series = create_tv_series(%{name: "Switch Show", tmdb_id: "246810"})
      season = create_season(%{tv_series_id: series.id, season_number: 1})

      _ =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Episode S1E1",
          content_url: "/tv/switch-show/s01e01.mkv"
        })

      create_title_intent(%{tmdb_id: 246_810, media_type: :tv_series, name: "Switch Show", rung: :list})

      movie = create_standalone_movie(%{name: "Complete Movie", tmdb_id: "777"})
      _ = create_linked_file(%{movie_id: movie.id})
      create_title_intent(%{tmdb_id: 777, media_type: :movie, name: "Complete Movie", rung: :list})

      {:ok, view, _html} = live_async!(conn, ~p"/library?title=tv_series-246810")
      assert has_element?(view, "#detail-watchlist-toggle[aria-pressed='true']")
      refute has_element?(view, "#detail-tracking")

      {:ok, view, _html} = live_async!(conn, ~p"/library?title=movie-777")
      assert has_element?(view, "#detail-watchlist-toggle[aria-pressed='true']")
      refute has_element?(view, "#detail-tracking")
      await_supervised_tasks()
    end
  end

  describe "detail modal view controls" do
    # The modal's view controls are a soft button and a Manage cog on Play's
    # own line. There is exactly ONE text control, in ONE slot: it offers
    # Cast from the root view and reads Back from anywhere else.
    #
    # That is what keeps "Back" in a fixed position. Until 2026-08-07 there
    # were two buttons, each relabelling itself to "Back" when its own view
    # was open, so the word moved between the second and third slot
    # depending on which sub-view was showing.
    #
    # A tab strip was tried in between and reverted — it spans the panel and
    # lands a band of chrome on the seam the eye crosses going from Play to
    # the episode list.

    setup do
      tv_series = create_tv_series(%{name: "View Control Show"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/view-control/s01e01.mkv"
        })

      movie = create_standalone_movie(%{name: "View Control Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      # Two parts: a singleton collection is presented as the movie itself,
      # so a one-part fixture would silently test the movie path.
      collection = create_movie_series(%{name: "View Control Collection"})

      for {name, position} <- [{"Part 1", 0}, {"Part 2", 1}] do
        part =
          create_movie(%{
            movie_series_id: collection.id,
            name: name,
            position: position,
            cast: [%{name: "#{name} Actor", character: "Lead", order: 0}]
          })

        create_linked_file(%{movie_id: part.id})
      end

      {:ok, tv_series: tv_series, movie: movie, collection: collection}
    end

    test "on the root view the control offers Cast", %{conn: conn, tv_series: tv_series} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, "[data-role='view-control']", "Cast")
      refute has_element?(view, "[data-role='manage-toggle'][aria-pressed='true']")
    end

    test "off the root view the same slot names the way back", %{conn: conn, tv_series: tv_series} do
      # "Episodes", not "Back" — the label says where you are going. "Back"
      # only says it is not here, and what it means changes per view.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=cast")

      assert has_element?(view, "[data-role='view-control']", "Episodes")
      refute has_element?(view, "[data-role='view-control']", "Cast")
    end

    test "the way back is named for its destination, not for the body", %{
      conn: conn,
      movie: movie
    } do
      # A bare movie's main view is its hero page, so Manage returns to
      # "Overview" — labelling it "Episodes" would be a lie, and it has no
      # episode list to name anyway.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      assert has_element?(view, "[data-role='view-control']", "Overview")
    end

    test "Manage shows its open state without changing any label", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      assert has_element?(view, "[data-role='manage-toggle'][aria-pressed='true']")
      assert has_element?(view, "[data-role='manage-toggle'][aria-label='Manage']")
      # The same slot is the way out of Manage too — one control, one meaning.
      assert has_element?(view, "[data-role='view-control']", "Episodes")
    end

    test "Cast encodes itself into the URL", %{conn: conn, tv_series: tv_series} do
      # Regression: the address must encode `view=cast`, not just
      # `view=info`. Without it the selection round-trips through the view
      # parser and lands back on the body, making the control look dead.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      view |> element("[data-role='view-control']") |> render_click()

      assert_patched(view, ~p"/library?entity=#{tv_series.id}&view=cast")
    end

    test "the control returns to the root view rather than closing", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      view |> element("[data-role='view-control']") |> render_click()

      assert_patched(view, ~p"/library?entity=#{tv_series.id}")
      assert has_element?(view, "[data-role='view-control']", "Cast")
    end

    test "a movie with no extras offers Cast from its hero page", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(view, "[data-role='view-control']", "Cast")
      assert has_element?(view, "[data-role='manage-toggle']")
    end

    test "a collection offers the selected member's Cast (UIDR-023)", %{
      conn: conn,
      collection: collection
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      assert has_element?(view, "[data-role='view-control']", "Cast")
    end

    test "a collection without extras names the way back Overview — the member hero is its main view",
         %{conn: conn, collection: collection} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}&view=info")

      assert has_element?(view, "[data-role='view-control']", "Overview")
    end

    test "Manage has its files on the first open, not one patch later", %{
      conn: conn,
      tv_series: tv_series
    } do
      # The file load used to be deferred until Manage was actually opened, so
      # the first press rendered an empty sheet and the files arrived as a
      # second patch. That reads as a flash: the sheet has nothing in it, so
      # the scrollport collapses to the top and snaps back once the content
      # lands. Loading with the modal costs a stat per file on open and buys a
      # Manage view that is right on its first frame.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      html = view |> element("[data-role='manage-toggle']") |> render_click()

      assert html =~ "s01e01.mkv",
             "Manage must render its file list in the same patch that opens it"
    end

    test "a movie's Letterboxd link is an item of the action row, like its neighbours", %{
      conn: conn
    } do
      movie = create_standalone_movie(%{name: "Letterboxd Movie", tmdb_id: "4321"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      assert has_element?(
               view,
               "[data-nav-zone='detail_actions'] [data-role='letterboxd-link'][data-nav-item][tabindex='0']"
             )
    end

    test "the cast filter is a nav item in its own zone above the cast grid", %{conn: conn} do
      # The filter shows once the cast outgrows one page.
      cast = for n <- 1..60, do: %{name: "Actor #{n}", character: "Role #{n}", order: n}

      movie =
        create_standalone_movie(%{name: "Large Cast Movie", description: "A synopsis", cast: cast})

      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=cast")

      assert has_element?(
               view,
               "[data-nav-zone='detail_cast_filter'] input[name='cast_filter'][data-nav-item][tabindex='0']"
             )
    end

    test "the series list's Show details toggle is an item of the episode list", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(
               view,
               "[data-nav-zone='detail_list'] [data-role='episode-details-toggle'][data-nav-item][tabindex='0']"
             )
    end

    test "the controls share Play's nav row, so DOWN still enters the body", %{
      conn: conn,
      tv_series: tv_series
    } do
      # UIDR-019 rule 2: DOWN from the action row lands on the episode you
      # would resume. The controls are items of that row, reached by
      # LEFT/RIGHT.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(
               view,
               "[data-nav-zone='detail_actions'] [data-role='view-control'][data-nav-item][tabindex='0']"
             )

      assert has_element?(
               view,
               "[data-nav-zone='detail_actions'] [data-role='manage-toggle'][data-nav-item][tabindex='0']"
             )
    end
  end

  describe "detail modal navigation contract (UIDR-019)" do
    # The modal navigates as two regions — an action row over the body of the
    # title — and the whole model rests on attributes this template writes and
    # `assets/js/input/` reads. Neither side can check the other: no JS test can
    # see the template, and no Elixir test runs the input system. These
    # assertions are the seam between them, so a rename on either side fails
    # here rather than silently in the user's hands.

    setup do
      tv_series = create_tv_series(%{name: "Nav Contract Show"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/nav-contract/s01e01.mkv"
        })

      {:ok, tv_series: tv_series}
    end

    test "the modal declares its navigation model", %{conn: conn, tv_series: tv_series} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, "#detail-modal[data-nav-overlay='detail']")
    end

    test "the action row and the body are separate nav zones", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      # Both regions must exist and be populated: entry resolves to the first
      # populated one, so an unmarked action row would silently drop the cursor
      # into the episode list instead of onto Play.
      assert has_element?(view, "[data-nav-zone='detail_actions'] [data-nav-item]")
      assert has_element?(view, "[data-nav-zone='detail_list'] [data-nav-item]")
    end

    test "a season is a disclosure group with its state on the header", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      # LEFT from an episode walks up to `[data-nav-group]` and collapses the
      # `[aria-expanded='true']` head it finds there.
      assert has_element?(view, "[data-nav-zone='detail_list'] [data-nav-group]")

      assert has_element?(
               view,
               "[data-nav-group] [data-nav-item][aria-expanded='true'][phx-click='toggle_season']"
             )
    end

    test "collapsing a season flips the header's expanded state", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      view |> element("[data-nav-group] [aria-expanded='true']") |> render_click()

      assert has_element?(view, "[data-nav-group] [data-nav-item][aria-expanded='false']")
    end

    test "the body opens on the episode Play would play", %{conn: conn, tv_series: tv_series} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      # `[data-resume-target]` is what the cursor seeds from when the list has
      # no remembered position — config names the selector, so it has to be on
      # a focusable row rather than an inner element.
      assert has_element?(view, "[data-nav-zone='detail_list'] [data-nav-item][data-resume-target]")
    end
  end

  describe "playback override badge + reset" do
    setup do
      movie = create_standalone_movie(%{name: "Track Override Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "Manage view shows the remembered-tracks badge when an override exists", %{
      conn: conn,
      movie: movie
    } do
      {:ok, _} =
        Library.PlaybackOverrides.upsert(owner_profile_id(), :movie, movie.id, %{
          audio_lang: "jpn",
          subtitle_lang: "eng"
        })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      html = render(view)
      assert html =~ "Remembered settings"
      assert html =~ "Japanese audio"
      assert html =~ "English subtitles"
      assert html =~ "Reset to default"
    end

    test "no badge when the entity has no override", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      refute render(view) =~ "Remembered settings"
    end

    test "Reset to default clears the override and drops the badge", %{conn: conn, movie: movie} do
      {:ok, _} =
        Library.PlaybackOverrides.upsert(owner_profile_id(), :movie, movie.id, %{audio_lang: "jpn"})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")
      assert render(view) =~ "Remembered settings"

      view |> element("button[phx-click='reset_playback_override']") |> render_click()

      assert Library.PlaybackOverrides.get(owner_profile_id(), :movie, movie.id) == nil
      refute render(view) =~ "Remembered settings"
    end

    test "PlaybackOverrideChanged broadcast surfaces the badge live without remount", %{
      conn: conn,
      movie: movie
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")
      refute render(view) =~ "Remembered settings"

      # Simulate a mid-playback capture: the override lands in the DB and
      # the MpvSession broadcasts PlaybackOverrideChanged. The open modal
      # must reflect it without the user reopening.
      {:ok, _} =
        Library.PlaybackOverrides.upsert(owner_profile_id(), :movie, movie.id, %{audio_lang: "fra"})

      Events.broadcast(%PlaybackOverrideChanged{
        profile_id: owner_profile_id(),
        owner_type: :movie,
        owner_id: movie.id
      })

      html = render(view)
      assert html =~ "Remembered settings"
      assert html =~ "French audio"
    end

    test "PlaybackOverrideChanged from another profile leaves the open detail alone", %{
      conn: conn,
      movie: movie
    } do
      ana = create_profile(%{name: "Ana"})

      # With two profiles a cookie-less conn lands on the picker, so the owner is picked.
      {:ok, view, _html} =
        conn
        |> with_profile(MediaCentaur.Profiles.get(owner_profile_id()))
        |> live_async!(~p"/library?entity=#{movie.id}&view=info")

      refute render(view) =~ "Remembered settings"

      {:ok, _} =
        Library.PlaybackOverrides.upsert(owner_profile_id(), :movie, movie.id, %{audio_lang: "fra"})

      Events.broadcast(%PlaybackOverrideChanged{
        profile_id: ana.id,
        owner_type: :movie,
        owner_id: movie.id
      })

      refute render(view) =~ "Remembered settings"
    end

    test "PlaybackOverrideChanged for a different entity is ignored", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      Events.broadcast(%PlaybackOverrideChanged{
        profile_id: owner_profile_id(),
        owner_type: :movie,
        owner_id: Ecto.UUID.generate()
      })

      refute render(view) =~ "Remembered settings"
    end
  end

  describe "Manage view file facts" do
    # Canned ffprobe output — probing "succeeds" for every path. Same
    # shape as `FileMediaInfoTest.StubRunner`; local because each test
    # module owns its stubs.
    defmodule StubProbeRunner do
      def run(_executable, _args) do
        json =
          Jason.encode!(%{
            "streams" => [
              %{
                "codec_type" => "video",
                "codec_name" => "hevc",
                "width" => 3840,
                "height" => 2160,
                "disposition" => %{"attached_pic" => 0}
              },
              %{
                "codec_type" => "audio",
                "codec_name" => "truehd",
                "channels" => 8,
                "channel_layout" => "7.1"
              }
            ],
            "format" => %{
              "duration" => "6073.6",
              "tags" => %{"title" => "Sample.Movie.2024.2160p-GRP"}
            }
          })

        {json, 0}
      end
    end

    setup do
      Application.put_env(:media_centaur, :media_probe_runner, StubProbeRunner)

      movie = create_standalone_movie(%{name: "Probed Movie"})
      file = create_linked_file(%{movie_id: movie.id})
      :ok = Library.MediaInfo.refresh(file.file_presence_id, file.file_path)

      {:ok, movie: movie}
    end

    test "file rows carry the probed container title and tech line", %{
      conn: conn,
      movie: movie
    } do
      # The file's own claims sit on its Manage row, next to the
      # filename-parsed badges — a renamed fake release stays visible.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      html = render(view)
      assert html =~ "Container title"
      assert html =~ "Sample.Movie.2024.2160p-GRP"
      assert html =~ "1h 41m · HEVC · 3840×2160 · TrueHD 7.1"
    end
  end

  describe "Manage ledger (collapsed folder groups)" do
    # Eight files across two folders — above the ≤6 auto-expand
    # threshold, so the ledger must open collapsed.
    setup do
      # TMDB capability on, so the toolbar renders Rematch/Refresh
      # artwork rather than the Settings hint. GlobalStateSandbox
      # restores the key — no hand-rolled backup (ADR-049 harness rule).
      :persistent_term.put({MediaCentaur.Capabilities, :ready_flags}, %{
        tmdb: true,
        prowlarr: false,
        download_client: false,
        acquisition: false
      })

      tv_series = create_tv_series(%{name: "Ledger Show", tmdb_id: "4556"})

      for season <- 1..2, episode <- 1..4 do
        _ =
          create_linked_file(%{
            tv_series_id: tv_series.id,
            file_path: "/tv/ledger-show/Season #{season}/Sample.Show.S0#{season}E0#{episode}.mkv",
            media_dir: "/tv"
          })
      end

      {:ok, tv_series: tv_series}
    end

    test "a large inventory rests collapsed — group heads, no file rows", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      assert has_element?(view, "[data-role='file-group-head'][aria-expanded='false']")
      refute has_element?(view, "[data-role='manage-file-row']")
    end

    test "group heads are disclosure nav items inside a nav group", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      # Same TREE contract as the season accordion: LEFT/RIGHT read
      # `aria-expanded` on a `data-nav-item` head inside `data-nav-group`.
      # The ledger is its own `manage_list` zone — NOT `detail_list`:
      # cursor memory is keyed by context name, so sharing the episode
      # list's name let ledger activity clobber its remembered position.
      assert has_element?(
               view,
               "[data-nav-zone='manage_list'] [data-nav-group] [data-nav-item][data-role='file-group-head'][phx-click='toggle_file_group']"
             )

      refute has_element?(view, "[data-nav-zone='detail_list'] [data-role='file-group-head']")
    end

    test "expanding a group reveals its file rows sorted by filename", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      view
      |> element("[data-role='file-group-head'][phx-click='toggle_file_group']", "Season 1")
      |> render_click()

      assert has_element?(view, "[data-role='file-group-head'][aria-expanded='true']")
      assert has_element?(view, "[data-role='manage-file-row']")

      # Only the expanded group's rows render — season 2 stays a summary.
      html = render(view)
      assert html =~ "Sample.Show.S01E01.mkv"
      refute html =~ "Sample.Show.S02E01.mkv"
    end

    test "collapsing an expanded group hides its rows again", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      view
      |> element("[data-role='file-group-head']", "Season 1")
      |> render_click()

      assert has_element?(view, "[data-role='manage-file-row']")

      view
      |> element("[data-role='file-group-head'][aria-expanded='true']", "Season 1")
      |> render_click()

      refute has_element?(view, "[data-role='manage-file-row']")
    end

    test "a group head summarises its contents without expanding", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      # Count and size are on the collapsed row — scoped cleanup needs
      # neither expansion nor arithmetic.
      assert has_element?(view, "[data-role='file-group-head']", "4 files")
    end

    test "folder delete is reachable on the collapsed row", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      assert has_element?(
               view,
               "[data-role='file-group-head'] [data-nav-sub-item][phx-click='delete_folder_prompt']"
             )
    end

    test "the toolbar card carries tools and identity above the ledger", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      assert has_element?(view, "[data-role='manage-toolbar'] button[phx-click='delete_all_prompt']")
      assert has_element?(view, "[data-role='manage-toolbar'] button[phx-click='rematch']")

      # config.js `entryDefaults.manage_tools` names this id: DOWN into
      # the card lands here, not on Delete all.
      assert has_element?(
               view,
               "[data-nav-zone='manage_tools'] #manage-refresh-from-tmdb[phx-click='refresh_from_tmdb'][data-nav-item]"
             )

      assert has_element?(
               view,
               "[data-role='manage-toolbar'] button[phx-click='refresh_artwork']"
             )
    end

    test "Refresh from TMDB checks the stored title and says what it found (UIDR-044)", %{
      conn: conn,
      tv_series: tv_series
    } do
      create_title_record(%{tmdb_id: 4556, media_type: :tv_series, etag: ~s(W/"held")})

      Req.Test.stub(:tmdb, fn conn ->
        case Plug.Conn.get_req_header(conn, "if-none-match") do
          [~s(W/"held")] -> Plug.Conn.send_resp(conn, 304, "")
          _other -> Req.Test.json(conn, %{"id" => 4556, "name" => "Ledger Show"})
        end
      end)

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      view
      |> element("[data-role='manage-toolbar'] button[phx-click='refresh_from_tmdb']")
      |> render_click()

      assert render_async(view) =~ "Checked TMDB — nothing has changed."
    end

    test "the toolbar card is its own nav zone, beside the list — not rows of it", %{
      conn: conn,
      tv_series: tv_series
    } do
      # The card is a horizontal strip: DOWN must drop past it into the
      # ledger, with its buttons reachable by LEFT/RIGHT. That means a
      # TOOLBAR-typed `manage_tools` region (config.js overlays.detail),
      # never toolbar buttons walked as detail_list tree items.
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=info")

      assert has_element?(
               view,
               "[data-nav-zone='manage_tools'] button[phx-click='delete_all_prompt']"
             )

      assert has_element?(view, "[data-nav-zone='manage_tools'] button[phx-click='rematch']")

      refute has_element?(
               view,
               "[data-nav-zone='manage_list'] button[phx-click='delete_all_prompt']"
             )

      # The ledger is its own manage_list tree; zones are siblings, never nested.
      assert has_element?(view, "[data-nav-zone='manage_list'] [data-role='file-group-head']")
      refute has_element?(view, "[data-nav-zone='manage_list'] [data-nav-zone='manage_tools']")
    end
  end

  describe "Manage ledger auto-expand for small inventories" do
    setup do
      movie = create_standalone_movie(%{name: "Small Inventory Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "a movie's single file is visible at rest, not hidden behind a chevron", %{
      conn: conn,
      movie: movie
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      assert has_element?(view, "[data-role='file-group-head'][aria-expanded='true']")
      assert has_element?(view, "[data-role='manage-file-row']")
    end
  end

  describe "cast view navigation contract" do
    setup do
      # Mixed cast: one unlinked member (no TMDB page) among linked ones —
      # both card variants must be on the keyboard path.
      cast =
        [%{name: "Unlinked Member", character: "Sample Role 0", order: 0}] ++
          for i <- 1..29 do
            %{
              name: "Nav Cast Member #{i}",
              character: "Sample Role #{i}",
              order: i,
              tmdb_person_id: 7000 + i
            }
          end

      tv_series = create_tv_series(%{name: "Nav Cast Show", cast: cast})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/nav-cast/s01e01.mkv"
        })

      {:ok, tv_series: tv_series}
    end

    test "the cast body replaces the tree zone with its own spatial region", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=cast")

      # One body zone at a time — nav zones must never nest, so the cast
      # region swaps in for the tree rather than wrapping inside it.
      assert has_element?(view, "[data-nav-zone='detail_cast']")
      refute has_element?(view, "[data-nav-zone='detail_list']")
    end

    test "every cast card is on the keyboard path", %{conn: conn, tv_series: tv_series} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=cast")

      assert has_element?(view, "[data-nav-zone='detail_cast'] a[data-nav-item][tabindex='0']")
      assert has_element?(view, "[data-nav-zone='detail_cast'] div[data-nav-item][tabindex='0']")
      # The paging disclosure keeps its place in the same region, and
      # activating it returns the cursor to the card it came from.
      assert has_element?(
               view,
               "[data-nav-zone='detail_cast'] [data-nav-item][data-nav-return-focus][phx-click='show_more_cast']"
             )
    end

    test "the episode list keeps the tree zone", %{conn: conn, tv_series: tv_series} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, "[data-nav-zone='detail_list']")
      refute has_element?(view, "[data-nav-zone='detail_cast']")
    end
  end

  describe "cast view paging" do
    setup do
      cast =
        for i <- 1..30 do
          %{name: "Cast Member #{i}", character: "Sample Role #{i}", order: i - 1}
        end

      tv_series = create_tv_series(%{name: "Big Cast Show", cast: cast})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/big-cast/s01e01.mkv"
        })

      {:ok, tv_series: tv_series}
    end

    test "one page of cast renders with a Show more disclosure counting the rest", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=cast")

      html = render(view)
      assert html =~ "Cast Member 24"
      refute html =~ "Cast Member 25"
      assert has_element?(view, "[phx-click='show_more_cast']", "Show more (6 more)")
    end

    test "Show more pages in the rest and the disclosure disappears", %{
      conn: conn,
      tv_series: tv_series
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=cast")

      view |> element("[phx-click='show_more_cast']") |> render_click()

      html = render(view)
      assert html =~ "Cast Member 30"
      refute has_element?(view, "[phx-click='show_more_cast']")
    end

    test "the play-target episode's cast leads; the rest page under Other episodes", %{
      conn: conn
    } do
      cast =
        for i <- 1..30 do
          %{
            name: "Counted Member #{i}",
            character: "Sample Role #{i}",
            order: i - 1,
            tmdb_person_id: 5000 + i,
            total_episode_count: 100 - i
          }
        end

      series = create_tv_series(%{name: "Partitioned Cast Show", cast: cast})
      season = create_season(%{tv_series_id: series.id, season_number: 1})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/partitioned/s01e01.mkv",
          cast_person_ids: [5001, 5003, 5030]
        })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}&view=cast")

      html = render(view)
      # Lead section renders in full, including the low-billed guest.
      assert has_element?(view, "#cast-grid-lead")
      assert html =~ "Counted Member 30"
      assert html =~ "Other episodes"
      # 27 non-members: 24 visible, 3 behind the disclosure.
      assert has_element?(view, "[phx-click='show_more_cast']", "Show more (3 more)")
      # Appearance counts render on the cards.
      assert html =~ "99 episodes"
    end

    test "a movie opens on its hero page; the Cast control leads to the grid", %{conn: conn} do
      cast =
        for i <- 1..10 do
          %{name: "Movie Cast Member #{i}", character: "Sample Role #{i}", order: i - 1}
        end

      movie = create_standalone_movie(%{name: "Casted Movie", cast: cast})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}")

      # The main view is the orientation block alone — no cast grid.
      refute has_element?(view, "[data-nav-zone='detail_cast']")
      refute render(view) =~ "Movie Cast Member 1"

      view |> element("[data-role='view-control']", "Cast") |> render_click()

      html = render_async(view)
      assert html =~ "Movie Cast Member 10"
      assert has_element?(view, "[data-nav-zone='detail_cast']")

      # And the control now leads back to the hero page.
      assert has_element?(view, "[data-role='view-control']", "Overview")
    end

    test "paging resets when the modal switches entities", %{conn: conn, tv_series: tv_series} do
      other_cast =
        for i <- 1..30 do
          %{name: "Other Member #{i}", character: "Sample Role #{i}", order: i - 1}
        end

      other = create_tv_series(%{name: "Other Big Cast Show", cast: other_cast})
      other_season = create_season(%{tv_series_id: other.id, season_number: 1})

      _other_episode =
        create_episode(%{
          season_id: other_season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/other-big-cast/s01e01.mkv"
        })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}&view=cast")
      view |> element("[phx-click='show_more_cast']") |> render_click()
      refute has_element?(view, "[phx-click='show_more_cast']")

      # Same mounted LiveView, different selection — the per-selection
      # reset in apply_modal_params/2 is what's under test, not a remount.
      # An entity switch always lands on the main view (entity_switched in
      # apply_modal_params), so the Cast view is re-entered via its control.
      render_patch(view, ~p"/library?entity=#{other.id}")
      render_async(view)

      view |> element("[data-role='view-control']", "Cast") |> render_click()

      html = render_async(view)
      assert html =~ "Other Member 24"
      refute html =~ "Other Member 25"
      assert has_element?(view, "[phx-click='show_more_cast']", "Show more (6 more)")
    end
  end

  describe "live updates from playback" do
    setup do
      movie = create_standalone_movie(%{name: "Live Update Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "entity_progress_updated broadcast paints the progress bar without remount",
         %{conn: conn, movie: movie} do
      # Pin the live-update contract: when MpvSession persists progress and
      # ProgressBroadcaster fires, the LibraryLive grid card must reflect
      # the new progress without the user reloading the page. Without this,
      # users start a movie and the catalog still shows it as untouched.
      {:ok, view, html} = live_async!(conn, "/library")
      assert html =~ "Live Update Movie"
      refute has_element?(view, "#entity-#{movie.id} [role='progressbar']")

      create_watch_progress(%{
        movie_id: movie.id,
        position_seconds: 600.0,
        duration_seconds: 1000.0
      })

      ProgressBroadcaster.broadcast(owner_profile_id(), movie.id, nil)

      assert has_element?(view, "#entity-#{movie.id} [role='progressbar'][aria-valuenow='60']")
    end

    test "entity_progress_updated from another profile leaves the card's progress alone",
         %{conn: conn, movie: movie} do
      ana = create_profile(%{name: "Ana"})

      # With two profiles a cookie-less conn lands on the picker, so the owner is picked.
      {:ok, view, _html} =
        conn |> with_profile(MediaCentaur.Profiles.get(owner_profile_id())) |> live_async!("/library")

      refute has_element?(view, "#entity-#{movie.id} .progress-fill")

      create_watch_progress(%{
        movie_id: movie.id,
        position_seconds: 600.0,
        duration_seconds: 1000.0
      })

      ProgressBroadcaster.broadcast(ana.id, movie.id, nil)

      _ = render(view)
      refute has_element?(view, "#entity-#{movie.id} .progress-fill")
    end

    test "playback_state_changed broadcast surfaces the now-playing pulse",
         %{conn: conn, movie: movie} do
      # The pulse dot in the top-right of the card is a high-signal "this
      # is playing right now" indicator. It must light up the moment another
      # device reports playback, not on the next page load.
      {:ok, view, _html} = live_async!(conn, "/library")
      refute has_element?(view, "#entity-#{movie.id} [data-role='now-playing']")

      Events.broadcast(%PlaybackStateChanged{
        player: :host,
        entity_id: movie.id,
        profile_id: owner_profile_id(),
        state: :playing,
        now_playing: %{},
        started_at: System.monotonic_time(:millisecond)
      })

      _ = render(view)
      assert has_element?(view, "#entity-#{movie.id} [data-role='now-playing']")
    end

    test "playback_failed broadcast renders an error flash",
         %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/library")

      Events.broadcast(%PlaybackFailed{
        player: :host,
        entity_id: movie.id,
        reason: :file_not_found,
        payload: %{reason: :file_not_found, file_path: "/missing.mkv"}
      })

      assert render(view) =~ "flash"
    end
  end

  describe "toggle_watched updates the modal in real time" do
    # Regression: the watched-toggle on a TV episode wrote to the DB
    # but the modal didn't reflect the change without a reload, because
    # the broadcast's `changed_record` lacked the synthesised
    # `:playable_item` association that subscribers key by. This test
    # exercises the full path — click → DB write → broadcast → hook
    # merge → re-render — and asserts the episode flips state without
    # the user navigating away.

    setup do
      tv_series = create_tv_series(%{name: "Toggle Live Update Show"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 1,
          name: "Pilot",
          content_url: "/tv/toggle-show/s01e01.mkv"
        })

      {:ok, tv_series: tv_series, episode: episode}
    end

    test "clicking the toggle flips the episode to watched without remount",
         %{conn: conn, tv_series: tv_series, episode: episode} do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.playback_events())

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      # Season 1 holds the next episode, so it opens expanded and the
      # episode row (with its toggle) is on screen already
      # (2026-08-05 auto-orient design).
      html = render(view)

      assert html =~ "Mark watched"
      refute html =~ "Mark unwatched"

      view
      |> element(~s|button[phx-click="toggle_watched"][phx-value-container-id="#{episode.id}"]|)
      |> render_click()

      # The handler dispatches the DB write to a Task; wait for the
      # broadcast so we know the task has run before we render the LV.
      assert_receive {:entity_progress_updated, %{entity_id: entity_id}}, 1000
      assert entity_id == tv_series.id

      html = render(view)
      assert html =~ "Mark unwatched"
    end

    test "clicking again flips back to unwatched without remount",
         %{conn: conn, tv_series: tv_series, episode: episode} do
      # Seed an already-completed progress so the modal opens in the
      # `:watched` state and the toggle goes :watched → :unwatched.
      _ =
        create_watch_progress(%{
          episode_id: episode.id,
          position_seconds: 0.0,
          duration_seconds: 0.0,
          completed: true
        })

      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.playback_events())

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      # Seasons open collapsed (2026-08-04 orientation design) — expand
      # season 1 so the episode row (and its toggle) renders.
      html =
        view
        |> element(~s|button[phx-click="toggle_season"][phx-value-season="1"]|)
        |> render_click()

      assert html =~ "Mark unwatched"

      view
      |> element(~s|button[phx-click="toggle_watched"][phx-value-container-id="#{episode.id}"]|)
      |> render_click()

      assert_receive {:entity_progress_updated, _payload}, 1000

      html = render(view)
      assert html =~ "Mark watched"
    end
  end

  describe "detail modal — Play and the rows read the title progress" do
    setup do
      tv_series = create_tv_series(%{name: "Sample Show"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      episodes =
        for number <- 1..3 do
          create_episode(%{
            season_id: season.id,
            episode_number: number,
            name: "Episode #{number}",
            content_url: "/tv/sample-show/s01e0#{number}.mkv"
          })
        end

      {:ok, tv_series: tv_series, episodes: episodes}
    end

    defp play_button(target_id),
      do: ~s|#detail-modal button[phx-click="play"][phx-value-id="#{target_id}"]|

    defp watched_control(episode_id, label) do
      ~s|button[phx-click="toggle_watched"][phx-value-container-id="#{episode_id}"][aria-label="#{label}"]|
    end

    test "a rewatched series offers the next episode of the pass, though every episode is marked",
         %{conn: conn, tv_series: tv_series, episodes: [first, second, _third] = episodes} do
      [finished | _rest] =
        for episode <- episodes, do: create_watch_progress(%{episode_id: episode.id, completed: true})

      create_series_watch_position(%{
        profile_id: owner_profile_id(),
        playable_item_id: finished.playable_item_id
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, play_button(second.id), "Play Episode 2")
      assert has_element?(view, ~s|[data-resume-target] [phx-value-container-id="#{second.id}"]|)
      assert has_element?(view, watched_control(first.id, "Mark unwatched"))
    end

    test "a series finished to its last episode offers Watch again",
         %{conn: conn, tv_series: tv_series, episodes: episodes} do
      rows =
        for episode <- episodes, do: create_watch_progress(%{episode_id: episode.id, completed: true})

      create_series_watch_position(%{
        profile_id: owner_profile_id(),
        playable_item_id: List.last(rows).playable_item_id
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, play_button(tv_series.id), "Watch again")
    end

    test "a replayed watched episode shows its mark beside the viewing, and offers Mark unwatched",
         %{conn: conn, tv_series: tv_series, episodes: [first, _second, _third]} do
      create_watch_progress(%{
        episode_id: first.id,
        completed: true,
        position_seconds: 600.0,
        duration_seconds: 1300.0
      })

      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.playback_events())
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, play_button(first.id), "Resume Episode 1")
      assert has_element?(view, watched_control(first.id, "Mark unwatched"))
      assert has_element?(view, ~s|#detail-modal [data-role="episode-row"]|, "remaining")

      view |> element(watched_control(first.id, "Mark unwatched")) |> render_click()
      assert_receive {:entity_progress_updated, %{changed_record: changed}}, 1000

      refute changed.completed
      assert changed.position_seconds == 0.0
      assert has_element?(view, watched_control(first.id, "Mark watched"))
    end

    test "a series whose episodes were marked by hand, without a timestamp, opens",
         %{conn: conn, tv_series: tv_series, episodes: [first, second, third]} do
      actor = MediaCentaur.Profiles.Actor.new(owner_profile_id())

      for episode <- [first, second] do
        {:ok, %{last_watched_at: nil}} =
          MediaCentaur.Library.ProgressRecords.toggle_watched(actor, :episode, episode.id)
      end

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{tv_series.id}")

      assert has_element?(view, play_button(third.id), "Play Episode 3")
    end
  end

  describe "collection modal — movie-first with poster rail (UIDR-023)" do
    # The collection modal renders the *selected member's* movie panel —
    # same component family as a standalone movie — with a poster rail
    # as the picker. Selecting never plays; Play targets the selected
    # member; Cast is the member's cast; the rail carries per-member
    # state plus the release-tracking overlay.

    setup do
      collection = create_movie_series(%{name: "Coherent Collection", tmdb_id: "888001"})

      [part_1, part_2] =
        for {name, position, date} <- [
              {"Coherent Part 1", 0, ~D[2010-01-01]},
              {"Coherent Part 2", 1, ~D[2013-01-01]}
            ] do
          part =
            create_movie(%{
              movie_series_id: collection.id,
              name: name,
              position: position,
              date_published: date,
              description: "#{name} synopsis: a rumour leads three siblings into the hills.",
              cast: [%{name: "#{name} Lead Actor", character: "Lead", order: 0}]
            })

          create_linked_file(%{movie_id: part.id})
          part
        end

      {:ok, collection: collection, part_1: part_1, part_2: part_2}
    end

    test "opens on the default member's panel with a poster rail",
         %{conn: conn, collection: collection, part_1: part_1, part_2: part_2} do
      {:ok, view, html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      # Unstarted collection → first member is the subject.
      assert html =~ "Coherent Part 1 synopsis"
      assert has_element?(view, ~s|button[phx-click="play"][phx-value-id="#{part_1.id}"]|)

      # No saga eyebrow over the title — the rail below already names
      # the collection and shows the selected tile (2026-08-13 revision
      # of UIDR-023).
      refute html =~ "Part 1 of 2"

      # Both members are rail tiles; the selected one is marked.
      assert has_element?(view, "#rail-tile-#{part_1.id}[data-selected]")
      assert has_element?(view, "#rail-tile-#{part_2.id}")
      refute has_element?(view, "#rail-tile-#{part_2.id}[data-selected]")
    end

    test "selecting a poster re-anchors the panel without starting playback",
         %{conn: conn, collection: collection, part_1: part_1, part_2: part_2} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      view
      |> element("#rail-tile-#{part_2.id}")
      |> render_click()

      assert_patch(view)
      html = render(view)

      assert html =~ "Coherent Part 2 synopsis"
      refute html =~ "Coherent Part 1 synopsis"
      assert has_element?(view, ~s|button[phx-click="play"][phx-value-id="#{part_2.id}"]|)
      assert has_element?(view, "#rail-tile-#{part_2.id}[data-selected]")
      refute has_element?(view, "#rail-tile-#{part_1.id}[data-selected]")

      # Selection is URL-reflected: the member's own address restores it.
      {:ok, _view, restored_html} = live_async!(conn, ~p"/library?entity=#{part_2.id}")

      assert restored_html =~ "Coherent Part 2 synopsis"
    end

    # UIDR-025: activity surfaces present member movies as movies. Their
    # click contract is "open the collection modal pre-selected on this
    # movie" — carried by the member's own id as `selected`, which the
    # resolver routes to the collection. The pointed-at movie is the
    # selection; the resume-target ladder applies only when the modal is
    # entered without one.
    test "opening by a member movie's id pre-selects that member",
         %{conn: conn, part_2: part_2} do
      {:ok, view, html} = live_async!(conn, ~p"/library?entity=#{part_2.id}")

      assert html =~ "Coherent Part 2 synopsis"
      assert has_element?(view, "#rail-tile-#{part_2.id}[data-selected]")
    end

    test "opens on the resume-target member mid-collection",
         %{conn: conn, collection: collection, part_1: part_1, part_2: part_2} do
      _ =
        create_watch_progress(%{
          movie_id: part_1.id,
          position_seconds: 0.0,
          duration_seconds: 0.0,
          completed: true
        })

      {:ok, view, html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      assert html =~ "Coherent Part 2 synopsis"
      assert has_element?(view, ~s|button[phx-click="play"][phx-value-id="#{part_2.id}"]|)

      # The watched member's tile carries its state.
      assert has_element?(view, "#rail-tile-#{part_1.id} [data-rail-state='watched']")
    end

    test "the play-line watched toggle addresses the selected member and flips live",
         %{conn: conn, collection: collection, part_1: part_1} do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.playback_events())

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      view
      |> element(~s|button[phx-click="toggle_watched"][phx-value-container-id="#{part_1.id}"]|)
      |> render_click()

      assert_receive {:entity_progress_updated, %{entity_id: entity_id}}, 1000
      assert entity_id == collection.id

      assert {:ok, %{completed: true}} =
               MediaCentaur.Library.ProgressRecords.fetch_for_container(
                 owner_profile_id(),
                 :movie,
                 part_1.id
               )

      assert has_element?(view, "#rail-tile-#{part_1.id} [data-rail-state='watched']")
    end

    test "the Cast view shows the selected member's cast and follows selection",
         %{conn: conn, collection: collection, part_2: part_2} do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}&view=cast")

      html = render(view)
      assert html =~ "Coherent Part 1 Lead Actor"
      refute html =~ "Coherent Part 2 Lead Actor"

      view
      |> element("#rail-tile-#{part_2.id}")
      |> render_click()

      html = render(view)
      assert html =~ "Coherent Part 2 Lead Actor"
      refute html =~ "Coherent Part 1 Lead Actor"
    end

    test "a tracked collection's announced part is a muted rail tile, not selectable",
         %{conn: conn, collection: collection} do
      item =
        create_tracking_item(%{
          tmdb_id: 888_001,
          media_type: :movie,
          name: "Coherent Collection",
          library_container_type: :movie_series,
          library_container_id: collection.id
        })

      create_tracking_release(%{
        item_id: item.id,
        air_date: Date.add(Date.utc_today(), 45),
        title: "Coherent Part 3",
        part_tmdb_id: 900_888
      })

      {:ok, view, html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      assert has_element?(view, "[data-role='rail-upcoming']", "Coherent Part 3")
      refute has_element?(view, ~s|[data-role='rail-upcoming'][phx-click]|)

      # The upcoming tile itself is the saga-extent signal — there is no
      # eyebrow restating it.
      refute html =~ "Part 1 of 3"
    end

    test "collection-level extras render in the body below the rail",
         %{conn: conn, collection: collection} do
      create_extra(%{
        movie_series_id: collection.id,
        name: "Coherent Making-Of",
        content_url: "/media/test/coherent-extra.mkv"
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{collection.id}")

      assert has_element?(view, "[data-role='extra-row']", "Coherent Making-Of")
    end
  end

  describe "live updates from availability" do
    test "availability_changed broadcast does not crash and re-renders",
         %{conn: conn} do
      # When a media dir goes offline (USB unplug, NFS drop), the LV must
      # consume the broadcast and re-render. The banner itself depends on
      # Availability GenServer state mutations that the LV does not own,
      # so this test pins the LV-side contract: subscribe + handle_info
      # without crashing and with a clean re-render.
      movie = create_standalone_movie(%{name: "Availability Movie"})
      file = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, "/library")

      Phoenix.PubSub.broadcast(
        MediaCentaur.PubSub,
        "library:availability",
        {:availability_changed, file.media_dir, :unavailable}
      )

      assert render(view) =~ "Availability Movie"
    end
  end

  describe "refresh artwork action" do
    @cache_key {MediaCentaur.Capabilities, :ready_flags}

    setup do
      :persistent_term.put(@cache_key, %{
        tmdb: true,
        prowlarr: false,
        download_client: false,
        acquisition: false
      })

      # Unidentified movie (no tmdb_id) → the click takes the no-HTTP
      # pre-check branch and flashes, so this test never touches TMDB.
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "clicking Refresh artwork on an unidentified movie flashes the Rematch hint", %{
      conn: conn,
      movie: movie
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      assert has_element?(view, "button[phx-click='refresh_artwork']")

      html = view |> element("button[phx-click='refresh_artwork']") |> render_click()

      assert html =~ "No TMDB match"
    end
  end

  describe "detail modal artwork lands while open" do
    # Regression: in production `load_modal_entry` reads the cached Detail
    # ETS projection, which the cache worker refreshes asynchronously
    # *after* `entities_changed`. Refreshing the open modal on the raw
    # `entities_changed` therefore re-read a stale (image-less) row, so a
    # placeholder never flipped to artwork without a page reload. The modal
    # must also react to the post-refresh `{:library_view_updated, :detail,
    # _}` event (the same projection-refresh signal the grid/home use).
    test "poster appears when the post-refresh detail event fires", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, html} = live_async!(conn, ~p"/library?entity=#{movie.id}")
      refute html =~ "/media-images/#{movie.id}/poster.jpg"

      # Artwork finished downloading: the Image row now exists in the DB.
      create_image_with_file(%{
        movie_id: movie.id,
        role: "poster",
        content_url: "#{movie.id}/poster.jpg",
        extension: "jpg"
      })

      # The Detail projection cache worker has refreshed and emits this.
      send(view.pid, {:library_view_updated, :detail, "any-playable-item-id"})

      assert render(view) =~ "/media-images/#{movie.id}/poster.jpg"
    end
  end

  describe "library card info toggle" do
    # The `library_show_card_info` Settings entry controls whether each
    # poster card renders its title + type/year footer beneath the image.
    # Default-on: when the entry is absent the footer renders. Live updates
    # flow via the `settings:updates` PubSub topic through the
    # `LibraryCardInfoAware` on_mount trait — no full re-mount required.

    alias MediaCentaur.Settings.Preferences.LibraryCardInfo
    alias MediaCentaur.Settings
    alias MediaCentaur.Topics

    setup do
      movie = create_standalone_movie(%{name: "Card Info Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "footer text renders by default (no Settings entry)", %{conn: conn, movie: movie} do
      assert Settings.get_by_key(LibraryCardInfo.setting_key()) == nil

      {:ok, _view, html} = live_async!(conn, "/library")

      assert html =~ movie.name,
             "card title must render in the default-on state"
    end

    test "broadcast of `enabled: false` hides footer text on re-render",
         %{conn: conn, movie: movie} do
      {:ok, view, html} = live_async!(conn, "/library")

      assert html =~ movie.name

      {:ok, _} =
        Settings.find_or_create_entry(%{
          key: LibraryCardInfo.setting_key(),
          value: %{"enabled" => false}
        })

      Phoenix.PubSub.broadcast(
        MediaCentaur.PubSub,
        Topics.settings_updates(),
        {:setting_changed, LibraryCardInfo.setting_key(), %{"enabled" => false}}
      )

      # Drain the message; broadcast is processed synchronously by the
      # LiveView's attached handle_info hook before the next render.
      _ = render(view)

      refute render(view) =~ movie.name,
             "card title must be suppressed when `enabled: false` is live-broadcast"
    end

    test "entry persisted with `enabled: false` hides footer text on first render",
         %{conn: conn, movie: movie} do
      {:ok, _} =
        Settings.find_or_create_entry(%{
          key: LibraryCardInfo.setting_key(),
          value: %{"enabled" => false}
        })

      {:ok, _view, html} = live_async!(conn, "/library")

      refute html =~ movie.name,
             "card title must be suppressed when the persisted setting is `enabled: false`"
    end
  end

  describe "delete files runs async" do
    # Regression: deleting an entity's files ran inline in handle_event.
    # For a large entity (dozens of files / tens of GB, or a network
    # mount) that blocked the LiveView process — clicks did nothing and
    # the heartbeat timed out, dropping the socket (it looked like a
    # crash). Deletion now runs in an owned start_async task (ADR-049):
    # handle_event returns immediately and the result lands in
    # handle_async. This drives that path to completion and asserts the
    # records are gone and the modal closed.
    setup do
      movie = create_standalone_movie(%{name: "Async Delete Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "confirming delete-all removes the files and closes the modal", %{
      conn: conn,
      movie: movie
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      assert Library.Files.list_by_entity_id(movie.id) != [],
             "fixture must start with files on disk"

      # First click arms the inline confirm gesture.
      armed_html =
        view
        |> element("button[phx-click='delete_all_prompt']")
        |> render_click()

      assert armed_html =~ "Press again to confirm"

      # Second click hands the deletion to start_async; drain it.
      view
      |> element("button[phx-click='delete_all_prompt']")
      |> render_click()

      _ = render_async(view, 2_000)

      assert Library.Files.list_by_entity_id(movie.id) == [],
             "async delete must remove the watched-file records"

      patched_to = assert_patch(view)

      refute patched_to =~ "selected=",
             "modal must close (selection cleared) once no files remain"
    end

    # Regression: a title open on Manage lost its last files (the library
    # change reached the modal before the delete's own result), and the
    # modal went on as the unowned title's with Manage still its stored
    # view. The page said "not in a sub-view", so BACK asked for a close;
    # the host compared the stale view, answered "return to the root view"
    # and left the modal up with the input system outside it.
    test "BACK closes a title whose last files went while Manage was showing", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Emptied Movie", tmdb_id: "703"})
      file = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?title=movie-703&view=info")

      {:ok, _paths} = Library.Deletion.delete_files([file.file_path])
      # The title has no Manage view any more: the modal leaves it.
      assert_patch(view, ~p"/library?title=movie-703")

      render_hook(view, "close_title", %{})
      assert_patch(view, ~p"/library")
    end

    # A title the library held is still a title once its files are gone:
    # the modal stays, as the unowned title's (owner, 2026-12-10). The
    # library change and the delete's own result arrive in either order,
    # and both end here.
    test "deleting every file of a title leaves its modal open on the title", %{conn: conn} do
      movie = create_standalone_movie(%{name: "Kept Open Movie", tmdb_id: "704"})
      _ = create_linked_file(%{movie_id: movie.id})

      {:ok, view, _html} = live_async!(conn, ~p"/library?title=movie-704&view=info")

      view |> element("button[phx-click='delete_all_prompt']") |> render_click()
      view |> element("button[phx-click='delete_all_prompt']") |> render_click()
      _ = render_async(view, 2_000)

      assert Library.Files.list_by_entity_id(movie.id) == []
      assert_patch(view, ~p"/library?title=movie-704")

      # The title is imported again with the modal still open: its Manage
      # view offers Delete all, not a delete still running.
      again = create_standalone_movie(%{name: "Kept Open Movie", tmdb_id: "704"})
      _ = create_linked_file(%{movie_id: again.id})
      Library.broadcast_entities_changed([again.id])

      render_patch(view, ~p"/library?title=movie-704&view=info")
      _ = render_async(view, 2_000)

      assert has_element?(view, "button[phx-click='delete_all_prompt']:not([disabled])")
    end

    # Regression: the hosts rendered `<.entity_modal>` without passing the
    # `deleting` assign, so the attr's nil default always won and the
    # confirmed button snapped back to its idle label while the async
    # delete ran — no feedback that anything was happening.
    test "second click shows the in-flight Deleting state until the async lands", %{
      conn: conn,
      movie: movie
    } do
      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{movie.id}&view=info")

      view
      |> element("button[phx-click='delete_all_prompt']")
      |> render_click()

      # Second click arms `deleting` and hands off to start_async; this
      # render happens before the async result message is processed.
      deleting_html =
        view
        |> element("button[phx-click='delete_all_prompt']")
        |> render_click()

      assert deleting_html =~ "Deleting…"
      assert has_element?(view, "button[phx-click='delete_all_prompt'][disabled]")

      # Drain the async so teardown stays clean; modal closes on completion.
      _ = render_async(view, 2_000)
      _ = assert_patch(view)
    end
  end

  # Byte offset of a card title in the rendered document — cheap way to
  # assert relative grid order without parsing the DOM.
  defp dom_position(html, name) do
    {position, _length} = :binary.match(html, name)
    position
  end

  describe "play in place (UIDR-027)" do
    setup do
      movie = create_standalone_movie(%{name: "Playable Sample Movie"})
      _ = create_linked_file(%{movie_id: movie.id})
      %{movie: movie}
    end

    test "poster card carries a direct play button", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/library")

      assert has_element?(
               view,
               ~s|[data-entity-id="#{movie.id}"] button[phx-click="play"][phx-value-id="#{movie.id}"]|
             )
    end

    test "the card play button plays directly — no modal opens", %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/library")

      view
      |> element(~s|[data-entity-id="#{movie.id}"] button[phx-click="play"]|)
      |> render_click()

      # The factory file has no bytes on disk, so reaching Playback.play/2
      # deterministically surfaces the file-not-available flash — proof the
      # click went straight to playback instead of routing through the modal.
      assert render(view) =~ "File not available"
      refute has_element?(view, "#detail-modal[data-state='open']")
    end

    test "a collection shelf card gets no play button", %{conn: conn} do
      # UIDR-025: a collection is filing, not content — the shelf never
      # plays. Two parts, so the singleton hoist doesn't present it as a
      # movie.
      collection = create_movie_series(%{name: "Sample Collection"})

      for {name, position} <- [{"Part 1", 0}, {"Part 2", 1}] do
        part =
          create_movie(%{movie_series_id: collection.id, name: name, position: position})

        create_linked_file(%{movie_id: part.id})
      end

      {:ok, view, _html} = live_async!(conn, "/library")

      refute has_element?(
               view,
               ~s|[data-entity-id="#{collection.id}"] button[phx-click="play"]|
             )
    end

    test "an autoplay URL param is inert — the modal opens without side effects",
         %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/library?entity=#{movie.id}&autoplay=1")

      assert has_element?(view, "#detail-modal[data-state='open']")
    end
  end

  describe "card play button toggle" do
    alias MediaCentaur.Settings.Preferences.CardPlayButton
    alias MediaCentaur.Settings
    alias MediaCentaur.Topics

    setup do
      movie = create_standalone_movie(%{name: "Play Toggle Fixture"})
      _ = create_linked_file(%{movie_id: movie.id})
      {:ok, movie: movie}
    end

    test "play button renders by default (no Settings entry)", %{conn: conn, movie: movie} do
      assert Settings.get_by_key(CardPlayButton.setting_key()) == nil

      {:ok, view, _html} = live_async!(conn, "/library")

      assert has_element?(view, ~s|[data-entity-id="#{movie.id}"] button[phx-click="play"]|)
    end

    test "broadcast of `enabled: false` removes the play button on re-render",
         %{conn: conn, movie: movie} do
      {:ok, view, _html} = live_async!(conn, "/library")

      assert has_element?(view, ~s|[data-entity-id="#{movie.id}"] button[phx-click="play"]|)

      {:ok, _} =
        Settings.find_or_create_entry(%{
          key: CardPlayButton.setting_key(),
          value: %{"enabled" => false}
        })

      Phoenix.PubSub.broadcast(
        MediaCentaur.PubSub,
        Topics.settings_updates(),
        {:setting_changed, CardPlayButton.setting_key(), %{"enabled" => false}}
      )

      # Drain the message; broadcast is processed synchronously by the
      # LiveView's attached handle_info hook before the next render.
      _ = render(view)

      refute has_element?(view, ~s|[data-entity-id="#{movie.id}"] button[phx-click="play"]|)
    end

    test "entry persisted with `enabled: false` removes the play button on first render",
         %{conn: conn, movie: movie} do
      {:ok, _} =
        Settings.find_or_create_entry(%{
          key: CardPlayButton.setting_key(),
          value: %{"enabled" => false}
        })

      {:ok, view, _html} = live_async!(conn, "/library")

      refute has_element?(view, ~s|[data-entity-id="#{movie.id}"] button[phx-click="play"]|)
    end
  end

  describe "downloading a missing episode" do
    setup do
      PlanningMode.set(:auto_select_best_release)
      TmdbStubs.stub_series_universe_for_targeting()
      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

      config = :persistent_term.get({MediaCentaur.Settings.Config, :config})

      :persistent_term.put(
        {MediaCentaur.Settings.Config, :config},
        config
        |> Map.put(:prowlarr_url, "http://prowlarr.test")
        |> Map.put(:prowlarr_api_key, MediaCentaur.Secret.wrap("test-key"))
        |> Map.put(:download_client_type, "qbittorrent")
        |> Map.put(:download_client_url, "http://qbit.test")
      )

      Capabilities.save_test_result(:prowlarr, :ok)
      Capabilities.save_test_result(:download_client, :ok)
      Capabilities.refresh_cache()

      on_exit(fn ->
        :persistent_term.put({MediaCentaur.Settings.Config, :config}, config)
        Capabilities.refresh_cache()
      end)

      :ok
    end

    test "clicking a missing row plans that one episode", %{conn: conn} do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810"})

      season =
        create_season(%{
          tv_series_id: series.id,
          season_number: 1,
          episode_list: [
            %{episode_number: 1, name: "Pilot", air_date: "2020-01-01"},
            %{episode_number: 2, name: "Second Sample", air_date: "2020-01-08"}
          ]
        })

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        name: "Pilot",
        content_url: "/tv/sample-show/s01e01.mkv"
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

      view
      |> element("[data-role='missing-episode-row'][phx-value-episode='2']")
      |> render_click()

      assert render_async(view) =~ "Finding a release for Sample Show S1E2"

      # The gap row stays put — more gaps may follow — but the sidebar's
      # Downloads entry is pointed at Activity for the next visit.
      assert has_element?(view, "#detail-modal[data-state='open']")
      assert_push_event(view, "nav-remember", %{path: "/downloads", url: "/downloads"})

      assert [plan] = Plans.list_drafts()

      assert plan.id
             |> Plans.units_for()
             |> Enum.map(& &1.episode_number) == [2]
    end

    # Regression: the pending guard only held while the async ran, so once
    # the plan existed the row was clickable again and every further click
    # drafted another plan. Ten clicks made nine duplicate drafts on the
    # owner's library before Claims discarded them.
    test "the row stops being clickable once something claims the episode", %{conn: conn} do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810"})

      season =
        create_season(%{
          tv_series_id: series.id,
          season_number: 1,
          episode_list: [
            %{episode_number: 1, name: "Pilot", air_date: "2020-01-01"},
            %{episode_number: 2, name: "Second Sample", air_date: "2020-01-08"}
          ]
        })

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        name: "Pilot",
        content_url: "/tv/sample-show/s01e01.mkv"
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

      assert has_element?(view, "[data-role='missing-episode-row'][phx-value-episode='2']")

      view
      |> element("[data-role='missing-episode-row'][phx-value-episode='2']")
      |> render_click()

      assert render_async(view) =~ "Finding a release for"

      # One plan, and the row now reads as under way rather than as a gap.
      assert [_one] = Plans.list_drafts()

      html = render(view)
      assert html =~ ~s(data-role="in-flight-episode-row")
      refute html =~ ~s(phx-value-episode="2")
    end

    test "the modal opens the picker on this page for a season the library lacks", %{conn: conn} do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810", number_of_seasons: 2})

      season =
        create_season(%{
          tv_series_id: series.id,
          season_number: 1,
          episode_list: [%{episode_number: 1, name: "Pilot", air_date: "2020-01-01"}]
        })

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        name: "Pilot",
        content_url: "/tv/sample-show/s01e01.mkv"
      })

      # The picker loads its targeting from TMDB once it opens.
      TmdbStubs.setup_tmdb_client()

      TmdbStubs.stub_routes([
        {"/tv/246810/season/1",
         TmdbStubs.season_detail(%{
           "season_number" => 1,
           "episodes" => [%{"episode_number" => 1, "name" => "Pilot", "air_date" => "2020-01-01"}]
         })},
        {"/tv/246810/season/2",
         TmdbStubs.season_detail(%{
           "season_number" => 2,
           "episodes" => [%{"episode_number" => 1, "name" => "Return", "air_date" => "2021-01-01"}]
         })},
        {"/tv/246810",
         TmdbStubs.tv_detail(%{
           "id" => 246_810,
           "name" => "Sample Show",
           "seasons" => [
             %{"season_number" => 1, "episode_count" => 1},
             %{"season_number" => 2, "episode_count" => 1}
           ]
         })}
      ])

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

      assert render(view) =~ "Download more of this show"

      # The picker is this page's (`Live.PlanHost`): the control patches the
      # page's own address, no trip to Downloads.
      view |> element("[data-role='download-more-link']") |> render_click()

      "/library?" <> query = assert_patch(view)
      assert URI.decode_query(query) == %{"plan" => "new", "tmdb_id" => "246810", "tmdb_type" => "tv"}
      assert render_async(view, 2_000) =~ "Download 1 episode"
    end

    test "the link is gone once the library holds the whole series", %{conn: conn} do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810", number_of_seasons: 1})

      season =
        create_season(%{
          tv_series_id: series.id,
          season_number: 1,
          episode_list: [%{episode_number: 1, name: "Pilot", air_date: "2020-01-01"}]
        })

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        name: "Pilot",
        content_url: "/tv/sample-show/s01e01.mkv"
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

      refute render(view) =~ "Download more of this show"
    end

    test "the metadata strip counts the show's seasons, not the library's", %{conn: conn} do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810", number_of_seasons: 5})

      season =
        create_season(%{
          tv_series_id: series.id,
          season_number: 1,
          episode_list: [%{episode_number: 1, name: "Pilot", air_date: "2020-01-01"}]
        })

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        name: "Pilot",
        content_url: "/tv/sample-show/s01e01.mkv"
      })

      {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")
      html = render(view)

      assert html =~ "5 seasons"
      refute html =~ "1 season"
    end
  end

  # One of the Review modal's sentiment choices, by its value.
  defp choice(sentiment), do: "#review-sentiment [phx-value-choice='#{sentiment}']"
end
