defmodule MediaCentaur.Acquisition.Pursuits.WatcherTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits.{Event, Pursuit, Units, Watcher}

  defp insert_pursuit(overrides) do
    {pursuit, _target} = create_pursuit_with_target(overrides)
    pursuit
  end

  @release "Sample.Show.S01E01.1080p.WEB-DL"

  defp downloading(overrides \\ %{}),
    do: insert_pursuit(Map.merge(%{status: "acquired", release_title: @release}, overrides))

  defp events(pursuit, kind) do
    Event
    |> Ecto.Query.where(pursuit_id: ^pursuit.id, kind: ^kind)
    |> Repo.all()
  end

  describe "perform/1" do
    # Regression: a unit whose count had reached the limit was given up on the
    # next tick, dropping its fourth release while it was downloading.
    test "a fourth release that is downloading is left to finish" do
      pursuit = downloading(%{tried_release_guids: ~w(a b c d)})

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert Repo.get!(Pursuit, pursuit.id).state == "active"
      assert events(pursuit, "pursuit_exhausted") == []
    end

    test "Downloads off: the tick judges nothing (ADR-081)" do
      pursuit = downloading(%{failure_reason: "Aborted, cannot be completed"})

      MediaCentaur.Features.set(:acquisition, false)

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})
      assert events(pursuit, "auto_cancelled") == []
    end

    test "skips terminal-state pursuits entirely" do
      pursuit = downloading(%{failure_reason: "Aborted, cannot be completed"})
      force_state(pursuit, "satisfied")

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"
      assert events(pursuit, "auto_cancelled") == []
    end

    test "is idempotent across runs" do
      pursuit =
        downloading(%{failure_reason: "Aborted, cannot be completed", tried_release_guids: ~w(a b c d)})

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})
      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert [_one] = events(pursuit, "auto_cancelled")
      assert [_one_replacement] = events(pursuit, "target_changed")
    end

    test "returns :ok when there are no active pursuits" do
      assert :ok = Watcher.perform(%Oban.Job{args: %{}})
    end

    test "library reconciler runs each tick — pursuit whose file is already on disk gets satisfied" do
      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      create_episode(%{
        season_id: season.id,
        episode_number: 3,
        content_url: "/library/Sample.Show.S01E03.mkv"
      })

      pursuit =
        insert_pursuit(%{
          tmdb_id: "246810",
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 3
        })

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert Repo.get!(Pursuit, pursuit.id).state == "satisfied"

      satisfied_events =
        Event
        |> Ecto.Query.where(pursuit_id: ^pursuit.id, kind: "pursuit_satisfied")
        |> Repo.all()

      assert length(satisfied_events) == 1
    end

    test "persistent stall past window → the unit awaits a decision" do
      pursuit =
        downloading(%{stall_first_seen_at: DateTime.add(DateTime.utc_now(:second), -25 * 3600)})

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert Repo.get!(Pursuit, pursuit.id).state == "active"
      assert %DateTime{} = Units.single!(pursuit.id).awaiting_decision_at
      assert [_one] = events(pursuit, "user_decision_requested")
    end

    # Regression: a stalled pack asked for a pick once per episode.
    test "a stalled pack is one question" do
      pursuit = downloading()

      create_covering_target(
        pursuit,
        [Units.single!(pursuit.id) | Enum.map(1..2, &create_pursuit_unit(pursuit, %{position: &1}))],
        %{
          status: "acquired",
          stall_first_seen_at: DateTime.add(DateTime.utc_now(:second), -25 * 3600)
        }
      )

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert [_one] = events(pursuit, "user_decision_requested")
      assert Enum.all?(Units.for_pursuit(pursuit.id), & &1.awaiting_decision_at)
    end

    # Dispatch wiring only — FailTargetTest covers what the command does.
    test "persistent zero-seeders past window → the release fails" do
      pursuit =
        downloading(%{
          zero_seeders_first_seen_at: DateTime.add(DateTime.utc_now(:second), -7 * 3600),
          stall_first_seen_at: DateTime.add(DateTime.utc_now(:second), -7 * 3600)
        })

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert [event] = events(pursuit, "auto_cancelled")
      assert event.payload["reason"] == "zero_seeders"
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end

    # Regression: a failed 10-episode pack was decided on, and cancelled, once
    # per episode.
    test "a failed pack is one failure, with the client's words" do
      pursuit = downloading()

      create_covering_target(
        pursuit,
        [Units.single!(pursuit.id) | Enum.map(1..2, &create_pursuit_unit(pursuit, %{position: &1}))],
        %{status: "acquired", failure_reason: "Repair failed, not enough repair blocks"}
      )

      assert :ok = Watcher.perform(%Oban.Job{args: %{"pursuit_id" => pursuit.id}})

      assert [event] = events(pursuit, "auto_cancelled")
      assert event.payload["reason"] == "download_failed"
      assert event.payload["detail"] == "Repair failed, not enough repair blocks"
      assert Repo.get!(Pursuit, pursuit.id).state == "active"
    end

    test "a pass owed to one pursuit leaves the others alone" do
      owed = downloading()
      other = downloading(%{tmdb_id: "999", failure_reason: "Aborted, cannot be completed"})

      assert :ok = Watcher.perform(%Oban.Job{args: %{"pursuit_id" => owed.id}})

      assert events(other, "auto_cancelled") == []
    end

    test "a healthy download is no action — the Watcher decides, it does not observe" do
      pursuit = downloading()

      assert :ok = Watcher.perform(%Oban.Job{args: %{}})

      assert Repo.get!(Pursuit, pursuit.id).state == "active"
      refute Units.single!(pursuit.id).awaiting_decision_at
      assert Repo.aggregate(Ecto.Query.where(Event, pursuit_id: ^pursuit.id), :count) == 0
    end
  end
end
