defmodule MediaCentaurWeb.TitleDetailEpisodeRangeTest do
  @moduledoc """
  The title detail of a series one of whose files holds two episodes: one
  row, whose watched control acts on the item and shows it at once.
  """
  use MediaCentaurWeb.ConnCase, async: false

  import MediaCentaur.TestFactory
  import Phoenix.LiveViewTest

  setup do
    series = create_tv_series(%{name: "Two Part Show"})

    season =
      create_season(%{
        tv_series_id: series.id,
        season_number: 6,
        episode_list: [
          %{episode_number: 6, name: "The Story (1)"},
          %{episode_number: 7, name: "The Story (2)"}
        ]
      })

    sixth = create_episode(%{season_id: season.id, episode_number: 6, name: "The Story (1)"})
    item = create_range_item(sixth, 2)
    create_linked_file(%{playable_item_id: item.id, file_path: "/media/test/S06E06-E07.mkv"})

    eighth =
      create_episode(%{season_id: season.id, episode_number: 8, content_url: "/media/test/S06E08.mkv"})

    %{series: series, sixth: sixth, eighth: eighth}
  end

  defp watched_control(episode_id, label),
    do:
      ~s|button[phx-click="toggle_watched"][phx-value-container-id="#{episode_id}"][aria-label="#{label}"]|

  test "is one row, and its watched control flips it and the header without a reload",
       %{conn: conn, series: series, sixth: sixth, eighth: eighth} do
    Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.playback_events())
    {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

    if not has_element?(view, watched_control(sixth.id, "Mark watched")),
      do: view |> element(~s|[phx-click="toggle_season"]|) |> render_click()

    assert has_element?(view, ~s|[data-role="episode-row"][phx-value-id="#{sixth.id}"]|, "6–7")
    assert has_element?(view, ~s|[data-role="episode-row"][phx-value-id="#{eighth.id}"]|)
    refute has_element?(view, ~s|[data-role="missing-episode-row"]|)
    assert render(view) =~ "3 remaining"

    view |> element(watched_control(sixth.id, "Mark watched")) |> render_click()
    assert_receive {:entity_progress_updated, _event}, 1000

    assert has_element?(view, watched_control(sixth.id, "Mark unwatched"))
    assert render(view) =~ "1 remaining"

    view |> element(watched_control(sixth.id, "Mark unwatched")) |> render_click()
    assert_receive {:entity_progress_updated, _event}, 1000

    assert has_element?(view, watched_control(sixth.id, "Mark watched"))
    assert render(view) =~ "3 remaining"
  end
end
