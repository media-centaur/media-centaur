defmodule MediaCentaur.Acquisition.WaitingOnPersonTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.PlanEvents
  alias MediaCentaur.Acquisition.Plans
  alias MediaCentaur.Acquisition.Pursuits.Commands.{Dismiss, RequestDecision}
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.WaitingOnPerson

  defp episode(attrs) do
    create_pursuit(
      Map.merge(
        %{tmdb_id: "500", tmdb_type: "tv", title: "Sample Show", origin: "manual", season_number: 1},
        attrs
      )
    )
  end

  describe "count/0" do
    test "is zero when nothing waits" do
      episode(%{episode_number: 1})

      assert WaitingOnPerson.count() == 0
    end

    test "counts a plan waiting for approval" do
      Req.Test.stub(:prowlarr, fn conn -> Req.Test.json(conn, []) end)
      :ok = MediaCentaur.ProwlarrStubs.mark_ready!()

      {:ok, _plan} = Plans.create_movie_plan(%{tmdb_id: "777", title: "Sample Movie", year: 2005})
      MediaCentaur.JobRuns.run_enqueued_jobs()

      assert WaitingOnPerson.count() == 1
    end

    test "counts a download with an open question once, however many episodes it asks about" do
      pursuit = episode(%{episode_number: 1})
      create_pursuit_unit(pursuit, %{season_number: 1, episode_number: 2, position: 1})
      {:ok, _pursuit} = RequestDecision.execute(%{pursuit_id: pursuit.id, prompt: "Pick one."})

      assert WaitingOnPerson.count() == 1
    end

    test "counts a download that gave up, until it is dismissed" do
      gave_up = episode(%{episode_number: 3, state: "exhausted"})

      assert WaitingOnPerson.count() == 1

      {:ok, _pursuit} = Dismiss.execute(%{pursuit_id: gave_up.id})

      assert WaitingOnPerson.count() == 0
    end

    test "adds the three together" do
      asked = episode(%{episode_number: 1})
      {:ok, _pursuit} = RequestDecision.execute(%{pursuit_id: asked.id, prompt: "Pick one."})
      episode(%{episode_number: 3, state: "exhausted"})
      episode(%{episode_number: 4, state: "exhausted"})

      assert WaitingOnPerson.count() == 3
    end
  end

  describe "changed_by?/1" do
    defp pursuit_event(module), do: struct(module, pursuit_id: "id", pursuit_title: "Sample Show")

    test "a plan changing status" do
      assert WaitingOnPerson.changed_by?(%PlanEvents.Changed{plan_id: "id", status: "ready"})
    end

    test "a question asked, answered or withdrawn, and a download ending or starting" do
      for module <- [
            Events.UserDecisionRequested,
            Events.UserDecisionRecorded,
            Events.UserDecisionWithdrawn,
            Events.PursuitExhausted,
            Events.PursuitDismissed,
            Events.PursuitSatisfied,
            Events.PursuitCancelled,
            Events.PursuitStarted
          ] do
        assert WaitingOnPerson.changed_by?(pursuit_event(module)), "#{inspect(module)} changes the count"
      end
    end

    test "not a download's telemetry, nor anything else" do
      refute WaitingOnPerson.changed_by?(pursuit_event(Events.HealthChanged))
      refute WaitingOnPerson.changed_by?(pursuit_event(Events.DownloadStarted))
      refute WaitingOnPerson.changed_by?({:queue_state, :anything})
    end
  end
end
