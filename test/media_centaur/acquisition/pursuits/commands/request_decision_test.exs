defmodule MediaCentaur.Acquisition.Pursuits.Commands.RequestDecisionTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.Pursuits.{Event, Pursuit, Unit, Units}
  alias MediaCentaur.Acquisition.Pursuits.Commands.RequestDecision
  alias MediaCentaur.Acquisition.Pursuits.Events.UserDecisionRequested
  alias MediaCentaur.TestFactory

  describe "execute/1" do
    test "sets the unit's awaiting_decision_at and records UserDecisionRequested event" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      pursuit = TestFactory.create_pursuit()

      assert {:ok, %Pursuit{state: "active"}} =
               RequestDecision.execute(%{
                 pursuit_id: pursuit.id,
                 prompt: "Download stalled for 24+ hours"
               })

      assert %Unit{awaiting_decision_at: %DateTime{}} = Units.single!(pursuit.id)

      [event] = Repo.all(Event)
      assert event.kind == "user_decision_requested"
      assert event.payload == %{"prompt" => "Download stalled for 24+ hours"}

      assert_receive %UserDecisionRequested{prompt: "Download stalled for 24+ hours"}
    end

    test "idempotent — re-issuing on an already-awaiting unit is a no-op (no event)" do
      original_ts = DateTime.add(DateTime.utc_now(:second), -3600, :second)
      pursuit = TestFactory.create_pursuit(%{awaiting_decision_at: original_ts})

      assert {:ok, %Pursuit{id: id}} =
               RequestDecision.execute(%{pursuit_id: pursuit.id, prompt: "X"})

      assert id == pursuit.id
      assert %Unit{awaiting_decision_at: ^original_ts} = Units.single!(pursuit.id)
      # No new event recorded — idempotent path returns early.
      assert Repo.aggregate(Event, :count) == 0
    end

    test "returns :not_found for missing pursuit" do
      assert {:error, :not_found} =
               RequestDecision.execute(%{pursuit_id: Ecto.UUID.generate(), prompt: "X"})
    end
  end

  describe "what a request without a unit covers" do
    defp season(count) do
      pursuit =
        TestFactory.create_pursuit(%{
          tmdb_type: "tv",
          title: "Sample Show",
          season_number: 1,
          episode_number: 1
        })

      for position <- 1..(count - 1) do
        TestFactory.create_pursuit_unit(pursuit, %{
          season_number: 1,
          episode_number: position + 1,
          position: position
        })
      end

      {pursuit, Units.for_pursuit(pursuit.id)}
    end

    defp cover(pursuit, units, status),
      do: TestFactory.create_covering_target(pursuit, units, %{status: status})

    defp asked(pursuit, attrs \\ %{}) do
      {:ok, _pursuit} = RequestDecision.execute(Map.merge(%{pursuit_id: pursuit.id, prompt: "X"}, attrs))

      for %{awaiting_decision_at: %DateTime{}} = unit <- Units.for_pursuit(pursuit.id),
          do: unit.episode_number
    end

    # Regression: the download-level button asked about the first episode of
    # a season pack and left the others to fend for themselves.
    test "every unfinished episode waiting on the same release, as one question" do
      {pursuit, [landed | waiting]} = season(4)
      cover(pursuit, [landed | waiting], "acquired")
      TestFactory.force_state(Repo.reload!(landed), "satisfied")

      assert asked(pursuit) == [2, 3, 4]
      assert Repo.aggregate(Event, :count) == 1
    end

    test "an episode on another release is not asked about" do
      {pursuit, [first, second, third]} = season(3)
      cover(pursuit, [first, second], "acquired")
      cover(pursuit, [third], "acquired")

      assert asked(pursuit) == [1, 2]
    end

    # A failed pack leaves each episode with a search of its own, so there
    # is no shared release left to name them by.
    test "when the release has failed, every episode with nothing downloading" do
      {pursuit, [first, second, third]} = season(3)
      cover(pursuit, [first], "seeking")
      cover(pursuit, [second], "failed")
      cover(pursuit, [third], "acquired")

      assert asked(pursuit) == [1, 2]
    end

    test "a unit asks for itself alone" do
      {pursuit, [_first, second, _third] = units} = season(3)
      cover(pursuit, units, "acquired")

      assert asked(pursuit, %{unit_id: second.id}) == [2]
    end

    test "a target asks for every episode waiting on it" do
      {pursuit, [first, second, third]} = season(3)
      cover(pursuit, [first], "acquired")
      stalled = cover(pursuit, [second, third], "acquired")

      assert asked(pursuit, %{target_id: stalled.id}) == [2, 3]
    end
  end
end
