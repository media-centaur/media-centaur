defmodule MediaCentaur.Acquisition.Jobs.RunPlanTest do
  use MediaCentaur.DataCase, async: false
  use Oban.Testing, repo: MediaCentaur.Repo, engine: Oban.Engines.Lite

  # Every plan carries one `TMDB.TitleIdentity` — see `Plans.create_plan/2`.
  defp tv_identity do
    MediaCentaur.TMDB.TitleIdentity.new(%{
      tmdb_type: :tv,
      tmdb_id: "246810",
      title: "Sample Show"
    })
  end

  alias MediaCentaur.Acquisition.ViewModels.PlanBoard
  alias MediaCentaur.Acquisition.TitleDownloadParams
  alias MediaCentaur.ReleaseTracking
  alias MediaCentaur.Acquisition.PlanEvents
  alias MediaCentaur.Acquisition.Jobs.RunPlan
  alias MediaCentaur.Acquisition.Plans
  alias MediaCentaur.Acquisition.Targeting
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.ProwlarrStubs

  setup do
    Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

    # Configured *and* tested green: the worker holds a plan when Prowlarr
    # is unconfigured, so a half-configured fixture would snooze every test.
    :ok = ProwlarrStubs.mark_ready!()

    :ok
  end

  defp selection do
    store_selection(%Targeting.Selection{
      tmdb_id: "246810",
      title: "Sample Show",
      tracked?: false,
      seasons: [
        %Targeting.Season{
          season_number: 1,
          episodes:
            for episode <- 1..3 do
              %Targeting.Episode{
                season_number: 1,
                episode_number: episode,
                label: "Episode #{episode}",
                aired?: true,
                in_library?: false
              }
            end
        },
        %Targeting.Season{
          season_number: 2,
          episodes: [
            %Targeting.Episode{
              season_number: 2,
              episode_number: 1,
              label: "Return",
              aired?: true,
              in_library?: false
            }
          ]
        }
      ]
    })
  end

  # Two seasons of ten aired episodes: wide enough that one season is
  # half the show (the series pack never fits a one-season want) and one
  # episode is a twentieth of it.
  defp wide_selection do
    store_selection(%Targeting.Selection{
      tmdb_id: "246810",
      title: "Sample Show",
      tracked?: false,
      seasons:
        for season <- 1..2 do
          %Targeting.Season{
            season_number: season,
            episodes:
              for episode <- 1..10 do
                %Targeting.Episode{
                  season_number: season,
                  episode_number: episode,
                  label: "Episode #{episode}",
                  aired?: true,
                  in_library?: false
                }
              end
          }
        end
    })
  end

  defp release(title, guid, attrs) do
    Map.merge(
      %{
        "title" => title,
        "guid" => guid,
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "seeders" => Map.get(attrs, :seeders, 10)
      },
      Map.new(Map.delete(attrs, :seeders), fn {key, value} -> {to_string(key), value} end)
    )
  end

  # Serves results_by_query and reports every live GET search back to
  # the test process — the search-order assertions read the mailbox.
  defp stub_recording_searches(results_by_query) do
    test_pid = self()

    Req.Test.stub(:prowlarr, fn conn ->
      case {conn.method, conn.request_path} do
        # IndexerHealth snapshot (UIDR-016): an empty roster classifies as
        # :unconfigured — not blind — so corpus recording behaves as before.
        {"GET", "/api/v1/indexer"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/indexerstatus"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/search"} ->
          %{"query" => query} = URI.decode_query(conn.query_string)
          send(test_pid, {:searched, query})
          Req.Test.json(conn, Map.get(results_by_query, query, []))

        {"POST", "/api/v1/search"} ->
          Req.Test.json(conn, %{"approved" => true})

        _other ->
          Req.Test.json(conn, %{})
      end
    end)
  end

  defp run_plan_job(plan_id) do
    Oban.Testing.perform_job(RunPlan, %{"plan_id" => plan_id},
      repo: MediaCentaur.Repo,
      engine: Oban.Engines.Lite
    )
  end

  # Regression: RunPlan was unique on plan_id for 60 s in states that
  # include `completed`, so a replan soon after the plan solved — a person
  # excluding a release on the board — inserted nothing and left the plan
  # planning with no job behind it (ADR-077, rule 6).
  # Regression: create inserted RunPlan after the plan's transaction
  # committed, and replan updated then inserted with no transaction — a
  # crash in between left the plan planning with no run behind it.
  describe "the solve commits with the plan (ADR-077, rule 1)" do
    test "creating a plan inserts its RunPlan inside the plan's transaction" do
      {{:ok, _plan}, inserts} =
        MediaCentaur.JobRuns.capture_inserts(fn -> Plans.create_series_plan(selection(), [{1, 1}]) end)

      assert [%{in_transaction?: true}] = Enum.filter(inserts, &(&1.worker == inspect(RunPlan)))
    end

    test "a replan inserts its RunPlan inside the replan's transaction" do
      stub_recording_searches(%{})
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, ready} = Plans.fetch(plan.id)

      {{:ok, _planning}, inserts} = MediaCentaur.JobRuns.capture_inserts(fn -> Plans.replan(ready) end)

      assert [%{in_transaction?: true}] = Enum.filter(inserts, &(&1.worker == inspect(RunPlan)))
    end
  end

  describe "one waiting run per plan" do
    test "a replan right after a finished run enqueues a new run" do
      stub_recording_searches(%{})
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, ready} = Plans.fetch(plan.id)
      assert ready.status == "ready"

      {:ok, _planning} = Plans.replan(ready)

      assert_enqueued(worker: RunPlan, args: %{"plan_id" => plan.id}, state: "available")
    end

    test "a second replan while one waits collapses into the waiting run" do
      stub_recording_searches(%{})
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, ready} = Plans.fetch(plan.id)

      {:ok, planning} = Plans.replan(ready)
      {:ok, _planning} = Plans.replan(planning)

      assert [_one] = all_enqueued(worker: RunPlan, args: %{"plan_id" => plan.id}, state: "available")
    end
  end

  describe "held work — a known-down Prowlarr is not searched" do
    test "the plan stays planning, nothing is searched, and the job snoozes at the probe cadence" do
      stub_recording_searches(%{})
      {:changed, _state} = IntegrationAvailability.report(:prowlarr, {:down, :unreachable})

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      refute_received {:searched, _query}
      assert {:ok, %{status: "planning"}} = Plans.fetch(plan.id)
      assert {:snooze, 60} = run_plan_job(plan.id)
    end

    test "an unconfigured Prowlarr waits an hour rather than at the probe cadence" do
      stub_recording_searches(%{})
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      :ok = ProwlarrStubs.mark_unconfigured!()

      assert {:snooze, 3600} = run_plan_job(plan.id)
    end

    test "Downloads off waits the same way, and the plan is kept (ADR-081)" do
      stub_recording_searches(%{})
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      MediaCentaur.Features.set(:acquisition, false)

      assert {:snooze, 3600} = run_plan_job(plan.id)
      assert {:ok, %{}} = Plans.fetch(plan.id)
    end
  end

  describe "residual-driven search" do
    test "an acceptable complete-series pack stops the search at the series scope" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S01-02.COMPLETE.1080p.WEB-DL", "series-pack", %{seeders: 20})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}, {1, 3}, {2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "found"))
      assert Enum.all?(units, &(&1.assigned_guid == "series-pack"))

      assert_received {:searched, "Sample Show"}
      refute_received {:searched, "Sample Show Season 1"}
      refute_received {:searched, "Sample Show S01"}
      refute_received {:searched, "Sample Show S01E01"}
      refute_received {:searched, "Sample Show S02E01"}
    end

    test "an origin-tagged pack satisfies the plan when the origin country matches (the Sample Title Gn bug)" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.US.S01-02.COMPLETE.1080p.WEB-DL", "us-pack", %{seeders: 20})
        ]
      })

      selection = %{selection() | origin_country: ["US"]}
      {:ok, plan} = Plans.create_series_plan(selection, [{1, 1}, {1, 2}, {1, 3}, {2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "found"))
      assert Enum.all?(units, &(&1.assigned_guid == "us-pack"))
    end

    test "an origin-tagged pack is still rejected when the plan's origin country differs" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.US.S01-02.COMPLETE.1080p.WEB-DL", "us-pack", %{seeders: 20})
        ]
      })

      selection = %{selection() | origin_country: ["AU"]}
      {:ok, plan} = Plans.create_series_plan(selection, [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "unfound"))
    end

    test "season packs satisfy the residual — the episode scope is never searched" do
      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show Season 2" => [
          release("Sample.Show.S02.COMPLETE.1080p.WEB-DL", "pack-s2", %{seeders: 30})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}, {1, 3}, {2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      season_one_units = Enum.filter(units, &(&1.season_number == 1))
      assert Enum.all?(season_one_units, &(&1.assigned_guid == "pack-s1"))
      assert Enum.find(units, &(&1.season_number == 2)).assigned_guid == "pack-s2"

      assert_received {:searched, "Sample Show"}
      assert_received {:searched, "Sample Show Season 1"}
      assert_received {:searched, "Sample Show S01"}
      assert_received {:searched, "Sample Show Season 2"}
      assert_received {:searched, "Sample Show S02"}
      refute_received {:searched, "Sample Show S01E01"}
      refute_received {:searched, "Sample Show S01E02"}
      refute_received {:searched, "Sample Show S01E03"}
      refute_received {:searched, "Sample Show S02E01"}
    end

    test "episode terms are searched only for units the wider scopes left uncovered" do
      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show S02E01" => [
          release("Sample.Show.S02E01.1080p.WEB-DL", "single-s2e1", %{seeders: 12})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}, {1, 3}, {2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.find(units, &(&1.season_number == 2)).assigned_guid == "single-s2e1"

      assert_received {:searched, "Sample Show S02E01"}
      refute_received {:searched, "Sample Show S01E01"}
      refute_received {:searched, "Sample Show S01E02"}
      refute_received {:searched, "Sample Show S01E03"}
    end

    test "one wanted episode never grabs the series pack — it narrows to the single (the bug)" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S01-02.COMPLETE.1080p.WEB-DL", "series-pack", %{seeders: 900})
        ],
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL", "single-s1e1", %{seeders: 5})
        ]
      })

      # Want just one of season 1's three aired episodes: fit 1/3 < 0.75,
      # so the series pack is set aside and the search reaches the
      # episode scope that the old broad-first halt never ran.
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "single-s1e1"

      assert_received {:searched, "Sample Show S01E01"}
    end

    test "one wanted episode with only an over-broad pack → unfound, pack offered (not grabbed)" do
      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{
            seeders: 30,
            size: 9_000_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.assigned_guid == nil
      assert unit.offered_guid == "pack-s1"
      assert unit.offered_scope == "Season 1 pack"
      assert unit.offered_size_bytes == 9_000_000_000
    end

    # Regression (2026-12-27): Search again built its plan with no season
    # sizes, which switched the fit rule off, so one episode took the
    # whole season pack without asking.
    test "Search again for one episode does not take a season pack without asking" do
      create_stored_series(246_810, %{1 => 10})

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1,
          state: "exhausted",
          status: "cancelled"
        })

      [given_up] = MediaCentaur.Acquisition.Pursuits.Units.for_pursuit(pursuit.id)
      force_attrs(given_up, state: "exhausted")

      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      {:ok, plan} = Plans.search_again(pursuit.id)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.assigned_guid == nil
      assert unit.offered_guid == "pack-s1"
    end

    test "a season whose size TMDB will not give makes its pack an offer, never an assignment" do
      MediaCentaur.TmdbStubs.setup_tmdb_client(self())
      MediaCentaur.TmdbStubs.stub_tmdb_error("/tv/246810", 500)

      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      # Every episode the plan names is wanted, and the title is not in
      # the store: nothing says the three are most of the season.
      {:ok, plan} =
        Plans.create_tracking_plan(
          %{identity: tv_identity()},
          for episode <- 1..3 do
            %{season_number: 1, episode_number: episode, label: "S01E0#{episode}", position: episode - 1}
          end
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "unfound"))
      assert Enum.all?(units, &(&1.offered_guid == "pack-s1"))
    end

    test "a dry show searches every scope and reports every unit unfound" do
      stub_recording_searches(%{})

      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"

      assert_received {:searched, "Sample Show"}
      assert_received {:searched, "Sample Show Season 2"}
      assert_received {:searched, "Sample Show S02"}
      assert_received {:searched, "Sample Show S02E01"}
    end

    test "an elevated per-unit floor keeps that unit in the residual past an acceptable pack" do
      create_stored_series(246_810, %{1 => 3})

      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.2160p.WEB-DL.x265", "e1-uhd", %{seeders: 8})
        ]
      })

      {:ok, plan} =
        Plans.create_tracking_plan(
          %{identity: tv_identity()},
          [
            %{season_number: 1, episode_number: 1, label: "S01E01", position: 0, min_quality: "uhd_4k"},
            %{season_number: 1, episode_number: 2, label: "S01E02", position: 1},
            %{season_number: 1, episode_number: 3, label: "S01E03", position: 2}
          ]
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.find(units, &(&1.episode_number == 1)).assigned_guid == "e1-uhd"
      assert Enum.find(units, &(&1.episode_number == 2)).assigned_guid == "pack-s1"
      assert Enum.find(units, &(&1.episode_number == 3)).assigned_guid == "pack-s1"

      # The narrowing was per-unit: only the elevated unit's episode term ran.
      assert_received {:searched, "Sample Show S01E01"}
      refute_received {:searched, "Sample Show S01E02"}
      refute_received {:searched, "Sample Show S01E03"}
    end

    test "the search narrates itself — full itinerary snapshots on acquisition:updates" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())

      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show Season 2" => [
          release("Sample.Show.S02.COMPLETE.1080p.WEB-DL", "pack-s2", %{seeders: 30})
        ]
      })

      {:ok, _plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}, {1, 3}, {2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert_received %PlanEvents.SearchProgress{wanted: 4} = series_active
      assert progress_states(series_active) == [series: :active, season: :pending, episode: :pending]

      assert_received %PlanEvents.SearchProgress{} = seasons_active
      assert progress_states(seasons_active) == [series: :done, season: :active, episode: :pending]

      assert_received %PlanEvents.SearchProgress{} = final
      assert progress_states(final) == [series: :done, season: :done, episode: :skipped]
      assert Enum.find(final.steps, &(&1.scope == :season)).residual_after == 0
      refute_received %PlanEvents.SearchProgress{}
    end
  end

  describe "fit-first search order (spec 2026-09-17)" do
    # Every {:searched, term} the stub reported, in the order the run
    # made them. Drains the mailbox — bind it once per test.
    defp searched_terms(acc \\ []) do
      receive do
        {:searched, term} -> searched_terms([term | acc])
      after
        0 -> Enum.reverse(acc)
      end
    end

    defp progress_events(acc \\ []) do
      receive do
        %PlanEvents.SearchProgress{} = event -> progress_events([event | acc])
      after
        0 -> Enum.reverse(acc)
      end
    end

    test "U1 — one episode of a finished season is one indexer request when the single exists" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S01-02.COMPLETE.1080p.WEB-DL", "series-pack", %{seeders: 900})
        ],
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ],
        "Sample Show S01E01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL", "single-s1e1", %{seeders: 5})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(wide_selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.assigned_guid == "single-s1e1"
      assert searched_terms() == ["Sample Show S01E01"]
    end

    test "U4 — a whole season starts at the season term, never the series" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S01-02.COMPLETE.1080p.WEB-DL", "series-pack", %{seeders: 900})
        ],
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})
        ]
      })

      wanted = for episode <- 1..10, do: {1, episode}
      {:ok, plan} = Plans.create_series_plan(wide_selection(), wanted)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.assigned_guid == "pack-s1"))

      searched = searched_terms()
      assert ["Sample Show Season 1" | _] = searched
      refute "Sample Show" in searched
    end

    test "U1 miss — no single: the season term runs as fallback, the pack is offered, nothing is assigned" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())

      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{
            seeders: 30,
            size: 9_000_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_series_plan(wide_selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.assigned_guid == nil
      assert unit.offered_guid == "pack-s1"

      assert searched_terms() == [
               "Sample Show S01E01",
               "Sample Show Season 1",
               "Sample Show S01",
               "Sample Show"
             ]

      active_steps =
        progress_events()
        |> Enum.flat_map(& &1.steps)
        |> Enum.filter(&(&1.state == :active))
        |> Enum.map(&{&1.scope, &1.kind})

      assert active_steps == [episode: :primary, season: :fallback, series: :fallback]
    end
  end

  describe "movie source ladder (ADR-061)" do
    defp stub_same_tier_movie do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.1080p.WEB-DL.DDP.5.1.H.264-GRP", "src-webdl", %{
            seeders: 90,
            size: 8_000_000_000
          }),
          release("Sample.Movie.2005.1080p.BluRay.x265", "src-encode", %{
            seeders: 90,
            size: 3_300_000_000
          }),
          release("Sample.Movie.2005.BluRay.1080p.REMUX.VC-1.DTS-HD.MA.5.1-GRP", "src-remux", %{
            seeders: 2,
            size: 28_000_000_000
          })
        ]
      })
    end

    test "equal-tier candidates pick by source fidelity, not list order or seeders" do
      stub_same_tier_movie()

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "src-remux"
    end

    test "the save-space preference picks the encode instead" do
      MediaCentaur.Settings.find_or_create_entry!(%{
        key: "auto_grab.size_preference",
        value: %{"value" => "space"}
      })

      stub_same_tier_movie()

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "src-encode"
    end
  end

  describe "a movie whose original title has no Latin spelling" do
    # The shape that crashed: the original title folded to an empty
    # term, the indexer answered the empty query with its newest
    # releases, and recording that search raised — discarding what the
    # name terms had already found.
    test "plans from its Latin name and searches no empty term" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.1080p.WEB-DL.H.264-GRP", "by-name", %{size: 4_000_000_000})
        ],
        "" => [release("Other.Movie.2005.1080p.WEB-DL.H.264-GRP", "newest", %{size: 4_000_000_000})]
      })

      {:ok, plan} =
        Plans.create_movie_plan(%{
          tmdb_id: "246813",
          title: "Sample Movie",
          year: 2005,
          original_title: "サンプル映画"
        })

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert {:ok, %{error: nil}} = Plans.fetch(plan.id)
      assert [%{status: "found", assigned_guid: "by-name"}] = Plans.units_for(plan.id)
      refute_received {:searched, ""}
    end

    test "a movie with an IMDb id is searched by it before its names" do
      stub_recording_searches(%{
        "{ImdbId:tt0000001}" => [
          release("Sanpuru.Eiga.2005.1080p.WEB-DL.H.264-GRP", "by-id", %{
            size: 4_000_000_000,
            imdbId: 1
          })
        ]
      })

      {:ok, plan} =
        Plans.create_movie_plan(%{
          tmdb_id: "246813",
          imdb_id: "tt0000001",
          title: "Sample Movie",
          year: 2005
        })

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [%{status: "found", assigned_guid: "by-id"}] = Plans.units_for(plan.id)
      assert_received {:searched, "{ImdbId:tt0000001}"}
      assert_received {:searched, "Sample Movie 2005"}
      assert_received {:searched, "Sample Movie"}
    end
  end

  describe "movie best-of-both-terms" do
    # Year-drift shape: a film whose TMDB year is a year later than the
    # one most release groups tagged it with. The year term then matches
    # only the handful of releases named for the TMDB year, while every
    # 4K remux sits behind the year-less term. Halting on the first
    # acceptable pick made the year term's lone 1080p win by default, so
    # the quality ceiling was decided by which term the year happened to
    # match rather than by what actually exists.

    defp stub_year_drifted_movie do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.1080p.BluRay.DDP.5.1.H.265-GRP", "year-1080p", %{
            seeders: 30,
            size: 9_000_000_000
          })
        ],
        "Sample Movie" => [
          release("Sample.Movie.2004.2160p.BluRay.REMUX.HEVC.DTS-HD.MA.5.1-GRP", "drift-4k", %{
            seeders: 4,
            size: 61_000_000_000
          })
        ]
      })
    end

    test "a better release behind the year-less term beats the year term's acceptable pick" do
      stub_year_drifted_movie()

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "drift-4k"
    end

    test "both movie terms are searched even when the first yields an acceptable pick" do
      stub_year_drifted_movie()

      {:ok, _plan} =
        Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert_receive {:searched, "Sample Movie 2005"}
      assert_receive {:searched, "Sample Movie"}
    end

    test "the year term wins an exact tie — precision breaks equal candidates" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.1080p.WEB-DL.H.264-GRP", "year-term", %{
            seeders: 7,
            size: 4_000_000_000
          })
        ],
        "Sample Movie" => [
          release("Sample.Movie.2004.1080p.WEB-DL.H.264-OTHER", "broad-term", %{
            seeders: 7,
            size: 4_000_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.assigned_guid == "year-term"
    end

    test "grabs break a tie when the indexer reports no seeders (usenet)" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [],
        "Sample Movie" => [
          release("Sample.Movie.2005.2160p.BluRay.REMUX.HEVC.DTS-HD.MA.5.1-LOW", "few-grabs", %{
            seeders: nil,
            grabs: 96,
            size: 56_000_000_000
          }),
          release("Sample.Movie.2005.2160p.BluRay.REMUX.HEVC.DTS-HD.MA.5.1-HIGH", "many-grabs", %{
            seeders: nil,
            grabs: 322,
            size: 61_000_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "many-grabs"
    end
  end

  describe "movie below-floor releases" do
    # Sample Title En (2005) shape: genuine releases of the film exist, all
    # below the quality floor (≤720p or no resolution token). The unit
    # stays unfound — the floor holds — but carries the count so the
    # board can surface "lower quality available" instead of a bare gap.

    test "a movie whose only releases are lower quality lands unfound carrying the count" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.720p.WEBRip.x264", "bf-720p", %{
            seeders: 9,
            size: 1_400_000_000
          }),
          release("Sample.Movie.2005.DVDRip.x264", "bf-dvd", %{seeders: 4, size: 700_000_000}),
          release("Sample.Movie.2005.AMZN.WEB-DL.DDP2.0.H.264", "bf-unlabeled", %{
            seeders: 2,
            size: 1_000_000_000
          })
        ],
        # The year-less term re-surfaces one of the same releases — the
        # count dedups by guid across terms.
        "Sample Movie" => [
          release("Sample.Movie.2005.720p.WEBRip.x264", "bf-720p", %{
            seeders: 9,
            size: 1_400_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.assigned_guid == nil
      assert unit.below_floor_count == 3
    end

    test "a cam claiming 1080p is below the floor, never assigned" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.CAM-Rip-GRP.1080p-Korean", "cam-copy", %{
            seeders: 90,
            size: 3_200_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.assigned_guid == nil
      assert unit.below_floor_count == 1
    end

    test "an acceptable release wins outright — no below-floor stamp" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.1080p.WEB-DL.H.264", "good-1080p", %{
            seeders: 12,
            size: 4_000_000_000
          }),
          release("Sample.Movie.2005.720p.WEBRip.x264", "bf-720p", %{
            seeders: 90,
            size: 1_400_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "good-1080p"
      assert unit.below_floor_count == 0
    end

    test "a dry movie search stays a bare unfound" do
      stub_recording_searches(%{})

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.below_floor_count == 0
    end

    test "releases that fail identity or look like bait never count" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Different.Film.2005.720p.WEBRip.x264", "wrong-title", %{
            seeders: 5,
            size: 1_400_000_000
          }),
          release("Sample.Movie.2005.720p.WEBRip.x264.exe", "bait-exe", %{
            seeders: 5,
            size: 1_400_000_000
          }),
          release("Sample.Movie.2005.720p.WEBRip.x264-TINY", "bait-tiny", %{
            seeders: 5,
            size: 10_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.below_floor_count == 0
    end

    test "a user-excluded release stops counting after the replan" do
      stub_recording_searches(%{
        "Sample Movie 2005" => [
          release("Sample.Movie.2005.720p.WEBRip.x264", "bf-720p", %{
            seeders: 9,
            size: 1_400_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.below_floor_count == 1

      {:ok, _plan} = Plans.exclude_release(unit.id, "bf-720p")
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [replanned] = Plans.units_for(plan.id)
      assert replanned.status == "unfound"
      assert replanned.below_floor_count == 0
    end
  end

  describe "crash containment" do
    test "an unexpected raise records the error and resolves planning — never a stuck spinner" do
      # A non-binary title from the indexer crashes SearchResult
      # construction deep inside the run — standing in for any
      # unexpected raise. The moduledoc contract: failures mark the
      # plan's error and still transition to ready.
      Req.Test.stub(:prowlarr, fn conn ->
        Req.Test.json(conn, [%{"title" => 123, "guid" => "garbage", "indexerId" => 1}])
      end)

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 1962})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      {:ok, reloaded} = Plans.fetch(plan.id)
      assert reloaded.status == "ready"
      assert reloaded.error =~ "planning crashed"
    end

    # Regression (campaign durable-work, M7): after recording the crash the
    # job returned `{:error, exception}`, so Oban retried a run that could
    # only find the plan no longer planning — and logged a failure for each.
    test "a crashed run is recorded once and not retried" do
      Req.Test.stub(:prowlarr, fn conn ->
        Req.Test.json(conn, [%{"title" => 123, "guid" => "garbage", "indexerId" => 1}])
      end)

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 1962})

      ExUnit.CaptureLog.capture_log(fn ->
        assert {:cancel, :crashed} = run_plan_job(plan.id)
      end)
    end

    test "a plan discarded mid-run finishes quietly — not a recorded crash" do
      # Simulate a concurrent discard (user walks away) landing while the run
      # is mid-flight: the prowlarr stub discards the planning plan, so the
      # final `planning -> ready` transition can't apply. That is a normal
      # race, not a fault — it must not log `plan run crashed` (which mints a
      # spurious error incident).
      Req.Test.stub(:prowlarr, fn conn ->
        Enum.each(Plans.list_drafts(), &Plans.discard/1)
        Req.Test.json(conn, [])
      end)

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 1962})
          MediaCentaur.JobRuns.run_enqueued_jobs()
          {:ok, reloaded} = Plans.fetch(plan.id)
          assert reloaded.status == "discarded"
        end)

      refute log =~ "plan run crashed"
    end
  end

  describe "cour-aware coverage guard" do
    # Air dates are synthetic; the shape mirrors a single TMDB season
    # split across broadcast runs (cours) the release world packages
    # separately — a "Season 01 COMPLETE" pack encoded before the later
    # cour aired. The guard caps each candidate to what it could
    # physically contain (aired on or before its publish date).

    # Season 1 spans two cours — E1–E3 (2023) and E4–E5 (2026). Stored,
    # as a title's facts are: the guard reads each episode's air date and
    # the post-search cour pass segments the season from the same record.
    setup do
      create_stored_series(246_810, %{
        1 => [
          %{"episode_number" => 1, "air_date" => "2023-10-01", "name" => "A"},
          %{"episode_number" => 2, "air_date" => "2023-10-08", "name" => "B"},
          %{"episode_number" => 3, "air_date" => "2023-10-15", "name" => "C"},
          %{"episode_number" => 4, "air_date" => "2026-01-16", "name" => "D"},
          %{"episode_number" => 5, "air_date" => "2026-01-23", "name" => "E"}
        ]
      })
    end

    test "a season pack is not credited with episodes that aired after it was published" do
      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "early-pack", %{
            seeders: 900,
            publishDate: "2024-06-01T00:00:00Z"
          })
        ]
      })

      # Want only the later-cour episodes, all aired after the pack was
      # published — exactly the silent never-completes case.
      {:ok, plan} =
        Plans.create_tracking_plan(
          %{identity: tv_identity()},
          [
            %{
              season_number: 1,
              episode_number: 4,
              label: "S01E04",
              position: 0
            },
            %{
              season_number: 1,
              episode_number: 5,
              label: "S01E05",
              position: 1
            }
          ]
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "unfound"))
      assert Enum.all?(units, &(&1.assigned_guid == nil))
      assert Enum.all?(units, &(&1.offered_guid == nil))

      # Coverage denied → the residual stayed non-empty → the search
      # kept going to the episode scope instead of falsely halting.
      assert_received {:searched, "Sample Show S01E04"}
      assert_received {:searched, "Sample Show S01E05"}
    end

    test "the guard trims only the post-publish episodes — the pack still delivers the early ones" do
      # A four-episode season here, so the pack's three early episodes are
      # most of it and the pack fits.
      create_stored_series(246_810, %{
        1 => [
          %{"episode_number" => 1, "air_date" => "2023-10-01", "name" => "A"},
          %{"episode_number" => 2, "air_date" => "2023-10-08", "name" => "B"},
          %{"episode_number" => 3, "air_date" => "2023-10-15", "name" => "C"},
          %{"episode_number" => 4, "air_date" => "2026-01-16", "name" => "D"}
        ]
      })

      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "early-pack", %{
            seeders: 900,
            publishDate: "2024-06-01T00:00:00Z"
          })
        ]
      })

      {:ok, plan} =
        Plans.create_tracking_plan(
          %{identity: tv_identity()},
          for episode <- 1..4 do
            %{season_number: 1, episode_number: episode, label: "S01E0#{episode}", position: episode - 1}
          end
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      early = Enum.filter(units, &(&1.episode_number in [1, 2, 3]))
      late = Enum.find(units, &(&1.episode_number == 4))

      assert Enum.all?(early, &(&1.assigned_guid == "early-pack"))
      assert late.status == "unfound"
      assert late.assigned_guid == nil
    end

    test "a nil publish date does not trim (monotonic opt-in)" do
      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "undated-pack", %{seeders: 900})
        ]
      })

      # The whole season is wanted, later cour included: with no publish
      # date the pack is credited with all of it.
      {:ok, plan} =
        Plans.create_tracking_plan(
          %{identity: tv_identity()},
          for episode <- 1..5 do
            %{season_number: 1, episode_number: episode, label: "S01E0#{episode}", position: episode - 1}
          end
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.assigned_guid == "undated-pack"))
    end

    test "a later-cour pack surfaces as an offer on the trimmed units (never auto-grabbed)" do
      # The first-run pack (2024) is found and trimmed by the guard, which
      # is the signal to search cour-shaped queries. The second-cour pack
      # is named "2nd Season", so plain ReleaseCoverage can't classify it —
      # the run-aware CourCoverage maps it to E4–E5 and offers it.
      stub_recording_searches(%{
        "Sample Show Season 1" => [
          release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "early-pack", %{
            seeders: 900,
            publishDate: "2024-06-01T00:00:00Z"
          })
        ],
        "Sample Show 2nd Season" => [
          release("Sample.Show.2nd.Season.1080p.BluRay", "cour2-pack", %{seeders: 50})
        ]
      })

      {:ok, plan} =
        Plans.create_tracking_plan(
          %{identity: tv_identity()},
          [
            %{
              season_number: 1,
              episode_number: 4,
              label: "S01E04",
              position: 0
            },
            %{
              season_number: 1,
              episode_number: 5,
              label: "S01E05",
              position: 1
            }
          ]
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "unfound"))
      assert Enum.all?(units, &(&1.assigned_guid == nil))
      assert Enum.all?(units, &(&1.offered_guid == "cour2-pack"))
      assert Enum.all?(units, &(&1.offered_scope == "S01E04-05"))
    end
  end

  defp progress_states(%PlanEvents.SearchProgress{steps: steps}) do
    Enum.map(steps, &{&1.scope, &1.state})
  end

  describe "TV below-preference counting" do
    test "a show whose only releases are lower quality lands each unit unfound carrying its count" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S02E01.DVDRip.x264", "tv-bf-dvd", %{seeders: 5, size: 300_000_000}),
          release("Sample.Show.S02E01.720p.WEBRip.x264", "tv-bf-720", %{
            seeders: 8,
            size: 900_000_000
          })
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.below_floor_count == 2

      board = plan.id |> Plans.fetch() |> then(fn {:ok, fetched} -> Plans.Board.build(fetched) end)
      assert PlanBoard.gap_labels(board) == []
      refute board.lower_quality_accepted?

      assert %PlanBoard.BelowPreference{
               units: 1,
               releases: 2,
               unit_id: unit_id,
               unit_label: "S02E01 · Return"
             } = PlanBoard.below_preference(board)

      assert unit_id == unit.id

      assert [%{kind: :below_preference, rows: [%{cells: [%{state: :below_preference}]}]}] = board.lines
    end

    test "a below-preference pack counts for uncovered episodes while acceptable singles still assign" do
      stub_recording_searches(%{
        "Sample Show S01" => [
          release("Sample.Show.S01E01.1080p.WEB-DL.H.264", "tv-good-e1", %{
            seeders: 10,
            size: 2_000_000_000
          }),
          release("Sample.Show.S01.DVDRip.x264", "tv-bf-pack", %{seeders: 3, size: 2_500_000_000})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [first_episode, second_episode] =
               plan.id |> Plans.units_for() |> Enum.sort_by(& &1.episode_number)

      assert first_episode.status == "found"
      assert first_episode.assigned_guid == "tv-good-e1"
      assert first_episode.below_floor_count == 0

      assert second_episode.status == "unfound"
      assert second_episode.below_floor_count == 1
    end
  end

  describe "stop searching (ADR-063: status is the cancellation channel)" do
    test "a plan discarded mid-run stops before the next search term" do
      test_pid = self()

      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/api/v1/indexer"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/indexerstatus"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/search"} ->
            %{"query" => query} = URI.decode_query(conn.query_string)
            send(test_pid, {:searched, query})
            Enum.each(Plans.list_drafts(), &Plans.discard/1)
            Req.Test.json(conn, [])

          _other ->
            Req.Test.json(conn, %{})
        end
      end)

      {:ok, _plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}, {2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert_received {:searched, "Sample Show"}
      refute_received {:searched, _any_later_term}
    end
  end

  describe "per-title quality bounds (ADR-063)" do
    test "a manual plan resolves a tracked title's any-minimum and assigns the lower-quality release" do
      {:ok, item} =
        ReleaseTracking.track_item(%{
          tmdb_id: 246_810,
          media_type: :tv_series,
          name: "Sample Show",
          tracking_mode: :watch
        })

      {:ok, _params} =
        TitleDownloadParams.put(item.tmdb_id, item.media_type, %{
          min_quality: "any"
        })

      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S02E01.DVDRip.x264", "sd-e1", %{seeders: 5, size: 300_000_000})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "sd-e1"
    end

    test "accept_lower_quality stores the acceptance, follows nothing, and re-solves to the lower-quality release" do
      stub_recording_searches(%{
        "Sample Show" => [
          release("Sample.Show.S02E01.DVDRip.x264", "sd-e1", %{seeders: 5, size: 300_000_000})
        ]
      })

      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"
      assert unit.below_floor_count == 1

      {:ok, ready} = Plans.fetch(plan.id)
      {:ok, _plan} = Plans.accept_lower_quality(ready)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert TitleDownloadParams.get(246_810, :tv_series).min_quality ==
               "any"

      # The campaign's first rule: adjusting a quality floor is not a
      # request to follow the show, and no longer creates a tracked title.
      refute ReleaseTracking.get_item_by_tmdb(246_810, :tv_series)

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "sd-e1"

      board = plan.id |> Plans.fetch() |> then(fn {:ok, fetched} -> Plans.Board.build(fetched) end)
      assert board.lower_quality_accepted?
      assert PlanBoard.below_preference(board) == nil

      {:ok, accepted} = Plans.fetch(plan.id)
      {:ok, _plan} = Plans.undo_lower_quality(accepted)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert TitleDownloadParams.get(246_810, :tv_series).min_quality ==
               nil

      refute ReleaseTracking.get_item_by_tmdb(246_810, :tv_series)

      board = plan.id |> Plans.fetch() |> then(fn {:ok, fetched} -> Plans.Board.build(fetched) end)
      refute board.lower_quality_accepted?
    end
  end
end
