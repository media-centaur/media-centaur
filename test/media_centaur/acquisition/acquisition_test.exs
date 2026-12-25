defmodule MediaCentaur.AcquisitionTest do
  use MediaCentaur.DataCase, async: false
  use Oban.Testing, repo: MediaCentaur.Repo, engine: Oban.Engines.Lite

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.CancelReasons
  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.Corpus
  alias MediaCentaur.ProwlarrStubs
  alias MediaCentaur.Acquisition.Targets
  alias MediaCentaur.Acquisition.{Target, TargetEvents}
  alias MediaCentaur.Search.SearchResult
  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.{Event, Pursuit, Units}
  alias MediaCentaur.Acquisition.ViewModels.Alternative
  alias MediaCentaur.Repo
  alias MediaCentaur.TmdbStubs

  setup do
    # A PursueTarget run calls Prowlarr.search — install an
    # empty-response stub so the worker snoozes cleanly instead of
    # crashing.
    Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

    # TV pursuit re-searches consult cour segmentation (a TMDB season
    # fetch). Stub it to an empty season so the worker degrades to the
    # regular queries instead of reaching the network (no TMDB in tests).
    MediaCentaur.TmdbStubs.setup_tmdb_client(self())
    Req.Test.stub(:tmdb, fn conn -> Req.Test.json(conn, %{"episodes" => []}) end)

    # The worker holds an unconfigured Prowlarr instead of searching it.
    :ok = ProwlarrStubs.mark_ready!()

    :ok
  end

  describe "PursueTarget snooze — next_attempt_at denormalisation" do
    # The suite-level setup stubs Prowlarr with empty results, so the
    # worker runs through `handle_no_results/3` and snoozes — perfect
    # for asserting that `next_attempt_at` lands on the target row in
    # the same transaction.
    test "writes next_attempt_at when snoozing after a no-results attempt" do
      before = DateTime.utc_now()
      target = create_target(%{tmdb_id: "snooze-1", title: "Sample Movie"})

      assert {:snooze, _seconds} =
               perform_job(MediaCentaur.Acquisition.Jobs.PursueTarget, %{
                 "target_id" => target.id
               })

      after_call = DateTime.utc_now()

      latest = Repo.get!(Target, target.id)

      assert latest.status == "seeking"
      assert %DateTime{} = latest.next_attempt_at
      # First-attempt snooze is 4h (2^0 * 4); allow a wide window.
      assert DateTime.diff(latest.next_attempt_at, before, :second) >= 3600
      assert DateTime.diff(latest.next_attempt_at, after_call, :second) >= 3600
    end
  end

  describe "pick_target/2 — manual unified path" do
    setup do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      :ok
    end

    test "records a manual-origin target owed its grab; the grab lands it as acquired" do
      result = %SearchResult{
        title: "Sample.Movie.2010.2160p.UHD.BluRay.REMUX-FGT",
        guid: "manual-guid-1",
        indexer_id: 1,
        quality: :uhd_4k
      }

      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, %{}) end)

      assert {:ok, %Target{} = target} = Acquisition.pick_target(result, "Sample Movie 2010")

      assert target.origin == "manual"
      assert target.prowlarr_guid == "manual-guid-1"
      assert target.status == "grabbing"

      MediaCentaur.JobRuns.run_enqueued_jobs()

      acquired = Repo.reload!(target)
      assert acquired.status == "acquired"
      assert acquired.quality == "4K"

      pursuit = Repo.get!(Pursuit, target.pursuit_id)
      assert pursuit.recipe_type == "prowlarr_query"
      assert pursuit.manual_query == "Sample Movie 2010"

      assert_received %TargetEvents.Picked{target: %Target{origin: "manual"}}
    end

    test "a release Prowlarr refuses: the pick stays recorded and its pursuit searches again" do
      result = %SearchResult{title: "Bad", guid: "fail-1", indexer_id: 1, quality: :hd_1080p}

      Req.Test.stub(:prowlarr, fn conn ->
        case conn.method do
          "POST" -> Plug.Conn.send_resp(conn, 400, "refused")
          _search -> Req.Test.json(conn, [])
        end
      end)

      assert {:ok, %Target{} = picked} = Acquisition.pick_target(result, "bad")
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert %Target{status: "failed", cancelled_reason: "grab_refused"} = Repo.reload!(picked)
      [unit] = Units.for_pursuit(picked.pursuit_id)
      refute unit.current_target_id == picked.id
      assert "fail-1" in unit.tried_release_guids
    end

    test "returns :not_configured when Prowlarr is not configured" do
      :persistent_term.put(
        {MediaCentaur.Settings.Config, :config},
        Map.put(:persistent_term.get({MediaCentaur.Settings.Config, :config}), :prowlarr_url, nil)
      )

      result = %SearchResult{title: "T", guid: "g", indexer_id: 1, quality: :uhd_4k}
      assert {:error, :not_configured} = Acquisition.pick_target(result, "t")
    end
  end

  describe "statuses_for_releases/1" do
    test "returns a map keyed by (tmdb_id, tmdb_type, season, episode) → {pursuit, target}" do
      {_pursuit, movie_target} =
        create_pursuit_with_target(%{tmdb_id: "100", tmdb_type: "movie", title: "M"})

      {_pursuit, episode_target} =
        create_pursuit_with_target(%{
          tmdb_id: "200",
          tmdb_type: "tv",
          title: "S",
          season_number: 3,
          episode_number: 4
        })

      {_pursuit, season_pack_target} =
        create_pursuit_with_target(%{
          tmdb_id: "200",
          tmdb_type: "tv",
          title: "S",
          season_number: 5
        })

      keys = [
        {"100", "movie", nil, nil},
        {"200", "tv", 3, 4},
        {"200", "tv", 5, nil},
        # not-present key — should be absent from result map
        {"999", "movie", nil, nil}
      ]

      result = Acquisition.statuses_for_releases(keys)

      assert {_, %Target{id: id1}} = result[{"100", "movie", nil, nil}]
      assert id1 == movie_target.id

      assert {_, %Target{id: id2}} = result[{"200", "tv", 3, 4}]
      assert id2 == episode_target.id

      assert {_, %Target{id: id3}} = result[{"200", "tv", 5, nil}]
      assert id3 == season_pack_target.id

      refute Map.has_key?(result, {"999", "movie", nil, nil})
    end

    test "keys a plan-born pursuit by its unit's episode, and an active pursuit outranks a cancelled one" do
      identity =
        MediaCentaur.TMDB.TitleIdentity.new(%{tmdb_type: :tv, tmdb_id: "300", title: "Sample Show"})

      start = fn ->
        {:ok, pursuit} =
          MediaCentaur.Acquisition.Pursuits.Commands.Start.execute(%{
            recipe_type: "tmdb",
            identity: identity,
            origin: "manual",
            units: [%{season_number: 2, episode_number: 5, label: "S02E05"}]
          })

        pursuit
      end

      # The active pursuit is inserted first so a "last row wins" merge
      # would wrongly surface the cancelled one.
      active = start.()
      active_unit = Units.single!(active.id)
      target = create_covering_target(active, [active_unit])
      _cancelled = force_state(start.(), "cancelled")

      result = Acquisition.statuses_for_releases([{"300", "tv", 2, 5}])

      assert {%Pursuit{id: pursuit_id}, %Target{id: target_id}} = result[{"300", "tv", 2, 5}]
      assert pursuit_id == active.id
      assert target_id == target.id
    end

    test "returns an empty map for an empty input list (no DB query)" do
      assert Acquisition.statuses_for_releases([]) == %{}
    end
  end

  describe "list_auto_targets/1" do
    test ":all returns every target" do
      _t1 = create_target(%{tmdb_id: "1", title: "First"})
      _t2 = create_target(%{tmdb_id: "2", title: "Second"})

      assert targets = Targets.list_auto_targets(:all)
      assert length(targets) == 2
    end
  end

  describe "rearm_target/1" do
    setup do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      :ok
    end

    test "flips a cancelled target back to seeking, broadcasts" do
      target = create_target(%{tmdb_id: "rearm-1", title: "Comeback"})

      force_attrs(target, status: "cancelled", cancelled_reason: CancelReasons.user_request())

      assert {:ok, rearmed} = Targets.rearm_target(target.id)

      assert rearmed.status == "seeking"
      assert rearmed.cancelled_at == nil
      assert rearmed.cancelled_reason == nil
      assert_received %TargetEvents.Armed{target: %Target{}}
    end

    test "returns :not_found for unknown id" do
      assert {:error, :not_found} = Targets.rearm_target(Ecto.UUID.generate())
    end

    # Regression: the re-arm wrote `seeking` and inserted its job as two
    # statements with no transaction, ignoring the insert's result.
    test "re-arming inserts the target's PursueTarget inside the re-arm's transaction" do
      target = create_target(%{tmdb_id: "rearm-3", title: "Comeback"})
      force_attrs(target, status: "cancelled", cancelled_reason: CancelReasons.user_request())

      {result, inserts} = MediaCentaur.JobRuns.capture_inserts(fn -> Targets.rearm_target(target.id) end)

      assert {:ok, %Target{status: "seeking"}} = result

      assert [%{in_transaction?: true}] =
               Enum.filter(inserts, &(&1.worker == "MediaCentaur.Acquisition.Jobs.PursueTarget"))
    end

    # Regression: PursueTarget was unique on target_id for 300 s in states
    # that include `completed`, and a re-arm reuses the target's id — so
    # re-arming soon after its last job finished inserted nothing and left
    # the target seeking with no job behind it (ADR-077, rule 6).
    test "re-arming right after the target's last job finished enqueues a new one" do
      target = create_target(%{tmdb_id: "rearm-2", title: "Comeback"})
      force_attrs(target, status: "cancelled", cancelled_reason: CancelReasons.user_request())

      {:ok, _job} =
        Oban.insert(MediaCentaur.Acquisition.Jobs.PursueTarget.new(%{"target_id" => target.id}))

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert {:ok, %Target{status: "seeking"}} = Targets.rearm_target(target.id)

      assert_enqueued(
        worker: MediaCentaur.Acquisition.Jobs.PursueTarget,
        args: %{"target_id" => target.id},
        state: "available"
      )
    end
  end

  describe "cancel_download/1" do
    # Cancelling from the UI cancelled the download at the client and left
    # the Target row in `seeking` — nothing closed it, because
    # `Pursuits.Policy` has no rule for "the download left the queue". The
    # row is now closed on the same act.
    setup do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      :ok
    end

    test "closes the in-flight target that was pursuing the cancelled download" do
      hash = String.duplicate("a1", 20)
      target = create_target(%{tmdb_id: "cancel-dl", title: "Sample Movie"})
      force_attrs(target, status: "seeking", torrent_hash: hash)

      assert :ok = Acquisition.cancel_download(hash)

      reloaded = Repo.get!(Target, target.id)
      assert reloaded.status == "cancelled"
      assert reloaded.cancelled_reason == CancelReasons.user_request()
    end

    test "is still :ok when no target owns the download" do
      assert :ok = Acquisition.cancel_download(String.duplicate("b2", 20))
    end
  end

  describe "cancel_target/2" do
    setup do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      :ok
    end

    test "marks status cancelled, sets reason and timestamp, broadcasts" do
      target = create_target()
      reason = CancelReasons.user_request()

      assert {:ok, cancelled} = Targets.cancel_target(target.id, reason)

      assert cancelled.status == "cancelled"
      assert cancelled.cancelled_reason == reason
      assert cancelled.cancelled_at != nil

      assert_received %TargetEvents.Cancelled{target: %Target{cancelled_reason: ^reason}}
    end

    test "returns :not_found for unknown target id" do
      assert {:error, :not_found} = Targets.cancel_target(Ecto.UUID.generate(), "x")
    end
  end

  describe "pursuit linkage" do
    test "pick_target/2 (manual) creates a pursuit linked to the target" do
      result = %SearchResult{
        title: "Sample.Movie.2010.2160p.UHD.BluRay-FGT",
        guid: "manual-guid-9001",
        indexer_id: 1,
        quality: :uhd_4k
      }

      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, %{}) end)

      assert {:ok, target} = Acquisition.pick_target(result, "Sample Movie 2010")

      refute is_nil(target.pursuit_id)

      pursuit = Repo.get!(Pursuit, target.pursuit_id)
      assert pursuit.origin == "manual"
      assert pursuit.recipe_type == "prowlarr_query"
    end
  end

  describe "living-intent re-resolution from the corpus (ADR-055)" do
    test "a pivoted unit re-resolves among already-known candidates with zero search traffic" do
      # The unit already tried guid-tried; the corpus knows an
      # alternative from the original discovery. On the next worker
      # wake the alternative must be grabbed WITHOUT a fresh indexer
      # search — only the grab POST is allowed through.
      # Seeded under the SAME key the TV pursuit reads: the category is
      # part of the corpus key, so a row recorded without it is invisible.
      Corpus.record!("Sample Show S01E01", [categories: :tv], [
        %SearchResult{
          title: "Sample.Show.S01E01.1080p.WEB-DL.x264-TRIED",
          guid: "guid-tried",
          indexer_id: 1,
          quality: :hd_1080p,
          seeders: 50,
          info_hash: "aaaa000000000000000000000000000000000000"
        },
        # 4K so the young pursuit's quality-patience window (which
        # elevates the floor to uhd_4k) accepts it.
        %SearchResult{
          title: "Sample.Show.S01E01.2160p.WEB-DL.x265-GROUP",
          guid: "guid-alt",
          indexer_id: 1,
          quality: :uhd_4k,
          seeders: 10,
          info_hash: "bbbb000000000000000000000000000000000000"
        }
      ])

      {pursuit, target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1,
          status: "seeking",
          tried_release_guids: ["guid-tried"]
        })

      Req.Test.stub(:prowlarr, fn conn ->
        case conn.method do
          # The grab gotcha: grabs POST to /api/v1/search.
          "POST" -> Req.Test.json(conn, %{"approved" => true})
          method -> raise "indexer searched (#{method} #{conn.request_path}) despite a fresh corpus"
        end
      end)

      assert {:ok, _} =
               MediaCentaur.Acquisition.Jobs.PursueTarget.perform(%Oban.Job{
                 args: %{"target_id" => target.id}
               })

      reloaded = Repo.get!(Target, target.id)
      assert reloaded.status == "acquired"
      assert reloaded.prowlarr_guid == "guid-alt"

      # The tried release stayed excluded by the unit's thread.
      refute reloaded.prowlarr_guid == "guid-tried"

      assert "guid-tried" in MediaCentaur.Acquisition.Pursuits.Units.single!(pursuit.id).tried_release_guids
    end
  end

  describe "pick_targets/2 — batch collapse into one composite pursuit (ADR-055)" do
    setup do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      :ok
    end

    defp pick(term, guid) do
      %{
        term: term,
        result: %SearchResult{
          title: "#{term}.1080p.WEB-DL",
          guid: guid,
          indexer_id: 1,
          quality: :hd_1080p
        }
      }
    end

    test "three picks land as one pursuit with three units, each covered by its grabbing target" do
      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, %{}) end)

      picks = [
        pick("Sample Show S01E01", "guid-e1"),
        pick("Sample Show S01E02", "guid-e2"),
        pick("Sample Show S01E03", "guid-e3")
      ]

      assert {:ok, pairs} = Acquisition.pick_targets(picks, "Sample Show S01E{01-03}")
      assert Enum.all?(pairs, fn {_pick, outcome} -> match?({:ok, %Target{}}, outcome) end)

      # One pursuit, named for the user's braced intent.
      [pursuit] = Repo.all(Pursuit)
      assert pursuit.recipe_type == "prowlarr_query"
      assert pursuit.manual_query == "Sample Show S01E{01-03}"
      assert pursuit.title == "Sample Show S01E{01-03}"

      # Three units in selection order, each carrying its concrete query.
      units = Units.for_pursuit(pursuit.id)

      assert Enum.map(units, & &1.query) == [
               "Sample Show S01E01",
               "Sample Show S01E02",
               "Sample Show S01E03"
             ]

      # Each unit's current target is owed its grab, covers exactly that
      # unit, and the unit's thread recorded the pick.
      for {unit, guid} <- Enum.zip(units, ~w(guid-e1 guid-e2 guid-e3)) do
        target = Repo.get!(Target, unit.current_target_id)
        assert target.status == "grabbing"
        assert target.prowlarr_guid == guid
        assert [covered] = Units.covered_by(target.id)
        assert covered.id == unit.id
        assert unit.tried_release_guids == [guid]
      end

      # One pursuit_started, three release_picked events.
      events = Repo.all(Event)
      assert Enum.count(events, &(&1.kind == "pursuit_started")) == 1
      assert Enum.count(events, &(&1.kind == "release_picked")) == 3

      # A Picked broadcast per target.
      assert_received %TargetEvents.Picked{}
      assert_received %TargetEvents.Picked{}
      assert_received %TargetEvents.Picked{}
    end

    test "a grab Prowlarr refuses searches again for that unit — the others land" do
      Req.Test.stub(:prowlarr, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)

        if body =~ "guid-bad" do
          Plug.Conn.send_resp(conn, 500, "boom")
        else
          Req.Test.json(conn, %{})
        end
      end)

      picks = [pick("Sample Show S01E01", "guid-ok"), pick("Sample Show S01E02", "guid-bad")]

      assert {:ok, pairs} = Acquisition.pick_targets(picks, "Sample Show S01E{01-02}")
      assert [{_, {:ok, %Target{}}}, {_, {:ok, %Target{}}}] = pairs

      MediaCentaur.JobRuns.run_enqueued_jobs()

      [pursuit] = Repo.all(Pursuit)
      [landed, refused] = Units.for_pursuit(pursuit.id)
      assert Repo.get!(Target, landed.current_target_id).status == "acquired"
      assert Repo.get!(Target, refused.current_target_id).status == "seeking"
      assert "guid-bad" in refused.tried_release_guids
    end

    test "a single pick keeps the release title as the pursuit title (legacy naming)" do
      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, %{}) end)

      [pick] = [pick("Sample Movie 2010", "guid-solo")]

      assert {:ok, [{_, {:ok, %Target{}}}]} = Acquisition.pick_targets([pick], "Sample Movie 2010")

      [pursuit] = Repo.all(Pursuit)
      assert pursuit.title == pick.result.title
    end
  end

  describe "search_expanded/2 — brace-aware Prowlarr search" do
    test "expands a single brace list into N parallel searches and merges results" do
      # Record every query string Prowlarr receives so we can assert on
      # the fan-out shape. The stub yields a unique result per query so
      # the merged list lets us also assert dedup-by-guid works.
      test_pid = self()

      Req.Test.stub(:prowlarr, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:prowlarr_query, conn.query_params["query"] || body})

        result = %{
          "title" => "Result for #{conn.query_params["query"]}",
          "guid" => "guid-#{conn.query_params["query"]}",
          "indexerId" => 1,
          "size" => 1_000_000_000,
          "seeders" => 10,
          "leechers" => 0,
          "indexer" => "Test Indexer",
          "publishDate" => "2026-04-01T00:00:00Z"
        }

        Req.Test.json(conn, [result])
      end)

      assert {:ok, results} =
               Acquisition.search_expanded("Sample Show S01E{01,02,03}")

      # Three concrete queries fired (order is non-deterministic since
      # Task.async_stream parallelises).
      queries =
        for _ <- 1..3 do
          assert_received {:prowlarr_query, q}
          q
        end

      assert Enum.sort(queries) == [
               "Sample Show S01E01",
               "Sample Show S01E02",
               "Sample Show S01E03"
             ]

      # Three unique guids → three merged results, no duplicates.
      assert length(results) == 3
      assert Enum.sort(Enum.map(results, & &1.guid)) == Enum.map(Enum.sort(queries), &"guid-#{&1}")
    end

    test "no braces fans out to a single search (returns same shape as search/2)" do
      Req.Test.stub(:prowlarr, fn conn ->
        Req.Test.json(conn, [
          %{
            "title" => "Sample.Movie.2049.1080p.WEB-DL",
            "guid" => "guid-one",
            "indexerId" => 1,
            "size" => 1_000_000_000,
            "seeders" => 10,
            "leechers" => 0,
            "indexer" => "Test Indexer",
            "publishDate" => "2026-04-01T00:00:00Z"
          }
        ])
      end)

      assert {:ok, [%SearchResult{guid: "guid-one"}]} =
               Acquisition.search_expanded("Sample Movie 2049")
    end

    test "returns {:error, :invalid_syntax} when braces are malformed" do
      assert {:error, :invalid_syntax} = Acquisition.search_expanded("bad {a,b{c}")
    end
  end

  describe "list_alternatives_for/1 — pursuit recipe contract" do
    test "expands brace syntax in manual_query for a prowlarr_query pursuit" do
      # The pursuit was created from a manual search like
      # "Sample Show S01E{01,02}". The decision card's refresh path goes
      # through `list_alternatives_for/1`, which must use the same
      # brace-aware fan-out as the original search — otherwise Prowlarr
      # receives the literal `S01E{01,02}` and returns nothing.
      # Factory's create_changeset always casts as recipe_type=tmdb first
      # (so tmdb_id/tmdb_type are required for the initial insert);
      # the prowlarr_query overlay is applied via Ecto.Changeset.change
      # after the insert. Dummy tmdb values get the row through.
      pursuit =
        create_pursuit(%{
          tmdb_id: "9999",
          tmdb_type: "tv",
          title: "Sample.Show.S01E01.1080p.WEB-DL",
          recipe_type: "prowlarr_query",
          manual_query: "Sample Show S01E{01,02}",
          origin: "manual"
        })

      test_pid = self()

      Req.Test.stub(:prowlarr, fn conn ->
        q = conn.query_params["query"]
        send(test_pid, {:prowlarr_query, q})

        Req.Test.json(conn, [
          %{
            "title" => "Result for #{q}",
            "guid" => "guid-#{q}",
            "indexerId" => 1,
            "size" => 1_000_000_000,
            "seeders" => 10,
            "leechers" => 0,
            "indexer" => "Test Indexer",
            "publishDate" => "2026-04-01T00:00:00Z"
          }
        ])
      end)

      results = Acquisition.list_alternatives_for(pursuit)

      # Prowlarr saw the two expanded queries, not the literal braces.
      assert_received {:prowlarr_query, "Sample Show S01E01"}
      assert_received {:prowlarr_query, "Sample Show S01E02"}
      refute_received {:prowlarr_query, "Sample Show S01E{01,02}"}

      # Both expanded results came back, deduped.
      assert length(results) == 2

      assert Enum.sort(Enum.map(results, & &1.guid)) == [
               "guid-Sample Show S01E01",
               "guid-Sample Show S01E02"
             ]
    end

    test "excludes guids in tried_release_guids and caps the list at 8" do
      # Pre-tried guids 0..4; expect the next eight from a deeper Prowlarr
      # response back (0..4 are filtered out, 5..12 remain — top 8 = 5..12).
      # Every release contains the episode — the cap is what is under test.
      TmdbStubs.setup_tmdb_client()
      tried = Enum.map(0..4, &"guid-#{&1}")

      pursuit =
        create_pursuit(%{
          tmdb_id: "tt-tried",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 3,
          tried_release_guids: tried
        })

      Req.Test.stub(:prowlarr, fn conn ->
        results =
          for n <- 0..15 do
            %{
              "title" => "Sample.Show.S01E03.1080p.WEB-DL-GROUP#{n}",
              "guid" => "guid-#{n}",
              "indexerId" => 1,
              "size" => 1_000_000_000,
              "seeders" => 10,
              "leechers" => 0,
              "indexer" => "Test Indexer",
              "publishDate" => "2026-04-01T00:00:00Z"
            }
          end

        Req.Test.json(conn, results)
      end)

      results = Acquisition.list_alternatives_for(pursuit)

      guids = Enum.map(results, & &1.guid)
      assert length(guids) == 8
      assert Enum.all?(tried, &(&1 not in guids))
    end
  end

  describe "list_alternatives_for/2 — a TMDB movie searches like the plan side" do
    # The card searched the bare title with options the corpus drops, so
    # the request carried no category and was cached under a key no other
    # search of the movie reads. It must search the movie's own terms in
    # the movie category and list only releases of that movie.

    setup do
      TmdbStubs.setup_tmdb_client()

      pursuit = create_pursuit(%{tmdb_id: "600", tmdb_type: "movie", title: "Sample Movie", year: 2010})
      test_pid = self()

      Req.Test.stub(:prowlarr, fn conn ->
        send(test_pid, {:prowlarr_search, conn.query_params["query"], conn.query_params["categories"]})

        Req.Test.json(conn, [
          release("Sample.Movie.1975.1080p.BluRay", "other-year"),
          release("Sample.Movie.2010.1080p.WEB-DL", "the-movie"),
          release("Another.Sample.Movie.2010.1080p.WEB-DL", "other-title")
        ])
      end)

      %{pursuit: pursuit}
    end

    test "asks the year term then the year-less term, each in the movie category", %{pursuit: pursuit} do
      Acquisition.list_alternatives_for(pursuit)

      assert_received {:prowlarr_search, "Sample Movie 2010", "2000"}
      assert_received {:prowlarr_search, "Sample Movie", "2000"}
      refute_received {:prowlarr_search, _term, _categories}
    end

    test "reads what another search of the movie already cached", %{pursuit: pursuit} do
      for term <- ["Sample Movie 2010", "Sample Movie"] do
        Corpus.record!(term, [categories: :movie], [
          %SearchResult{
            title: "Sample.Movie.2010.2160p.WEB-DL",
            guid: "cached",
            indexer_id: 1,
            indexer_name: "Test Indexer"
          }
        ])
      end

      assert ["cached"] = pursuit |> Acquisition.list_alternatives_for() |> Enum.map(& &1.guid)
      refute_received {:prowlarr_search, _term, _categories}
    end

    test "lists only releases of the movie", %{pursuit: pursuit} do
      guids = pursuit |> Acquisition.list_alternatives_for() |> Enum.map(& &1.guid)

      assert guids == ["the-movie"]
    end

    test "assess_alternatives_for/2 offers flagged releases last and counts what it left out by reason" do
      pursuit =
        create_pursuit(%{
          tmdb_id: "601",
          tmdb_type: "movie",
          title: "Sample Movie",
          year: 2010,
          tried_release_guids: ["tried"]
        })

      Req.Test.stub(:prowlarr, fn conn ->
        Req.Test.json(conn, [
          Map.put(release("Sample.Movie.2010.1080p.WEB-DL.exe", "flagged"), "size", 1_000_000_000),
          release("Sample.Movie.2010.1080p.BluRay", "tried"),
          release("Sample.Movie.1975.1080p.BluRay", "other-year"),
          release("Sample.Movie.2010.1080p.WEB-DL", "the-movie"),
          release("Another.Sample.Movie.2010.1080p.WEB-DL", "other-title")
        ])
      end)

      assert %{offered: offered, left_out: left_out} = Acquisition.assess_alternatives_for(pursuit)

      assert Enum.map(offered, fn {result, assessment} -> {result.guid, assessment.reasons} end) ==
               [{"the-movie", []}, {"flagged", [:red_flag]}]

      assert left_out == [excluded: 1, identity: 2]
    end

    test "leaves out a release posted before the movie's first release date", %{pursuit: pursuit} do
      {:ok, _record} =
        MediaCentaur.TMDB.Store.record_fetched(
          {600, :movie},
          %{"id" => 600, "title" => "Sample Movie", "release_date" => "2010-07-16"},
          nil
        )

      Req.Test.stub(:prowlarr, fn conn ->
        Req.Test.json(conn, [
          Map.put(
            release("Sample.Movie.2010.1080p.WEB-DL", "posted-early"),
            "publishDate",
            "2010-03-01T00:00:00Z"
          ),
          Map.put(
            release("Sample.Movie.2010.1080p.BluRay", "posted-after"),
            "publishDate",
            "2010-11-01T00:00:00Z"
          )
        ])
      end)

      guids = pursuit |> Acquisition.list_alternatives_for() |> Enum.map(& &1.guid)

      assert guids == ["posted-after"]
    end
  end

  describe "list_alternatives_for/2 — a TMDB episode unit searches like the plan side" do
    # F10 (spec 2026-09-17): the decision card searched the bare show
    # title with options Prowlarr ignores and listed the first eight
    # results whatever they were. For an episode unit that is eight
    # arbitrary releases of the show. The card must search the unit's
    # own terms in plan order — the episode term first, then the season
    # and series terms that can only offer a pack — and list only what
    # contains the episode.

    setup do
      TmdbStubs.setup_tmdb_client()

      pursuit =
        create_pursuit(%{
          tmdb_id: "500",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 3
        })

      test_pid = self()

      Req.Test.stub(:prowlarr, fn conn ->
        case conn.method do
          "GET" ->
            send(test_pid, {:prowlarr_query, conn.query_params["query"]})

            Req.Test.json(conn, [
              release("Sample.Show.Release.7", "unknown-7"),
              release("Sample.Show.S02.1080p.WEB-DL", "pack-s02"),
              release("Sample.Show.S01E03.1080p.WEB-DL", "single-s01e03"),
              release("Sample.Show.S01.1080p.WEB-DL", "pack-s01")
            ])

          "POST" ->
            Req.Test.json(conn, %{"approved" => true})
        end
      end)

      %{pursuit: pursuit}
    end

    defp release(title, guid) do
      %{
        "title" => title,
        "guid" => guid,
        "indexerId" => 1,
        "size" => 1_000_000_000,
        "seeders" => 10,
        "leechers" => 0,
        "indexer" => "Test Indexer",
        "publishDate" => "2026-04-01T00:00:00Z"
      }
    end

    test "asks the episode term first, then the wider terms that can only offer a pack", %{
      pursuit: pursuit
    } do
      Acquisition.list_alternatives_for(pursuit)

      assert_received {:prowlarr_query, "Sample Show S01E03"}
      assert_received {:prowlarr_query, "Sample Show Season 1"}
      assert_received {:prowlarr_query, "Sample Show S01"}
      assert_received {:prowlarr_query, "Sample Show"}
      refute_received {:prowlarr_query, _other}
    end

    test "lists only releases that contain the episode — the single and its season pack", %{
      pursuit: pursuit
    } do
      guids = pursuit |> Acquisition.list_alternatives_for() |> Enum.map(& &1.guid)

      assert guids == ["single-s01e03", "pack-s01"]
    end

    # Regression: the list was cut at eight in search order, own term first,
    # so a season pack never showed when a whole season was wanted.
    test "a release that brings more of the wanted episodes comes first", %{pursuit: pursuit} do
      for position <- 1..2 do
        create_pursuit_unit(pursuit, %{
          season_number: 1,
          episode_number: position + 3,
          position: position
        })
      end

      guids = pursuit |> Acquisition.list_alternatives_for() |> Enum.map(& &1.guid)
      assert guids == ["pack-s01", "single-s01e03"]

      lead = MediaCentaur.Acquisition.Pursuits.Units.lead(pursuit.id)

      {:ok, _pursuit} =
        MediaCentaur.Acquisition.Pursuits.Commands.RequestDecision.execute(%{
          pursuit_id: pursuit.id,
          unit_id: lead.id,
          prompt: "Pick one."
        })

      guids = pursuit |> Acquisition.list_alternatives_for() |> Enum.map(& &1.guid)
      assert guids == ["single-s01e03", "pack-s01"]
    end

    test "leaves out a release posted before the episode aired", %{pursuit: pursuit} do
      {:ok, _record} =
        MediaCentaur.TMDB.Store.record_season_fetched(
          500,
          1,
          %{
            "season_number" => 1,
            "episodes" => [%{"episode_number" => 3, "air_date" => "2026-05-01"}]
          },
          nil
        )

      assert %{offered: [], left_out: left_out} = Acquisition.assess_alternatives_for(pursuit)
      assert left_out[:published_early] == 2
    end

    test "a pack alternative carries its scope for the card", %{pursuit: pursuit} do
      pack = pursuit |> Acquisition.list_alternatives_for() |> Enum.find(&(&1.guid == "pack-s01"))

      assert %Alternative{scope: {:season, 1}} = Alternative.from(pack)

      assert %Alternative{scope: {:episode, 1, 3}} =
               Alternative.from(%{pack | title: "Sample.Show.S01E03.1080p.WEB-DL"})
    end

    test "picking the pack by guid resolves the release the card was shown", %{pursuit: pursuit} do
      # The card's search recorded the release in the corpus; the pick reads
      # it from there rather than searching again.
      Acquisition.list_alternatives_for(pursuit)

      assert {:ok, %Pursuit{} = picked} =
               Acquisition.pick_alternative(pursuit.id, "pack-s01", "Season 1 pack")

      assert %{release_title: "Sample.Show.S01.1080p.WEB-DL"} = Pursuits.current_target(picked)
    end

    test "pick_alternative succeeds against a brace-expanded prowlarr_query pursuit" do
      # Regression: prior to consolidating onto `do_search_for_pursuit/1`,
      # `find_alternative/2` used literal `search/2` and would report
      # `:release_unavailable` for a guid that the decision card had
      # just surfaced via brace-expanded search. They now share one
      # private helper, so the round-trip validates the same way.
      pursuit =
        create_pursuit(%{
          tmdb_id: "9998",
          tmdb_type: "tv",
          title: "Sample.Show.S01E02.1080p",
          recipe_type: "prowlarr_query",
          manual_query: "Sample Show S01E{01,02}",
          origin: "manual"
        })

      target_guid = "guid-Sample Show S01E02"

      Req.Test.stub(:prowlarr, fn conn ->
        case conn.method do
          "GET" ->
            q = conn.query_params["query"]

            Req.Test.json(conn, [
              %{
                "title" => "Sample.Show.#{q}.1080p",
                "guid" => "guid-#{q}",
                "indexerId" => 1,
                "size" => 1_000_000_000,
                "seeders" => 10,
                "leechers" => 0,
                "indexer" => "Test Indexer",
                "publishDate" => "2026-04-01T00:00:00Z"
              }
            ])

          "POST" ->
            # Prowlarr.grab — acknowledge the grab succeeded.
            Req.Test.json(conn, %{})
        end
      end)

      # The card surfaces the guid through the brace-expanded search, which
      # records it in the corpus the pick reads.
      assert Enum.any?(Acquisition.list_alternatives_for(pursuit), &(&1.guid == target_guid))

      assert {:ok, %Pursuit{}} =
               Acquisition.pick_alternative(pursuit.id, target_guid, "S01E02 1080p")
    end

    test "a guid the corpus does not know is no longer available" do
      pursuit = create_pursuit(%{tmdb_id: "9996", tmdb_type: "movie", title: "Sample Movie", year: 2010})

      assert {:error, :release_unavailable} =
               Acquisition.pick_alternative(pursuit.id, "unknown-guid", "1080p WEB-DL")
    end

    test "pick_alternative broadcasts %TargetEvents.Picked{} on the unified dialect" do
      # Regression: until 2026-05-14 this path broadcast the legacy
      # `{:target_picked, target}` tuple, which the LiveView's
      # struct-only `handle_info` (`TargetEvents.event?/1`) ignored —
      # the modal silently failed to refresh after the user picked an
      # alternative. Phase 5 unified the dialect to typed structs; this
      # test pins that contract.
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())

      pursuit =
        create_pursuit(%{
          tmdb_id: "broadcast-1",
          tmdb_type: "movie",
          title: "Sample.Movie.2010",
          year: 2010
        })

      cached_result = %SearchResult{
        title: "Sample.Movie.2010.1080p.WEB-DL.H264-NTG",
        guid: "broadcast-guid-1",
        indexer_id: 1,
        quality: :hd_1080p,
        size_bytes: 4_500_000_000,
        seeders: 25,
        indexer_name: "Test Indexer"
      }

      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, %{}) end)

      assert {:ok, %Pursuit{}} =
               Acquisition.pick_alternative(pursuit.id, cached_result, "1080p WEB-DL")

      assert_received %TargetEvents.Picked{target: %Target{}}
      refute_received {:target_picked, _}
    end

    test "picking records the choice without asking Prowlarr; the grab follows in its job" do
      # Regression: the pick grabbed at Prowlarr before recording anything,
      # on a task the page started — a crash between the two left a
      # download no pursuit knew about, and a lost task lost the pick.
      pursuit =
        create_pursuit(%{
          tmdb_id: "9997",
          tmdb_type: "movie",
          title: "Sample.Movie.2010.1080p",
          year: 2010
        })

      cached_result = %SearchResult{
        title: "Sample.Movie.2010.1080p.WEB-DL.H264-NTG",
        guid: "cached-guid-1",
        indexer_id: 1,
        quality: :hd_1080p,
        size_bytes: 4_500_000_000,
        seeders: 25,
        indexer_name: "Test Indexer"
      }

      test_pid = self()

      Req.Test.stub(:prowlarr, fn conn ->
        send(test_pid, {:prowlarr_request, conn.method, conn.request_path})

        case conn.method do
          "POST" -> Req.Test.json(conn, %{})
          _ -> Req.Test.json(conn, [])
        end
      end)

      {{:ok, %Pursuit{} = picked}, inserts} =
        MediaCentaur.JobRuns.capture_inserts(fn ->
          Acquisition.pick_alternative(pursuit.id, cached_result, "1080p WEB-DL")
        end)

      refute_received {:prowlarr_request, _method, _path}

      assert %Target{status: "grabbing", prowlarr_guid: "cached-guid-1"} =
               Pursuits.current_target(picked)

      assert [%{in_transaction?: true}] =
               Enum.filter(inserts, &(&1.worker == "MediaCentaur.Acquisition.Jobs.GrabTarget"))

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert_received {:prowlarr_request, "POST", _}
      refute_received {:prowlarr_request, "GET", _}
    end

    test "the pick closes the unit's previous search as replaced" do
      {pursuit, previous} = create_pursuit_with_target(%{status: "seeking"})

      picked_result = %SearchResult{
        title: "Sample.Movie.1080p",
        guid: "new-guid",
        indexer_id: 1,
        quality: :hd_1080p
      }

      assert {:ok, _picked} = Acquisition.pick_alternative(pursuit.id, picked_result, "1080p")

      assert %Target{status: "cancelled", cancelled_reason: "replaced_by_pick"} = Repo.reload!(previous)
    end
  end
end
