defmodule MediaCentaur.Acquisition.Pursuits.PolicyTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Acquisition.Pursuits.{Policy, Pursuit, Snapshot, Thresholds, Unit}
  alias MediaCentaur.Acquisition.Target

  # The thread overrides (tried_release_guids, awaiting_decision_at,
  # inserted_at) land on the unit — the thread carrier (ADR-055). The
  # unit's lifecycle state mirrors the pursuit's, matching how the
  # commands keep them folded in production.
  defp build_snapshot(overrides, snapshot_overrides \\ %{}) do
    pursuit_id = Ecto.UUID.generate()
    state = Map.get(overrides, :state, "active")

    pursuit =
      struct(Pursuit, %{
        id: pursuit_id,
        state: state,
        inserted_at: ~U[2026-04-01 00:00:00Z],
        updated_at: ~U[2026-04-01 00:00:00Z]
      })

    unit_attrs =
      Map.merge(
        %{
          id: Ecto.UUID.generate(),
          pursuit_id: pursuit_id,
          state: state,
          inserted_at: ~U[2026-04-01 00:00:00Z],
          updated_at: ~U[2026-04-01 00:00:00Z]
        },
        overrides
      )

    base = %Snapshot{
      pursuit: pursuit,
      unit: struct(Unit, unit_attrs),
      current_target: %Target{status: "acquired"},
      now: ~U[2026-04-10 00:00:00Z],
      thresholds: Thresholds.defaults()
    }

    Map.merge(base, snapshot_overrides)
  end

  describe "evaluate/1 — terminal states" do
    test "satisfied returns :no_action" do
      assert Policy.evaluate(build_snapshot(%{state: "satisfied"})) == :no_action
    end

    test "exhausted returns :no_action" do
      assert Policy.evaluate(build_snapshot(%{state: "exhausted"})) == :no_action
    end

    test "cancelled returns :no_action" do
      assert Policy.evaluate(build_snapshot(%{state: "cancelled"})) == :no_action
    end
  end

  describe "evaluate/1 — awaiting decision" do
    test "pursuit with awaiting_decision_at set returns :no_action (waiting on user)" do
      assert Policy.evaluate(
               build_snapshot(%{
                 state: "active",
                 awaiting_decision_at: ~U[2026-04-09 00:00:00Z]
               })
             ) == :no_action
    end
  end

  describe "evaluate/1 — a release that failed" do
    defp failed_release(status \\ "acquired"),
      do: %{current_target: %Target{status: status, failure_reason: "Aborted, cannot be completed"}}

    # The same release fails the same way again, so there is no window.
    test "fails the target at once" do
      assert Policy.evaluate(build_snapshot(%{}, failed_release())) == {:fail_target, :download_failed}
    end

    test "takes precedence over zero seeders and stall" do
      snapshot =
        build_snapshot(
          %{},
          Map.merge(failed_release(), %{
            zero_seeders_observed?: true,
            zero_seeders_window_elapsed?: true,
            stall_observed?: true,
            stall_window_elapsed?: true
          })
        )

      assert Policy.evaluate(snapshot) == {:fail_target, :download_failed}
    end

    test "a unit waiting for a pick does not hide the failure" do
      snapshot = build_snapshot(%{awaiting_decision_at: ~U[2026-04-09 00:00:00Z]}, failed_release())

      assert Policy.evaluate(snapshot) == {:fail_target, :download_failed}
    end

    test "a target that has already ended is not failed again" do
      for status <- ["failed", "cancelled"] do
        assert Policy.evaluate(build_snapshot(%{}, failed_release(status))) == :no_action
      end
    end

    test "a terminal pursuit stays untouched" do
      assert Policy.evaluate(build_snapshot(%{state: "satisfied"}, failed_release())) == :no_action
    end
  end

  describe "evaluate/1 — a hand-off the client never took" do
    defp never_taken(status),
      do: %{current_target: %Target{status: status, handoff_missed_at: ~U[2026-04-09 00:00:00Z]}}

    test "fails the target as never taken" do
      assert Policy.evaluate(build_snapshot(%{}, never_taken("acquired"))) ==
               {:fail_target, :never_taken}
    end

    test "a unit waiting for a pick does not hide it" do
      snapshot =
        build_snapshot(%{awaiting_decision_at: ~U[2026-04-09 00:00:00Z]}, never_taken("acquired"))

      assert Policy.evaluate(snapshot) == {:fail_target, :never_taken}
    end

    test "a target that has already ended is not failed again" do
      assert Policy.evaluate(build_snapshot(%{}, never_taken("failed"))) == :no_action
    end
  end

  describe "evaluate/1 — the limit" do
    # Regression: any unit whose count had reached the limit was given up on
    # the next tick, so its fourth release was dropped while downloading.
    test "the last release is left to finish" do
      assert Policy.evaluate(build_snapshot(%{tried_release_guids: ~w(a b c d)})) == :no_action
    end
  end

  describe "after_failure/2" do
    defp next(attrs, reasons \\ ["download_failed"]),
      do: Policy.after_failure(struct(Unit, attrs), reasons)

    # Owner report 2026-12-26: an episode gave up after four releases while
    # about 25 others had never been tried.
    test "another release is searched for however many have failed" do
      assert next(tried_release_guids: ~w(a)) == :replace
      assert next(tried_release_guids: ~w(a b c d)) == :replace
      assert next(tried_release_guids: Enum.map(1..40, &to_string/1)) == :replace
    end

    test "one refused grab is that release's failure" do
      assert next([tried_release_guids: ~w(a b)], ["grab_refused", "download_failed"]) == :replace
    end

    # Two refusals with no download between them are more likely the indexer
    # than the releases, and replacing would run through every release.
    test "two refused grabs in a row end the unit" do
      assert next([tried_release_guids: ~w(a b)], ["grab_refused", "grab_refused"]) == :give_up
    end

    test "one grab the client never took is that release's failure" do
      assert next([tried_release_guids: ~w(a b)], ["never_taken", "download_failed"]) == :replace
    end

    # A hand-off fails when Prowlarr refuses it or the client never takes
    # it. Two in a row, of either kind, say the trouble is not the releases.
    test "two failed hand-offs in a row end the unit, refused or never taken" do
      for outcomes <- [
            ~w(never_taken never_taken),
            ~w(never_taken grab_refused),
            ~w(grab_refused never_taken)
          ] do
        assert next([tried_release_guids: ~w(a b)], outcomes) == :give_up
      end
    end

    test "a unit waiting for a pick keeps waiting, whatever failed" do
      assert next(
               [awaiting_decision_at: ~U[2026-04-09 00:00:00Z], tried_release_guids: ~w(a b)],
               ["grab_refused", "grab_refused"]
             ) == :wait
    end
  end

  describe "evaluate/1 — zero seeders" do
    test "observed but window not yet elapsed returns :no_action" do
      snapshot =
        build_snapshot(
          %{state: "active"},
          %{zero_seeders_observed?: true, zero_seeders_window_elapsed?: false}
        )

      assert Policy.evaluate(snapshot) == :no_action
    end

    test "observed AND window elapsed returns {:fail_target, :zero_seeders}" do
      snapshot =
        build_snapshot(
          %{state: "active"},
          %{zero_seeders_observed?: true, zero_seeders_window_elapsed?: true}
        )

      assert Policy.evaluate(snapshot) == {:fail_target, :zero_seeders}
    end

    test "not observed → no failure even if elapsed flag is true" do
      snapshot =
        build_snapshot(
          %{state: "active"},
          %{zero_seeders_observed?: false, zero_seeders_window_elapsed?: true}
        )

      assert Policy.evaluate(snapshot) == :no_action
    end

    test "zero seeders takes precedence over stall when both are confirmed" do
      snapshot =
        build_snapshot(
          %{state: "active"},
          %{
            zero_seeders_observed?: true,
            zero_seeders_window_elapsed?: true,
            stall_observed?: true,
            stall_window_elapsed?: true
          }
        )

      assert Policy.evaluate(snapshot) == {:fail_target, :zero_seeders}
    end
  end

  describe "evaluate/1 — stall" do
    test "observed but window not yet elapsed returns :no_action" do
      snapshot =
        build_snapshot(
          %{state: "active"},
          %{stall_observed?: true, stall_window_elapsed?: false}
        )

      assert Policy.evaluate(snapshot) == :no_action
    end

    test "observed AND window elapsed returns {:request_decision, prompt}" do
      snapshot =
        build_snapshot(
          %{state: "active"},
          %{stall_observed?: true, stall_window_elapsed?: true}
        )

      assert {:request_decision, prompt} = Policy.evaluate(snapshot)
      assert prompt =~ "stalled"
      assert prompt =~ "24+"
    end

    test "stall does not fire while the pursuit is already awaiting a decision" do
      snapshot =
        build_snapshot(
          %{state: "active", awaiting_decision_at: ~U[2026-04-09 00:00:00Z]},
          %{stall_observed?: true, stall_window_elapsed?: true}
        )

      assert Policy.evaluate(snapshot) == :no_action
    end

    test "prompt reflects the threshold value carried on the snapshot" do
      thresholds = %Thresholds{
        stall_window_hours: 12,
        zero_seeders_window_hours: 6
      }

      snapshot =
        build_snapshot(
          %{state: "active"},
          %{
            thresholds: thresholds,
            stall_observed?: true,
            stall_window_elapsed?: true
          }
        )

      assert {:request_decision, prompt} = Policy.evaluate(snapshot)
      assert prompt =~ "12+"
    end
  end

  describe "purity" do
    test "evaluate/1 produces the same output for the same input" do
      snapshot = build_snapshot(%{}, failed_release())
      assert Policy.evaluate(snapshot) == Policy.evaluate(snapshot)
    end
  end
end
