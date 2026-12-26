defmodule MediaCentaurWeb.EpisodeMappingLiveTest do
  use MediaCentaurWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import MediaCentaur.TestFactory

  alias MediaCentaur.Library
  alias MediaCentaur.EpisodeMapping
  alias MediaCentaur.TmdbStubs

  setup do
    TmdbStubs.setup_tmdb_client(self())
    :ok
  end

  defp seed_show do
    series = create_tv_series(%{name: "Sample Show", tmdb_id: "42"})
    season = create_season(%{tv_series_id: series.id, season_number: 1, name: "Season 1"})

    for episode_number <- [1, 2] do
      episode = create_episode(%{season_id: season.id, episode_number: episode_number, name: "Ep"})
      playable_item = create_playable_item_for_episode(episode)

      create_linked_file(%{
        playable_item_id: playable_item.id,
        file_path: "/media/s/E#{episode_number}.mkv"
      })
    end

    TmdbStubs.stub_routes([
      {"/tv/42/season/1",
       TmdbStubs.season_detail(%{
         "season_number" => 1,
         "episodes" => [
           %{"episode_number" => 1, "name" => "Alpha"},
           %{"episode_number" => 2, "name" => "Beta"},
           %{"episode_number" => 3, "name" => "Gamma"},
           %{"episode_number" => 4, "name" => "Delta"}
         ]
       })},
      {"/tv/42", TmdbStubs.tv_detail(%{"id" => 42, "seasons" => [%{"season_number" => 1}]})}
    ])

    series
  end

  defp divert_file do
    {:ok, file} =
      EpisodeMapping.divert(%{
        file_path: "/media/s/S02E01.mkv",
        media_dir: "/media/s",
        tmdb_id: 42,
        series_title: "Sample Show",
        claimed_season: 2,
        claimed_episode: 1,
        claimed_title: "Gamma"
      })

    file
  end

  test "Dismiss all arms on the first click and fires on the second (MC0027 tier 2)", %{conn: conn} do
    seed_show()
    divert_file()
    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    html = render_click(view, "dismiss_all", %{})
    assert html =~ "Press again to dismiss all"
    assert length(EpisodeMapping.list_awaiting()) == 1, "the first click must only arm"

    render_click(view, "dismiss_all", %{})
    assert EpisodeMapping.list_awaiting() == []
  end

  # Regression: selecting a show left Dismiss all armed, so the next click
  # dismissed every file of whatever show was now selected. Any other
  # interaction is a change of mind (MC0027).
  test "any other interaction disarms Dismiss all", %{conn: conn} do
    seed_show()
    divert_file()
    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    render_click(view, "dismiss_all", %{})
    render_click(view, "select_show", %{"tmdb" => "42"})

    html = render_click(view, "dismiss_all", %{})
    assert html =~ "Press again to dismiss all"
    assert length(EpisodeMapping.list_awaiting()) == 1, "the click after a change of mind only arms"
  end

  test "empty queue renders the explainer, not a crash", %{conn: conn} do
    {:ok, _view, html} = live(conn, "/episode-mapping")

    assert html =~ "Episode mapping"
    assert html =~ "Episode files we could not place show up here"
    assert html =~ "absolute numbering"
  end

  test "Confirm matches and Dismiss all are a toolbar of their own; the selected show says so",
       %{conn: conn} do
    seed_show()
    divert_file()
    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    assert has_element?(view, "[data-nav-zone='episode-mapping-actions'] button[phx-click='confirm']")

    assert has_element?(
             view,
             "[data-nav-zone='episode-mapping-actions'] button[phx-click='dismiss_all']"
           )

    assert has_element?(
             view,
             "[data-nav-zone='episode-mapping-list'] #episode-mapping-show-42[aria-current='true']"
           )
  end

  test "selected show renders its recommended mapping", %{conn: conn} do
    seed_show()
    divert_file()

    {:ok, view, _html} = live(conn, "/episode-mapping")
    # The show resolves off the LiveView process (ADR-044, 2026-09-29).
    html = render_async(view)

    assert html =~ "Sample Show"
    assert html =~ "1 file to map"
    assert html =~ "The name says season 2, episode 1"
    assert html =~ "The episode list has no season 2."
    # The recommended target (E3 — Gamma) appears as the selected option.
    assert html =~ "Gamma"
  end

  test "Confirm matches waits for a choice: disabled with none, enabled once a file has an episode",
       %{conn: conn} do
    seed_show()

    {:ok, file} =
      EpisodeMapping.divert(%{
        file_path: "/media/s/loose.mkv",
        media_dir: "/media/s",
        tmdb_id: 42,
        series_title: "Sample Show",
        claimed_year: 1999
      })

    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    assert has_element?(view, "button[phx-click='confirm'][disabled]")

    view
    |> element("#episode-mapping-row-#{file.id} form")
    |> render_change(%{"_target" => ["target"], "target" => "1-4"})

    assert has_element?(view, "button[phx-click='confirm']:not([disabled])")
  end

  test "confirming links the file to its canonical episode and clears the queue", %{conn: conn} do
    seed_show()
    divert_file()

    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    html = view |> element("button", "Confirm matches") |> render_click()

    assert html =~ "Linked 1 file(s)"
    assert {:ok, "/media/s/S02E01.mkv"} = Library.ExternalIds.find_present_episode("42", 1, 3)
    assert EpisodeMapping.list_awaiting() == []
  end

  test "overriding the target episode is honored on confirm", %{conn: conn} do
    seed_show()
    file = divert_file()

    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    # The picker change (a form phx-change) re-targets the file from E3 to E4.
    view
    |> element("#episode-mapping-row-#{file.id} form")
    |> render_change(%{"_target" => ["target"], "target" => "1-4"})

    view |> element("button", "Confirm matches") |> render_click()

    assert {:ok, _} = Library.ExternalIds.find_present_episode("42", 1, 4)
    assert Library.ExternalIds.find_present_episode("42", 1, 3) == :not_found
  end

  test "the second menu puts one file on several episodes; another episode starts over", %{conn: conn} do
    seed_show()
    file = divert_file()

    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    form = fn -> element(view, "#episode-mapping-row-#{file.id} form") end
    through = "#episode-mapping-row-#{file.id} select[name='through']"

    # Recommended on E3; E4 is the only one after it.
    assert has_element?(view, through <> " option[value='4']", "through E4")
    render_change(form.(), %{"_target" => ["through"], "target" => "1-3", "through" => "4"})
    assert has_element?(view, through <> " option[value='4'][selected]")

    render_change(form.(), %{"_target" => ["target"], "target" => "1-2"})
    assert has_element?(view, through <> " option[value='2'][selected]", "Only this episode")

    render_change(form.(), %{"_target" => ["target"], "target" => "1-3"})
    render_change(form.(), %{"_target" => ["through"], "target" => "1-3", "through" => "4"})
    view |> element("button", "Confirm matches") |> render_click()

    for number <- [3, 4],
        do:
          assert(
            Library.ExternalIds.find_present_episode("42", 1, number) == {:ok, "/media/s/S02E01.mkv"}
          )
  end

  test "dismiss all clears the queue without linking", %{conn: conn} do
    seed_show()
    divert_file()

    {:ok, view, _html} = live(conn, "/episode-mapping")
    render_async(view)

    view |> element("button", "Dismiss all") |> render_click()
    html = view |> element("button", "Press again to dismiss all") |> render_click()

    assert html =~ "Dismissed 1 file(s)"
    assert EpisodeMapping.list_awaiting() == []
    assert Library.ExternalIds.find_present_episode("42", 1, 3) == :not_found
  end

  describe "dismissed files" do
    test "are listed under Dismissed, and Restore puts one back in the queue", %{conn: conn} do
      seed_show()
      file = divert_file()
      {:ok, _} = EpisodeMapping.dismiss_awaiting(file)

      {:ok, view, _html} = live(conn, "/episode-mapping")
      render_async(view)
      render_async(view)

      view |> element("#episode-mapping-dismissed .disclosure-head") |> render_click()
      assert has_element?(view, "#episode-mapping-dismissed-#{file.id}")

      view |> element("#episode-mapping-dismissed-#{file.id} button", "Restore") |> render_click()
      render_async(view)

      assert [%{id: restored_id}] = EpisodeMapping.list_awaiting()
      assert restored_id == file.id
      refute has_element?(view, "#episode-mapping-dismissed")
      assert has_element?(view, "#episode-mapping-row-#{file.id}")
    end
  end
end
