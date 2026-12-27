defmodule MediaCentaurWeb.ShellBadgesTest do
  use MediaCentaurWeb.ConnCase, async: false

  import MediaCentaur.TestFactory
  import Phoenix.LiveViewTest

  alias MediaCentaur.Console.Entry
  alias MediaCentaur.ErrorReports
  alias MediaCentaur.ErrorReports.Buckets
  alias MediaCentaur.ErrorReports.Fingerprint
  alias MediaCentaur.Review.Events.FileAdded
  alias MediaCentaur.Review.Events.FileReviewed
  alias MediaCentaur.Review.Events.FilesApproved
  alias MediaCentaur.Topics
  alias MediaCentaurWeb.ShellBadges

  describe "counts projection" do
    test "refresh_cache stores counts readable via counts/0" do
      create_pending_file()

      assert :ok = ShellBadges.refresh_cache()

      counts = ShellBadges.counts()
      assert counts.review_pending == 1
      assert counts.mapping_pending == 0
      assert is_integer(counts.diagnostics_unseen)
    end

    test "counts/0 falls back to a live computation when nothing is cached" do
      create_pending_file()
      create_pending_file()

      assert ShellBadges.counts().review_pending == 2
    end

    test "cached counts win over the live values until the next refresh" do
      assert :ok = ShellBadges.refresh_cache()
      assert ShellBadges.counts().review_pending == 0

      create_pending_file()
      # Still the cached snapshot — the worker refresh (event-driven in
      # prod) is what advances it.
      assert ShellBadges.counts().review_pending == 0

      assert :ok = ShellBadges.refresh_cache()
      assert ShellBadges.counts().review_pending == 1
    end

    test "refresh_cache broadcasts the derived update" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.shell_badges())

      assert :ok = ShellBadges.refresh_cache()

      assert_receive {:shell_badges_updated}
    end

    test "counts/0 carries what waits on a person in Downloads" do
      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)

      # Configured *and* tested green: a plan run holds while Prowlarr is
      # unconfigured, so a half-configured fixture would snooze instead.
      :ok = MediaCentaur.ProwlarrStubs.mark_ready!()

      {:ok, _plan} =
        MediaCentaur.Acquisition.Plans.create_movie_plan(%{
          tmdb_id: "777",
          title: "Sample Movie",
          year: 2005
        })

      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert %ShellBadges.Counts{downloads_waiting: 1} = ShellBadges.counts()
    end

    test "relevant?/1 accepts a plan status change" do
      assert ShellBadges.relevant?(%MediaCentaur.Acquisition.PlanEvents.Changed{
               plan_id: "id",
               status: "ready"
             })
    end

    test "relevant?/1 accepts a download giving up, and not its telemetry" do
      alias MediaCentaur.Acquisition.Pursuits.Events

      assert ShellBadges.relevant?(struct(Events.PursuitExhausted, pursuit_id: "id"))
      refute ShellBadges.relevant?(struct(Events.HealthChanged, pursuit_id: "id"))
    end

    test "relevant?/1 accepts the source events feeding the counts" do
      assert ShellBadges.relevant?({:file_added, %FileAdded{pending_file_id: "id"}})
      assert ShellBadges.relevant?({:file_reviewed, %FileReviewed{pending_file_id: "id"}})
      assert ShellBadges.relevant?({:files_approved, %FilesApproved{pending_file_ids: ["id"]}})
      assert ShellBadges.relevant?({:episode_mapping_updated})
      assert ShellBadges.relevant?({:buckets_changed, []})
      assert ShellBadges.relevant?({:setting_changed, "diagnostics_seen_at", %{}})
      refute ShellBadges.relevant?({:setting_changed, "unrelated_key", %{}})
      refute ShellBadges.relevant?(:unrelated_noise)
    end
  end

  describe "status_errors count" do
    # Letter-only token: the redactor collapses 3+ digit runs, so a numeric
    # id would merge distinct test fingerprints (same trick as BucketsTest).
    defp uniq do
      System.unique_integer([:positive])
      |> Integer.to_string()
      |> String.to_charlist()
      |> Enum.map_join(fn digit -> <<digit - ?0 + ?a>> end)
    end

    # Ingests into the app's global bucket cache (the one `compute_counts`
    # reads).
    defp ingest_global(level, message) do
      entry =
        Entry.new(%{
          id: System.unique_integer([:positive]),
          timestamp: DateTime.utc_now(),
          level: level,
          component: :pipeline,
          message: message,
          metadata: %{}
        })

      Buckets.ingest(entry)

      fingerprint = Fingerprint.fingerprint(:pipeline, message).key

      # ingest/2 is a cast; the follow-up call serializes on the GenServer
      # so the bucket is guaranteed cached before we assert.
      assert %ErrorReports.Bucket{} = Buckets.get_bucket(fingerprint)
      fingerprint
    end

    test "error buckets raise the count; warning-only buckets don't" do
      baseline = ShellBadges.counts().status_errors

      ingest_global(:error, "pipeline exploded #{uniq()}")
      assert ShellBadges.counts().status_errors == baseline + 1

      ingest_global(:warning, "pipeline grumbled #{uniq()}")
      assert ShellBadges.counts().status_errors == baseline + 1
    end
  end

  describe "Status nav error dot render" do
    test "shows the red dot on the Status entry while an error bucket is live" do
      ingest_global(:error, "watcher exploded #{uniq()}")

      {:ok, view, _html} = live(local_conn(), ~p"/history")

      assert has_element?(view, "#sidebar-status-condition-dot")
    end

    test "no dot without error-severity buckets" do
      ingest_global(:warning, "watcher grumbled #{uniq()}")

      {:ok, view, _html} = live(local_conn(), ~p"/history")

      refute has_element?(view, "#sidebar-status-condition-dot")
    end
  end
end
