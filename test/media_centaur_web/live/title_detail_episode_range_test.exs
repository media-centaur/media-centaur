defmodule MediaCentaurWeb.TitleDetailEpisodeRangeTest do
  @moduledoc """
  The title detail of a series one of whose files holds two episodes: a row
  for each, and either's watched control marks both at once.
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

    seventh =
      MediaCentaur.Repo.get_by!(MediaCentaur.Library.Episode, season_id: season.id, episode_number: 7)

    eighth =
      create_episode(%{season_id: season.id, episode_number: 8, content_url: "/media/test/S06E08.mkv"})

    %{series: series, sixth: sixth, seventh: seventh, eighth: eighth}
  end

  defp watched_control(episode_id, label),
    do:
      ~s|button[phx-click="toggle_watched"][phx-value-container-id="#{episode_id}"][aria-label="#{label}"]|

  test "either row's watched control flips both and the header without a reload",
       %{conn: conn, series: series, sixth: sixth, seventh: seventh, eighth: eighth} do
    Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.playback_events())
    {:ok, view, _html} = live_async!(conn, ~p"/library?entity=#{series.id}")

    if not has_element?(view, watched_control(sixth.id, "Mark watched")),
      do: view |> element(~s|[phx-click="toggle_season"]|) |> render_click()

    for episode <- [sixth, seventh, eighth],
        do: assert(has_element?(view, ~s|[data-role="episode-row"][phx-value-id="#{episode.id}"]|))

    refute has_element?(view, ~s|[data-role="missing-episode-row"]|)
    assert render(view) =~ "3 remaining"

    view |> element(watched_control(seventh.id, "Mark watched")) |> render_click()
    assert_receive {:entity_progress_updated, _event}, 1000

    assert has_element?(view, watched_control(sixth.id, "Mark unwatched"))
    assert has_element?(view, watched_control(seventh.id, "Mark unwatched"))
    assert render(view) =~ "1 remaining"

    view |> element(watched_control(sixth.id, "Mark unwatched")) |> render_click()
    assert_receive {:entity_progress_updated, _event}, 1000

    assert has_element?(view, watched_control(sixth.id, "Mark watched"))
    assert has_element?(view, watched_control(seventh.id, "Mark watched"))
    assert render(view) =~ "3 remaining"
  end
end
