defmodule MediaCentaur.EpisodeMapping.RejudgeTest do
  @moduledoc """
  Links import made are judged again against the stored episode list: a
  link that does not hold up waits in the queue while the file stays
  linked, and confirming moves it.
  """
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.EpisodeMapping
  alias MediaCentaur.Library
  alias MediaCentaur.TMDB
  alias MediaCentaur.TmdbStubs

  @tmdb_id 4242

  # A 7-episode season: six 21-minute episodes and an 84-minute finale.
  defp season_payload do
    TmdbStubs.season_detail(%{
      "season_number" => 1,
      "episodes" =>
        for episode <- 1..7 do
          %{
            "episode_number" => episode,
            "name" => "Episode #{episode}",
            "runtime" => if(episode == 7, do: 84, else: 21)
          }
        end
    })
  end

  # Episodes 5 and 6 are the parts of one double-length story.
  defp parts_payload do
    Map.update!(season_payload(), "episodes", fn episodes ->
      Enum.map(episodes, fn
        %{"episode_number" => 5} = episode -> %{episode | "name" => "The Long Night (1)"}
        %{"episode_number" => 6} = episode -> %{episode | "name" => "The Long Night (2)"}
        episode -> episode
      end)
    end)
  end

  defp path(episode), do: "/media/tv/Sample Show/Sample.Show.S01E0#{episode}.1080p.WEB-DL.mkv"

  # Links one file per `{episode, duration}` to the episode its name
  # claims, as import did before it weighed evidence.
  defp link_by_name(files) do
    series = create_tv_series(%{name: "Sample Show", tmdb_id: to_string(@tmdb_id)})
    season = create_season(%{tv_series_id: series.id, season_number: 1, name: "Season 1"})
    {:ok, _season} = TMDB.Store.record_season_fetched(@tmdb_id, 1, season_payload(), nil)

    for {episode_number, duration_seconds} <- files do
      episode = create_episode(%{season_id: season.id, episode_number: episode_number, name: "Linked"})

      %{
        playable_item_id: create_playable_item_for_episode(episode).id,
        file_path: path(episode_number),
        media_dir: "/media/tv"
      }
      |> create_linked_file()
      |> describe_file(%{duration_seconds: duration_seconds})
    end

    series
  end

  # The release counts a 42-minute special as episode 1: every file is
  # numbered one later than the list. Its eighth file has no episode to
  # link to and waits in the queue.
  defp shifted_release do
    series = link_by_name([{1, 2496}] ++ for(episode <- 2..7, do: {episode, 1270}))

    {:ok, _parked} =
      EpisodeMapping.divert(%{
        file_path: path(8),
        media_dir: "/media/tv",
        tmdb_id: @tmdb_id,
        series_title: "Sample Show",
        claimed_season: 1,
        claimed_episode: 8
      })

    describe_path(path(8), "/media/tv", %{duration_seconds: 5050})
    series
  end

  defp queued_paths, do: EpisodeMapping.list_awaiting() |> Enum.map(& &1.file_path) |> Enum.sort()

  defp linked_at(series_id) do
    for file <- Library.Files.list_episode_files(tmdb_id: @tmdb_id),
        file.tv_series_id == series_id,
        into: %{},
        do: {file.file_path, file.episode_number}
  end

  describe "rejudge/1" do
    test "leaves links that hold up alone" do
      link_by_name(for(episode <- 1..6, do: {episode, 1270}) ++ [{7, 5050}])

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
      assert queued_paths() == []
    end

    test "flags one file whose length contradicts its episode, and it stays linked" do
      series = link_by_name([{1, 1270}, {2, 2700}])

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 1, cleared: 0}
      assert queued_paths() == [path(2)]
      assert linked_at(series.id)[path(2)] == 2
    end

    test "flags every file of a release numbered one later than the list" do
      shifted_release()

      assert %{flagged: 7} = EpisodeMapping.rejudge(@tmdb_id)
      assert queued_paths() == Enum.map(1..8, &path/1)
    end

    test "does not flag a link a person kept, and flags it again once restored" do
      link_by_name([{1, 1270}, {2, 2700}])
      EpisodeMapping.rejudge(@tmdb_id)

      [flagged] = EpisodeMapping.list_awaiting()
      {:ok, _kept} = EpisodeMapping.dismiss_awaiting(flagged)

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
      assert queued_paths() == []
      assert [%{file_path: kept_path}] = EpisodeMapping.list_dismissed()
      assert kept_path == path(2)

      {:ok, _restored} = EpisodeMapping.restore_awaiting(flagged.id)
      assert queued_paths() == [path(2)]
    end

    test "removes the row of a parked file that has linked since and holds up" do
      link_by_name([{1, 1270}])

      {:ok, _stale} =
        EpisodeMapping.divert(%{
          file_path: path(1),
          media_dir: "/media/tv",
          tmdb_id: @tmdb_id,
          claimed_season: 1,
          claimed_episode: 1
        })

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 1}
      assert queued_paths() == []
    end

    test "does not judge a file a person linked somewhere its name does not say" do
      series = create_tv_series(%{name: "Sample Show", tmdb_id: to_string(@tmdb_id)})
      season = create_season(%{tv_series_id: series.id, season_number: 1, name: "Season 1"})
      {:ok, _season} = TMDB.Store.record_season_fetched(@tmdb_id, 1, season_payload(), nil)
      episode = create_episode(%{season_id: season.id, episode_number: 7, name: "Finale"})

      # Named episode 2, placed on the finale by hand; 21 minutes there
      # would contradict a link the name had made.
      %{
        playable_item_id: create_playable_item_for_episode(episode).id,
        file_path: path(2),
        media_dir: "/media/tv"
      }
      |> create_linked_file()
      |> describe_file(%{duration_seconds: 1270})

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
    end
  end

  describe "a link import made, before it read ranges, for a name that states one" do
    @range_path "/media/tv/Sample Show/Sample.Show.S01E05-E06.1080p.WEB-DL.mkv"

    # Episode 4 by its name, and a file named for episodes 5 to 6 linked
    # to episode 5 alone.
    defp range_named(duration_seconds) do
      series = link_by_name([{4, 1270}])
      season = hd(Library.Seasons.list_for_tv_series(series.id))
      episode = create_episode(%{season_id: season.id, episode_number: 5, name: "Linked"})

      %{
        playable_item_id: create_playable_item_for_episode(episode).id,
        file_path: @range_path,
        media_dir: "/media/tv"
      }
      |> create_linked_file()
      |> describe_file(%{duration_seconds: duration_seconds})

      series
    end

    defp range_link do
      [link] =
        for file <- Library.Files.list_episode_files(tmdb_id: @tmdb_id),
            file.file_path == @range_path,
            do: {file.episode_number, file.episode_count}

      link
    end

    test "is re-made as the range, with what was watched" do
      series = range_named(2537)
      profile = create_profile()
      fifth = Library.Episodes.find_by_season_episode(series.id, 1, 5)
      create_watch_progress(%{profile_id: profile.id, episode_id: fifth.id, completed: true})

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}

      assert range_link() == {5, 2}
      assert queued_paths() == []

      for number <- [5, 6] do
        episode = Library.Episodes.find_by_season_episode(series.id, 1, number)

        assert {:ok, %{completed: true}} =
                 Library.ProgressRecords.fetch_for_container(profile.id, :episode, episode.id)
      end

      # Where its name puts it now: judged like any other, and it holds up.
      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
      assert range_link() == {5, 2}
    end

    test "waits for a person when its length is one episode's" do
      range_named(1270)

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 1, cleared: 0}

      assert range_link() == {5, 1}
      assert queued_paths() == [@range_path]
    end

    test "is left where a person kept it" do
      range_named(2537)

      {:ok, row} =
        EpisodeMapping.divert(%{
          file_path: @range_path,
          media_dir: "/media/tv",
          tmdb_id: @tmdb_id,
          series_title: "Sample Show",
          claimed_season: 1,
          claimed_episode: 5
        })

      {:ok, _kept} = EpisodeMapping.dismiss_awaiting(row)

      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
      assert range_link() == {5, 1}
    end
  end

  describe "confirming flagged links" do
    setup do
      TmdbStubs.setup_tmdb_client(self())

      TmdbStubs.stub_routes([
        {"/tv/#{@tmdb_id}/season/1", season_payload()},
        {"/tv/#{@tmdb_id}",
         TmdbStubs.tv_detail(%{"id" => @tmdb_id, "seasons" => [%{"season_number" => 1}]})}
      ])

      :ok
    end

    test "the recommendation moves a shifted release back by one, and the page says so" do
      series = shifted_release()
      EpisodeMapping.rejudge(@tmdb_id)

      review = EpisodeMapping.resolve_show(@tmdb_id)

      assert Enum.any?(
               review.resolution.alternatives,
               &(&1.rationale == "These 7 files are numbered one episode later than the episode list.")
             )

      assert {:ok, %{linked: 7, failed: 0}} = EpisodeMapping.confirm_recommended(review)

      assert linked_at(series.id) ==
               Map.put(Map.new(2..8, &{path(&1), &1 - 1}), path(1), 1)

      # The special keeps waiting for a person; nothing else does.
      assert queued_paths() == [path(1)]
    end

    test "watch progress and the series position follow the files a confirm moves" do
      series = shifted_release()
      profile = create_profile()

      # Watched as named: episodes 2, 3 and 4, which hold the real 1, 2 and 3.
      [_two, _three, four] =
        for number <- 2..4 do
          episode = Library.Episodes.find_by_season_episode(series.id, 1, number)
          create_watch_progress(%{profile_id: profile.id, episode_id: episode.id, completed: true})
        end

      {:ok, _position} =
        Library.SeriesWatchPositions.record_finish(
          profile.id,
          four.playable_item_id,
          ~U[2026-12-01 10:00:00Z]
        )

      EpisodeMapping.rejudge(@tmdb_id)

      assert {:ok, %{linked: 7}} =
               EpisodeMapping.confirm_recommended(EpisodeMapping.resolve_show(@tmdb_id))

      watched =
        for record <- Library.ProgressRecords.list_for_container(profile.id, :tv_series, series.id),
            record.completed,
            do:
              Repo.get!(Library.Episode, Library.ProgressRecords.progress_container_id(record)).episode_number

      assert Enum.sort(watched) == [1, 2, 3]
      assert Library.SeriesWatchPositions.get(profile.id, series.id).order_key == ["00001", "00003"]
    end

    test "an episode a move leaves with no file is removed" do
      series = link_by_name([{1, 1270}, {2, 2700}])
      EpisodeMapping.rejudge(@tmdb_id)
      review = EpisodeMapping.resolve_show(@tmdb_id)
      [flagged] = review.awaiting_files

      assert {:ok, %{linked: 1}} = EpisodeMapping.confirm(review, %{flagged.id => {1, 7, 1}})

      assert linked_at(series.id) == %{path(1) => 1, path(2) => 7}
      assert Library.Episodes.find_by_season_episode(series.id, 1, 2) == nil
    end

    test "confirming a linked file where it already is keeps it" do
      series = link_by_name([{1, 1270}, {2, 2700}])
      EpisodeMapping.rejudge(@tmdb_id)
      review = EpisodeMapping.resolve_show(@tmdb_id)
      [flagged] = review.awaiting_files

      assert review.linked == %{flagged.id => {1, 2, 1}}
      assert {:ok, %{linked: 1}} = EpisodeMapping.confirm(review, %{flagged.id => {1, 2, 1}})

      assert linked_at(series.id)[path(2)] == 2
      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
      assert queued_paths() == []
    end

    test "two files of one double episode are both moved onto its two parts, and progress is kept" do
      series = link_by_name([{4, 1270}, {5, 2537}, {6, 2544}])
      profile = create_profile()
      other = create_profile()
      {:ok, _season} = TMDB.Store.record_season_fetched(@tmdb_id, 1, parts_payload(), nil)

      for {viewer, number, completed} <- [{profile, 5, true}, {profile, 6, false}, {other, 6, true}] do
        episode = Library.Episodes.find_by_season_episode(series.id, 1, number)
        create_watch_progress(%{profile_id: viewer.id, episode_id: episode.id, completed: completed})
      end

      assert %{flagged: 2} = EpisodeMapping.rejudge(@tmdb_id)
      review = EpisodeMapping.resolve_show(@tmdb_id)

      assert Enum.map(
               review.resolution.recommended.placements,
               &{&1.season, &1.episode, &1.episode_count}
             ) ==
               [{1, 5, 2}, {1, 5, 2}]

      assert {:ok, %{linked: 2, failed: 0}} = EpisodeMapping.confirm_recommended(review)

      files = Library.Files.list_episode_files(tmdb_id: @tmdb_id)

      assert Enum.sort(Enum.map(files, &{&1.file_path, &1.episode_number, &1.episode_count})) ==
               [{path(4), 4, 1}, {path(5), 5, 2}, {path(6), 5, 2}]

      # Both parts keep their row, and each viewer their watched mark.
      for viewer <- [profile, other], number <- [5, 6] do
        episode = Library.Episodes.find_by_season_episode(series.id, 1, number)

        assert {:ok, %{completed: true}} =
                 Library.ProgressRecords.fetch_for_container(viewer.id, :episode, episode.id)
      end

      # Placed by a person now: not judged by the name again.
      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 0, cleared: 0}
      assert queued_paths() == []
    end

    test "every episode a settled file covers is taken, and a flagged range says where it is" do
      series = link_by_name([{1, 1270}])
      season = hd(Library.Seasons.list_for_tv_series(series.id))

      link_range = fn first, count, file_path, duration ->
        episode = create_episode(%{season_id: season.id, episode_number: first, name: "First"})
        {:ok, item} = Library.PlayableItems.find_or_create_for_range(episode, count)

        %{playable_item_id: item.id, file_path: file_path, media_dir: "/media/tv"}
        |> create_linked_file()
        |> describe_file(%{duration_seconds: duration})
      end

      link_range.(2, 2, "/media/tv/Sample Show/Sample.Show.S01E02-E03.1080p.mkv", 2530)
      link_range.(5, 2, "/media/tv/Sample Show/Sample.Show.S01E05-E06.1080p.mkv", 1270)

      # Two episodes' length holds up; one episode's does not.
      assert EpisodeMapping.rejudge(@tmdb_id) == %{flagged: 1, cleared: 0}
      review = EpisodeMapping.resolve_show(@tmdb_id)
      assert [flagged] = review.awaiting_files
      assert review.linked == %{flagged.id => {1, 5, 2}}
      assert %{claimed_episode: 5, claimed_last_episode: 6} = review.artifacts[flagged.id]
      assert for(%{present?: true, episode: episode} <- review.spine, do: episode) == [1, 2, 3]
    end
  end
end
