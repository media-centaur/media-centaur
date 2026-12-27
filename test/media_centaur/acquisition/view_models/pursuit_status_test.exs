defmodule MediaCentaur.Acquisition.ViewModels.PursuitStatusTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, StatusContext, Unit}
  alias MediaCentaur.Acquisition.Target
  alias MediaCentaur.Acquisition.ViewModels.PursuitStatus
  alias MediaCentaur.Acquisition.ViewModels.UnitBoard.Fold
  alias MediaCentaur.Downloads.QueueItem

  @now ~U[2026-09-21 12:00:00Z]

  defp pursuit(state, attrs \\ %{}) do
    base = %Pursuit{
      id: "p-1",
      title: "Sample Movie",
      state: Atom.to_string(state),
      origin: "auto",
      tmdb_type: "movie"
    }

    struct(base, attrs)
  end

  defp unit(attrs \\ %{}) do
    base = %Unit{
      id: "u-1",
      pursuit_id: "p-1",
      state: "active",
      tried_release_guids: []
    }

    struct(base, attrs)
  end

  # Acquired, seen at the download client, and gone from the queue since —
  # the only shape for which "Downloaded" is a true statement.
  defp left_the_client(attrs \\ %{}) do
    target(
      :acquired,
      Map.merge(
        %{
          acquired_at: DateTime.add(@now, -7200, :second),
          first_seen_in_queue_at: DateTime.add(@now, -7000, :second)
        },
        attrs
      )
    )
  end

  defp target(status, attrs \\ %{}) do
    base = %Target{
      id: "t-1",
      status: Atom.to_string(status),
      title: "Sample Movie",
      release_title: "Sample.Movie.1080p.WEB-DL.mkv"
    }

    struct(base, attrs)
  end

  # Every call goes through the full `derive/6`; these defaults keep the
  # unrelated inputs out of the way of whatever a test is actually about.
  defp derive(
         pursuit,
         unit,
         target,
         queue_item,
         location \\ :none,
         context \\ context(),
         fold \\ %Fold{wanted: 1}
       ), do: PursuitStatus.derive(pursuit, unit, target, queue_item, location, context, fold)

  defp context(attrs \\ %{}) do
    struct(
      %StatusContext{
        now: @now,
        handoff_window_minutes: 30,
        client_reachable?: true,
        pending_file_paths: MapSet.new()
      },
      attrs
    )
  end

  defp queue_item(state, attrs \\ %{}) do
    base = %QueueItem{
      id: "qi-1",
      title: "Sample.Movie.1080p.WEB-DL.mkv",
      state: state
    }

    struct(base, attrs)
  end

  describe "derive/7 — active + seeking" do
    test "Searching with cancel + request_decision" do
      {action, next, actions} = derive(pursuit(:active), unit(), target(:seeking), nil)

      assert action.verb == "Searching"
      assert action.severity == :info
      assert next != nil
      assert :cancel in actions
      assert :request_decision in actions
    end

    test "a search says what it is doing" do
      {action, _next, _actions} =
        derive(pursuit(:active), unit(), target(:seeking, %{next_attempt_at: nil}), nil)

      assert action.description == "Looking for an acceptable release."
    end

    test "a search held by a Prowlarr error says when it runs again" do
      future = DateTime.add(DateTime.utc_now(), 15 * 60, :second)

      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:seeking, %{next_attempt_at: future, last_attempt_outcome: "prowlarr_error"}),
          nil
        )

      assert action.description == "Prowlarr did not answer the search. Next attempt in 15m."
    end

    test "names the outage when the last grab could not reach the download client" do
      future = DateTime.add(DateTime.utc_now(), 15 * 60, :second)

      {action, next, actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:seeking, %{
            next_attempt_at: future,
            last_attempt_outcome: "download_client_unavailable"
          }),
          nil
        )

      assert action.verb == "Waiting"
      assert action.severity == :warning
      assert action.description == "Prowlarr could not reach your download client. Next attempt in 15m."

      assert next.description ==
               "Check that the download client is running. The same release will be retried."

      assert :cancel in actions
      assert :request_decision in actions
    end
  end

  describe "derive/7 — active + grabbing" do
    test "Grabbing, and what happens if the release is refused" do
      {action, next, actions} = derive(pursuit(:active), unit(), target(:grabbing), nil)

      assert action.verb == "Grabbing"
      assert action.severity == :info
      assert action.description == "Sending the chosen release to your download client."
      assert next.description == "If it's refused, we'll search for another release."
      assert actions == [:cancel]
    end

    test "Prowlarr down holds the grab like a search" do
      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:grabbing),
          nil,
          :none,
          context(%{held_integration: :prowlarr})
        )

      assert action.verb == "Waiting"
    end
  end

  describe "derive/7 — held on a down integration" do
    test "Prowlarr down reads as waiting on Prowlarr, with no attempt clock" do
      {action, next_step, actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:seeking, %{next_attempt_at: nil}),
          nil,
          :none,
          context(%{held_integration: :prowlarr})
        )

      assert action.verb == "Waiting"
      assert action.severity == :warning
      assert action.description == "Prowlarr is unreachable. Resumes when it answers again."
      assert next_step == nil
      assert :cancel in actions
    end

    test "nothing held keeps today's copy" do
      {action, _next_step, _actions} =
        derive(pursuit(:active), unit(), target(:seeking), nil, :none, context())

      assert action.description == "Looking for an acceptable release."
    end

    test "a pending decision outranks the hold — the pick is still the user's" do
      {action, _next_step, _actions} =
        derive(
          pursuit(:active),
          unit(%{awaiting_decision_at: DateTime.utc_now()}),
          target(:seeking),
          nil,
          :none,
          context(%{held_integration: :prowlarr})
        )

      assert action.verb == "Decision needed"
    end

    test "a target that is not seeking ignores the hold" do
      {action, _next_step, _actions} =
        derive(
          pursuit(:active),
          unit(),
          left_the_client(),
          nil,
          :none,
          context(%{held_integration: :prowlarr})
        )

      assert action.verb == "Downloaded"
    end
  end

  describe "derive/7 — active + acquired + queue states" do
    test "downloading -> Downloading, cancel only" do
      {action, _next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), queue_item(:downloading))

      assert action.verb == "Downloading"
      assert action.severity == :info
      assert actions == [:cancel]
    end

    # Regression: QueueItem.progress is already a 0..100 percentage, so the
    # download description must not multiply by 100 again (the "2330%" bug).
    test "download description shows progress as a percentage without re-scaling" do
      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired),
          queue_item(:downloading, %{progress: 23.3, timeleft: "13m", download_client: "qBittorrent"})
        )

      assert action.description =~ "23%"
      refute action.description =~ "2330%"
    end

    test "queued -> Queued, cancel only" do
      {action, _next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), queue_item(:queued))

      assert action.verb == "Queued"
      assert actions == [:cancel]
    end

    test "stalled -> Stalled (warning) with the release picker" do
      {action, _next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), queue_item(:stalled))

      assert action.verb == "Stalled"
      assert action.severity == :warning
      assert :request_decision in actions
      assert :request_decision in actions
    end

    test "post-processing states -> their own verbs, never 'unrecognized', never a crash" do
      # SABnzbd's post-download pipeline (verify → repair → unpack → move)
      # reports through these states. "Moving" in particular runs for
      # minutes on a large file crossing mounts — showing it as an
      # unrecognized state with a "change target" hint invites the user
      # to abandon a healthy download.
      for {state, verb} <- [
            {:verifying, "Verifying"},
            {:repairing, "Repairing"},
            {:extracting, "Unpacking"},
            {:moving, "Moving"}
          ] do
        {action, next, actions} =
          derive(pursuit(:active), unit(), target(:acquired), queue_item(state))

        assert action.verb == verb
        assert action.severity == :info
        assert action.description =~ "download client"
        assert next.description =~ "lands in the library"
        assert actions == [:cancel], "post-processing must not offer the release picker"
      end
    end

    test "a post-processing step with a figure says how far along it is" do
      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired),
          queue_item(:extracting, %{
            status: "Extracting",
            protocol: :usenet,
            stage_line: "Unpacking: 45%"
          })
        )

      assert action.verb == "Unpacking"
      assert action.description == "45% through this step at the download client."
    end

    test "a post-processing step without a figure keeps the plain sentence" do
      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired),
          queue_item(:moving, %{status: "Moving", protocol: :usenet, stage_line: nil})
        )

      assert action.description == "Post-processing at the download client."
    end

    test "paused -> Paused" do
      {action, _next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), queue_item(:paused))

      assert action.verb == "Paused"
      assert actions == [:cancel]
    end

    test "completed -> Verifying" do
      {action, next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), queue_item(:completed))

      assert action.verb == "Verifying"
      assert next.description =~ "InboundListener"
      assert actions == [:cancel]
    end

    test "error without a failure detail -> Failed with the generic description" do
      {action, next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), queue_item(:error))

      assert action.verb == "Failed"
      assert action.severity == :error
      assert action.description == "Download client reported an error."
      assert next.description =~ "download client"
      assert :request_decision in actions
    end

    test "error with a client failure message -> the client's own words, verbatim" do
      # SABnzbd's terminal failures ("Repair failed, not enough repair
      # blocks", "Unpacking failed") name the exact condition — the user
      # must see that, not a generic "reported an error".
      {action, next, actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired),
          queue_item(:error, %{
            download_client: "SABnzbd",
            failure_message: "Repair failed, not enough repair blocks"
          })
        )

      assert action.verb == "Failed"
      assert action.severity == :error
      assert action.description == "SABnzbd: Repair failed, not enough repair blocks"
      assert next.description =~ "different release"
      assert :request_decision in actions
    end

    test "no queue match -> Downloaded with the release picker hint" do
      {action, _next, actions} = derive(pursuit(:active), unit(), left_the_client(), nil)

      assert action.verb == "Downloaded"
      assert :request_decision in actions
    end
  end

  describe "derive/7 — after a release has failed" do
    @reason "Aborted, cannot be completed"

    test "the search for another says why the last one failed" do
      fold = %Fold{wanted: 1, trying: 1, last_failure: @reason}

      {action, _next, _actions} =
        derive(pursuit(:active), unit(), target(:seeking), nil, :none, context(), fold)

      assert action.verb == "Searching"
      assert action.description =~ "The last release failed: #{@reason}."
      assert action.description =~ "Looking for an acceptable release"
    end

    # Regression: a pending pick replaced the failure, so the page asked for
    # a pick without saying that the download had failed.
    test "a pending pick says why the release failed" do
      failed = target(:failed, %{failure_reason: @reason})
      waiting = unit(%{awaiting_decision_at: @now})

      {action, _next, _actions} = derive(pursuit(:active), waiting, failed, nil)

      assert action.verb == "Decision needed"
      assert action.description == "The last release failed: #{@reason}. Pick another below."
    end
  end

  describe "derive/7 — location-aware post-download stage" do
    test "acquired + no queue + :in_review -> In review (no release picker)" do
      {action, next, actions} =
        derive(pursuit(:active), unit(), target(:acquired), nil, :in_review)

      assert action.verb == "In review"
      assert action.severity == :info
      assert next.description =~ "Review"
      assert actions == [:cancel]
    end

    test "acquired + no queue + :none -> Downloaded" do
      {action, _next, actions} =
        derive(pursuit(:active), unit(), left_the_client(), nil, :none)

      assert action.verb == "Downloaded"
      assert :request_decision in actions
    end

    test "location is ignored once a queue item is present" do
      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired),
          queue_item(:downloading),
          :in_review
        )

      assert action.verb == "Downloading"
    end
  end

  describe "derive/7 — hand-off, before the download client has the release" do
    test "a grab the client has not registered yet does not read as finished" do
      now = ~U[2026-09-21 12:00:00Z]

      {action, _next, actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired, acquired_at: DateTime.add(now, -20, :second)),
          nil,
          :none,
          context(%{now: now})
        )

      assert action.verb == "Grabbed"
      assert action.severity == :info
      refute action.description =~ "Finished"
      assert actions == [:cancel]
    end

    test "a grab that never arrived says so instead of claiming it finished" do
      now = ~U[2026-09-21 12:00:00Z]

      {action, next, actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired, acquired_at: DateTime.add(now, -3, :hour)),
          nil,
          :none,
          context(%{now: now})
        )

      assert action.verb == "Not at your client"
      assert action.description == "Your download client never took it."
      assert action.severity == :warning
      assert next.description == "A different release will be tried automatically."
      assert :request_decision in actions
    end

    test "an observed download that has left the client is the only 'Downloaded'" do
      now = ~U[2026-09-21 12:00:00Z]

      {action, _next, actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired,
            acquired_at: DateTime.add(now, -3, :hour),
            first_seen_in_queue_at: DateTime.add(now, -2, :hour)
          ),
          nil,
          :none,
          context(%{now: now})
        )

      assert action.verb == "Downloaded"
      assert :request_decision in actions
    end

    test "a live queue item outranks a missing first-sighting stamp" do
      now = ~U[2026-09-21 12:00:00Z]

      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired, acquired_at: DateTime.add(now, -3, :hour)),
          queue_item(:downloading),
          :none,
          context(%{now: now})
        )

      assert action.verb == "Downloading"
    end

    test "a file already in review outranks a missing first-sighting stamp" do
      now = ~U[2026-09-21 12:00:00Z]

      {action, _next, _actions} =
        derive(
          pursuit(:active),
          unit(),
          target(:acquired, acquired_at: DateTime.add(now, -3, :hour)),
          nil,
          :in_review,
          context(%{now: now})
        )

      assert action.verb == "In review"
    end
  end

  describe "derive/7 — active + terminal-failure target states" do
    test "failed -> Stopped with the release picker" do
      {action, _next, actions} = derive(pursuit(:active), unit(), target(:failed), nil)

      assert action.verb == "Stopped"
      assert :request_decision in actions
      assert :request_decision in actions
    end

    test "cancelled target -> Stopped with the release picker" do
      {action, _next, actions} = derive(pursuit(:active), unit(), target(:cancelled), nil)

      assert action.verb == "Stopped"
      assert :request_decision in actions
    end
  end

  describe "derive/7 — active + no target" do
    test "missing target -> Unknown with cancel + the release picker" do
      {action, _next, actions} = derive(pursuit(:active), unit(), nil, nil)

      assert action.verb == "Unknown"
      assert action.severity == :warning
      assert :cancel in actions
      assert :request_decision in actions
    end
  end

  describe "derive/7 — terminal pursuit states" do
    test "active + awaiting_decision_at -> Decision needed" do
      {action, _next, actions} =
        derive(
          pursuit(:active),
          unit(%{awaiting_decision_at: DateTime.utc_now(:second)}),
          target(:seeking),
          nil
        )

      assert action.verb == "Decision needed"
      assert actions == [:cancel]
    end

    test "satisfied -> Done, no actions, no next_step" do
      {action, next, actions} =
        derive(pursuit(:satisfied), unit(%{state: "satisfied"}), target(:acquired), nil)

      assert action.verb == "Done"
      assert action.severity == :success
      assert next == nil
      assert actions == []
    end

    test "exhausted -> Gave up, offers Search again" do
      {action, _next, actions} =
        derive(pursuit(:exhausted), unit(%{state: "exhausted"}), target(:failed), nil)

      assert action.verb == "Gave up"
      assert action.severity == :error
      assert actions == [:search_again]
    end

    test "partial -> the episodes that gave up can be searched again" do
      {_action, _next, actions} =
        derive(pursuit(:partial), unit(%{state: "exhausted"}), target(:failed), nil)

      assert actions == [:search_again]
    end

    test "cancelled -> Cancelled, no actions" do
      {action, next, actions} =
        derive(pursuit(:cancelled), unit(%{state: "cancelled"}), nil, nil)

      assert action.verb == "Cancelled"
      assert next == nil
      assert actions == []
    end
  end

  describe "compose_downloads/2 — composite download presentation (UIDR-029 follow-up)" do
    alias MediaCentaur.Acquisition.ViewModels.{CurrentAction, DownloadProgress}

    defp entry(pct, title \\ "Sample.Show.S01E01.DVDRip.x264") do
      %{
        item_id: "qi-#{title}-#{pct}",
        download: %DownloadProgress{
          state: :downloading,
          progress_pct: pct,
          eta: "0:00:10",
          client: "SABnzbd"
        },
        release_title: title
      }
    end

    defp downloading_action do
      %CurrentAction{
        verb: "Downloading",
        description: "ETA 0:00:00 • 100% • From SABnzbd",
        severity: :info
      }
    end

    test "finished entries leave the list and are counted in the header" do
      {action, kept} =
        PursuitStatus.compose_downloads(downloading_action(), [
          entry(100.0, "Sample.Show.S01E01.x264"),
          entry(40.0, "Sample.Show.S01E02.x264"),
          entry(100.0, "Sample.Show.S01E03.x264")
        ])

      assert action.description == "2 of 3 finished • From SABnzbd"
      assert [%{release_title: "Sample.Show.S01E02.x264"}] = kept
    end

    test "a multi-file pursuit's header aggregates instead of narrating one file" do
      {action, _kept} =
        PursuitStatus.compose_downloads(downloading_action(), [
          entry(100.0, "Sample.Show.S01E01.x264"),
          entry(40.0, "Sample.Show.S01E02.x264"),
          entry(0.0, "Sample.Show.S01E03.x264")
        ])

      assert action.description == "1 of 3 finished • From SABnzbd"
    end

    test "all finished reads as done, list empties" do
      {action, kept} =
        PursuitStatus.compose_downloads(downloading_action(), [
          entry(100.0, "Sample.Show.S01E01.x264"),
          entry(100.0, "Sample.Show.S01E02.x264")
        ])

      assert kept == []
      assert action.description == "2 of 2 finished • From SABnzbd"
    end

    test "a single-download pursuit keeps the per-file description untouched" do
      action = downloading_action()

      {composed, kept} = PursuitStatus.compose_downloads(action, [entry(40.0)])

      assert composed == action
      assert [_one] = kept

      # And a finished single download still empties the list without
      # rewriting the verb's description (the header already says it).
      {composed, kept} = PursuitStatus.compose_downloads(action, [entry(100.0)])
      assert composed == action
      assert kept == []
    end

    test "non-downloading actions never get rewritten" do
      action = %CurrentAction{verb: "Stalled", description: "No peers.", severity: :warning}

      {composed, _kept} =
        PursuitStatus.compose_downloads(action, [entry(100.0, "a"), entry(50.0, "b")])

      assert composed == action
    end
  end

  describe "criteria_summary/1 — user-facing copy, never raw keys" do
    test "the per-title acceptance reads as words" do
      assert PursuitStatus.criteria_summary(%{"min_quality" => "any"}) == "lower quality accepted"
    end

    test "quality bounds read as words" do
      assert PursuitStatus.criteria_summary(%{"min_quality" => "hd_1080p"}) == "1080p or better"

      assert PursuitStatus.criteria_summary(%{"min_quality" => "any", "max_quality" => "hd_1080p"}) ==
               "lower quality accepted, up to 1080p"
    end

    test "empty or missing criteria summarize to nothing" do
      assert PursuitStatus.criteria_summary(nil) == nil
      assert PursuitStatus.criteria_summary(%{}) == nil
    end

    test "unknown keys fall back to key: value rather than disappearing" do
      assert PursuitStatus.criteria_summary(%{"weird" => "thing"}) == "weird: thing"
    end
  end

  describe "derive/7 — the fold in words" do
    defp series(state), do: pursuit(state, %{tmdb_type: "tv", origin: "auto"})

    test "a partly done series counts what landed, what gave up and what was cancelled" do
      fold = %Fold{wanted: 30, landed: 27, cancelled: 3, releases_tried: 252}

      {action, next, actions} =
        derive(series(:partial), unit(%{state: "cancelled"}), nil, nil, :none, context(), fold)

      assert action.verb == "Partly done"

      assert action.description ==
               "27 of 30 episodes landed. 3 were cancelled. 252 releases were tried in all."

      assert next.description =~ "plans the 3 that didn't land"
      assert next.description =~ "Auto-grab keeps looking on its own."
      assert actions == [:search_again]
    end

    test "a series that gave up on everything says so, and a manual one does not mention Auto-grab" do
      fold = %Fold{wanted: 6, gave_up: 6, releases_tried: 24}
      manual = pursuit(:exhausted, %{tmdb_type: "tv", origin: "manual"})

      {action, next, _actions} =
        derive(manual, unit(%{state: "exhausted"}), nil, nil, :none, context(), fold)

      assert action.description == "None of the 6 episodes landed. 24 releases were tried in all."
      refute next.description =~ "Auto-grab"
    end

    test "a single-unit download keeps its one-line copy" do
      {done, _, _} = derive(pursuit(:satisfied), unit(%{state: "satisfied"}), target(:acquired), nil)
      assert done.description == "File landed and identity verified."

      {gave_up, _, _} =
        derive(
          pursuit(:exhausted),
          unit(%{state: "exhausted", tried_release_guids: ~w(a b c d)}),
          target(:failed),
          nil
        )

      assert gave_up.description == "Gave up after 4 releases."

      gave_up_for = fn reason, tried ->
        {action, _, _} =
          derive(
            pursuit(:exhausted),
            unit(%{state: "exhausted", tried_release_guids: tried}),
            target(:failed, %{cancelled_reason: reason}),
            nil
          )

        action.description
      end

      assert gave_up_for.("no_release_left", ~w(a b c d e f)) == "All 6 releases failed."
      assert gave_up_for.("no_release_left", ~w(a)) == "The only release failed."

      assert gave_up_for.("outside_quality", ~w(a b)) ==
               "2 releases failed, and the ones left are outside your quality settings."

      assert gave_up_for.("grab_refused", ~w(a b)) ==
               "Prowlarr refused the last two releases, so the indexer may be limiting grabs."

      assert gave_up_for.("only_a_pack", ~w(a)) == "Only a pack has this episode."

      assert gave_up_for.("never_taken", ~w(a b)) ==
               "Your download client did not take the last two releases."

      {cancelled, _, _} = derive(pursuit(:cancelled), unit(%{state: "cancelled"}), nil, nil)
      assert cancelled.description == "This download was cancelled."
    end

    test "a cancelled series says how far it got" do
      fold = %Fold{wanted: 10, landed: 4, cancelled: 6, releases_tried: 11}

      {action, _, _} =
        derive(series(:cancelled), unit(%{state: "cancelled"}), nil, nil, :none, context(), fold)

      assert action.description ==
               "4 of 10 episodes had landed when it was cancelled. 11 releases were tried in all."
    end
  end
end
