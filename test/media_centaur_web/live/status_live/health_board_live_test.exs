defmodule MediaCentaurWeb.StatusLive.HealthBoardLiveTest do
  use MediaCentaurWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias MediaCentaur.Console.Entry
  alias MediaCentaur.ErrorReports.Buckets
  alias MediaCentaur.Settings.Config

  test "renders a tile per subsystem and opens a drill-in on ?subsystem=", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status")
    assert has_element?(view, "#subsystem-tile-pipeline")
    assert has_element?(view, "#subsystem-tile-watcher")

    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")
    assert has_element?(view, "#health-drill-in", "Media import")
  end

  test "drilling into the watcher subsystem renders its Activity widget", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=watcher")
    assert has_element?(view, "#health-drill-in [data-testid=watcher-widget]")
  end

  test "drilling into the pipeline subsystem renders its Activity widget", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")
    assert has_element?(view, "#health-drill-in [data-testid=pipeline-widget]")
  end

  test "drilling into the tmdb subsystem renders its Activity widget", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=tmdb")
    assert has_element?(view, "#health-drill-in [data-testid=tmdb-widget]")
  end

  test "drilling into the playback subsystem renders its Activity widget", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=playback")
    assert has_element?(view, "#health-drill-in [data-testid=playback-widget]")
  end

  test "the playback drill-in has a row per player that follows its connection", %{conn: conn} do
    MediaCentaur.Features.set(:players, true)
    player = MediaCentaur.TestFactory.create_player(name: "Living room TV")
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=playback")

    assert has_element?(view, "#playback-player-host", "This computer")
    assert has_element?(view, "#playback-player-#{player.id}", "Not connected")

    MediaCentaur.Playback.Events.broadcast_connection(
      %MediaCentaur.Playback.Events.PlayerConnectionChanged{
        player: player.id,
        connected: true
      }
    )

    render_until(view, fn _html -> has_element?(view, "#playback-player-#{player.id}", "Connected") end)

    {:ok, _player} = MediaCentaur.Players.rename(player, "Den TV")
    render_until(view, fn _html -> has_element?(view, "#playback-player-#{player.id}", "Den TV") end)
  end

  test "with the players feature off, the playback drill-in shows this computer alone", %{conn: conn} do
    MediaCentaur.Features.set(:players, false)
    player = MediaCentaur.TestFactory.create_player(name: "Living room TV")
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=playback")

    assert has_element?(view, "#playback-player-host")
    refute has_element?(view, "#playback-player-#{player.id}")
  end

  test "clicking a tile patches to that subsystem", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status")
    view |> element("#subsystem-tile-tmdb") |> render_click()
    assert_patch(view, ~p"/status?subsystem=tmdb")
    assert has_element?(view, "#health-drill-in", "Metadata")
  end

  test "the selected tile is marked selected; others aren't", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=tmdb")

    selected = view |> element("#subsystem-tile-tmdb") |> render()
    assert selected =~ ~s(data-selected)
    assert selected =~ ~s(aria-pressed="true")

    other = view |> element("#subsystem-tile-watcher") |> render()
    refute other =~ ~s(data-selected)
    assert other =~ ~s(aria-pressed="false")
  end

  test "a buckets_changed broadcast renders the unhealthy tile + reportable incident",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")

    bucket = %MediaCentaur.ErrorReports.Bucket{
      fingerprint: "fp-pipeline-error",
      component: :pipeline,
      normalized_message: "image download failed",
      display_title: "Image downloads failing for 11 items",
      headline: "Image downloads failing for 11 items",
      severity: :error,
      count: 11,
      first_seen: ~U[2026-06-01 14:02:00Z],
      last_seen: ~U[2026-06-01 15:00:00Z],
      sample_entries: [%{timestamp: ~U[2026-06-01 14:02:00Z], message: "TMDB image 503"}]
    }

    Phoenix.PubSub.broadcast(
      MediaCentaur.PubSub,
      MediaCentaur.Topics.error_reports(),
      {:buckets_changed, [bucket]}
    )

    # The error tile gains its accent and the drill-in renders the incident row.
    assert render(view) =~ "Image downloads failing for 11 items"
    assert has_element?(view, "#incident-fp-pipeline-error")
    # The row body is a button that opens the issue view (report now lives there).
    assert has_element?(view, "#incident-fp-pipeline-error button[phx-click=select_incident]")
  end

  defp inject_bucket(view, fingerprint) do
    bucket = %MediaCentaur.ErrorReports.Bucket{
      fingerprint: fingerprint,
      component: :pipeline,
      normalized_message: "image download failed",
      display_title: "Image downloads failing",
      severity: :error,
      count: 4,
      first_seen: ~U[2026-06-01 14:02:00Z],
      last_seen: ~U[2026-06-01 15:00:00Z],
      sample_entries: [%{timestamp: ~U[2026-06-01 14:02:00Z], message: "503"}]
    }

    Phoenix.PubSub.broadcast(
      MediaCentaur.PubSub,
      MediaCentaur.Topics.error_reports(),
      {:buckets_changed, [bucket]}
    )

    assert has_element?(view, "#incident-#{fingerprint}")
  end

  test "dismissing one incident removes its row", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")
    inject_bucket(view, "fp-dismiss-one")

    view
    |> element("#incident-fp-dismiss-one button[aria-label=Dismiss]")
    |> render_click()

    refute has_element?(view, "#incident-fp-dismiss-one")
  end

  test "dismissing all clears every incident in the subsystem", %{conn: conn} do
    # The all-clear is only offered to a subsystem that actually runs; the
    # test env has no media directories and no TMDB key, which would leave
    # pipeline dormant.
    Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])
    Config.update(:tmdb_api_key, "k")
    MediaCentaur.Capabilities.save_test_result(:tmdb, :ok)

    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")
    inject_bucket(view, "fp-dismiss-all")

    view |> element("#health-drill-in button", "Dismiss all") |> render_click()

    refute has_element?(view, "#incident-fp-dismiss-all")
    assert has_element?(view, "#health-drill-in", "No issues")
  end

  describe "a feature's subsystem (ADR-081)" do
    test "the Social tile leaves the board while Social is off, and its drill-in is the off state", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/status?subsystem=social")
      assert has_element?(view, "#subsystem-tile-social")
      assert has_element?(view, "#health-drill-in")

      MediaCentaur.Features.set(:social, false)

      render_until(view, fn _html -> has_element?(view, "#status-social-off") end)
      refute has_element?(view, "#subsystem-tile-social")
      refute has_element?(view, "#health-drill-in")
      assert render(view) =~ "Social is off"
    end
  end

  describe "dormant subsystems" do
    test "an unconfigured subsystem reads Not configured, not healthy", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/status?subsystem=tmdb")

      assert has_element?(view, "#health-drill-in", "Not configured")
      refute has_element?(view, "#health-drill-in", "Healthy")
    end

    test "a dormant drill-in names the one action that starts it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/status?subsystem=tmdb")

      assert has_element?(view, "#health-drill-in", "Add a TMDB API key under Settings")
      refute has_element?(view, "#health-drill-in", "No issues")
    end

    test "media import with a directory and no tested TMDB key says files wait for the key", %{
      conn: conn
    } do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])

      {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")

      assert has_element?(view, "#health-drill-in", "Not configured")
      assert has_element?(view, "#health-drill-in", "imported once its test passes")
    end

    test "configuring the prerequisites takes the subsystem out of dormancy", %{conn: conn} do
      Config.put_media_dirs([%{"dir" => System.tmp_dir!()}])
      Config.update(:tmdb_api_key, "k")
      MediaCentaur.Capabilities.save_test_result(:tmdb, :ok)

      {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")

      assert has_element?(view, "#health-drill-in", "No issues")
      refute has_element?(view, "#health-drill-in", "Not configured")
    end
  end

  # The issue view is open when its footer Dismiss button (which carries the
  # bucket's fingerprint) is in the DOM — that subtree only renders when a
  # bucket is selected.
  defp incident_open?(view, fingerprint) do
    has_element?(view, "#issue-view button[phx-value-fingerprint='#{fingerprint}']")
  end

  test "clicking an incident patches in ?incident= and opens the issue view", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")
    inject_bucket(view, "fp-deeplink")

    view |> element("#incident-fp-deeplink button[phx-click=select_incident]") |> render_click()

    assert_patch(view, ~p"/status?subsystem=pipeline&incident=fp-deeplink")
    assert incident_open?(view, "fp-deeplink")
  end

  test "closing the issue view drops ?incident= but keeps the subsystem", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/status?subsystem=pipeline")
    inject_bucket(view, "fp-close")
    view |> element("#incident-fp-close button[phx-click=select_incident]") |> render_click()
    assert_patch(view, ~p"/status?subsystem=pipeline&incident=fp-close")

    view |> element("#issue-view button", "Close") |> render_click()

    assert_patch(view, ~p"/status?subsystem=pipeline")
    refute incident_open?(view, "fp-close")
  end

  test "a deep link to ?incident= opens the issue view on a cold load", %{conn: conn} do
    # Seed the buckets cache the way production does (the LogHandler ingests
    # entries), then cold-load the URL and assert the modal is already open.
    Buckets.ingest(
      Entry.new(%{
        id: 1,
        timestamp: ~U[2026-06-08 08:11:00Z],
        level: :error,
        component: :pipeline,
        message: "cold-load deep link probe",
        metadata: %{}
      })
    )

    bucket =
      Enum.find(Buckets.list_buckets(), fn bucket ->
        Enum.any?(bucket.sample_entries, &(&1.message == "cold-load deep link probe"))
      end)

    {:ok, view, _html} = live(conn, ~p"/status?incident=#{bucket.fingerprint}")

    assert incident_open?(view, bucket.fingerprint)
  end
end
