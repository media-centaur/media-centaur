defmodule MediaCentaur.Acquisition.Pursuits.Commands.TerminalCommandsTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits.{Event, Pursuit, Units}
  alias MediaCentaur.Acquisition.Pursuits.Commands.{Cancel, Exhaust, Satisfy}

  alias MediaCentaur.Acquisition.Pursuits.Events.{
    PursuitCancelled,
    PursuitExhausted,
    PursuitSatisfied
  }

  alias MediaCentaur.Acquisition.Plans.Plan
  alias MediaCentaur.Acquisition.Target
  alias MediaCentaur.Watchlist
  alias MediaCentaur.Topics

  defp insert_active_pursuit(state \\ "active") do
    create_pursuit(%{state: state})
  end

  describe "Satisfy.execute/1" do
    defp land(pursuit, units, title),
      do:
        Satisfy.execute(%{
          pursuit_id: pursuit.id,
          unit_ids: Enum.map(units, & &1.id),
          final_release_title: title
        })

    defp land_all(pursuit, title), do: land(pursuit, Units.for_pursuit(pursuit.id), title)

    # A season pack taken for `count` episodes.
    defp pack_of(count) do
      pursuit =
        create_pursuit(%{tmdb_type: "tv", title: "Sample Show", season_number: 1, episode_number: 1})

      others =
        for episode <- 2..count//1 do
          create_pursuit_unit(pursuit, %{
            season_number: 1,
            episode_number: episode,
            position: episode - 1
          })
        end

      units = [Units.lead(pursuit.id) | others]

      target =
        create_covering_target(pursuit, units, %{
          status: "acquired",
          release_title: "Sample.Show.S01.1080p.WEB-DL"
        })

      {pursuit, target, Units.for_pursuit(pursuit.id)}
    end

    test "transitions an active pursuit to satisfied and records the event" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.acquisition_updates())
      {pursuit, target} = create_pursuit_with_target(%{status: "acquired"})

      assert {:ok, %Pursuit{state: "satisfied"} = closed} = land_all(pursuit, "Sample.Movie.2010.1080p")

      assert closed.id == pursuit.id

      [event] = Repo.all(Event)
      assert event.kind == "pursuit_satisfied"
      assert event.payload["final_target_id"] == target.id
      assert event.payload["final_release_title"] == "Sample.Movie.2010.1080p"

      assert_receive %PursuitSatisfied{}
    end

    test "satisfying a pursuit born from a plan leaves the title's rung alone" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          recipe_type: "tmdb",
          tmdb_id: "42001",
          tmdb_type: "tv",
          title: "Sample Future Show",
          season_number: 1,
          episode_number: 1,
          origin: "manual",
          status: "acquired"
        })

      # The committed plan behind the pursuit, stamped the way CommitPlan does.
      {:ok, plan} =
        Repo.insert(
          Plan.create_changeset(%{
            tmdb_id: pursuit.tmdb_id,
            tmdb_type: pursuit.tmdb_type,
            title: pursuit.title,
            grab_future: true
          })
        )

      force_attrs(plan, status: "committed", pursuit_id: pursuit.id)

      assert {:ok, %Pursuit{state: "satisfied"}} = land_all(pursuit, "Sample.Future.Show.S01E01.1080p")

      # A download completing is not a watchlist act: nothing but a
      # person puts a title on the ladder (ADR-066).
      assert Watchlist.rung(42_001, :tv_series) == nil
    end

    test "rejects already-terminal pursuit" do
      pursuit = insert_active_pursuit("satisfied")

      assert {:error, :not_eligible} = land_all(pursuit, "X")
    end

    test "returns :not_found for missing pursuit" do
      assert {:error, :not_found} =
               Satisfy.execute(%{
                 pursuit_id: Ecto.UUID.generate(),
                 unit_ids: [],
                 final_release_title: "X"
               })
    end

    test "the landed release succeeds and the download's other in-flight targets are cancelled" do
      # Reproduces the Sample Title Bz scenario: a satisfied pursuit
      # left in-flight `seeking` / `acquired` siblings alive, and their
      # snoozed PursueTarget workers later grabbed duplicate releases.
      {pursuit, final_target} = create_pursuit_with_target(%{status: "acquired"})

      {:ok, sibling_seeking} =
        %Target{}
        |> Ecto.Changeset.change(
          pursuit_id: pursuit.id,
          title: pursuit.title,
          origin: pursuit.origin,
          status: "seeking"
        )
        |> Repo.insert()

      {:ok, sibling_acquired} =
        %Target{}
        |> Ecto.Changeset.change(
          pursuit_id: pursuit.id,
          title: pursuit.title,
          origin: pursuit.origin,
          status: "acquired"
        )
        |> Repo.insert()

      assert {:ok, %Pursuit{state: "satisfied"}} = land_all(pursuit, "Sample.Movie.2026.1080p")

      assert Repo.get!(Target, final_target.id).status == "succeeded"

      assert Repo.get!(Target, sibling_seeking.id).status == "cancelled"
      assert Repo.get!(Target, sibling_seeking.id).cancelled_reason == "pursuit_satisfied"

      assert Repo.get!(Target, sibling_acquired.id).status == "cancelled"
      assert Repo.get!(Target, sibling_acquired.id).cancelled_reason == "pursuit_satisfied"
    end

    test "a unit that lands while its search is running ends the search" do
      # The file arrived by another road (a watcher import), not by a grab.
      {pursuit, seeking} = create_pursuit_with_target(%{status: "seeking"})

      assert {:ok, %Pursuit{state: "satisfied"}} = land_all(pursuit, "Sample.Movie.2026.1080p")

      assert Repo.get!(Target, seeking.id).status == "cancelled"
      assert Repo.get!(Target, seeking.id).cancelled_reason == "pursuit_satisfied"
    end

    # Regression: the first file of a ten-episode pack marked all ten
    # episodes landed, including one the pack did not hold.
    test "a pack's file lands the episode it holds and leaves the others waiting" do
      {pursuit, target, [first, second, third]} = pack_of(3)

      assert {:ok, %Pursuit{state: "active"}} = land(pursuit, [first], "Sample.Show.S01E01.mkv")

      assert Repo.reload!(first).state == "satisfied"
      assert Repo.reload!(second).state == "active"
      assert Repo.reload!(third).state == "active"
      assert Repo.reload!(target).status == "acquired"
      assert Repo.all(Event) == []
    end

    test "a pack succeeds when the last episode waiting on it lands" do
      {pursuit, target, [first, second, third]} = pack_of(3)

      assert {:ok, %Pursuit{state: "active"}} = land(pursuit, [first, second], "Sample.Show.S01E02.mkv")
      assert Repo.reload!(target).status == "acquired"

      assert {:ok, %Pursuit{state: "satisfied"}} = land(pursuit, [third], "Sample.Show.S01E03.mkv")
      assert Repo.reload!(target).status == "succeeded"
    end

    test "a release whose episodes landed succeeds while another release of the download is in flight" do
      {pursuit, pack, [first, second, third]} = pack_of(3)

      single =
        create_covering_target(pursuit, [third], %{
          status: "acquired",
          release_title: "Sample.Show.S01E03"
        })

      assert {:ok, %Pursuit{state: "active"}} = land(pursuit, [first, second], "Sample.Show.S01E02.mkv")

      assert Repo.reload!(pack).status == "succeeded"
      assert Repo.reload!(single).status == "acquired"
    end
  end

  describe "Exhaust.exhaust_unit/3" do
    defp exhaust(pursuit, reason), do: Exhaust.exhaust_unit(pursuit, Units.single!(pursuit.id), reason)

    test "transitions to exhausted and records the event" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.acquisition_updates())
      pursuit = insert_active_pursuit()

      assert {:ok, %Pursuit{state: "exhausted"}} =
               exhaust(pursuit, :grab_refused)

      [event] = Repo.all(Event)
      assert event.kind == "pursuit_exhausted"
      assert event.payload["reason"] == "grab_refused"

      assert_receive %PursuitExhausted{}
    end

    test "exhausting an awaiting-decision pursuit clears the unit's awaiting flag" do
      pursuit = create_pursuit(%{awaiting_decision_at: DateTime.utc_now(:second)})

      assert {:ok, %Pursuit{state: "exhausted"}} =
               exhaust(pursuit, :grab_refused)

      unit = Units.single!(pursuit.id)
      assert unit.state == "exhausted"
      assert unit.awaiting_decision_at == nil
    end

    test "cancels in-flight targets" do
      {pursuit, seeking} = create_pursuit_with_target(%{status: "seeking"})

      assert {:ok, %Pursuit{state: "exhausted"}} =
               exhaust(pursuit, :grab_refused)

      assert Repo.get!(Target, seeking.id).status == "cancelled"
      assert Repo.get!(Target, seeking.id).cancelled_reason == "pursuit_exhausted"
    end
  end

  describe "Cancel.execute/1 — stopping client downloads" do
    # Cancelling a pursuit takes its in-flight downloads out of the
    # client (user-settled 2026-06-11, campaign
    # pursuit-identity-and-lifecycle) — cancel must not mint orphans.
    # Client I/O is post-transaction and best-effort: a failure is
    # logged, never blocks the cancel (the orphan zone is the net).

    test "cancelling deletes the pursuit's in-flight downloads from the client" do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      MediaCentaur.DownloadClientStubs.forward_deletes_to(self())

      {pursuit, _target} =
        create_pursuit_with_target(%{
          status: "acquired",
          torrent_hash: "feedbeef00feedbeef00feedbeef00feedbeef00"
        })

      assert {:ok, cancelled} =
               Cancel.execute(%{pursuit_id: pursuit.id, cancelled_by: :user, reason: "user_cancelled"})

      assert cancelled.state == "cancelled"

      assert_receive {:qbit_delete,
                      %{"hashes" => "feedbeef00feedbeef00feedbeef00feedbeef00", "deleteFiles" => "true"}}
    end

    test "a download with a file in the library stays at the client" do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      MediaCentaur.DownloadClientStubs.forward_deletes_to(self())

      {pursuit, _target} =
        create_pursuit_with_target(%{
          status: "acquired",
          release_title: "Sample.Show.S01.1080p.WEB-DL",
          torrent_hash: "feedbeef00feedbeef00feedbeef00feedbeef00"
        })

      create_movie(%{
        name: "Sample Episode File",
        content_url: "/media/tv/Sample.Show.S01.1080p.WEB-DL/Sample.Show.S01E01.mkv"
      })

      assert {:ok, %Pursuit{state: "cancelled"}} =
               Cancel.execute(%{pursuit_id: pursuit.id, cancelled_by: :user, reason: "user_cancelled"})

      refute_receive {:qbit_delete, _params}, 50
    end

    test "a never-grabbed target (no hash) sends nothing to the client" do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      test_pid = self()

      Req.Test.stub(:qbittorrent, fn conn ->
        send(test_pid, {:qbit_request, conn.request_path})
        Req.Test.json(conn, %{})
      end)

      {pursuit, _target} = create_pursuit_with_target(%{status: "seeking", torrent_hash: nil})

      assert {:ok, cancelled} =
               Cancel.execute(%{pursuit_id: pursuit.id, cancelled_by: :user, reason: "user_cancelled"})

      assert cancelled.state == "cancelled"
      refute_receive {:qbit_request, _path}, 100
    end

    test "an unconfigured download client never blocks the cancel" do
      # Default test config has no download_client_type — the removal
      # step must degrade to a no-op, not an error.
      {pursuit, _target} =
        create_pursuit_with_target(%{
          status: "acquired",
          torrent_hash: "feedbeef00feedbeef00feedbeef00feedbeef00"
        })

      assert {:ok, cancelled} =
               Cancel.execute(%{pursuit_id: pursuit.id, cancelled_by: :user, reason: "user_cancelled"})

      assert cancelled.state == "cancelled"
    end
  end

  describe "Cancel.execute/1" do
    test "transitions to cancelled and records the event" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.acquisition_updates())
      pursuit = insert_active_pursuit()

      assert {:ok, %Pursuit{state: "cancelled"}} =
               Cancel.execute(%{
                 pursuit_id: pursuit.id,
                 cancelled_by: :user,
                 reason: "user_request"
               })

      [event] = Repo.all(Event)
      assert event.kind == "pursuit_cancelled"
      assert event.payload["cancelled_by"] == "user"
      assert event.payload["reason"] == "user_request"

      assert_receive %PursuitCancelled{}
    end

    test "cancels in-flight targets" do
      {pursuit, seeking} = create_pursuit_with_target(%{status: "seeking"})

      assert {:ok, %Pursuit{state: "cancelled"}} =
               Cancel.execute(%{
                 pursuit_id: pursuit.id,
                 cancelled_by: :user,
                 reason: "user_request"
               })

      assert Repo.get!(Target, seeking.id).status == "cancelled"
      assert Repo.get!(Target, seeking.id).cancelled_reason == "pursuit_cancelled"
    end
  end
end
