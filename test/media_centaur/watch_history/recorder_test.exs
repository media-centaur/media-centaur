defmodule MediaCentaur.WatchHistory.RecorderTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.{Topics, WatchHistory}
  alias MediaCentaur.WatchHistory.Recorder

  setup do
    # Recorder is excluded from pubsub_listeners in test env — start it manually.
    # Allow it to access the sandbox DB connection owned by this test process.
    {:ok, pid} = Recorder.start_link([])
    Ecto.Adapters.SQL.Sandbox.allow(MediaCentaur.Repo, self(), pid)
    %{recorder: pid}
  end

  describe "handle_info :entity_watch_completed" do
    test "records a WatchEvent when a movie is completed", %{recorder: recorder} do
      movie = create_movie(%{name: "Sample Movie"})

      progress =
        create_watch_progress(%{
          movie_id: movie.id,
          completed: true,
          duration_seconds: 8880.0
        })

      WatchHistory.subscribe()

      actor = build_actor()
      send(recorder, {:entity_watch_completed, progress, actor})

      # The actor is not stored; it rides on the message (ADR-082).
      assert_receive {:watch_events_created, [event], ^actor}, 2000
      assert event.title == "Sample Movie"
      assert event.entity_type == :movie
      assert event.movie_id == movie.id
      assert_in_delta event.duration_seconds, 8880.0, 0.01
      assert event.profile_id == progress.profile_id
    end

    test "records a WatchEvent when an episode is completed", %{recorder: recorder} do
      tv_series = create_tv_series(%{name: "Sample Show"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})
      episode = create_episode(%{season_id: season.id, episode_number: 4})

      progress =
        create_watch_progress(%{
          episode_id: episode.id,
          completed: true,
          duration_seconds: 3600.0
        })

      WatchHistory.subscribe()

      send(recorder, {:entity_watch_completed, progress, nil})

      assert_receive {:watch_events_created, [event], nil}, 2000
      assert event.title == "Sample Show S01E04"
      assert event.entity_type == :episode
      assert event.episode_id == episode.id
    end

    test "a file covering a range records each covered episode, in order, in one message",
         %{recorder: recorder} do
      series = create_tv_series(%{name: "Sample Show"})
      season = create_season(%{tv_series_id: series.id, season_number: 1})
      first = create_episode(%{season_id: season.id, episode_number: 4, name: "Fourth"})
      create_range_item(first, 3)

      progress =
        create_watch_progress(%{
          episode_id: first.id,
          completed: true,
          duration_seconds: 5400.0
        })

      WatchHistory.subscribe()
      send(recorder, {:entity_watch_completed, progress, nil})

      assert_receive {:watch_events_created, events, nil}, 2000

      assert Enum.map(events, & &1.title) == [
               "Sample Show S01E04 — Fourth",
               "Sample Show S01E05",
               "Sample Show S01E06"
             ]

      # The three share the file's length, so the hours stay the hours watched.
      assert Enum.map(events, & &1.duration_seconds) == [1800.0, 1800.0, 1800.0]
      assert WatchHistory.stats(progress.profile_id).total_seconds == 5400.0

      # Newest first: the last episode of the file is on top.
      assert Enum.map(WatchHistory.list_events(progress.profile_id), & &1.id) ==
               events |> Enum.reverse() |> Enum.map(& &1.id)

      assert Enum.map(WatchHistory.recent_events(:all), & &1.id) ==
               events |> Enum.reverse() |> Enum.map(& &1.id)

      assert progress.profile_id |> WatchHistory.rewatch_count_map(:episode) |> Map.values() == [1, 1, 1]
      refute_receive {:watch_events_created, _events, _actor}, 50
    end

    test "records a WatchEvent when a video object is completed", %{recorder: recorder} do
      video_object = create_video_object(%{name: "Extra Feature Reel"})

      progress =
        create_watch_progress(%{
          video_object_id: video_object.id,
          completed: true,
          duration_seconds: 1800.0
        })

      WatchHistory.subscribe()

      send(recorder, {:entity_watch_completed, progress, nil})

      assert_receive {:watch_events_created, [event], nil}, 2000
      assert event.title == "Extra Feature Reel"
      assert event.entity_type == :video_object
      assert event.video_object_id == video_object.id
    end
  end

  describe "ignores unrelated playback events" do
    test "does not record on :entity_progress_updated even with completed record",
         %{recorder: _recorder} do
      # Regression test for the duplicate-event bug: before the fix, Recorder
      # subscribed to playback_events and matched on every progress tick that
      # carried a completed record, inserting one WatchEvent per ~10s tick.
      movie = create_movie(%{name: "Sample Movie Thirteen"})

      progress =
        create_watch_progress(%{
          movie_id: movie.id,
          completed: true,
          duration_seconds: 9000.0
        })

      WatchHistory.subscribe()

      Phoenix.PubSub.broadcast(
        MediaCentaur.PubSub,
        Topics.playback_events(),
        {:entity_progress_updated,
         %{
           entity_id: movie.id,
           changed_records: [progress],
           title_progress: nil,
           last_activity_at: DateTime.utc_now()
         }}
      )

      refute_receive {:watch_events_created, _events, _actor}, 500
      assert WatchHistory.list_events(progress.profile_id) == []
    end
  end
end
