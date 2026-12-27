defmodule MediaCentaur.Acquisition.Pursuits.LibraryReconcilerTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits.{Event, LibraryReconciler, Pursuit, Units, Watcher}

  defp insert_active_pursuit(overrides) do
    {pursuit, _target} =
      create_pursuit_with_target(Map.merge(%{recipe_type: "tmdb"}, overrides))

    pursuit
  end

  defp pursuit_events(pursuit_id) do
    Event
    |> Ecto.Query.where(pursuit_id: ^pursuit_id)
    |> Repo.all()
  end

  describe "reconcile_active/0 — TV pursuits" do
    test "satisfies an active TV pursuit whose episode is present in the library" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "777"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 2})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 5,
          name: "Sample Episode",
          content_url: "/library/Sample.Show.S02E05.mkv"
        })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 2,
          episode_number: 5
        })

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
      assert Enum.any?(pursuit_events(pursuit.id), &(&1.kind == "pursuit_satisfied"))
    end

    test "tmdb match reads the unit's identity — plan-created pursuits carry none on the parent" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "888"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      _episode =
        create_episode(%{
          season_id: season.id,
          episode_number: 4,
          name: "Sample Episode",
          content_url: "/library/Sample.Show.S01E04.mkv"
        })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "888",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 4
        })

      # CommitPlan-created pursuits carry identity only on units.
      _pursuit = force_attrs(pursuit, season_number: nil, episode_number: nil)

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
    end

    test "satisfies a pursuit whose episode sits inside another file's range" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "889"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})
      item = create_range_item(create_episode(%{season_id: season.id, episode_number: 4}), 2)

      create_linked_file(%{
        playable_item_id: item.id,
        file_path: "/library/Sample.Show.S01E04-E05.mkv"
      })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "889",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 5
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
    end

    test "leaves an active TV pursuit untouched when no matching library episode exists" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "777"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 2})

      create_episode(%{
        season_id: season.id,
        episode_number: 3,
        content_url: "/library/Sample.Show.S02E03.mkv"
      })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 2,
          episode_number: 5
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end

    test "leaves an active TV pursuit untouched when the library episode has no file (content_url nil)" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "777"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 2})

      create_episode(%{
        season_id: season.id,
        episode_number: 5,
        content_url: nil
      })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 2,
          episode_number: 5
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end
  end

  describe "reconcile_active/0 — movie pursuits" do
    test "satisfies an active movie pursuit whose movie is present in the library" do
      _movie =
        create_movie(%{
          name: "Sample Movie",
          tmdb_id: "555",
          content_url: "/library/Sample.Movie.2024.mkv"
        })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "555",
          tmdb_type: "movie",
          title: "Sample Movie"
        })

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
      assert Enum.any?(pursuit_events(pursuit.id), &(&1.kind == "pursuit_satisfied"))
    end

    test "leaves an active movie pursuit untouched when the library movie has no file" do
      _movie =
        create_movie(%{
          name: "Sample Movie",
          tmdb_id: "555",
          content_url: nil
        })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "555",
          tmdb_type: "movie",
          title: "Sample Movie"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end
  end

  describe "reconcile_active/0 — prowlarr_query pursuits" do
    test "satisfies a prowlarr_query pursuit whose downloaded file is present in the library" do
      # The grabbed release downloads to a file named after the release; the
      # pipeline imports it (TMDB-matched), so the library file basename
      # matches the pursuit's release title even though the pursuit has no
      # tmdb_id of its own.
      _movie =
        create_movie(%{
          name: "Sample Movie",
          tmdb_id: "555",
          content_url: "/library/Sample.Movie.2024.1080p.BluRay.x264-GRP.mkv"
        })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          manual_query: "Sample Movie 2024",
          title: "Sample.Movie.2024.1080p.BluRay.x264-GRP",
          status: "acquired",
          release_title: "Sample.Movie.2024.1080p.BluRay.x264-GRP"
        })

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
      assert Enum.any?(pursuit_events(pursuit.id), &(&1.kind == "pursuit_satisfied"))
    end

    test "satisfies via release name when the title bakes the container as a trailing token" do
      # Some indexers name the release with the container extension as a
      # space-separated token ("... x264-FS mkv"). The landed file's leaf is
      # extension-stripped before indexing, so the normalized release name
      # (…x264fsmkv) only matches if the leaf is *also* indexed with its
      # extension. Without that, the one-token "mkv" drift orphans the
      # pursuit (the production Sample Title Cl miss). content_path is nil
      # here — the download was gone before it could be captured — so this
      # exercises the path-less release-name safety net.
      _movie =
        create_movie(%{
          name: "Sample Movie",
          tmdb_id: "556",
          content_url: "/library/Sample.Movie.2026.1080p.DCPRip.x264-FS.mkv"
        })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          manual_query: "Sample Movie 2026",
          title: "Sample Movie 2026 1080p DCPRip x264-FS mkv",
          status: "acquired",
          release_title: "Sample Movie 2026 1080p DCPRip x264-FS mkv"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
    end

    test "leaves a prowlarr_query pursuit active when no library file matches its release" do
      _movie =
        create_movie(%{
          name: "Other Movie",
          tmdb_id: "999",
          content_url: "/library/Other.Movie.2019.720p.WEB-DL-XYZ.mkv"
        })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          manual_query: "Sample Movie 2024",
          title: "Sample.Movie.2024.1080p.BluRay.x264-GRP",
          status: "acquired",
          release_title: "Sample.Movie.2024.1080p.BluRay.x264-GRP"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end
  end

  describe "reconcile_active/0 — multi-file pack (prowlarr_query)" do
    test "satisfies a pack pursuit by matching the release-folder ancestor, not the leaf basename" do
      # A complete-series pack downloads as one torrent whose top-level
      # folder is named after the release; the pipeline imports the
      # individual episode files in place, preserving that folder as an
      # ancestor of every episode path. The pursuit carries no tmdb_id
      # (manual grab) and its content_path is the stale *incomplete*
      # download dir — but the release-folder name survives as a path
      # segment, which is the only durable binding back to the library.
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "888"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})
      base = "/srv/media/Sample.Show.S01-S03.COMPLETE.SERIES.1080p.BluRay.x265-GRP"

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        content_url:
          "#{base}/Sample.Show.S01.1080p.BluRay.x265-GRP/Sample.Show.S01E01.1080p.BluRay.x265-GRP.mkv"
      })

      create_episode(%{
        season_id: season.id,
        episode_number: 2,
        content_url:
          "#{base}/Sample.Show.S01.1080p.BluRay.x265-GRP/Sample.Show.S01E02.1080p.BluRay.x265-GRP.mkv"
      })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          manual_query: "Sample Show Complete Series",
          title: "Sample.Show.S01-S03.COMPLETE.SERIES.1080p.BluRay.x265-GRP",
          status: "acquired",
          release_title: "Sample Show S01-S03 COMPLETE SERIES 1080p BluRay x265-GRP",
          content_path: "/downloads/incomplete/Sample.Show.S01-S03.COMPLETE.SERIES.1080p.BluRay.x265-GRP"
        })

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
      assert Enum.any?(pursuit_events(pursuit.id), &(&1.kind == "pursuit_satisfied"))
    end

    test "leaves a pack pursuit active when its release folder is not present in the library" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "888"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        content_url:
          "/srv/media/Other.Show.S01.1080p.BluRay.x265-GRP/Other.Show.S01E01.1080p.BluRay.x265-GRP.mkv"
      })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          manual_query: "Sample Show Complete Series",
          title: "Sample.Show.S01-S03.COMPLETE.SERIES.1080p.BluRay.x265-GRP",
          status: "acquired",
          release_title: "Sample Show S01-S03 COMPLETE SERIES 1080p BluRay x265-GRP",
          content_path: "/downloads/incomplete/Sample.Show.S01-S03.COMPLETE.SERIES.1080p.BluRay.x265-GRP"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end
  end

  describe "reconcile_active/0 — content_path match" do
    test "satisfies via the target's content_path even when title + tmdb don't match" do
      _movie =
        create_movie(%{
          name: "Renamed Movie",
          content_url: "/library/Renamed.Movie.Different.Name.mkv"
        })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          title: "Original.Release.Name.2024-GRP",
          release_title: "Original.Release.Name.2024-GRP",
          content_path: "/library/Renamed.Movie.Different.Name.mkv"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
    end

    test "satisfies when the content_path is a directory containing the present file" do
      _movie =
        create_movie(%{
          name: "Folder Movie",
          content_url: "/downloads/Folder.Movie.2024-GRP/Folder.Movie.2024-GRP.mkv"
        })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          title: "Folder.Movie.2024-GRP",
          release_title: "no-title-match",
          content_path: "/downloads/Folder.Movie.2024-GRP"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
    end
  end

  describe "reconcile_active/0 — coverage-by-contents (episode-identity units)" do
    test "does NOT satisfy a TV episode unit from a wrong-cour pack that delivered other episodes" do
      # TMDB models the show as one long season (anime split-cour): the
      # library holds S01E01–E02 (stand-in for the first cour), imported
      # under a folder named after a "Season 01 COMPLETE" pack. A pursuit
      # wants S01E29 (the later cour, not in this pack). The pack folder is
      # an ancestor segment of the present files, so the coarse release-name
      # match would wrongly satisfy E29 with an E01 file. Coverage-by-
      # contents: an episode-identity unit may be satisfied only when its
      # OWN episode is present. (ADR-058; the Sample Title Gm bug.)
      pack = "Sample.Show.Season.01.2023-2024.COMPLETE.1080p.BluRay.x265-GRP"
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "888"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        content_url: "/srv/media/#{pack}/#{pack}/Sample.Show.S01E01.1080p.BluRay.x265-GRP.mkv"
      })

      create_episode(%{
        season_id: season.id,
        episode_number: 2,
        content_url: "/srv/media/#{pack}/#{pack}/Sample.Show.S01E02.1080p.BluRay.x265-GRP.mkv"
      })

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "888",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 29,
          status: "acquired",
          release_title: "Sample Show Season 01 2023-2024 COMPLETE 1080p BluRay x265-GRP",
          content_path: "/downloads/completed/#{pack}"
        })

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "active",
             "E29 must not be satisfied by a pack that delivered only E01–E02"
    end

    test "still satisfies a TV episode unit when its own episode is present" do
      # Guard must not over-reach: the authoritative per-episode match still
      # satisfies when the wanted episode really landed.
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "889"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      create_episode(%{
        season_id: season.id,
        episode_number: 29,
        content_url: "/srv/media/Sample.Show/Sample.Show.S01E29.1080p.WEB-DL.mkv"
      })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "889",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 29
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
    end
  end

  describe "reconcile_active/0 — scope" do
    test "leaves a prowlarr_query pursuit active when it has no matched release to look up" do
      pursuit =
        insert_active_pursuit(%{
          recipe_type: "prowlarr_query",
          tmdb_id: nil,
          tmdb_type: nil,
          title: "Some manual query",
          manual_query: "Some manual query"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end

    test "ignores terminal-state pursuits even when a library match exists" do
      _movie =
        create_movie(%{
          name: "Sample Movie",
          tmdb_id: "555",
          content_url: "/library/Sample.Movie.2024.mkv"
        })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "555",
          tmdb_type: "movie",
          title: "Sample Movie"
        })

      force_state(pursuit, "cancelled")

      assert :ok = LibraryReconciler.reconcile_active()
      assert Repo.get!(Pursuit, pursuit.id).state == "cancelled"
    end

    test "is idempotent — running twice on a satisfied pursuit is a no-op" do
      _movie =
        create_movie(%{
          name: "Sample Movie",
          tmdb_id: "555",
          content_url: "/library/Sample.Movie.2024.mkv"
        })

      pursuit =
        insert_active_pursuit(%{
          tmdb_id: "555",
          tmdb_type: "movie",
          title: "Sample Movie"
        })

      assert :ok = LibraryReconciler.reconcile_active()
      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"

      satisfied_events = Enum.filter(pursuit_events(pursuit.id), &(&1.kind == "pursuit_satisfied"))

      assert length(satisfied_events) == 1
    end
  end

  describe "reconcile_active/0 — a season pack" do
    @release "Sample.Show.S01.1080p.WEB-DL-GROUP"

    # A pack taken for episodes 1 to `count` of season 1, with one file per
    # entry of `on_disk` in its folder under a media directory, those in
    # `in_library` linked to their episodes.
    defp pack(tmp_dir, opts) do
      count = Keyword.get(opts, :count, 3)
      register_media_dir(tmp_dir)
      folder = Path.join(tmp_dir, @release)
      File.mkdir_p!(folder)

      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "4242"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      for episode <- Keyword.fetch!(opts, :on_disk) do
        File.write!(episode_path(folder, episode), "video")
      end

      for episode <- Keyword.fetch!(opts, :in_library) do
        create_episode(%{
          season_id: season.id,
          episode_number: episode,
          content_url: episode_path(folder, episode)
        })
      end

      pursuit =
        create_pursuit(%{
          tmdb_id: "4242",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1
        })

      others =
        for episode <- 2..count//1 do
          create_pursuit_unit(pursuit, %{
            season_number: 1,
            episode_number: episode,
            position: episode - 1
          })
        end

      target =
        create_covering_target(pursuit, [Units.lead(pursuit.id) | others], %{
          status: "acquired",
          release_title: @release,
          last_queue_state: Keyword.get(opts, :queue_state, "completed")
        })

      {pursuit, target}
    end

    defp episode_path(folder, episode),
      do: Path.join(folder, "Sample.Show.S01E#{String.pad_leading("#{episode}", 2, "0")}.mkv")

    defp unit_states(pursuit) do
      pursuit.id |> Units.for_pursuit() |> Map.new(&{&1.episode_number, &1.state})
    end

    defp owed_passes(pursuit) do
      import Ecto.Query

      Repo.all(
        from j in Oban.Job,
          where:
            j.worker == "MediaCentaur.Acquisition.Pursuits.Watcher" and
              j.args["pursuit_id"] == ^pursuit.id
      )
    end

    # Regression: the first file of a pack marked every episode the pack was
    # taken for landed, including one the pack did not hold.
    @tag :tmp_dir
    test "lands the episodes whose files are in the library and leaves the others waiting", %{
      tmp_dir: tmp_dir
    } do
      {pursuit, target} = pack(tmp_dir, on_disk: [1, 2, 3], in_library: [1, 2])

      assert :ok = LibraryReconciler.reconcile_active()

      assert unit_states(pursuit) == %{1 => "satisfied", 2 => "satisfied", 3 => "active"}
      assert Repo.get!(Pursuit, pursuit.id).state == "active"

      # Episode 3's file is on disk and not imported yet: no verdict.
      assert %{status: "acquired", failure_reason: nil} = Repo.reload!(target)
      assert owed_passes(pursuit) == []
    end

    @tag :tmp_dir
    test "a finished download with every file in the library has failed for the episode it lacks",
         %{tmp_dir: tmp_dir} do
      {pursuit, target} = pack(tmp_dir, on_disk: [1, 2], in_library: [1, 2])

      assert :ok = LibraryReconciler.reconcile_active()

      assert unit_states(pursuit) == %{1 => "satisfied", 2 => "satisfied", 3 => "active"}
      assert Repo.reload!(target).failure_reason == "The download finished without S01E03."
      assert [_pass] = owed_passes(pursuit)
    end

    @tag :tmp_dir
    test "the pass it owes replaces the lacking episode alone and leaves the download at the client",
         %{tmp_dir: tmp_dir} do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      MediaCentaur.DownloadClientStubs.forward_deletes_to(self())
      {pursuit, target} = pack(tmp_dir, on_disk: [1, 2], in_library: [1, 2])
      force_attrs(target, torrent_hash: "deadbeef00deadbeef00deadbeef00deadbeef00")

      assert :ok = LibraryReconciler.reconcile_active()
      assert :ok = Watcher.perform(%Oban.Job{args: %{"pursuit_id" => pursuit.id}})

      assert %{status: "failed", cancelled_reason: "download_failed"} = Repo.reload!(target)
      assert unit_states(pursuit) == %{1 => "satisfied", 2 => "satisfied", 3 => "active"}

      third = Enum.find(Units.for_pursuit(pursuit.id), &(&1.episode_number == 3))
      assert third.current_target_id != target.id
      assert Units.current_target(third).status == "seeking"

      assert Repo.get!(Pursuit, pursuit.id).state == "active"
      refute_receive {:qbit_delete, _params}, 50
    end

    @tag :tmp_dir
    test "names every episode the download lacks, once", %{tmp_dir: tmp_dir} do
      {pursuit, target} = pack(tmp_dir, count: 4, on_disk: [1], in_library: [1])

      assert :ok = LibraryReconciler.reconcile_active()
      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.reload!(target).failure_reason ==
               "The download finished without S01E02, S01E03 and S01E04."

      assert [_pass] = owed_passes(pursuit)
    end

    @tag :tmp_dir
    test "a download the client has not reported complete gets no verdict", %{tmp_dir: tmp_dir} do
      {pursuit, target} = pack(tmp_dir, on_disk: [1, 2], in_library: [1, 2], queue_state: "downloading")

      assert :ok = LibraryReconciler.reconcile_active()

      assert unit_states(pursuit)[3] == "active"
      assert Repo.reload!(target).failure_reason == nil
      assert owed_passes(pursuit) == []
    end

    @tag :tmp_dir
    test "a download with no file in the library yet gets no verdict", %{tmp_dir: tmp_dir} do
      {pursuit, target} = pack(tmp_dir, on_disk: [1, 2], in_library: [])

      assert :ok = LibraryReconciler.reconcile_active()

      assert Repo.reload!(target).failure_reason == nil
      assert owed_passes(pursuit) == []
    end
  end
end
