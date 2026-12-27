defmodule MediaCentaur.Acquisition.Pursuits.Commands.WithdrawDecisionTest do
  use MediaCentaur.DataCase, async: false
  use Oban.Testing, repo: MediaCentaur.Repo, engine: Oban.Engines.Lite

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.Jobs.PursueTarget
  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Commands.RequestDecision
  alias MediaCentaur.Acquisition.Pursuits.{Units, Watcher}
  alias MediaCentaur.Repo

  defp season(count) do
    pursuit =
      create_pursuit(%{
        tmdb_id: "500",
        tmdb_type: "tv",
        title: "Sample Show",
        season_number: 1,
        episode_number: 1
      })

    for position <- 1..(count - 1)//1 do
      create_pursuit_unit(pursuit, %{
        season_number: 1,
        episode_number: position + 1,
        position: position
      })
    end

    pursuit
  end

  defp units(pursuit), do: Units.for_pursuit(pursuit.id)

  defp target(pursuit, attrs), do: create_covering_target(pursuit, units(pursuit), attrs)

  defp ask(pursuit), do: RequestDecision.execute(%{pursuit_id: pursuit.id, prompt: "Pick one."})

  defp awaiting(pursuit), do: Enum.count(units(pursuit), & &1.awaiting_decision_at)

  defp kinds(pursuit), do: pursuit.id |> Pursuits.events_for() |> Enum.map(& &1.kind)

  test "with a release in hand, the download goes on with it" do
    pursuit = season(3)
    pack = target(pursuit, %{status: "acquired"})
    ask(pursuit)

    assert Pursuits.withdrawal(pursuit) == :keep
    assert {:ok, :keep} = Acquisition.withdraw_decision(pursuit.id)

    assert awaiting(pursuit) == 0
    assert Repo.reload!(pack).status == "acquired"
    assert Enum.all?(units(pursuit), &(&1.current_target_id == pack.id))
    refute_enqueued(worker: PursueTarget)
    assert "user_decision_withdrawn" in kinds(pursuit)
  end

  describe "a question about a pack, the only release that has the episode" do
    # A search that found only a pack leaves the unit's seeking target
    # marked `pack_offered` and the unit waiting for a pick.
    defp pack_question do
      pursuit = season(1)
      search = target(pursuit, %{status: "seeking", last_attempt_outcome: "pack_offered"})
      ask(pursuit)
      {pursuit, search}
    end

    # Regression: "Let the app pick" started a search whose only finding
    # was the same pack, so the question came straight back.
    test "declining it ends the episode with that reason and searches nothing" do
      {pursuit, search} = pack_question()

      assert Pursuits.withdrawal(pursuit) == :skip
      assert {:ok, :skip} = Acquisition.withdraw_decision(pursuit.id)

      assert [%{state: "exhausted", awaiting_decision_at: nil}] = units(pursuit)
      assert %{status: "failed", cancelled_reason: "only_a_pack"} = Repo.reload!(search)
      assert Repo.reload!(pursuit).state == "exhausted"
      refute_enqueued(worker: PursueTarget)
      assert "user_decision_withdrawn" in kinds(pursuit)
    end

    test "the pack is not recorded as a release that failed" do
      {pursuit, _search} = pack_question()

      assert {:ok, :skip} = Acquisition.withdraw_decision(pursuit.id)

      assert [%{tried_release_guids: []}] = units(pursuit)
    end
  end

  test "a stalled release kept is given the whole wait again before the next question" do
    pursuit = season(2)

    target(pursuit, %{
      status: "acquired",
      stall_first_seen_at: DateTime.add(DateTime.utc_now(:second), -25 * 3600)
    })

    assert :ok = Watcher.perform(%Oban.Job{args: %{}})
    assert awaiting(pursuit) == 2

    assert {:ok, :keep} = Acquisition.withdraw_decision(pursuit.id)
    assert :ok = Watcher.perform(%Oban.Job{args: %{}})

    assert awaiting(pursuit) == 0
  end

  test "searches for each episode of a release that failed meanwhile" do
    pursuit = season(2)
    pack = target(pursuit, %{status: "acquired"})
    ask(pursuit)
    force_attrs(pack, status: "failed")

    assert Pursuits.withdrawal(pursuit) == :search
    assert {:ok, :search} = Acquisition.withdraw_decision(pursuit.id)

    targets = Enum.map(units(pursuit), &Units.current_target/1)
    assert Enum.map(targets, & &1.status) == ["seeking", "seeking"]
    for target <- targets, do: assert_enqueued(worker: PursueTarget, args: %{"target_id" => target.id})
  end

  test "a search owed its run is left to it" do
    pursuit = season(1)
    target(pursuit, %{status: "seeking", last_attempt_outcome: "prowlarr_error"})
    ask(pursuit)

    assert {:ok, :search} = Acquisition.withdraw_decision(pursuit.id)

    refute_enqueued(worker: PursueTarget)
  end

  # A typed search asks whenever it finds anything: searching again would find
  # the same releases and ask the same question.
  test "a typed search has nothing to go back to" do
    pursuit = create_pursuit(%{recipe_type: "prowlarr_query", manual_query: "Sample Show"})
    target(pursuit, %{status: "seeking", last_attempt_outcome: "needs_decision"})
    ask(pursuit)

    assert Pursuits.withdrawal(pursuit) == nil
    assert {:error, :not_eligible} = Acquisition.withdraw_decision(pursuit.id)
    assert awaiting(pursuit) == 1
  end

  test "with no question open nothing happens" do
    pursuit = season(1)
    target(pursuit, %{status: "acquired"})

    assert {:error, :not_eligible} = Acquisition.withdraw_decision(pursuit.id)
    refute "user_decision_withdrawn" in kinds(pursuit)
  end
end
