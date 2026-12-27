defmodule MediaCentaur.Acquisition.Pursuits.Commands.FailTargetTest do
  use MediaCentaur.DataCase, async: false

  import Ecto.Query
  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits.{Event, Pursuit, Units}
  alias MediaCentaur.Acquisition.Pursuits.Commands.FailTarget
  alias MediaCentaur.Acquisition.Pursuits.Events.AutoCancelled
  alias MediaCentaur.Acquisition.{Target, TargetEvents}

  @hash "deadbeef00deadbeef00deadbeef00deadbeef00"

  defp enqueued_searches do
    Repo.all(from j in Oban.Job, where: j.worker == "MediaCentaur.Acquisition.Jobs.PursueTarget")
  end

  defp fail(target, reason \\ :download_failed),
    do: FailTarget.execute(%{target_id: target.id, reason: reason})

  defp acquired(attrs \\ %{}) do
    create_pursuit_with_target(
      Map.merge(
        %{
          status: "acquired",
          release_title: "Sample.Show.S01E01.x264",
          prowlarr_guid: "dead-release",
          tried_release_guids: ["dead-release"]
        },
        attrs
      )
    )
  end

  defp events(pursuit, kind) do
    Event
    |> where([e], e.pursuit_id == ^pursuit.id and e.kind == ^kind)
    |> Repo.all()
  end

  # A season pack covering `count` episodes, each having tried it.
  defp pack(count, unit_attrs \\ fn _position -> %{} end) do
    pursuit =
      create_pursuit(
        Map.merge(
          %{
            tmdb_type: "tv",
            title: "Sample Show",
            season_number: 1,
            episode_number: 1,
            tried_release_guids: ["pack"]
          },
          unit_attrs.(0)
        )
      )

    others =
      for position <- 1..(count - 1)//1 do
        create_pursuit_unit(
          pursuit,
          Map.merge(
            %{
              season_number: 1,
              episode_number: position + 1,
              position: position,
              tried_release_guids: ["pack"]
            },
            unit_attrs.(position)
          )
        )
      end

    target =
      create_covering_target(pursuit, [Units.lead(pursuit.id) | others], %{
        status: "acquired",
        release_title: "Sample.Show.S01.1080p.WEB-DL",
        prowlarr_guid: "pack",
        failure_reason: "Aborted, cannot be completed"
      })

    {pursuit, target}
  end

  describe "a pack that failed" do
    # Regression: a failed 10-episode pack was cancelled once per episode, on
    # ten separate decisions, and the timeline said so ten times.
    test "fails once and gives each episode a new search" do
      {pursuit, target} = pack(3)

      assert {:ok, %Pursuit{state: "active"}} = fail(target)

      assert %{status: "failed", cancelled_reason: "download_failed"} = Repo.reload!(target)

      assert [event] = events(pursuit, "auto_cancelled")
      assert event.payload["target_id"] == target.id
      assert event.payload["detail"] == "Aborted, cannot be completed"

      units = Units.for_pursuit(pursuit.id)
      assert length(Enum.uniq_by(units, & &1.current_target_id)) == 3
      assert Enum.all?(units, &(Repo.get!(Target, &1.current_target_id).status == "seeking"))
      assert length(enqueued_searches()) == 3
    end

    test "an episode waiting for a pick keeps its question and starts no search" do
      now = DateTime.utc_now(:second)

      {pursuit, target} =
        pack(2, fn position -> if position == 0, do: %{awaiting_decision_at: now}, else: %{} end)

      assert {:ok, _pursuit} = fail(target)

      [waiting, searching] = Units.for_pursuit(pursuit.id)
      assert waiting.awaiting_decision_at == now
      assert waiting.current_target_id == target.id
      assert Repo.get!(Target, searching.current_target_id).status == "seeking"
      assert length(enqueued_searches()) == 1
    end

    test "episodes that landed, or moved to another release, are left alone" do
      {pursuit, target} = pack(3)
      [landed, moved, _still_waiting] = Units.for_pursuit(pursuit.id)
      force_state(landed, "satisfied")
      other = create_covering_target(pursuit, [moved], %{status: "acquired", prowlarr_guid: "single"})

      assert {:ok, _pursuit} = fail(target)

      assert %{state: "satisfied", current_target_id: current} = Repo.reload!(landed)
      assert current == target.id
      assert Repo.reload!(moved).current_target_id == other.id
      assert Repo.reload!(other).status == "acquired"
      assert length(enqueued_searches()) == 1
    end
  end

  describe "a release that failed at the client" do
    # Owner report 2026-12-26: an episode gave up after four releases while
    # about 25 others had never been tried.
    test "is replaced however many failed before it" do
      {pursuit, target} = acquired(%{tried_release_guids: ["a", "b", "c", "d", "dead-release"]})

      assert {:ok, %Pursuit{state: "active"}} = fail(target)

      assert [_search] = enqueued_searches()
      assert Units.single!(pursuit.id).state == "active"
      assert events(pursuit, "pursuit_exhausted") == []
    end
  end

  describe "a release the download client never took" do
    test "fails with that reason and is replaced" do
      {pursuit, target} = acquired(%{tried_release_guids: ["a", "dead-release"]})

      assert {:ok, %Pursuit{state: "active"}} = fail(target, :never_taken)

      assert Repo.reload!(target).cancelled_reason == "never_taken"
      assert [_search] = enqueued_searches()
      assert Units.single!(pursuit.id).state == "active"
    end

    test "ends the unit when the hand-off before it failed too, with this release's reason" do
      {pursuit, target} = acquired(%{tried_release_guids: ["refused-first", "dead-release"]})

      create_covering_target(pursuit, [Units.single!(pursuit.id)], %{
        status: "failed",
        cancelled_reason: "grab_refused",
        prowlarr_guid: "refused-first"
      })

      force_attrs(Units.single!(pursuit.id), %{current_target_id: target.id})

      assert {:ok, %Pursuit{state: "exhausted"}} = fail(target, :never_taken)

      assert enqueued_searches() == []
      assert [event] = events(pursuit, "pursuit_exhausted")
      assert event.payload["reason"] == "never_taken"
    end
  end

  describe "a release Prowlarr refused" do
    defp refused_before(pursuit) do
      create_covering_target(pursuit, [Units.single!(pursuit.id)], %{
        status: "failed",
        cancelled_reason: "grab_refused",
        prowlarr_guid: "refused-first"
      })
    end

    test "is replaced when the release before it was not refused" do
      {pursuit, target} = acquired(%{status: "grabbing", tried_release_guids: ["a", "dead-release"]})

      assert {:ok, %Pursuit{state: "active"}} = fail(target, :grab_refused)

      assert [_search] = enqueued_searches()
      assert Units.single!(pursuit.id).state == "active"
    end

    # Replacing would mark every release of the episode failed within seconds
    # when the cause is the indexer, a grab limit for one.
    test "ends the unit when the release before it was refused too" do
      {pursuit, target} =
        acquired(%{status: "grabbing", tried_release_guids: ["refused-first", "dead-release"]})

      refused_before(pursuit)
      # The unit points at the release being refused now.
      force_attrs(Units.single!(pursuit.id), %{current_target_id: target.id})

      assert {:ok, %Pursuit{state: "exhausted"}} = fail(target, :grab_refused)

      assert Units.single!(pursuit.id).state == "exhausted"
      assert enqueued_searches() == []
      assert [event] = events(pursuit, "pursuit_exhausted")
      assert event.payload["reason"] == "grab_refused"
      assert event.payload["attempt_count"] == 2
    end
  end

  describe "the replacement search" do
    # ADR-077, rule 1. Regression: the job was inserted after the pivot
    # committed, and an insert failure was logged and ignored.
    test "is inserted inside the command's transaction" do
      {_pursuit, target} = acquired()

      {result, inserts} = MediaCentaur.JobRuns.capture_inserts(fn -> fail(target) end)

      assert {:ok, _pursuit} = result

      assert [%{in_transaction?: true}] =
               Enum.filter(inserts, &(&1.worker == "MediaCentaur.Acquisition.Jobs.PursueTarget"))
    end

    test "the timeline reads the failure, then the new release" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      {pursuit, target} = acquired()

      assert {:ok, _pursuit} = fail(target, :zero_seeders)

      kinds =
        Event
        |> where([e], e.pursuit_id == ^pursuit.id)
        |> order_by([e], asc: e.occurred_at, asc: e.inserted_at)
        |> Repo.all()
        |> Enum.map(& &1.kind)

      assert kinds == ["auto_cancelled", "target_changed"]
      assert_receive %AutoCancelled{reason: "zero_seeders", detail: nil}
      assert_receive %TargetEvents.Failed{target: %Target{status: "failed"}}
    end
  end

  describe "the failed download at the client" do
    # An abandoned zero-seeders torrent must not linger as an orphan
    # (user-settled 2026-06-11).
    test "is deleted" do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      MediaCentaur.DownloadClientStubs.forward_deletes_to(self())
      {_pursuit, target} = acquired(%{torrent_hash: @hash})

      assert {:ok, _pursuit} = fail(target, :zero_seeders)

      assert_receive {:qbit_delete, %{"hashes" => @hash, "deleteFiles" => "true"}}
    end

    # Removal deletes the download's data, and a pack that failed part-way
    # may already have put episodes in the library.
    test "stays at the client when the library holds a file of it" do
      MediaCentaur.DownloadClientStubs.setup_qbittorrent_client()
      MediaCentaur.DownloadClientStubs.forward_deletes_to(self())
      {_pursuit, target} = pack(2)
      force_attrs(target, torrent_hash: @hash)

      create_movie(%{
        name: "Sample Episode File",
        content_url: "/media/tv/Sample.Show.S01.1080p.WEB-DL/Sample.Show.S01E01.mkv"
      })

      assert {:ok, _pursuit} = fail(target)

      assert %{status: "failed"} = Repo.reload!(target)
      assert length(enqueued_searches()) == 2
      refute_receive {:qbit_delete, _params}, 50
    end

    test "an unconfigured download client never blocks the command" do
      {_pursuit, target} = acquired(%{torrent_hash: @hash})

      assert {:ok, %Pursuit{state: "active"}} = fail(target, :zero_seeders)
    end
  end

  describe "a target that has already ended" do
    test "is not failed again" do
      {pursuit, target} = acquired()
      assert {:ok, _pursuit} = fail(target)

      assert {:error, :not_eligible} = fail(target)

      assert length(events(pursuit, "auto_cancelled")) == 1
      assert length(enqueued_searches()) == 1
    end

    test "an unknown target is not found" do
      assert {:error, :not_found} =
               FailTarget.execute(%{target_id: Ecto.UUID.generate(), reason: :zero_seeders})
    end
  end
end
