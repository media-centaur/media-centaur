defmodule MediaCentaurWeb.ViewModel.SeriesDetailTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Library.TitleProgress
  alias MediaCentaurWeb.ViewModel.EpisodeRow
  alias MediaCentaurWeb.ViewModel.SeasonView
  alias MediaCentaurWeb.ViewModel.SeriesDetail

  # Post-Phase-7 no-op (legacy hook from the library-presence-unification campaign).
  defp record_present(_file), do: :ok

  describe "build/3 — pure composition" do
    test "no releases: items mirror library episodes with gap-fill" do
      season = season_with_episodes(1, 5, [1, 2, 3, 5])
      tv = build_tv_series(%{seasons: [season]})

      view_model =
        SeriesDetail.build(
          %{
            entity: tv,
            progress_records: []
          },
          [],
          nil
        )

      assert [%SeasonView{kind: :library, season_number: 1, items: items}] = view_model.seasons
      assert length(items) == 5

      assert [
               %EpisodeRow.Library{},
               %EpisodeRow.Library{},
               %EpisodeRow.Library{},
               %EpisodeRow.Missing{episode_number: 4},
               %EpisodeRow.Library{}
             ] = items
    end

    test "release matching a Missing slot replaces it with Upcoming" do
      season = season_with_episodes(1, 5, [1, 2, 3])
      tv = build_tv_series(%{seasons: [season]})

      releases = [
        release_map(%{season_number: 1, episode_number: 4, released: false, title: "The Gap"}),
        release_map(%{season_number: 1, episode_number: 5, released: false, title: "The End"})
      ]

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          releases,
          nil
        )

      [%SeasonView{items: items}] = view_model.seasons

      assert [
               %EpisodeRow.Library{episode: %{episode_number: 1}},
               %EpisodeRow.Library{episode: %{episode_number: 2}},
               %EpisodeRow.Library{episode: %{episode_number: 3}},
               %EpisodeRow.Upcoming{episode_number: 4, title: "The Gap"},
               %EpisodeRow.Upcoming{episode_number: 5, title: "The End"}
             ] = items
    end

    test "release beyond the episode list extends the items list" do
      season = season_with_episodes(1, 3, [1, 2, 3])
      tv = build_tv_series(%{seasons: [season]})

      releases = [
        release_map(%{season_number: 1, episode_number: 4, released: false}),
        release_map(%{season_number: 1, episode_number: 5, released: false})
      ]

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          releases,
          nil
        )

      [%SeasonView{items: items, total_count: total}] = view_model.seasons
      assert length(items) == 5
      # total_count tracks library size; the extra upcoming rows past
      # episode-list entries do not inflate watched-against-X copy.
      assert total == 3

      assert [
               _,
               _,
               _,
               %EpisodeRow.Upcoming{episode_number: 4},
               %EpisodeRow.Upcoming{episode_number: 5}
             ] =
               items
    end

    test "an episode numbered far above the TMDB count gets its own row, with no placeholders between" do
      # A misparsed filename (E1080) must not gap-fill a thousand rows.
      season = season_with_episodes(1, 3, [1, 2, 1080])
      tv = build_tv_series(%{seasons: [season]})

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: []}, [], nil)

      [%SeasonView{items: items}] = view_model.seasons

      assert [
               %EpisodeRow.Library{episode: %{episode_number: 1}},
               %EpisodeRow.Library{episode: %{episode_number: 2}},
               %EpisodeRow.Missing{episode_number: 3},
               %EpisodeRow.Library{episode: %{episode_number: 1080}}
             ] = items
    end

    test "a release numbered far above the TMDB count gets its own row, with no placeholders between" do
      season = season_with_episodes(1, 3, [1, 2, 3])
      tv = build_tv_series(%{seasons: [season]})

      releases = [
        release_map(%{season_number: 1, episode_number: 4, released: false}),
        release_map(%{season_number: 1, episode_number: 9, released: false})
      ]

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: []}, releases, nil)

      [%SeasonView{items: items}] = view_model.seasons

      assert [
               %EpisodeRow.Library{},
               %EpisodeRow.Library{},
               %EpisodeRow.Library{},
               %EpisodeRow.Upcoming{episode_number: 4},
               %EpisodeRow.Upcoming{episode_number: 9}
             ] = items
    end

    # Changed 2026-09-13. A numbering gap in the library used to be
    # enough to draw a Missing row; it no longer is. Only the season's
    # episode list says an episode exists, and an empty list means the
    # season has never been refreshed — not that episode 2 is absent.
    # Inferring existence from a gap is the same heuristic the Status
    # tile used and that this change deleted.
    test "with an empty episode list, a numbering gap draws no Missing row" do
      season = build_season(%{season_number: 1, episode_list: [], episodes: build_episodes([1, 3])})
      tv = build_tv_series(%{seasons: [season]})

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: []}, [], nil)

      [%SeasonView{items: items}] = view_model.seasons

      assert [
               %EpisodeRow.Library{episode: %{episode_number: 1}},
               %EpisodeRow.Library{episode: %{episode_number: 3}}
             ] = items
    end

    test "release in a season not in library becomes a future-season bucket" do
      season1 = season_with_episodes(1, 3, [1, 2, 3])
      tv = build_tv_series(%{seasons: [season1]})

      releases = [
        release_map(%{season_number: 2, episode_number: 1, released: false, title: "S2 Premiere"}),
        release_map(%{season_number: 2, episode_number: 2, released: false})
      ]

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          releases,
          nil
        )

      assert [
               %SeasonView{kind: :library, season_number: 1},
               %SeasonView{kind: :future, season_number: 2, items: future_items, watched_count: nil}
             ] = view_model.seasons

      assert length(future_items) == 2
      assert Enum.all?(future_items, &match?(%EpisodeRow.Upcoming{}, &1))
    end

    test "future-season items are sorted by episode_number regardless of input order" do
      tv = build_tv_series(%{seasons: []})

      releases = [
        release_map(%{season_number: 2, episode_number: 3}),
        release_map(%{season_number: 2, episode_number: 1}),
        release_map(%{season_number: 2, episode_number: 2})
      ]

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: []}, releases, nil)

      [%SeasonView{items: items}] = view_model.seasons
      assert Enum.map(items, & &1.episode_number) == [1, 2, 3]
    end

    test "an aired release with no file is Missing, carrying the calendar's title and date" do
      tv = build_tv_series(%{seasons: []})

      releases = [
        release_map(%{
          season_number: 1,
          episode_number: 1,
          released: true,
          in_library: false,
          title: "First Sample",
          air_date: ~D[2026-04-01]
        })
      ]

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: []}, releases, nil)

      [%SeasonView{items: [item]}] = view_model.seasons

      assert %EpisodeRow.Missing{
               episode_number: 1,
               title: "First Sample",
               air_date: ~D[2026-04-01]
             } = item
    end

    test "a claimed aired episode is InFlight, not Missing" do
      season =
        build_season(%{
          season_number: 1,
          episode_list: past_episode_list(2),
          episodes: build_episodes([1])
        })

      tv = build_tv_series(%{seasons: [season]})
      claimed = MapSet.new([{1, 2}])

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          [],
          nil,
          claimed
        )

      [%SeasonView{items: items}] = view_model.seasons

      assert [%EpisodeRow.Library{}, %EpisodeRow.InFlight{episode_number: 2}] = items
    end

    test "a claimed aired release is InFlight too" do
      tv = build_tv_series(%{seasons: []})

      releases = [
        release_map(%{
          season_number: 1,
          episode_number: 1,
          released: true,
          in_library: false,
          air_date: ~D[2020-01-01]
        })
      ]

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          releases,
          nil,
          MapSet.new([{1, 1}])
        )

      [%SeasonView{items: [item]}] = view_model.seasons

      assert %EpisodeRow.InFlight{episode_number: 1} = item
    end

    test "the claim never touches an unaired episode" do
      future = Date.add(Date.utc_today(), 30)

      season =
        build_season(%{
          season_number: 1,
          episode_list: [%{episode_number: 1, name: "Later", air_date: future}],
          episodes: []
        })

      tv = build_tv_series(%{seasons: [season]})

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          [],
          nil,
          MapSet.new([{1, 1}])
        )

      [%SeasonView{items: [item]}] = view_model.seasons

      assert %EpisodeRow.Upcoming{episode_number: 1} = item
    end

    test "an unaired release is still Upcoming" do
      future = Date.add(Date.utc_today(), 30)
      tv = build_tv_series(%{seasons: []})

      releases = [
        release_map(%{
          season_number: 1,
          episode_number: 1,
          released: false,
          in_library: false,
          title: "The Finale",
          air_date: future
        })
      ]

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: []}, releases, nil)

      [%SeasonView{items: [item]}] = view_model.seasons

      assert %EpisodeRow.Upcoming{episode_number: 1, title: "The Finale", air_date: ^future} = item
    end

    test "watched_count and total_count reflect library state, not releases" do
      [ep1, ep2, ep3] = build_episodes([1, 2, 3])

      season =
        build_season(%{season_number: 1, episode_list: past_episode_list(3), episodes: [ep1, ep2, ep3]})

      tv = build_tv_series(%{seasons: [season]})

      progress_records = [
        build_progress(%{episode_id: ep1.id, completed: true}),
        build_progress(%{episode_id: ep2.id, completed: false, position_seconds: 100.0})
      ]

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: progress_records},
          [],
          nil
        )

      [%SeasonView{watched_count: watched, total_count: total}] = view_model.seasons
      assert watched == 1
      assert total == 3
    end

    test "is_resume_target marks the library item the title progress names as next" do
      [ep1, ep2] = build_episodes([1, 2])

      season =
        build_season(%{season_number: 1, episode_list: past_episode_list(2), episodes: [ep1, ep2]})

      tv = build_tv_series(%{seasons: [season]})

      title_progress = %TitleProgress{
        state: :in_progress,
        next: %{item_id: ep2.id, offset_seconds: 600.0, duration_seconds: 1300.0},
        before_next: 1,
        total: 2
      }

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          [],
          title_progress
        )

      assert view_model.title_progress == title_progress

      [%SeasonView{items: [item1, item2]}] = view_model.seasons
      assert %EpisodeRow.Library{is_resume_target: false} = item1
      assert %EpisodeRow.Library{is_resume_target: true} = item2
    end

    test "a complete title has no next item, so no row is the resume target" do
      [ep1, ep2] = build_episodes([1, 2])

      season =
        build_season(%{season_number: 1, episode_list: past_episode_list(2), episodes: [ep1, ep2]})

      tv = build_tv_series(%{seasons: [season]})
      complete = %TitleProgress{state: :complete, next: nil, before_next: 2, total: 2}

      view_model = SeriesDetail.build(%{entity: tv, progress_records: []}, [], complete)

      [%SeasonView{items: items}] = view_model.seasons
      refute Enum.any?(items, & &1.is_resume_target)
    end

    test "a rewatch: every episode is marked and the next one of the pass is the resume target" do
      [ep1, ep2, ep3] = build_episodes([1, 2, 3])

      season =
        build_season(%{season_number: 1, episode_list: past_episode_list(3), episodes: [ep1, ep2, ep3]})

      tv = build_tv_series(%{seasons: [season]})

      records =
        for episode <- [ep1, ep2, ep3], do: build_progress(%{episode_id: episode.id, completed: true})

      title_progress = %TitleProgress{
        state: :in_progress,
        next: %{item_id: ep2.id, offset_seconds: 0.0, duration_seconds: 1300.0},
        before_next: 1,
        total: 3
      }

      view_model =
        SeriesDetail.build(%{entity: tv, progress_records: records}, [], title_progress)

      assert [%SeasonView{watched_count: 3, items: [first, second, third]}] = view_model.seasons
      assert Enum.all?([first, second, third], & &1.progress.completed)

      assert [first.is_resume_target, second.is_resume_target, third.is_resume_target] == [
               false,
               true,
               false
             ]
    end

    test "each library row carries its own progress record" do
      [ep1, ep2, ep3] = build_episodes([1, 2, 3])

      season =
        build_season(%{season_number: 1, episode_list: past_episode_list(3), episodes: [ep1, ep2, ep3]})

      tv = build_tv_series(%{seasons: [season]})

      progress_records = [
        build_progress(%{episode_id: ep1.id, completed: true}),
        build_progress(%{
          episode_id: ep2.id,
          completed: false,
          position_seconds: 250.0,
          duration_seconds: 1500.0
        })
      ]

      view_model =
        SeriesDetail.build(
          %{entity: tv, progress_records: progress_records},
          [],
          nil
        )

      [%SeasonView{items: [item1, item2, item3]}] = view_model.seasons
      assert %EpisodeRow.Library{progress: %{completed: true}} = item1
      assert %EpisodeRow.Library{progress: %{completed: false, position_seconds: 250.0}} = item2
      assert %EpisodeRow.Library{progress: nil} = item3
    end

    test "each episode of a shared file is a row of its own, all on the one item and its progress" do
      %{entity: tv, sixth: sixth, seventh: seventh, eighth: eighth} = two_part_series()

      records =
        for id <- [sixth.id, seventh.id],
            do: build_progress(%{episode_id: id, completed: true, position_seconds: 0.0})

      %{seasons: [season]} = SeriesDetail.build(%{entity: tv, progress_records: records}, [], nil)

      assert [
               %EpisodeRow.Library{episode: %{episode_number: 6}, playable_item: shared} = first,
               %EpisodeRow.Library{episode: %{episode_number: 7}, playable_item: shared} = second,
               %EpisodeRow.Library{episode: %{episode_number: 8}, playable_item: %{episode_count: 1}},
               %EpisodeRow.Missing{episode_number: 9}
             ] = season.items

      assert shared.episode_ids == [sixth.id, seventh.id]
      assert first.progress.completed
      assert second.progress.completed
      assert season.watched_count == 2
      assert season.total_count == 4

      next = %TitleProgress{
        state: :in_progress,
        next: %{item_id: eighth.id, offset_seconds: 0.0, duration_seconds: nil},
        before_next: 2,
        total: 3
      }

      %{seasons: [season]} = SeriesDetail.build(%{entity: tv, progress_records: records}, [], next)

      assert [false, false, true] =
               for(%EpisodeRow.Library{} = row <- season.items, do: row.is_resume_target)
    end

    test "a shared file being next marks its first episode's row only" do
      %{entity: tv, sixth: sixth} = two_part_series()

      next = %TitleProgress{
        state: :in_progress,
        next: %{item_id: sixth.id, offset_seconds: 0.0, duration_seconds: nil},
        before_next: 0,
        total: 3
      }

      %{seasons: [season]} = SeriesDetail.build(%{entity: tv, progress_records: []}, [], next)

      assert [true, false, false] =
               for(%EpisodeRow.Library{} = row <- season.items, do: row.is_resume_target)
    end

    test "a covered episode the library has no record of is never offered as missing" do
      %{entity: tv, seventh: seventh} = two_part_series()

      # The library row of the covered episode is not there yet; the range
      # still says the episode is covered.
      [season] = tv.seasons
      episodes = Enum.reject(season.episodes, &(&1.id == seventh.id))
      tv = %{tv | seasons: [%{season | episodes: episodes}]}

      %{seasons: [season]} =
        SeriesDetail.build(
          %{entity: tv, progress_records: []},
          [release_map(%{season_number: 6, episode_number: 7, air_date: ~D[2020-01-01]})],
          nil
        )

      assert [6, 8, 9] =
               Enum.map(season.items, fn
                 %EpisodeRow.Library{episode: episode} -> episode.episode_number
                 row -> row.episode_number
               end)
    end

    test "season with no episodes and an empty episode list produces empty items" do
      season = build_season(%{season_number: 1, episode_list: past_episode_list(0), episodes: []})
      tv = build_tv_series(%{seasons: [season]})

      view_model = SeriesDetail.build(%{entity: tv, progress_records: []}, [], nil)

      [%SeasonView{items: []}] = view_model.seasons
    end
  end

  describe "compose/1 — DB-backed assembly" do
    test "returns :not_found when entity_id matches no library record" do
      assert :not_found == SeriesDetail.compose(owner_profile_id(), Ecto.UUID.generate())
    end

    test "returns :not_found for non-TV entities" do
      # `compose/1` no longer differentiates "exists but wrong type"
      # from "doesn't exist at all" — both return `:not_found` and the
      # caller (`EntityModal.load_entry_and_expand/1`) falls through to
      # `Library.ModalEntry.load/1` which handles non-TV opens. The
      # previous `{:error, :wrong_type}` branch existed only because
      # the older path went through `TypeResolver.resolve_container/2`
      # (4 `Repo.get` probes) — that probe was waste; callers acted
      # identically on either return.
      movie = create_standalone_movie()
      record_present(create_linked_file(%{movie_id: movie.id}))

      assert :not_found = SeriesDetail.compose(owner_profile_id(), movie.id)
    end

    test "tv_series with no Item: seasons mirror library; no future seasons" do
      tv = create_tv_series_with_one_episode("Sample Series")

      assert {:ok, view_model} = SeriesDetail.compose(owner_profile_id(), tv.id)
      assert [%SeasonView{kind: :library, items: items}] = view_model.seasons
      assert Enum.all?(items, &match?(%EpisodeRow.Library{}, &1))
    end

    test "tv_series with tracked Item and future-season releases produces a future bucket" do
      tv = create_tv_series_with_one_episode("Tracked Series", tmdb_id: "424242")

      item =
        create_tracking_item(%{
          tmdb_id: 424_242,
          name: "Tracked Series",
          library_container_type: :tv_series,
          library_container_id: tv.id
        })

      create_tracking_release(%{
        item_id: item.id,
        air_date: Date.add(Date.utc_today(), 7),
        season_number: 2,
        episode_number: 1,
        released: false
      })

      assert {:ok, view_model} = SeriesDetail.compose(owner_profile_id(), tv.id)

      assert [
               %SeasonView{kind: :library, season_number: 1},
               %SeasonView{kind: :future, season_number: 2, items: [item]}
             ] = view_model.seasons

      assert %EpisodeRow.Upcoming{episode_number: 1} = item
    end
  end

  describe "compose/2 over an item covering two episodes" do
    test "reads a row for each from the projection, both present and on the one item" do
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

      assert {:ok, view_model} = SeriesDetail.compose(owner_profile_id(), series.id)

      assert [%SeasonView{items: [first, second], total_count: 2}] = view_model.seasons
      assert first.episode.id == sixth.id
      assert %{episode_number: 7, name: "The Story (2)"} = seventh = second.episode
      assert first.playable_item == second.playable_item
      assert first.playable_item.episode_ids == [sixth.id, seventh.id]
      assert seventh.content_url == "/media/test/S06E06-E07.mkv"
      assert seventh.range_first_episode_id == sixth.id
    end
  end

  # --- Test helpers ---

  # Season 6 of a series: one item covers episodes 6 and 7, episode 8 has
  # its own file, and episode 9 aired without one.
  defp two_part_series do
    sixth = build_episode(%{episode_number: 6, name: "The Story (1)", content_url: "/s06e06-e07.mkv"})
    range = %{range_first_episode_id: sixth.id, range_episode_count: 2}
    sixth = struct!(sixth, range)

    seventh =
      %{episode_number: 7, name: "The Story (2)", content_url: "/s06e06-e07.mkv"}
      |> Map.merge(range)
      |> build_episode()

    eighth = build_episode(%{episode_number: 8, name: "Eight", content_url: "/s06e08.mkv"})

    episode_list =
      for number <- 6..9, do: %{episode_number: number, name: "Listed", air_date: ~D[2020-01-01]}

    season =
      build_season(%{
        season_number: 6,
        episodes: [sixth, seventh, eighth],
        episode_list: episode_list
      })

    %{entity: build_tv_series(%{seasons: [season]}), sixth: sixth, seventh: seventh, eighth: eighth}
  end

  # A season TMDB says has `total` episodes, of which `present_numbers`
  # have files. Every listed episode is dated in the past, so an absent
  # one is Missing rather than Upcoming.
  defp season_with_episodes(season_number, total, present_numbers) do
    build_season(%{
      season_number: season_number,
      episode_list: past_episode_list(total),
      episodes: build_episodes(present_numbers)
    })
  end

  # Plain maps: `build_season/1` puts them straight on the struct and the
  # DB-backed helpers cast them through `Season.create_changeset/1`. The
  # composer reads both shapes the same way.
  defp past_episode_list(total) do
    for n <- 1..total//1 do
      %{
        episode_number: n,
        name: "Episode " <> Integer.to_string(n),
        air_date: Date.add(Date.utc_today(), -100 + n)
      }
    end
  end

  defp build_episodes(numbers) do
    Enum.map(numbers, fn n -> build_episode(%{episode_number: n, name: "Episode #{n}"}) end)
  end

  defp release_map(overrides) do
    Map.merge(
      %{
        season_number: 1,
        episode_number: 1,
        air_date: Date.add(Date.utc_today(), 7),
        title: "Untitled",
        released: false,
        in_library: false
      },
      overrides
    )
  end

  defp create_tv_series_with_one_episode(name, opts \\ []) do
    tv = create_tv_series(%{name: name})

    if tmdb_id = Keyword.get(opts, :tmdb_id) do
      create_external_id(%{tv_series_id: tv.id, source: "tmdb", external_id: tmdb_id})
    end

    season = create_season(%{tv_series_id: tv.id, season_number: 1, episode_list: past_episode_list(1)})

    episode =
      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        name: "Pilot",
        content_url: "/media/test/#{tv.id}-s01e01.mkv"
      })

    # Library Schema v2 Phase 2 Task B: WatchedFile attaches to an
    # Episode-level PlayableItem, not the TVSeries directly.
    playable_item = create_playable_item_for_episode(episode)

    record_present(
      create_linked_file(%{
        playable_item_id: playable_item.id,
        file_path: episode.content_url
      })
    )

    tv
  end
end
