defmodule MediaCentaur.Acquisition.Jobs.PursueTargetTest do
  @moduledoc """
  Defensive checks on the worker that should NEVER reach Prowlarr.

  The architectural primary defense is that `Satisfy` / `Exhaust` /
  `Cancel` cancel in-flight targets at terminal-pursuit transition, so
  the worker's next wake sees a cancelled target and early-exits via the
  pre-existing target-status guard. This test asserts the second layer:
  even if a `seeking` target row somehow survives on a terminal pursuit
  (race, manual DB edit, code path that bypasses the cleanup), the worker
  must not call Prowlarr — pursuit state is the authority.
  """
  use MediaCentaur.DataCase, async: false
  use Oban.Testing, repo: MediaCentaur.Repo, engine: Oban.Engines.Lite

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Jobs.{GrabTarget, PursueTarget}
  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Units
  alias MediaCentaur.Acquisition.Targets
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.ProwlarrStubs

  setup do
    # Install a stub that crashes if invoked — any Prowlarr call is a
    # bug since the worker should early-exit before reaching the network.
    Req.Test.stub(:prowlarr, fn _conn -> flunk("Prowlarr must not be called") end)

    # The worker refuses to search an unconfigured Prowlarr. Configuration
    # is the durable half; `IntegrationAvailability` is the runtime half
    # these tests drive.
    :ok = ProwlarrStubs.mark_ready!()

    :ok
  end

  # Shared fixtures — two describes build the same seeking movie target
  # and drive the same Prowlarr stub.

  defp movie_release(title, guid, attrs) do
    Map.merge(
      %{"title" => title, "guid" => guid, "indexerId" => 1, "indexer" => "indexer-a"},
      Map.new(attrs, fn {key, value} -> {to_string(key), value} end)
    )
  end

  # The stored season the retry job reads an episode's air date from:
  # `air_dates` maps episode number to an ISO date.
  defp store_season(tmdb_id, season_number, air_dates) do
    episodes =
      for {episode_number, air_date} <- air_dates do
        %{"episode_number" => episode_number, "air_date" => air_date}
      end

    {:ok, _record} =
      MediaCentaur.TMDB.Store.record_season_fetched(
        tmdb_id,
        season_number,
        %{"season_number" => season_number, "episodes" => episodes},
        nil
      )

    :ok
  end

  defp seeking_movie_target do
    {_pursuit, target} =
      create_pursuit_with_target(%{
        status: "seeking",
        title: "Sample Movie",
        year: 2005
      })

    target
  end

  describe "perform/1 — pursuit-state guard" do
    for terminal_state <- ["satisfied", "exhausted", "cancelled"] do
      test "early-exits for #{terminal_state} pursuit even when target is seeking" do
        {_pursuit, target} =
          create_pursuit_with_target(%{state: unquote(terminal_state), status: "seeking"})

        assert {:ok, :pursuit_terminal} =
                 PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})
      end
    end
  end

  describe "movie search — best of every query, not the first that hits" do
    # Same defect as the plan runner's movie terms, on the unattended
    # path: the movie queries are alternate phrasings of ONE want, so
    # halting on the first that yields an acceptable release let the year
    # term decide the quality ceiling. Nobody clicks "Find more" on a
    # snooze-retry loop, so an auto-grabbed movie kept the worse copy
    # permanently.

    defp stub_movie_queries(results_by_query) do
      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/api/v1/indexer"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/indexerstatus"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/search"} ->
            %{"query" => query} = URI.decode_query(conn.query_string)
            Req.Test.json(conn, Map.get(results_by_query, query, []))

          {"POST", "/api/v1/search"} ->
            Req.Test.json(conn, %{"approved" => true})
        end
      end)
    end

    test "grabs the better release found behind the year-less query" do
      stub_movie_queries(%{
        "Sample Movie 2005" => [
          movie_release("Sample.Movie.2005.1080p.BluRay.H.264-GRP", "year-1080p", %{seeders: 40})
        ],
        "Sample Movie" => [
          movie_release(
            "Sample.Movie.2004.2160p.BluRay.REMUX.HEVC.DTS-HD.MA.5.1-GRP",
            "drift-4k",
            %{seeders: 3}
          )
        ]
      })

      {_pursuit, target} =
        create_pursuit_with_target(%{
          status: "seeking",
          title: "Sample Movie",
          year: 2005
        })

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert MediaCentaur.Repo.reload!(target).prowlarr_guid == "drift-4k"
    end

    test "grabs break a tie when the indexer reports no seeders (usenet)" do
      stub_movie_queries(%{
        "Sample Movie 2005" => [],
        "Sample Movie" => [
          movie_release("Sample.Movie.2005.1080p.WEB-DL.H.264-LOW", "few-grabs", %{grabs: 12}),
          movie_release("Sample.Movie.2005.1080p.WEB-DL.H.264-HIGH", "many-grabs", %{grabs: 480})
        ]
      })

      {_pursuit, target} =
        create_pursuit_with_target(%{
          status: "seeking",
          title: "Sample Movie",
          year: 2005
        })

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert MediaCentaur.Repo.reload!(target).prowlarr_guid == "many-grabs"
    end

    test "never grabs a cam, even one whose title claims 1080p" do
      stub_movie_queries(%{
        "Sample Movie 2005" => [
          movie_release("Sample.Movie.2005.CAM-Rip-GRP.1080p-Korean", "cam-copy", %{grabs: 900})
        ],
        "Sample Movie" => []
      })

      {_pursuit, target} =
        create_pursuit_with_target(%{
          status: "seeking",
          title: "Sample Movie",
          year: 2005
        })

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert MediaCentaur.Repo.reload!(target).prowlarr_guid == nil
    end
  end

  describe "the release the search chooses" do
    # Regression: only a failed release was recorded, so a wrong release that
    # landed could be found and grabbed again.
    test "is recorded as tried and handed to the grab job" do
      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/api/v1/search"} ->
            Req.Test.json(conn, [
              %{
                "title" => "Sample.Movie.2005.1080p.WEB-DL.H264-GRP",
                "guid" => "found-1",
                "indexerId" => 1
              }
            ])

          {"POST", "/api/v1/search"} ->
            flunk("the grab is the grab job's")
        end
      end)

      {pursuit, target} = create_pursuit_with_target(%{title: "Sample Movie", year: 2005})

      assert :ok = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert %{status: "grabbing", prowlarr_guid: "found-1"} = MediaCentaur.Repo.reload!(target)
      assert pursuit_unit(pursuit).tried_release_guids == ["found-1"]
      assert_enqueued(worker: GrabTarget, args: %{target_id: target.id})
    end
  end

  describe "a replacement search for an episode" do
    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client()

      {pursuit, target} =
        create_pursuit_with_target(%{
          tmdb_id: "500",
          tmdb_type: "tv",
          title: "Sample Show",
          origin: "manual",
          season_number: 1,
          episode_number: 3,
          status: "seeking",
          tried_release_guids: ["dead-1"]
        })

      %{pursuit: pursuit, target: target}
    end

    defp stub_indexer(results_by_query) do
      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/api/v1/indexer"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/indexerstatus"} ->
            Req.Test.json(conn, [])

          {"GET", "/api/v1/search"} ->
            %{"query" => query} = URI.decode_query(conn.query_string)
            Req.Test.json(conn, Map.get(results_by_query, query, []))
        end
      end)
    end

    defp single(guid, attrs \\ %{}) do
      Map.merge(
        %{
          "title" => "Sample.Show.S01E03.1080p.WEB-DL-#{guid}",
          "guid" => guid,
          "indexerId" => 1,
          "indexer" => "indexer-a",
          "size" => 2_000_000_000,
          "grabs" => 40,
          "publishDate" => "2026-04-01T00:00:00Z"
        },
        attrs
      )
    end

    defp season_pack do
      %{
        "title" => "Sample.Show.S01.1080p.WEB-DL",
        "guid" => "pack-s01",
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "size" => 20_000_000_000,
        "grabs" => 40,
        "publishDate" => "2026-04-01T00:00:00Z"
      }
    end

    defp exhausted_events(pursuit) do
      pursuit.id |> Pursuits.events_for() |> Enum.filter(&(&1.kind == "pursuit_exhausted"))
    end

    # Owner report 2026-12-26: three downloads of one episode each replaced
    # their first release with the same three dead ones, because the search
    # knew only what its own download had tried.
    test "skips a release that failed in an earlier download of the episode", %{target: target} do
      create_pursuit(%{
        tmdb_id: "500",
        tmdb_type: "tv",
        title: "Sample Show",
        origin: "manual",
        season_number: 1,
        episode_number: 3,
        state: "exhausted",
        tried_release_guids: ["dead-2"]
      })

      stub_indexer(%{
        "Sample Show S01E03" => [single("dead-1"), single("dead-2", %{"grabs" => 900}), single("fresh")]
      })

      assert :ok = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert MediaCentaur.Repo.reload!(target).prowlarr_guid == "fresh"
    end

    test "with nothing left untried the episode gives up at once", %{pursuit: pursuit, target: target} do
      stub_indexer(%{"Sample Show S01E03" => [single("dead-1")]})

      assert :ok = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert %{status: "failed", cancelled_reason: "no_release_left"} = MediaCentaur.Repo.reload!(target)
      assert Units.single!(pursuit.id).state == "exhausted"
      assert MediaCentaur.Repo.reload!(pursuit).state == "exhausted"

      assert [%{payload: %{"reason" => "no_release_left", "attempt_count" => 1}}] =
               exhausted_events(pursuit)
    end

    test "the reason says when the releases left are outside the quality settings", %{
      pursuit: pursuit,
      target: target
    } do
      stub_indexer(%{
        "Sample Show S01E03" => [
          single("dead-1"),
          single("low", %{"title" => "Sample.Show.S01E03.480p.WEB-DL"})
        ]
      })

      assert :ok = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert %{status: "failed", cancelled_reason: "outside_quality"} = MediaCentaur.Repo.reload!(target)
      assert [%{payload: %{"reason" => "outside_quality"}}] = exhausted_events(pursuit)
    end

    # F5 (spec 2026-09-17): an episode that survives only inside a season
    # pack was invisible to the episode term. The search that comes up empty
    # runs the wider terms once and, when a pack contains the episode, asks.
    test "a pack that has the episode is asked about instead", %{pursuit: pursuit, target: target} do
      stub_indexer(%{"Sample Show S01E03" => [], "Sample Show S01" => [season_pack()]})

      assert {:ok, :needs_decision} =
               PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert MediaCentaur.Repo.reload!(target).status == "seeking"
      assert %{awaiting_decision_at: %DateTime{}, state: "active"} = Units.lead(pursuit.id)

      assert [
               %{
                 payload: %{
                   "prompt" => "Only a pack has this episode. Picking it downloads the whole pack."
                 }
               }
             ] =
               pursuit.id
               |> Pursuits.events_for()
               |> Enum.filter(&(&1.kind == "user_decision_requested"))
    end

    test "a pack flagged as bait is not a pack that has the episode", %{target: target} do
      bait = Map.put(season_pack(), "size", 1024)
      stub_indexer(%{"Sample Show S01E03" => [], "Sample Show S01" => [bait]})

      assert :ok = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})
      assert MediaCentaur.Repo.reload!(target).status == "failed"
    end

    test "a pack posted before the episode aired is not a pack that has it", %{target: target} do
      store_season(500, 1, %{3 => "2026-05-01"})
      stub_indexer(%{"Sample Show S01E03" => [], "Sample Show S01" => [season_pack()]})

      assert :ok = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})
      assert MediaCentaur.Repo.reload!(target).status == "failed"
    end
  end

  describe "the episodes of one failed release" do
    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client()
      :ok = create_stored_series("500", %{1 => 3})
    end

    # Three episodes whose season pack failed: each is left searching, as
    # `FailTarget` leaves them.
    defp searching_episodes do
      attrs = %{season_number: 1, tried_release_guids: ["dead-pack"]}

      pursuit =
        create_pursuit(
          Map.merge(attrs, %{
            tmdb_id: "500",
            tmdb_type: "tv",
            title: "Sample Show",
            origin: "manual",
            episode_number: 1
          })
        )

      for position <- 1..2 do
        create_pursuit_unit(
          pursuit,
          Map.merge(attrs, %{episode_number: position + 1, position: position})
        )
      end

      {:ok, targets} = Targets.seek_again(pursuit, Units.for_pursuit(pursuit.id))
      {pursuit, targets}
    end

    defp pack(guid) do
      %{
        "title" => "Sample.Show.S01.1080p.WEB-DL-#{guid}",
        "guid" => guid,
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "size" => 20_000_000_000,
        "grabs" => 40
      }
    end

    defp episode(number, guid) do
      %{
        "title" => "Sample.Show.S01E0#{number}.1080p.WEB-DL-#{guid}",
        "guid" => guid,
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "size" => 2_000_000_000,
        "grabs" => 40
      }
    end

    defp stub_queries(results_by_query) do
      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/api/v1/search"} ->
            %{"query" => query} = URI.decode_query(conn.query_string)
            Req.Test.json(conn, Map.get(results_by_query, query, []))

          _other ->
            Req.Test.json(conn, [])
        end
      end)
    end

    defp run(target), do: PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

    defp current_targets(pursuit),
      do: pursuit.id |> Units.for_pursuit() |> Enum.map(&Units.current_target/1)

    # The opening case of the campaign: a failed ten-episode pack was
    # replaced by nine single episodes, which failed for the same reason.
    test "get one pack together when another fits them" do
      {pursuit, [first | followers]} = searching_episodes()
      stub_queries(%{"Sample Show S01" => [pack("dead-pack"), pack("pack-2")]})

      assert :ok = run(first)

      assert [%{id: id, status: "grabbing", prowlarr_guid: "pack-2"}, %{id: id}, %{id: id}] =
               current_targets(pursuit)

      assert [_one_grab] = all_enqueued(worker: GrabTarget)
      assert Enum.all?(Units.for_pursuit(pursuit.id), &("pack-2" in &1.tried_release_guids))

      # The other episodes' searches have nothing left to do.
      for follower <- followers, do: assert({:ok, _done} = run(follower))
      assert [_still_one] = all_enqueued(worker: GrabTarget)
    end

    test "each get a release of their own when no pack is left, and one with none gives up" do
      {pursuit, [first | _followers]} = searching_episodes()

      stub_queries(%{
        "Sample Show S01" => [pack("dead-pack")],
        "Sample Show S01E01" => [episode(1, "single-1")],
        "Sample Show S01E02" => [episode(2, "single-2")]
      })

      assert :ok = run(first)

      assert [
               %{status: "grabbing", prowlarr_guid: "single-1"},
               %{status: "grabbing", prowlarr_guid: "single-2"},
               %{status: "failed", cancelled_reason: "no_release_left"}
             ] = current_targets(pursuit)

      assert [_first, _second] = all_enqueued(worker: GrabTarget)

      assert [%{state: "active"}, %{state: "active"}, %{state: "exhausted"}] =
               Units.for_pursuit(pursuit.id)
    end

    # A search that did not run says nothing about what exists.
    test "a search the indexer fails holds the run: nothing gives up" do
      {pursuit, [first | _followers]} = searching_episodes()
      Req.Test.stub(:prowlarr, fn conn -> Plug.Conn.send_resp(conn, 500, "boom") end)

      assert {:snooze, 60} = run(first)

      assert Enum.all?(current_targets(pursuit), &(&1.status == "seeking"))
      assert Enum.all?(Units.for_pursuit(pursuit.id), &(&1.state == "active"))
      assert Repo.reload!(first).last_attempt_outcome == "prowlarr_error"
    end

    test "an episode waiting for a person's pick is left to them" do
      {pursuit, [first | _followers]} = searching_episodes()
      [_one, _two, asked] = Units.for_pursuit(pursuit.id)
      force_attrs(asked, %{awaiting_decision_at: ~U[2026-12-27 00:00:00Z]})

      stub_queries(%{
        "Sample Show S01E01" => [episode(1, "single-1")],
        "Sample Show S01E02" => [episode(2, "single-2")]
      })

      assert :ok = run(first)

      assert [%{status: "grabbing"}, %{status: "grabbing"}, %{status: "seeking"}] =
               current_targets(pursuit)

      assert Repo.reload!(asked).state == "active"
    end
  end

  describe "an episode's release posted before the episode aired" do
    setup do
      MediaCentaur.TmdbStubs.setup_tmdb_client()

      {_pursuit, target} =
        create_pursuit_with_target(%{
          tmdb_id: "500",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 3,
          status: "seeking"
        })

      %{target: target}
    end

    defp episode_release(published) do
      %{
        "title" => "Sample.Show.S01E03.1080p.WEB-DL",
        "guid" => "single-s01e03",
        "indexerId" => 1,
        "indexer" => "indexer-a",
        "size" => 2_000_000_000,
        "grabs" => 40,
        "publishDate" => published
      }
    end

    test "is not grabbed", %{target: target} do
      store_season(500, 1, %{3 => "2026-05-01"})
      stub_indexer(%{"Sample Show S01E03" => [episode_release("2026-04-01T00:00:00Z")]})

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert %{status: "failed", prowlarr_guid: nil} = MediaCentaur.Repo.reload!(target)
    end
  end

  describe "a film that has opened in theaters and has no home release yet" do
    # The reported fake: a retail-quality name posted the day after the
    # cinema opening, a real video file inside, an executable beside it.
    # Nothing in the name or the size gives it away; the calendar does.
    setup do
      {_pursuit, target} =
        create_pursuit_with_target(%{
          tmdb_id: "700",
          tmdb_type: "movie",
          title: "Sample Movie",
          year: 2026,
          status: "seeking"
        })

      %{target: target}
    end

    defp store_movie(us_dates) do
      {:ok, _record} =
        MediaCentaur.TMDB.Store.record_fetched(
          {700, :movie},
          %{
            "id" => 700,
            "title" => "Sample Movie",
            "release_date" => "2026-12-18",
            "release_dates" => %{
              "results" => [
                %{
                  "iso_3166_1" => "US",
                  "release_dates" =>
                    Enum.map(us_dates, fn {type, date} ->
                      %{"type" => type, "release_date" => "#{date}T00:00:00.000Z"}
                    end)
                }
              ]
            }
          },
          nil
        )

      :ok
    end

    defp stub_every_query(releases) do
      Req.Test.stub(:prowlarr, fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/api/v1/search"} -> Req.Test.json(conn, releases)
          {"GET", _status_path} -> Req.Test.json(conn, [])
          {"POST", "/api/v1/search"} -> Req.Test.json(conn, %{"approved" => true})
        end
      end)
    end

    defp retail_release(published) do
      movie_release("Sample Movie 2026 1080p WEB h264-GRP", "retail-copy", %{
        size: 2_655_673_986,
        seeders: 900,
        publishDate: published
      })
    end

    test "a retail-quality release posted the day after the opening is not grabbed", %{target: target} do
      store_movie([{3, "2026-12-18"}])
      stub_every_query([retail_release("2026-12-19T08:00:00Z")])

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert %{status: "failed", prowlarr_guid: nil} = MediaCentaur.Repo.reload!(target)
    end

    test "it stays refused once the home release has come — it was posted before one existed", %{
      target: target
    } do
      store_movie([{3, "2026-12-18"}, {4, "2027-02-02"}])
      stub_every_query([retail_release("2026-12-19T08:00:00Z")])

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert %{status: "failed", prowlarr_guid: nil} = MediaCentaur.Repo.reload!(target)
    end

    test "a release posted on the home release date is grabbed", %{target: target} do
      store_movie([{3, "2026-12-18"}, {4, "2027-02-02"}])
      stub_every_query([retail_release("2027-02-02T06:00:00Z")])

      PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      assert MediaCentaur.Repo.reload!(target).prowlarr_guid == "retail-copy"
    end
  end

  describe "held work — a known-down integration is not asked" do
    # A search never spends a Prowlarr request while Prowlarr is known down.
    # It is held — no request, no stamp — and asks again at the probe cadence.
    # The hand-off to the download client is the grab job's to hold.

    test "Prowlarr down: no search, snoozed at the probe cadence" do
      {:changed, _state} = IntegrationAvailability.report(:prowlarr, {:down, :unreachable})
      target = seeking_movie_target()
      Req.Test.stub(:prowlarr, fn _conn -> flunk("Prowlarr must not be called while down") end)

      assert {:snooze, 60} = PursueTarget.perform(%Oban.Job{args: %{"target_id" => target.id}})

      reloaded = MediaCentaur.Repo.reload!(target)
      assert reloaded.status == "seeking"
      assert reloaded.last_attempt_outcome == target.last_attempt_outcome
      assert reloaded.next_attempt_at == target.next_attempt_at
    end
  end
end
