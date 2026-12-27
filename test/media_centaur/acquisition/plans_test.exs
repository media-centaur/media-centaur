defmodule MediaCentaur.Acquisition.PlansTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.Plans
  alias MediaCentaur.Acquisition.ViewModels.PlanBoard
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Units}
  alias MediaCentaur.Acquisition.{Target, Targeting}

  setup do
    Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

    # Configured *and* tested green: a plan run holds while Prowlarr is
    # unconfigured, so a half-configured fixture would snooze instead.
    :ok = MediaCentaur.ProwlarrStubs.mark_ready!()

    :ok
  end

  # The snapshots the title doors plan from: the ids the TMDB stubs serve.
  defp movie_title do
    MediaCentaur.TMDB.Title.new!(%{
      tmdb_id: 246_813,
      media_type: :movie,
      name: "Sample Movie",
      year: "2005"
    })
  end

  defp show_title do
    MediaCentaur.TMDB.Title.new!(%{
      tmdb_id: 246_810,
      media_type: :tv_series,
      name: "Sample Show",
      year: "2010"
    })
  end

  defp selection do
    store_selection(%Targeting.Selection{
      tmdb_id: "246810",
      imdb_id: "tt0903747",
      tvdb_id: "81189",
      original_title: "Beispielserie",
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

  defp release(title, guid, attrs) do
    Map.merge(
      %{
        "title" => title,
        "guid" => guid,
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "seeders" => Map.get(attrs, :seeders, 10)
      },
      Map.new(Map.delete(attrs, :seeders), fn {k, v} -> {to_string(k), v} end)
    )
  end

  defp stub_ladder_results do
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

          results =
            case query do
              "Sample Show Season 1" ->
                [release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{seeders: 30})]

              "Sample Show S01E01" ->
                [release("Sample.Show.S01E01.2160p.WEB-DL.x265", "e1-uhd", %{seeders: 8})]

              _other ->
                []
            end

          Req.Test.json(conn, results)

        {"POST", "/api/v1/search"} ->
          Req.Test.json(conn, %{"approved" => true})

        _other ->
          Req.Test.json(conn, %{})
      end
    end)
  end

  # The exclusion replan legitimately narrows to the episode scope for
  # the newly-uncovered units — those terms were never searched in the
  # first pass (the pack covered them), so they aren't fresh. The
  # wider scopes MUST still come from the corpus: a series/season
  # re-search here would be the consult-first regression this guards.
  defp poison_wide_searches_allow_episode_terms do
    Req.Test.stub(:prowlarr, fn conn ->
      case {conn.method, conn.request_path} do
        # IndexerHealth snapshot (UIDR-016): an empty roster classifies as
        # :unconfigured — not blind — so corpus recording behaves as before.
        {"GET", "/api/v1/indexer"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/indexerstatus"} ->
          Req.Test.json(conn, [])

        {"POST", _path} ->
          Req.Test.json(conn, %{"approved" => true})

        {"GET", "/api/v1/search"} ->
          %{"query" => query} = URI.decode_query(conn.query_string)

          if !(query =~ ~r/S\d{2}E\d{2}$/) do
            raise "wide scope searched (#{query}) despite a fresh corpus"
          end

          results =
            if query == "Sample Show S01E01" do
              [release("Sample.Show.S01E01.2160p.WEB-DL.x265", "e1-uhd", %{seeders: 8})]
            else
              []
            end

          Req.Test.json(conn, results)

        _other ->
          Req.Test.json(conn, %{})
      end
    end)
  end

  # Movie whose only real releases sit below the quality floor (the
  # Magician-2005 shape): 720p, DVD, and one with no resolution token.
  defp stub_below_floor_movie do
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

          results =
            if query == "Sample Movie 2005" do
              [
                release("Sample.Movie.2005.720p.WEBRip.x264", "bf-720p", %{
                  seeders: 9,
                  size: 1_400_000_000
                }),
                release("Sample.Movie.2005.DVDRip.x264", "bf-dvd", %{
                  seeders: 4,
                  size: 700_000_000
                }),
                release("Sample.Movie.2005.AMZN.WEB-DL.DDP2.0.H.264", "bf-unlabeled", %{
                  seeders: 2,
                  size: 1_000_000_000
                })
              ]
            else
              []
            end

          Req.Test.json(conn, results)

        _other ->
          Req.Test.json(conn, %{})
      end
    end)
  end

  # Movie with same-tier (all 1080p) candidates across the source ladder,
  # so ordering is decided by source fidelity alone (ADR-061).
  defp stub_same_tier_movie do
    Req.Test.stub(:prowlarr, fn conn ->
      case {conn.method, conn.request_path} do
        {"GET", "/api/v1/indexer"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/indexerstatus"} ->
          Req.Test.json(conn, [])

        {"GET", "/api/v1/search"} ->
          %{"query" => query} = URI.decode_query(conn.query_string)

          results =
            if query == "Sample Movie 2005" do
              [
                release("Sample.Movie.2005.1080p.BluRay.x265", "src-encode", %{
                  seeders: 90,
                  size: 3_300_000_000
                }),
                release("Sample.Movie.2005.1080p.WEB-DL.DDP.5.1.H.264-GRP", "src-webdl", %{
                  seeders: 2,
                  size: 8_000_000_000
                }),
                release("Sample.Movie.2005.BluRay.1080p.REMUX.VC-1-GRP", "src-remux", %{
                  seeders: 2,
                  size: 28_000_000_000
                })
              ]
            else
              []
            end

          Req.Test.json(conn, results)

        _other ->
          Req.Test.json(conn, %{})
      end
    end)
  end

  describe "swap-picker source ladder (ADR-061)" do
    test "alternatives sort by source fidelity within the tier" do
      stub_same_tier_movie()

      {:ok, created} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert [unit] = Plans.units_for(created.id)

      # The run assigns the remux (fidelity default); the remaining
      # alternatives order by the same ladder, seeders notwithstanding.
      assert unit.assigned_guid == "src-remux"

      {:ok, alternatives} = Plans.Alternatives.for_unit(unit.id)
      assert Enum.map(alternatives, & &1.guid) == ["src-webdl", "src-encode"]
    end
  end

  describe "below-floor movie offers on the board" do
    test "board_for surfaces the below-floor offer instead of a bare gap" do
      stub_below_floor_movie()

      {:ok, created} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(created.id)
      assert plan.status == "ready"

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "unfound"

      board = Plans.Board.build(plan)

      assert %PlanBoard.BelowPreference{units: 1, releases: 3, unit_label: "Sample Movie"} =
               PlanBoard.below_preference(board)

      assert PlanBoard.below_preference(board).unit_id == unit.id

      # The grouped row owns the unit — it is not also a bare "not
      # available" gap, and its cell reads as available-below-preference.
      assert PlanBoard.gap_labels(board) == []

      assert [%PlanBoard.Line{kind: :below_preference, rows: [row]}] = board.lines
      assert [%{state: :below_preference}] = row.cells
    end

    test "the candidates are choosable through the swap picker, with display-quality labels" do
      stub_below_floor_movie()

      {:ok, created} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert [unit] = Plans.units_for(created.id)

      {:ok, alternatives} = Plans.Alternatives.for_unit(unit.id)

      assert Enum.map(alternatives, &{&1.guid, &1.quality}) == [
               {"bf-720p", "720p"},
               {"bf-dvd", "DVD"},
               {"bf-unlabeled", nil}
             ]

      # Grabbing one is a deliberate user pick — the floor does not
      # apply, and the assignment carries the display quality.
      assert {:ok, _plan} = Plans.Alternatives.choose_release(unit.id, "bf-720p")

      assert [grabbed] = Plans.units_for(created.id)
      assert grabbed.status == "found"
      assert grabbed.assigned_guid == "bf-720p"
      assert grabbed.assigned_quality == "720p"

      {:ok, reloaded} = Plans.fetch(created.id)
      assert PlanBoard.below_preference(Plans.Board.build(reloaded)) == nil
    end
  end

  describe "the draft-plan lifecycle (ADR-055 Phase 3)" do
    test "create → autonomous solve → steer → approve → one composite pursuit" do
      stub_ladder_results()

      # ── Create, then run the planning pass it enqueued. ──────────────
      assert {:ok, plan} =
               Plans.create_series_plan(
                 %{selection() | origin_country: ["US"]},
                 [{1, 1}, {1, 2}, {1, 3}, {2, 1}]
               )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      units = Plans.units_for(plan.id)
      assert length(units) == 4

      # Coverage first: the season pack covers all of S1 (the 4K single
      # only covers one unit), so all three S1 units share the pack.
      s1_units = Enum.filter(units, &(&1.season_number == 1))
      assert Enum.all?(s1_units, &(&1.status == "found"))
      assert Enum.all?(s1_units, &(&1.assigned_guid == "pack-s1"))
      assert Enum.all?(s1_units, &(&1.assigned_scope == "Season 1 pack"))

      # Nothing covers S2E01 — a reported gap, never a pursuit leaf.
      [s2_unit] = Enum.filter(units, &(&1.season_number == 2))
      assert s2_unit.status == "unfound"

      # ── Steer: "not this release" on the pack. The replan re-reads
      # the fresh corpus for the wider scopes and goes live only for
      # the episode terms the first pass never needed. ──────────────────
      poison_wide_searches_allow_episode_terms()

      [first_s1 | _] = s1_units
      assert {:ok, _plan} = Plans.exclude_release(first_s1.id, "pack-s1")
      MediaCentaur.JobRuns.run_enqueued_jobs()

      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      units = Plans.units_for(plan.id)

      # Exclusions are plan-wide: the pack is gone everywhere; only the
      # 4K single remains, covering exactly its episode.
      assert Enum.find(units, &(&1.episode_number == 1 and &1.season_number == 1)).assigned_guid ==
               "e1-uhd"

      assert Enum.count(units, &(&1.status == "unfound")) == 3

      # ── Approve: found units become ONE composite pursuit. ───────────
      assert {:ok, committed} = Plans.approve(plan)
      assert committed.status == "committed"
      assert committed.pursuit_id
      # The grab each release is owed runs in its own job.
      MediaCentaur.JobRuns.run_enqueued_jobs()

      pursuit = Repo.get!(Pursuit, committed.pursuit_id)
      assert pursuit.recipe_type == "tmdb"
      assert pursuit.tmdb_id == "246810"
      assert pursuit.title == "Sample Show"
      # Origin countries cross the plan → pursuit boundary so the
      # auto-grab matcher keeps accepting origin-tagged releases.
      assert pursuit.origin_country == ["US"]

      # Only the found unit crossed the search→pursuit boundary.
      assert [unit] = Units.for_pursuit(pursuit.id)
      assert unit.season_number == 1
      assert unit.episode_number == 1
      assert "e1-uhd" in unit.tried_release_guids

      target = Repo.get!(Target, unit.current_target_id)
      assert target.status == "acquired"
      assert target.prowlarr_guid == "e1-uhd"
      assert [covered] = Units.covered_by(target.id)
      assert covered.id == unit.id
    end

    test "board_for surfaces a fit-gated pack as one offer covering every unfound unit it would bring" do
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

            results =
              if query == "Sample Show Season 1" do
                [
                  release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{
                    seeders: 30,
                    size: 9_400_000_000
                  })
                ]
              else
                []
              end

            Req.Test.json(conn, results)

          _other ->
            Req.Test.json(conn, %{})
        end
      end)

      # 2 of season 1's 3 aired episodes — fit 0.67 < 0.75, so the only
      # cover (the season pack) is set aside as an offer, not grabbed.
      {:ok, created} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(created.id)
      assert plan.status == "ready"

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.status == "unfound"))

      board = Plans.Board.build(plan)

      # One offer for the pack, not one per unfound unit.
      assert [%PlanBoard.Line{kind: :offer, offer: offer}] =
               Enum.filter(board.lines, &(&1.kind == :offer))

      assert offer.guid == "pack-s1"
      assert offer.scope_label == "Season 1 pack"
      assert offer.unit_label == "2 episodes"
      assert offer.size_bytes == 9_400_000_000

      # Grabbing the offer claims every unit the pack covers.
      assert {:ok, _plan} = Plans.Alternatives.choose_release(offer.unit_id, offer.guid)
      regrabbed = Plans.units_for(plan.id)
      assert Enum.all?(regrabbed, &(&1.assigned_guid == "pack-s1"))
      refute Enum.any?(Plans.Board.build(plan).lines, &(&1.kind == :offer))
    end

    test "the swap picker: find-more live-fills the unit's terms consult-first, suspicious flagged not hidden, choice reassigns" do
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

            results =
              case query do
                "Sample Show Season 1" ->
                  [
                    release("Sample.Show.S01.COMPLETE.1080p.WEB-DL", "pack-s1", %{
                      seeders: 30,
                      size: 9_200_000_000
                    })
                  ]

                "Sample Show S01E01" ->
                  [
                    release("Sample.Show.S01E01.2160p.WEB-DL.x265", "e1-uhd", %{
                      seeders: 8,
                      size: 2_400_000_000
                    }),
                    # Bait: clean-looking name, implausible 4MB payload —
                    # the size floor must catch it without the exe token.
                    release("Sample.Show.S01E01.1080p.WEB-DL.x264", "e1-evil", %{
                      seeders: 999,
                      size: 4_000_000
                    })
                  ]

                _other ->
                  []
              end

            Req.Test.json(conn, results)

          {"POST", "/api/v1/search"} ->
            Req.Test.json(conn, %{"approved" => true})

          _other ->
            Req.Test.json(conn, %{})
        end
      end)

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}, {1, 3}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      units = Plans.units_for(plan.id)
      assert Enum.all?(units, &(&1.assigned_guid == "pack-s1"))

      [first_unit | _rest] = units

      # The search stopped at the season scope, so the corpus holds
      # nothing deeper — the picker starts honest and empty.
      assert {:ok, []} = Plans.Alternatives.for_unit(first_unit.id)

      # "Find more" live-fills exactly the unit's never-searched terms.
      {:ok, alternatives} = Plans.Alternatives.search(first_unit.id)

      # Clean candidate first; the bait visible but flagged and sorted
      # last — and it was never auto-picked despite 999 seeders.
      assert [clean, evil] = alternatives
      assert clean.guid == "e1-uhd"
      refute clean.suspicious?
      assert clean.size_bytes == 2_400_000_000
      assert evil.guid == "e1-evil"
      assert evil.suspicious?

      # Consult-first: a second find-more is served entirely from the
      # now-fresh corpus — zero indexer traffic.
      Req.Test.stub(:prowlarr, fn conn ->
        case conn.method do
          "POST" -> Req.Test.json(conn, %{"approved" => true})
          method -> raise "indexer searched (#{method}) despite a fresh corpus"
        end
      end)

      assert {:ok, again} = Plans.Alternatives.search(first_unit.id)
      assert Enum.map(again, & &1.guid) == Enum.map(alternatives, & &1.guid)

      # Deliberate choice reassigns exactly the units the choice covers.
      assert {:ok, _plan} = Plans.Alternatives.choose_release(first_unit.id, "e1-uhd")

      units = Plans.units_for(plan.id)
      chosen_unit = Enum.find(units, &(&1.episode_number == 1))
      assert chosen_unit.assigned_guid == "e1-uhd"
      assert chosen_unit.assigned_size_bytes == 2_400_000_000
      assert Enum.find(units, &(&1.episode_number == 2)).assigned_guid == "pack-s1"
      assert Enum.find(units, &(&1.episode_number == 3)).assigned_guid == "pack-s1"

      # The narrowing choice created containment overlap: the pack still
      # physically contains E01. The board flags it, CTA aimed at the pack.
      {:ok, plan} = Plans.fetch(plan.id)
      board = Plans.Board.build(plan)

      assert [overlap] =
               board |> PlanBoard.releases() |> Enum.map(& &1.overlap) |> Enum.reject(&is_nil/1)

      assert overlap.exclude_guid == "pack-s1"
      assert overlap.description =~ "download twice"

      # Taking the CTA (exclude the container, re-solve) resolves the
      # overlap and keeps the user's narrower choice. The replan's episode
      # search for E02/E03 legitimately goes live — allow it, empty.
      Req.Test.stub(:prowlarr, fn conn ->
        case conn.method do
          "POST" -> Req.Test.json(conn, %{"approved" => true})
          _get -> Req.Test.json(conn, [])
        end
      end)

      assert {:ok, _plan} = Plans.exclude_release(overlap.exclude_unit_id, overlap.exclude_guid)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      {:ok, plan} = Plans.fetch(plan.id)
      assert plan |> Plans.Board.build() |> PlanBoard.releases() |> Enum.all?(&is_nil(&1.overlap))

      units = Plans.units_for(plan.id)
      assert Enum.find(units, &(&1.episode_number == 1)).assigned_guid == "e1-uhd"
      assert Enum.find(units, &(&1.episode_number == 2)).status == "unfound"
      assert Enum.find(units, &(&1.episode_number == 3)).status == "unfound"
    end

    test "approve grabs with the assigned indexer id even after the corpus candidate aged out" do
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

            results =
              if query == "Sample Show S01E01" do
                [release("Sample.Show.S01E01.2160p.WEB-DL.x265", "e1-uhd", %{seeders: 8, indexerId: 7})]
              else
                []
              end

            Req.Test.json(conn, results)

          {"POST", "/api/v1/search"} ->
            {:ok, body, _conn} = Plug.Conn.read_body(conn)
            send(test_pid, {:grabbed, Jason.decode!(body)})
            Req.Test.json(conn, %{"approved" => true})

          _other ->
            Req.Test.json(conn, %{})
        end
      end)

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)

      unit = Enum.find(Plans.units_for(plan.id), &(&1.assigned_guid == "e1-uhd"))
      assert unit.assigned_indexer_id == 7

      # Retention prunes the candidate between ready and approve: rehydrate
      # must fall back to the unit's denormalized assignment, not nil.
      Repo.delete_all(MediaCentaur.Acquisition.Corpus.Candidate)

      assert {:ok, _committed} = Plans.approve(plan)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert_received {:grabbed, payload}
      assert payload["indexerId"] == 7
    end

    test "approve rejects a plan whose units an active pursuit already claims (overlap check)" do
      stub_ladder_results()

      {:ok, first_plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, first_plan} = Plans.fetch(first_plan.id)
      {:ok, _committed} = Plans.approve(first_plan)

      {:ok, second_plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, second_plan} = Plans.fetch(second_plan.id)

      assert {:error, {:overlap, [{1, 1}]}} = Plans.approve(second_plan)
    end

    test "approve rejects against an auto-origin tmdb pursuit purely via unit identity" do
      # Pin for the ADR-055 retirement: the overlap check reads unit
      # identity only (no parent-level fallback), so a legacy
      # auto-grab-shaped pursuit must be visible through its unit.
      stub_ladder_results()

      {_pursuit, _target} =
        create_pursuit_with_target(%{
          tmdb_id: selection().tmdb_id,
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1
        })

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)

      assert {:error, {:overlap, [{1, 1}]}} = Plans.approve(plan)
    end

    test "a plan with nothing found cannot be approved; discard closes it out" do
      # Default stub returns no results anywhere.
      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      assert {:error, :nothing_to_grab} = Plans.approve(plan)

      assert {:ok, discarded} = Plans.discard(plan)
      assert discarded.status == "discarded"
    end

    test "movie plans: one unit, best acceptable pick" do
      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          # IndexerHealth snapshot (UIDR-016): an empty roster classifies as
          # :unconfigured — not blind — so corpus recording behaves as before.
          {"GET", "/api/v1/indexer"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/indexerstatus"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/search"} ->
            Req.Test.json(conn, [
              release("Sample.Movie.2010.1080p.BluRay.x264", "movie-hd", %{seeders: 40}),
              release("Sample.Movie.2010.2160p.BluRay.x265", "movie-uhd", %{seeders: 4})
            ])

          _other ->
            Req.Test.json(conn, %{})
        end
      end)

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "777", title: "Sample Movie", year: 2010})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      # User preference: the acceptable 4K wins over the better-seeded 1080p.
      assert unit.assigned_guid == "movie-uhd"
    end

    # Serves results keyed by exact query text — misses return empty,
    # so a query the indexer wouldn't match (apostrophe, wrong year)
    # stays a miss in the test exactly as it is live.
    defp stub_movie_searches(results_by_query) do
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
            Req.Test.json(conn, Map.get(results_by_query, query, []))

          _other ->
            Req.Test.json(conn, %{})
        end
      end)
    end

    test "movie plans: a drifted release year descends to the year-less term and still matches" do
      # TMDB says 2000 (theatrical); every release says 1999 (festival
      # premiere). The year term finds nothing; the year-less term plus
      # the ±1 year tolerance land the release.
      stub_movie_searches(%{
        "Sample Movie" => [
          release("Sample.Movie.1999.1080p.BluRay.x264", "movie-1999", %{seeders: 15})
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "778", title: "Sample Movie", year: 2000})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "movie-1999"
      assert unit.assigned_term == "Sample Movie"
    end

    test "movie plans: the search term carries no apostrophe (scene names carry none)" do
      stub_movie_searches(%{
        "Samples Movie 2010" => [
          release("Samples.Movie.2010.1080p.BluRay.x264", "movie-apos", %{seeders: 15})
        ]
      })

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "779", title: "Sample's Movie", year: 2010})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)
      assert plan.status == "ready"

      assert [unit] = Plans.units_for(plan.id)
      assert unit.status == "found"
      assert unit.assigned_guid == "movie-apos"
    end
  end

  describe "excluding a unit from the plan" do
    # The `excluded` status was honoured by the planner, Claims, Alternatives
    # and the board — and rendered with its own strikethrough treatment and
    # the copy "you excluded this earlier" — while nothing could ever set it.
    # These guard the round trip now that the board offers the control.
    #
    # Asserted on unit status rather than `Board.wanted`: `Board.build/1`
    # calls `String.to_existing_atom(plan.status)`, which depends on whether
    # some other module has already put that atom in the table, so it is
    # load-order fragile in an isolated test.
    test "exclude_unit takes the unit out of what the plan wants" do
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      [first, second] = plan.id |> Plans.units_for() |> Enum.sort_by(& &1.episode_number)

      assert {:ok, _plan} = Plans.exclude_unit(first.id)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      units = Plans.units_for(plan.id)
      assert Enum.find(units, &(&1.id == first.id)).status == "excluded"
      refute Enum.find(units, &(&1.id == second.id)).status == "excluded"
    end

    test "include_unit puts an excluded unit back in play" do
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      [first, _second] = plan.id |> Plans.units_for() |> Enum.sort_by(& &1.episode_number)

      {:ok, _plan} = Plans.exclude_unit(first.id)
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert {:ok, _plan} = Plans.include_unit(first.id)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      # Back in play, not necessarily back to `pending`: `include_unit/1`
      # re-plans, so the planner has already looked and — with nothing on
      # offer from the stub — settled it at `unfound`. The contract is that
      # it is no longer excluded, which is what the board counts.
      restored = plan.id |> Plans.units_for() |> Enum.find(&(&1.id == first.id))
      refute restored.status == "excluded"
      assert restored.status in ["pending", "unfound", "found"]
      assert restored.assigned_guid == nil
    end

    test "toggle_unit_excluded flips whichever way the unit currently sits" do
      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      [first, _second] = plan.id |> Plans.units_for() |> Enum.sort_by(& &1.episode_number)

      assert {:ok, _plan} = Plans.toggle_unit_excluded(first.id)
      assert status_of(plan, first) == "excluded"

      assert {:ok, _plan} = Plans.toggle_unit_excluded(first.id)
      refute status_of(plan, first) == "excluded"
    end

    defp status_of(plan, unit) do
      plan.id |> Plans.units_for() |> Enum.find(&(&1.id == unit.id)) |> Map.fetch!(:status)
    end
  end

  describe "releases that already failed for a unit" do
    # Regression: Auto-grab skipped releases a previous pursuit had tried,
    # but the Download button did not — a person retrying a given-up
    # episode was offered the same dead releases again. Every door plans
    # through one function, so every door now skips them.
    defp failed_before(attrs, guids) do
      {pursuit, _target} =
        create_pursuit_with_target(Map.merge(%{recipe_type: "tmdb", status: "failed"}, attrs))

      [unit] = Units.for_pursuit(pursuit.id)
      force_attrs(unit, state: "exhausted", tried_release_guids: guids)
    end

    test "a series plan's unit excludes the releases tried for that episode before" do
      failed_before(
        %{tmdb_id: "246810", tmdb_type: "tv", title: "Sample Show", season_number: 1, episode_number: 1},
        ["dead-1", "dead-2"]
      )

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}, {1, 2}])

      by_episode = Map.new(Plans.units_for(plan.id), &{&1.episode_number, &1.excluded_release_guids})
      assert Enum.sort(by_episode[1]) == ["dead-1", "dead-2"]
      assert by_episode[2] == []
    end

    test "a release that landed is not a failure — downloading the title again may pick it" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          status: "succeeded",
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1
        })

      [unit] = Units.for_pursuit(pursuit.id)
      force_attrs(unit, state: "satisfied", tried_release_guids: ["landed-1"])

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])

      assert [%{excluded_release_guids: []}] = Plans.units_for(plan.id)
    end

    test "a movie plan excludes the releases tried for that film before" do
      failed_before(%{tmdb_id: "246813", tmdb_type: "movie", title: "Sample Movie"}, ["dead-m"])

      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})

      assert [%{excluded_release_guids: ["dead-m"]}] = Plans.units_for(plan.id)
    end
  end

  describe "search_again/2" do
    defp given_up_episode do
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

      [unit] = Units.for_pursuit(pursuit.id)
      force_attrs(unit, state: "exhausted", tried_release_guids: ["dead-1"])
      pursuit
    end

    test "plans the given-up episodes again, skipping the releases that failed" do
      pursuit = given_up_episode()

      assert {:ok, plan} = Plans.search_again(pursuit.id, approval_policy: "review")

      assert plan.tmdb_id == "246810"
      assert plan.title == "Sample Show"
      assert plan.approval_policy == "review"

      assert [%{season_number: 1, episode_number: 1, excluded_release_guids: ["dead-1"]}] =
               Plans.units_for(plan.id)
    end

    test "a pursuit with nothing given up has nothing to search for" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "246813",
          tmdb_type: "movie",
          title: "Sample Movie",
          state: "satisfied",
          status: "succeeded"
        })

      [unit] = Units.for_pursuit(pursuit.id)
      force_attrs(unit, state: "satisfied")

      assert {:error, :nothing_to_plan} = Plans.search_again(pursuit.id, approval_policy: "review")
    end
  end

  describe "external identity on the plan" do
    test "a series plan snapshots how TMDB spells the show elsewhere" do
      stub_ladder_results()

      assert {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert plan.imdb_id == "tt0903747"
      assert plan.tvdb_id == "81189"
    end

    test "a movie plan snapshots the film's IMDb id" do
      stub_ladder_results()

      assert {:ok, plan} =
               Plans.create_movie_plan(%{
                 tmdb_id: "246813",
                 title: "Sample Movie",
                 year: 2005,
                 imdb_id: "tt0137523"
               })

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert plan.imdb_id == "tt0137523"
    end

    test "a movie plan snapshots the film's original-language title" do
      stub_ladder_results()

      assert {:ok, plan} =
               Plans.create_movie_plan(%{
                 tmdb_id: "246813",
                 title: "Sample Movie",
                 original_title: "Beispielfilm"
               })

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert plan.original_title == "Beispielfilm"
    end

    test "the committed pursuit inherits the plan's identity" do
      stub_ladder_results()

      {:ok, plan} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, plan} = Plans.fetch(plan.id)
      {:ok, pursuit} = Plans.approve(plan)

      assert pursuit.imdb_id == "tt0903747"
      assert pursuit.tvdb_id == "81189"
      assert pursuit.original_title == "Beispielserie"
    end
  end

  describe "approval policy stamping" do
    test "picker plans default to review" do
      {:ok, series} = Plans.create_series_plan(selection(), [{1, 1}])
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, movie} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert {:ok, %{approval_policy: "review"}} = Plans.fetch(series.id)
      assert {:ok, %{approval_policy: "review"}} = Plans.fetch(movie.id)
    end

    test "creators can stamp automatic" do
      {:ok, series} = Plans.create_series_plan(selection(), [{1, 1}], approval_policy: "automatic")
      MediaCentaur.JobRuns.run_enqueued_jobs()

      {:ok, movie} =
        Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005},
          approval_policy: "automatic"
        )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert {:ok, %{approval_policy: "automatic"}} = Plans.fetch(series.id)
      assert {:ok, %{approval_policy: "automatic"}} = Plans.fetch(movie.id)
    end

    test "count_awaiting_review/0 counts ready drafts of any origin" do
      assert Plans.count_awaiting_review() == 0

      # Nothing found → the movie plan solves to ready with a gap.
      {:ok, _plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert Plans.count_awaiting_review() == 1

      {:ok, ready} = Plans.create_movie_plan(%{tmdb_id: "246814", title: "Sample Movie B", year: 2006})
      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, ready} = Plans.fetch(ready.id)
      {:ok, _discarded} = Plans.discard(ready)
      assert Plans.count_awaiting_review() == 1
    end
  end

  describe "plan_title/2" do
    alias MediaCentaur.ReleaseTracking
    alias MediaCentaur.TMDB.Title

    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client()
      :ok
    end

    # Regression: the click planned the title on a fire-and-forget task —
    # the targeting fetch and the plan's creation — so a crash or restart
    # lost the person's Download.
    test "the click records the owed plan as a job and asks TMDB nothing" do
      Req.Test.stub(:tmdb, fn _conn -> flunk("the click must not ask TMDB") end)

      {:ok, inserts} =
        MediaCentaur.JobRuns.capture_inserts(fn ->
          Plans.plan_title(movie_title(), approval_policy: "automatic")
        end)

      assert [%{args: args}] =
               Enum.filter(inserts, &(&1.worker == "MediaCentaur.Acquisition.Jobs.PlanTitle"))

      assert %{"tmdb_id" => 246_813, "media_type" => "movie", "approval_policy" => "automatic"} = args
      assert Plans.list_drafts() == []
    end

    test "a movie plans with the given policy" do
      assert :ok = Plans.plan_title(movie_title(), approval_policy: "automatic")
      MediaCentaur.JobRuns.run_enqueued_jobs()

      [plan] = Plans.list_drafts()
      assert plan.tmdb_type == "movie"
      assert plan.tmdb_id == "246813"
      assert plan.year == 2005
      assert plan.approval_policy == "automatic"
      assert plan.origin == "manual"
    end

    test "a movie resolves its IMDb id from TMDB — the snapshot carries none" do
      MediaCentaur.TmdbStubs.stub_get_movie("246813", %{
        "title" => "Sample Movie",
        "imdb_id" => "tt0137523"
      })

      assert :ok = Plans.plan_title(movie_title())
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [%{imdb_id: "tt0137523"}] = Plans.list_drafts()
    end

    test "the policy defaults to review" do
      assert :ok = Plans.plan_title(movie_title())
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert [%{approval_policy: "review"}] = Plans.list_drafts()
    end

    test "a series with :first_missing_season plans season 1's pickable episodes, no tracking" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert :ok =
               Plans.plan_title(show_title(), scope: :first_missing_season, approval_policy: "automatic")

      MediaCentaur.JobRuns.run_enqueued_jobs()

      [plan] = Plans.list_drafts()
      assert plan.approval_policy == "automatic"

      assert Enum.map(Plans.units_for(plan.id), &{&1.season_number, &1.episode_number}) ==
               [{1, 1}, {1, 2}]

      assert ReleaseTracking.get_item_by_tmdb(246_810, :tv_series) == nil
    end

    test "a series with :latest_season plans the latest aired season's pickable episodes" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert :ok = Plans.plan_title(show_title(), scope: :latest_season)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      [plan] = Plans.list_drafts()

      assert Enum.map(Plans.units_for(plan.id), &{&1.season_number, &1.episode_number}) ==
               [{2, 1}]

      refute ReleaseTracking.get_item_by_tmdb(246_810, :tv_series)
    end

    test "a series with :everything plans every pickable episode and follows nothing" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert :ok = Plans.plan_title(show_title(), scope: :everything)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      [plan] = Plans.list_drafts()
      assert length(Plans.units_for(plan.id)) == 3

      # "Download all" downloads what has aired. It says nothing about
      # what is still to come, so it starts following nothing.
      refute ReleaseTracking.get_item_by_tmdb(246_810, :tv_series)
    end

    test "a TMDB failure leaves no plan, and the job will ask again" do
      Req.Test.stub(:tmdb, fn conn -> Plug.Conn.send_resp(conn, 500, "") end)

      assert :ok = Plans.plan_title(show_title(), scope: :first_missing_season)
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert Plans.list_drafts() == []
    end

    test "nothing to plan is logged once, by title and id, and leaves no plan" do
      MediaCentaur.TmdbStubs.stub_unaired_series_for_targeting()

      unaired =
        Title.new!(%{tmdb_id: 246_811, media_type: :tv_series, name: "Unaired Show", year: "2199"})

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert :ok = Plans.plan_title(unaired, scope: :first_missing_season)
          MediaCentaur.JobRuns.run_enqueued_jobs()
        end)

      assert log =~ "nothing to plan — Unaired Show tmdb:246811"
      assert Plans.list_drafts() == []
    end
  end

  describe "create_title_plan_by_id/3" do
    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client()
      :ok
    end

    test "plans a film from its TMDB id alone, as the caller's policy says" do
      MediaCentaur.TmdbStubs.stub_get_movie("246813", %{
        "title" => "Sample Movie",
        "release_date" => "2005-01-01"
      })

      assert {:ok,
              %MediaCentaur.Acquisition.Plans.Plan{
                approval_policy: "automatic",
                tmdb_id: "246813",
                title: "Sample Movie"
              }} =
               Plans.create_title_plan_by_id(246_813, :movie, approval_policy: "automatic")
    end

    test "a TMDB id that does not exist is not found" do
      Req.Test.stub(:tmdb, fn conn -> Plug.Conn.send_resp(conn, 404, "{}") end)

      assert {:error, :not_found} = Plans.create_title_plan_by_id(999, :movie)
    end

    test "refuses while Prowlarr is not configured" do
      :ok = MediaCentaur.ProwlarrStubs.mark_unconfigured!()

      assert {:error, :not_configured} = Plans.create_title_plan_by_id(246_813, :movie)
    end

    test "a film the library already has is nothing to plan" do
      MediaCentaur.TmdbStubs.stub_get_movie("246813", %{"title" => "Sample Movie"})
      movie = create_standalone_movie(%{name: "Sample Movie"})
      create_external_id(%{movie_id: movie.id, source: "tmdb", external_id: "246813"})
      create_linked_file(%{movie_id: movie.id})

      assert {:error, :nothing_to_plan} = Plans.create_title_plan_by_id(246_813, :movie)
      assert Plans.list_drafts() == []
    end

    test "a film already being downloaded or planned is refused as an overlap" do
      MediaCentaur.TmdbStubs.stub_get_movie("246813", %{"title" => "Sample Movie"})
      create_pursuit(%{tmdb_id: "246813", tmdb_type: "movie", title: "Sample Movie", origin: "manual"})

      assert {:error, {:overlap, _units}} = Plans.create_title_plan_by_id(246_813, :movie)
      assert Plans.list_drafts() == []
    end

    test "a repeated request for a film with an open plan does not create another" do
      MediaCentaur.TmdbStubs.stub_get_movie("246813", %{"title" => "Sample Movie"})
      assert {:ok, _plan} = Plans.create_title_plan_by_id(246_813, :movie)

      assert {:error, {:overlap, _units}} = Plans.create_title_plan_by_id(246_813, :movie)
      assert length(Plans.list_drafts()) == 1
    end

    test "a series leaves out the episodes already being downloaded" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      create_pursuit(%{
        tmdb_id: "246810",
        tmdb_type: "tv",
        title: "Sample Show",
        origin: "manual",
        season_number: 1,
        episode_number: 1
      })

      assert {:ok, plan} =
               Plans.create_title_plan_by_id(246_810, :tv_series, scope: :first_missing_season)

      assert Enum.map(Plans.units_for(plan.id), &{&1.season_number, &1.episode_number}) == [{1, 2}]
    end

    test "a series whose seasons TMDB cannot answer is an upstream error" do
      MediaCentaur.TmdbStubs.stub_routes([
        {"/tv/246810/season/1", {:error, 500}},
        {"/tv/246810", MediaCentaur.TmdbStubs.series_universe_tv()}
      ])

      assert {:error, :upstream_error} = Plans.create_title_plan_by_id(246_810, :tv_series)
    end

    test "a series can be asked for chosen episodes" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert {:ok, plan} =
               Plans.create_title_plan_by_id(246_810, :tv_series, scope: {:episodes, [{2, nil}, {1, 2}]})

      assert Enum.map(Plans.units_for(plan.id), &{&1.season_number, &1.episode_number}) == [
               {1, 2},
               {2, 1}
             ]
    end

    test "a series whose scope is entirely claimed is refused, not moved on to the next season" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert {:ok, _plan} =
               Plans.create_title_plan_by_id(246_810, :tv_series, scope: :first_missing_season)

      assert {:error, {:overlap, [{1, 1}, {1, 2}]}} =
               Plans.create_title_plan_by_id(246_810, :tv_series, scope: :first_missing_season)

      assert length(Plans.list_drafts()) == 1
    end
  end

  describe "replan/2" do
    test "clears the error the previous run recorded" do
      {:ok, plan} = Plans.create_movie_plan(%{tmdb_id: "246813", title: "Sample Movie"})
      plan = force_attrs(plan, %{status: "ready", error: "search failed: Sample Movie"})

      assert {:ok, %{status: "planning", error: nil}} = Plans.replan(plan)
    end
  end

  describe "awaiting_approval?/1 and wrong-state discards" do
    test "a ready plan on review waits for a person; a planning or committed one does not" do
      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      refute Plans.awaiting_approval?(plan)

      MediaCentaur.JobRuns.run_enqueued_jobs()
      {:ok, ready} = Plans.fetch(plan.id)

      assert ready.status == "ready"
      assert Plans.awaiting_approval?(ready)
    end

    test "a plan already discarded cannot be discarded again" do
      {:ok, plan} = Plans.create_series_plan(selection(), [{2, 1}])
      {:ok, discarded} = Plans.discard(plan)

      assert {:error, :not_ready} = Plans.discard(discarded)
    end

    test "an id that is not a UUID is simply not found" do
      assert {:error, :not_found} = Plans.fetch("not-a-uuid")
    end
  end

  describe "create_title_plan/2" do
    alias MediaCentaur.Acquisition.Plans.Plan
    alias MediaCentaur.TMDB.Title

    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client()
      :ok
    end

    test "a movie returns its plan, stamped with the policy" do
      assert {:ok, %Plan{} = plan} = Plans.create_title_plan(movie_title(), approval_policy: "automatic")
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert plan.tmdb_type == "movie"
      assert plan.tmdb_id == "246813"
      assert plan.approval_policy == "automatic"
      assert plan.origin == "manual"
      assert [%Plan{id: id}] = Plans.list_drafts()
      assert id == plan.id
    end

    test "the policy defaults to review" do
      assert {:ok, %Plan{approval_policy: "review"}} = Plans.create_title_plan(movie_title())
      MediaCentaur.JobRuns.run_enqueued_jobs()
    end

    test "a series with :first_missing_season plans season 1's pickable episodes" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert {:ok, %Plan{} = plan} =
               Plans.create_title_plan(show_title(),
                 scope: :first_missing_season,
                 approval_policy: "review"
               )

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert plan.tmdb_type == "tv"
      assert plan.approval_policy == "review"

      assert Enum.map(Plans.units_for(plan.id), &{&1.season_number, &1.episode_number}) ==
               [{1, 1}, {1, 2}]
    end

    test "a series with :everything plans every pickable episode" do
      MediaCentaur.TmdbStubs.stub_series_universe_for_targeting()

      assert {:ok, %Plan{} = plan} = Plans.create_title_plan(show_title(), scope: :everything)
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert length(Plans.units_for(plan.id)) == 3
    end

    test "a series with nothing pickable is :nothing_to_plan and leaves no plan" do
      MediaCentaur.TmdbStubs.stub_unaired_series_for_targeting()

      unaired =
        Title.new!(%{tmdb_id: 246_811, media_type: :tv_series, name: "Unaired Show", year: "2199"})

      assert {:error, :nothing_to_plan} = Plans.create_title_plan(unaired, scope: :first_missing_season)
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert Plans.list_drafts() == []
    end

    test "a TMDB failure returns the error and leaves no plan" do
      Req.Test.stub(:tmdb, fn conn -> Plug.Conn.send_resp(conn, 500, "") end)

      assert {:error, _reason} = Plans.create_title_plan(show_title(), scope: :first_missing_season)
      MediaCentaur.JobRuns.run_enqueued_jobs()
      assert Plans.list_drafts() == []
    end
  end
end
