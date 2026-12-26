defmodule MediaCentaur.Acquisition.PursuitsTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Event
  alias MediaCentaur.Acquisition.Target

  defp insert_pursuit(overrides \\ %{}), do: create_pursuit(overrides)

  # The page-level reads `status_from/2` derives against, built around a known
  # queue instead of whatever a live QueueMonitor happens to hold.
  defp context_with(queue_items) do
    MediaCentaur.Acquisition.Pursuits.StatusContext.from_queue_state(%MediaCentaur.Downloads.QueueState{
      items: queue_items,
      connectivity: :live
    })
  end

  defp set_state(pursuit, new_state) do
    force_state(pursuit, new_state)
  end

  defp insert_event(pursuit, kind, occurred_at) do
    {:ok, event} =
      Repo.insert(
        Event.create_changeset(%{
          pursuit_id: pursuit.id,
          denormalized_pursuit_title: pursuit.title,
          kind: kind,
          payload: %{},
          occurred_at: occurred_at
        })
      )

    event
  end

  defp insert_target_for(pursuit, attrs \\ %{}) do
    now = DateTime.utc_now(:second)

    {:ok, target} =
      %Target{}
      |> Ecto.Changeset.change(
        Map.merge(
          %{
            pursuit_id: pursuit.id,
            title: pursuit.title,
            origin: pursuit.origin,
            status: "seeking",
            inserted_at: now,
            updated_at: now
          },
          attrs
        )
      )
      |> Repo.insert()

    target
  end

  # Sets the awaiting flag on the pursuit's unit (ADR-055) and returns
  # the pursuit unchanged.
  defp set_awaiting(pursuit) do
    pursuit.id
    |> MediaCentaur.Acquisition.Pursuits.Units.single!()
    |> force_attrs(awaiting_decision_at: DateTime.utc_now(:second))

    pursuit
  end

  describe "get/1" do
    test "returns the pursuit by id" do
      pursuit = insert_pursuit()
      assert {:ok, fetched} = Pursuits.fetch(pursuit.id)
      assert fetched.id == pursuit.id
    end

    test "returns :not_found when missing" do
      assert {:error, :not_found} = Pursuits.fetch(Ecto.UUID.generate())
    end
  end

  describe "list_active/0" do
    test "returns only in-flight pursuits, excludes terminal states" do
      terminal = set_state(insert_pursuit(), "satisfied")
      active_old = insert_pursuit(%{tmdb_id: "111", title: "Old"})
      active_new = insert_pursuit(%{tmdb_id: "222", title: "New"})

      ids = Enum.map(Pursuits.list_active(), & &1.id)

      assert active_new.id in ids
      assert active_old.id in ids
      refute terminal.id in ids
    end

    test "awaiting-decision pursuits still count as active (state stays active, flag is orthogonal)" do
      pursuit = set_awaiting(insert_pursuit())

      ids = Enum.map(Pursuits.list_active(), & &1.id)
      assert pursuit.id in ids
    end

    test "excludes satisfied, exhausted, and cancelled" do
      satisfied = set_state(insert_pursuit(%{tmdb_id: "1"}), "satisfied")
      exhausted = set_state(insert_pursuit(%{tmdb_id: "2"}), "exhausted")
      cancelled = set_state(insert_pursuit(%{tmdb_id: "3"}), "cancelled")

      ids = Enum.map(Pursuits.list_active(), & &1.id)

      refute satisfied.id in ids
      refute exhausted.id in ids
      refute cancelled.id in ids
    end
  end

  describe "events_for/1" do
    test "returns events for a pursuit, newest first" do
      pursuit = insert_pursuit()
      old = insert_event(pursuit, "pursuit_started", DateTime.add(DateTime.utc_now(:second), -60))
      new = insert_event(pursuit, "release_picked", DateTime.utc_now(:second))

      [first, second] = Pursuits.events_for(pursuit.id)
      assert first.id == new.id
      assert second.id == old.id
    end

    test "returns empty list for unknown pursuit_id" do
      assert Pursuits.events_for(Ecto.UUID.generate()) == []
    end
  end

  describe "latest_target/1" do
    test "returns the most recently inserted target linked to the pursuit" do
      pursuit = insert_pursuit()
      old = insert_target_for(pursuit)

      backdate(old, :inserted_at, ~U[2026-01-01 00:00:00Z])

      newer = insert_target_for(pursuit, %{title: "Newer attempt"})

      assert {:ok, found} = Pursuits.latest_target(pursuit.id)
      assert found.id == newer.id
    end

    test "returns :not_found when no targets exist" do
      pursuit = insert_pursuit()
      assert {:error, :not_found} = Pursuits.latest_target(pursuit.id)
    end
  end

  describe "find_active_for_target/1" do
    test "returns active movie pursuits matching tmdb_id + tmdb_type" do
      match = insert_pursuit(%{tmdb_id: "555", tmdb_type: "movie"})
      _other = insert_pursuit(%{tmdb_id: "999", tmdb_type: "movie"})

      [result] = Pursuits.find_active_for_target(%{tmdb_id: "555", tmdb_type: "movie"})
      assert result.id == match.id
    end

    test "excludes terminal-state pursuits" do
      pursuit = insert_pursuit(%{tmdb_id: "555", tmdb_type: "movie"})
      set_state(pursuit, "satisfied")

      assert [] = Pursuits.find_active_for_target(%{tmdb_id: "555", tmdb_type: "movie"})
    end

    test "includes awaiting-decision pursuits (state still active, just blocked)" do
      pursuit = set_awaiting(insert_pursuit(%{tmdb_id: "555", tmdb_type: "movie"}))

      [result] = Pursuits.find_active_for_target(%{tmdb_id: "555", tmdb_type: "movie"})
      assert result.id == pursuit.id
    end

    test "matches TV pursuits by tmdb_id, season_number, and episode_number" do
      match =
        insert_pursuit(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 2,
          episode_number: 5
        })

      _wrong_episode =
        insert_pursuit(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 2,
          episode_number: 6
        })

      [result] =
        Pursuits.find_active_for_target(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          season_number: 2,
          episode_number: 5,
          episode_count: 1
        })

      assert result.id == match.id
    end

    test "TV pursuit without season pin matches any episode (e.g., season-pack pursuit)" do
      match =
        insert_pursuit(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          title: "Sample Show"
        })

      [result] =
        Pursuits.find_active_for_target(%{
          tmdb_id: "777",
          tmdb_type: "tv",
          season_number: 2,
          episode_number: 5,
          episode_count: 1
        })

      assert result.id == match.id
    end

    test "does not cross movie pursuits to tv events" do
      _movie = insert_pursuit(%{tmdb_id: "777", tmdb_type: "movie"})

      assert [] =
               Pursuits.find_active_for_target(%{
                 tmdb_id: "777",
                 tmdb_type: "tv",
                 season_number: 1,
                 episode_number: 1,
                 episode_count: 1
               })
    end

    test "returns [] for malformed targets" do
      assert [] = Pursuits.find_active_for_target(%{})
      assert [] = Pursuits.find_active_for_target(%{tmdb_id: nil, tmdb_type: "movie"})
    end
  end

  describe "list_active_rows/0" do
    alias MediaCentaur.Acquisition.ViewModels.{CurrentAction, PursuitRow}

    test "returns PursuitRow VMs for in-flight pursuits" do
      pursuit = insert_pursuit()

      [row] = Pursuits.list_active_rows()

      assert %PursuitRow{} = row
      assert row.id == pursuit.id
      assert row.title == "Sample Movie"
      assert row.state == :active
    end

    test "excludes terminal pursuits" do
      _terminal = set_state(insert_pursuit(), "satisfied")
      assert Pursuits.list_active_rows() == []
    end

    test "row carries season_number and episode_number from a TV pursuit" do
      _pursuit =
        insert_pursuit(%{
          tmdb_type: "tv",
          tmdb_id: "1001",
          title: "Sample Show",
          season_number: 2,
          episode_number: 1
        })

      [row] = Pursuits.list_active_rows()

      assert row.season_number == 2
      assert row.episode_number == 1
    end

    test "row season_number/episode_number are nil for a movie pursuit" do
      _pursuit = insert_pursuit()

      [row] = Pursuits.list_active_rows()

      assert row.season_number == nil
      assert row.episode_number == nil
    end

    test "row.status is a CurrentAction derived from pursuit + current target" do
      {_pursuit, _target} =
        create_pursuit_with_target(%{
          release_title: "Sample.Movie.2010.1080p.WEB-DL",
          status: "seeking"
        })

      [row] = Pursuits.list_active_rows()

      assert %CurrentAction{verb: "Searching", severity: :info} = row.status
    end

    test "row.status reflects awaiting_decision_at on an active pursuit" do
      pursuit = insert_pursuit()
      _ = set_awaiting(pursuit)

      [row] = Pursuits.list_active_rows()

      assert %CurrentAction{verb: "Decision needed", severity: :warning} = row.status
      assert row.awaiting_decision? == true
    end

    test "row carries the current target's release_title and status for queue matching" do
      {pursuit, target} =
        create_pursuit_with_target(%{
          release_title: "Sample.Movie.2010.1080p.WEB-DL",
          status: "acquired"
        })

      _ = pursuit
      _ = target

      [row] = Pursuits.list_active_rows()

      assert row.release_title == "Sample.Movie.2010.1080p.WEB-DL"
      assert row.target_status == :acquired
    end

    test "row release_title and target_status are nil when no target is linked" do
      _pursuit = insert_pursuit()

      [row] = Pursuits.list_active_rows()

      assert row.release_title == nil
      assert row.target_status == nil
    end
  end

  describe "list_rows/1" do
    alias MediaCentaur.Acquisition.ViewModels.PursuitRow

    test ":active matches list_active_rows/0 — every pursuit with state == :active" do
      active = insert_pursuit(%{title: "Active Show", tmdb_id: "2001"})

      awaiting = set_awaiting(insert_pursuit(%{title: "Decision Show", tmdb_id: "2002"}))

      _terminal = set_state(insert_pursuit(%{title: "Done Show", tmdb_id: "2003"}), "satisfied")

      rows = Pursuits.list_rows(:active)

      assert Enum.all?(rows, &match?(%PursuitRow{}, &1))
      ids = Enum.sort(Enum.map(rows, & &1.id))
      assert ids == Enum.sort([active.id, awaiting.id])
    end

    test ":failed returns only pursuits in :exhausted state" do
      exhausted = set_state(insert_pursuit(%{title: "Exhausted", tmdb_id: "2010"}), "exhausted")
      _cancelled = set_state(insert_pursuit(%{title: "Cancelled", tmdb_id: "2011"}), "cancelled")
      _satisfied = set_state(insert_pursuit(%{title: "Satisfied", tmdb_id: "2012"}), "satisfied")
      _active = insert_pursuit(%{title: "Active", tmdb_id: "2013"})

      [row] = Pursuits.list_rows(:failed)
      assert row.id == exhausted.id
      assert row.state == :exhausted
    end

    test ":cancelled returns only pursuits in :cancelled state" do
      cancelled = set_state(insert_pursuit(%{title: "Cancelled", tmdb_id: "2020"}), "cancelled")
      _exhausted = set_state(insert_pursuit(%{title: "Exhausted", tmdb_id: "2021"}), "exhausted")

      [row] = Pursuits.list_rows(:cancelled)
      assert row.id == cancelled.id
      assert row.state == :cancelled
    end

    test ":succeeded returns only pursuits in :satisfied state" do
      satisfied = set_state(insert_pursuit(%{title: "Satisfied", tmdb_id: "2030"}), "satisfied")
      _exhausted = set_state(insert_pursuit(%{title: "Exhausted", tmdb_id: "2031"}), "exhausted")

      [row] = Pursuits.list_rows(:succeeded)
      assert row.id == satisfied.id
      assert row.state == :satisfied
    end

    test ":all_terminal returns every terminal-state pursuit, excludes in-flight" do
      _active = insert_pursuit(%{title: "Active", tmdb_id: "2040"})
      ex = set_state(insert_pursuit(%{title: "Exhausted", tmdb_id: "2041"}), "exhausted")
      ca = set_state(insert_pursuit(%{title: "Cancelled", tmdb_id: "2042"}), "cancelled")
      sa = set_state(insert_pursuit(%{title: "Satisfied", tmdb_id: "2043"}), "satisfied")

      rows = Pursuits.list_rows(:all_terminal)
      ids = Enum.sort(Enum.map(rows, & &1.id))
      assert ids == Enum.sort([ex.id, ca.id, sa.id])
    end

    test "rows carry season_number, episode_number, and release_title from the current target" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          tmdb_type: "tv",
          tmdb_id: "2050",
          title: "Sample Show",
          season_number: 1,
          episode_number: 4,
          release_title: "Sample.Show.S01E04.1080p.WEB-DL",
          status: "failed"
        })

      _ = set_state(pursuit, "exhausted")

      [row] = Pursuits.list_rows(:failed)
      assert row.season_number == 1
      assert row.episode_number == 4
      assert row.release_title == "Sample.Show.S01E04.1080p.WEB-DL"
    end
  end

  describe "list_rows/2 with search:" do
    test "narrows by case-insensitive pursuit-title substring" do
      match = set_state(insert_pursuit(%{title: "Sample Adventure", tmdb_id: "2060"}), "satisfied")
      _other = set_state(insert_pursuit(%{title: "Other Feature", tmdb_id: "2061"}), "satisfied")

      rows = Pursuits.list_rows(:all_terminal, search: "sample adv")
      assert Enum.map(rows, & &1.id) == [match.id]
    end

    test "matches a target's release_title when the title doesn't hit" do
      match = set_state(insert_pursuit(%{title: "Sample Show", tmdb_id: "2062"}), "satisfied")

      insert_target_for(match, %{
        release_title: "Sample.Show.S01E01.1080p.WEB-DL",
        status: "succeeded"
      })

      _other = set_state(insert_pursuit(%{title: "Sample Show", tmdb_id: "2063"}), "satisfied")

      rows = Pursuits.list_rows(:all_terminal, search: "1080p")
      assert Enum.map(rows, & &1.id) == [match.id]
    end

    test "treats LIKE wildcards as literals" do
      match = set_state(insert_pursuit(%{title: "Sample 100% Show", tmdb_id: "2064"}), "satisfied")
      _other = set_state(insert_pursuit(%{title: "Sample 1000 Show", tmdb_id: "2065"}), "satisfied")

      rows = Pursuits.list_rows(:all_terminal, search: "100%")
      assert Enum.map(rows, & &1.id) == [match.id]
    end

    test "empty search returns every row in the bucket" do
      satisfied = set_state(insert_pursuit(%{title: "Sample A", tmdb_id: "2066"}), "satisfied")
      cancelled = set_state(insert_pursuit(%{title: "Sample B", tmdb_id: "2067"}), "cancelled")

      rows = Pursuits.list_rows(:all_terminal, search: "")
      assert Enum.sort(Enum.map(rows, & &1.id)) == Enum.sort([satisfied.id, cancelled.id])
    end

    test "limit: caps the newest-first read after search narrowing" do
      titles_by_age = [
        {"Sample Newest", "2068", ~U[2026-08-01 12:00:00Z]},
        {"Sample Middle", "2069", ~U[2026-07-01 12:00:00Z]},
        {"Sample Oldest", "2070", ~U[2026-06-01 12:00:00Z]}
      ]

      [newest, middle, _oldest] =
        for {title, tmdb_id, updated_at} <- titles_by_age do
          %{title: title, tmdb_id: tmdb_id}
          |> insert_pursuit()
          |> force_attrs(state: "satisfied", updated_at: updated_at)
        end

      _nonmatch = set_state(insert_pursuit(%{title: "Other", tmdb_id: "2071"}), "satisfied")

      rows = Pursuits.list_rows(:all_terminal, search: "sample", limit: 2)
      assert Enum.map(rows, & &1.id) == [newest.id, middle.id]
    end
  end

  describe "header_for/1" do
    alias MediaCentaur.Acquisition.ViewModels.PursuitHeader

    test "returns a PursuitHeader VM for an existing pursuit" do
      pursuit =
        insert_pursuit(%{
          criteria: %{"min_quality" => "1080p", "max_quality" => "2160p"}
        })

      assert {:ok, %PursuitHeader{} = header} = Pursuits.header_for(pursuit.id)

      assert header.id == pursuit.id
      assert header.title == "Sample Movie"
      assert header.state == :active
      assert header.criteria_summary =~ "1080p"
    end

    test "returns :not_found for missing pursuit" do
      assert {:error, :not_found} = Pursuits.header_for(Ecto.UUID.generate())
    end

    test "movie recipe carries the year query plus the year-less fallback" do
      pursuit = insert_pursuit(%{tmdb_type: "movie", title: "Sample Movie", year: 2010})

      assert %MediaCentaur.Acquisition.ViewModels.PursuitStatus{search_queries: queries} =
               Pursuits.status_from(pursuit, context_with([]))

      assert queries == ["Sample Movie 2010", "Sample Movie"]
    end

    test "TV episode recipe carries the episode-specific query only" do
      pursuit =
        insert_pursuit(%{
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 3
        })

      assert %MediaCentaur.Acquisition.ViewModels.PursuitStatus{search_queries: queries} =
               Pursuits.status_from(pursuit, context_with([]))

      assert queries == ["Sample Show S01E03"]
    end
  end

  describe "detail_for/1 — History" do
    alias MediaCentaur.Acquisition.ViewModels.{Timeline, TimelineEntry}

    test "returns a Timeline VM with all events newest-first" do
      pursuit = insert_pursuit()
      insert_event(pursuit, "pursuit_started", DateTime.add(DateTime.utc_now(:second), -300))
      insert_event(pursuit, "stall_confirmed", DateTime.add(DateTime.utc_now(:second), -60))
      insert_event(pursuit, "user_decision_requested", DateTime.utc_now(:second))

      %{timeline: timeline} = Pursuits.detail_for(pursuit)

      assert %Timeline{pursuit_id: pid, total_events: 3, total_runs: 3} = timeline
      assert pid == pursuit.id

      kinds = Enum.map(timeline.recent, & &1.entry.kind)
      assert kinds == ["user_decision_requested", "stall_confirmed", "pursuit_started"]

      stall = Enum.find(timeline.recent, &(&1.entry.kind == "stall_confirmed"))
      assert %TimelineEntry{severity: :warning} = stall.entry
    end

    test "returns an empty Timeline when there are no events" do
      pursuit = insert_pursuit()
      %{timeline: timeline} = Pursuits.detail_for(pursuit)
      assert timeline.pursuit_id == pursuit.id
      assert timeline.recent == [] and timeline.rest == [] and timeline.total_events == 0
    end

    test "search_started entries surface the literal query in the summary" do
      pursuit = insert_pursuit()

      create_pursuit_event(pursuit, "search_started", %{
        payload: %{"query" => "Sample Show S01E03"}
      })

      %{timeline: timeline} = Pursuits.detail_for(pursuit)
      [%{entry: entry}] = timeline.recent
      assert entry.summary == "Searching Prowlarr — Sample Show S01E03"
    end

    test "release_no_match entries surface the literal query in the summary" do
      pursuit = insert_pursuit()

      create_pursuit_event(pursuit, "release_no_match", %{
        payload: %{"query" => "Sample Show S01E03"}
      })

      %{timeline: timeline} = Pursuits.detail_for(pursuit)
      [%{entry: entry}] = timeline.recent
      assert entry.summary == "No acceptable release found — Sample Show S01E03"
    end
  end

  describe "status_from/2 — infohash-first queue pairing" do
    defp downloading_item(attrs) do
      struct!(
        %MediaCentaur.Downloads.QueueItem{
          id: "x",
          title: "t",
          status: "downloading",
          state: :downloading,
          progress: 12.0,
          timeleft: "30m",
          download_client: "qBit"
        },
        attrs
      )
    end

    test "pairs the live download by infohash even when the torrent name is tracker-prefixed" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          status: "acquired",
          release_title: "Sample.Show.S05E03.clean.release.2160p",
          torrent_hash: "ABCDEF0123"
        })

      # qBittorrent reports the hash lowercase; the name bears a tracker
      # prefix that title matching could never bridge.
      item =
        downloading_item(%{
          id: "abcdef0123",
          title: "www.UIndex.org - Sample Show S05E03 a totally different name"
        })

      status = Pursuits.status_from(pursuit, context_with([item]))

      assert status.current_action.verb == "Downloading"
      assert status.download != nil
    end

    test "an acquired target whose hash is absent from the queue is not paired to a same-titled stranger" do
      # Seen at the client once and gone now — the premise of "the real torrent
      # completed and left", which the first-sighting stamp is what records.
      seen_at = DateTime.add(DateTime.utc_now(:second), -3600)

      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          status: "acquired",
          release_title: "Sample Movie 2010 1080p WEB-DL",
          torrent_hash: "gonehash",
          acquired_at: seen_at,
          first_seen_in_queue_at: seen_at
        })

      # Same title, different torrent — the hash is authoritative, so this
      # must NOT pair (the real torrent completed and left the client).
      stranger =
        downloading_item(%{id: "stranger", title: "Sample Movie 2010 1080p WEB-DL"})

      status = Pursuits.status_from(pursuit, context_with([stranger]))

      assert status.current_action.verb == "Downloaded"
      assert status.download == nil
    end
  end

  describe "status_from/2 — held on a down integration" do
    test "a seeking pursuit waits on Prowlarr while Prowlarr is down" do
      {pursuit, _target} = create_pursuit_with_target(%{status: "seeking"})

      MediaCentaur.IntegrationAvailability.report(:prowlarr, {:down, :unreachable})

      status = Pursuits.status_from(pursuit, context_with([]))

      assert status.current_action.verb == "Waiting"
      assert status.current_action.description =~ "Prowlarr is unreachable"
      assert status.next_step == nil
    end

    test "a hand-off held pursuit waits on the download client — the target row says so" do
      {pursuit, target} = create_pursuit_with_target(%{status: "seeking"})

      # What the worker stamps when it holds a grab on a down hand-off.
      force_attrs(target, %{
        last_attempt_outcome: "download_client_unavailable",
        next_attempt_at: DateTime.add(DateTime.utc_now(:second), 60, :second)
      })

      status = Pursuits.status_from(pursuit, context_with([]))

      assert status.current_action.verb == "Waiting"
      assert status.current_action.description =~ "could not reach your download client"
    end

    test "a hand-off down with nothing stamped is still Searching — the other protocol works" do
      {pursuit, _target} = create_pursuit_with_target(%{status: "seeking"})

      MediaCentaur.IntegrationAvailability.report({:handoff, :torrent}, {:down, :client_unavailable})

      status = Pursuits.status_from(pursuit, context_with([]))

      assert status.current_action.verb == "Searching"
    end

    test "the Downloads index card says Waiting too" do
      create_pursuit_with_target(%{status: "seeking"})

      MediaCentaur.IntegrationAvailability.report(:prowlarr, {:down, :unreachable})

      assert [row] = Pursuits.list_active_rows()
      assert row.status.verb == "Waiting"
      assert row.status.description == "Prowlarr is unreachable. Resumes when it answers again."
    end

    test "the Downloads index card reads the hand-off hold off the target row" do
      {_pursuit, target} = create_pursuit_with_target(%{status: "seeking"})

      force_attrs(target, %{
        last_attempt_outcome: "download_client_unavailable",
        next_attempt_at: DateTime.add(DateTime.utc_now(:second), 60, :second)
      })

      assert [row] = Pursuits.list_active_rows()
      assert row.status.verb == "Waiting"
      assert row.status.description =~ "could not reach your download client"
    end

    test "everything up keeps the searching copy" do
      {pursuit, _target} = create_pursuit_with_target(%{status: "seeking"})

      status = Pursuits.status_from(pursuit, context_with([]))

      assert status.current_action.verb == "Searching"
    end
  end

  describe "detail_for/1 — the coverage board (ADR-055 drill-down)" do
    test "one row per unit, in position order, with release and counts" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "prowlarr_query",
          manual_query: "Sample Show S01E{01-02}",
          title: "Sample Show S01E{01-02}",
          label: "Sample Show S01E01",
          query: "Sample Show S01E01",
          status: "acquired",
          release_title: "Sample.Show.S01E01.1080p"
        })

      satisfied_unit =
        create_pursuit_unit(pursuit, %{
          label: "Sample Show S01E02",
          query: "Sample Show S01E02",
          position: 1,
          state: "satisfied"
        })

      %{unit_board: board} = Pursuits.detail_for(pursuit)

      assert board.pursuit_id == pursuit.id
      assert board.wanted == 2
      assert board.satisfied == 1

      [first, second] = board.units
      assert first.label == "Sample Show S01E01"
      assert first.state == :active
      assert first.release_title == "Sample.Show.S01E01.1080p"
      assert first.actionable?

      assert second.id == satisfied_unit.id
      assert second.state == :satisfied
      assert second.release_title == nil
      refute second.actionable?
    end

    test "an awaiting-decision unit is flagged and not actionable" do
      pursuit = create_pursuit(%{awaiting_decision_at: DateTime.utc_now(:second)})

      %{unit_board: board} = Pursuits.detail_for(pursuit)

      assert [row] = board.units
      assert row.awaiting_decision?
      refute row.actionable?
      # Unitless label falls back to the pursuit title.
      assert row.label == pursuit.title
    end
  end

  describe "plan-born pursuits — scope lives on the unit (ADR-055)" do
    alias MediaCentaur.Acquisition.Pursuits.Commands.Start
    alias MediaCentaur.Acquisition.ViewModels.{PursuitHeader, PursuitRow, PursuitStatus}
    alias MediaCentaur.TMDB.TitleIdentity

    # The shape every plan commit produces: a TMDB identity, one unit per
    # wanted episode, and nothing in the pursuit row's own scope columns.
    defp start_plan_born_pursuit(units) do
      identity = TitleIdentity.new(%{tmdb_type: :tv, tmdb_id: "777", title: "Sample Show"})

      {:ok, pursuit} =
        Start.execute(%{recipe_type: "tmdb", identity: identity, origin: "manual", units: units})

      pursuit
    end

    defp episode_unit(season, episode) do
      %{season_number: season, episode_number: episode, label: "S0#{season}E0#{episode}"}
    end

    test "the pursuit row itself carries no scope" do
      pursuit = start_plan_born_pursuit([episode_unit(1, 3)])

      assert is_nil(pursuit.season_number)
      assert is_nil(pursuit.episode_number)
    end

    test "header_for/1 searches the unit's episode, not the whole series" do
      pursuit = start_plan_born_pursuit([episode_unit(1, 3)])

      assert {:ok, %PursuitHeader{} = header} = Pursuits.header_for(pursuit.id)
      assert header.scope_label == "S01E03"
      assert header.recipe.season_number == 1
      assert header.recipe.episode_number == 3
    end

    test "status_from/2 searches the unit's episode, not the whole series" do
      pursuit = start_plan_born_pursuit([episode_unit(1, 3)])

      assert %PursuitStatus{} = status = Pursuits.status_from(pursuit, context_with([]))
      assert status.search_queries == ["Sample Show S01E03"]
    end

    test "list_rows/1 labels a single-unit pursuit with its unit's episode" do
      start_plan_born_pursuit([episode_unit(1, 3)])

      assert [%PursuitRow{season_number: 1, episode_number: 3}] = Pursuits.list_rows(:active)
    end

    test "list_rows/1 leaves a multi-unit pursuit unlabelled — the row shows unit counts instead" do
      start_plan_born_pursuit([episode_unit(1, 3), episode_unit(1, 4)])

      assert [%PursuitRow{season_number: nil, episode_number: nil, units_wanted: 2}] =
               Pursuits.list_rows(:active)
    end

    test "find_active_for_target/1 matches the unit's episode and no other" do
      pursuit = start_plan_born_pursuit([episode_unit(1, 3)])

      assert [found] =
               Pursuits.find_active_for_target(%{
                 tmdb_id: "777",
                 tmdb_type: "tv",
                 season_number: 1,
                 episode_number: 3,
                 episode_count: 1
               })

      assert found.id == pursuit.id

      assert [] =
               Pursuits.find_active_for_target(%{
                 tmdb_id: "777",
                 tmdb_type: "tv",
                 season_number: 1,
                 episode_number: 1,
                 episode_count: 1
               })
    end
  end
end
