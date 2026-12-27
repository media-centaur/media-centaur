defmodule MediaCentaur.Acquisition.ViewModels.TimelineEntryTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Acquisition.Pursuits.Event
  alias MediaCentaur.Acquisition.ViewModels.Timeline.Resolver
  alias MediaCentaur.Acquisition.ViewModels.TimelineEntry

  defp event(attrs) do
    defaults = %{
      kind: "pursuit_started",
      occurred_at: DateTime.utc_now(:second),
      payload: %{},
      denormalized_pursuit_title: nil
    }

    struct(Event, Map.merge(defaults, Map.new(attrs)))
  end

  describe "summary line" do
    test "pursuit_started carries origin when present" do
      assert %TimelineEntry{summary: "Started by Auto-grab"} =
               from_event(event(kind: "pursuit_started", payload: %{"origin" => "auto"}))

      assert %TimelineEntry{summary: "Started by you"} =
               from_event(event(kind: "pursuit_started", payload: %{"origin" => "manual"}))

      assert %TimelineEntry{summary: "Started"} =
               from_event(event(kind: "pursuit_started"))
    end

    test "release_picked appends release_title when present" do
      assert %TimelineEntry{summary: "Release picked — Sample.Show.S01E01.1080p"} =
               from_event(
                 event(
                   kind: "release_picked",
                   payload: %{"release_title" => "Sample.Show.S01E01.1080p"}
                 )
               )
    end

    test "health_changed says what the download is doing now: the state, and the health under it when both changed" do
      assert %TimelineEntry{summary: "Download stalled", detail: "Download stopped making progress"} =
               from_event(
                 event(
                   kind: "health_changed",
                   payload: %{
                     "from_state" => "downloading",
                     "to_state" => "stalled",
                     "from_health" => "healthy",
                     "to_health" => "frozen"
                   }
                 )
               )
    end

    test "health_changed humanizes internal vocabulary" do
      # :other is qBittorrent's checking/moving phases; health atoms are
      # internal grades — neither should leak raw into user copy.
      assert %TimelineEntry{summary: "Checking or moving the files", detail: nil} =
               from_event(
                 event(
                   kind: "health_changed",
                   payload: %{
                     "from_state" => "downloading",
                     "to_state" => "other",
                     "from_health" => nil,
                     "to_health" => nil
                   }
                 )
               )

      assert %TimelineEntry{summary: "Download nearly stalled"} =
               from_event(
                 event(
                   kind: "health_changed",
                   payload: %{
                     "from_state" => "downloading",
                     "to_state" => "downloading",
                     "from_health" => "warming_up",
                     "to_health" => "soft_stall"
                   }
                 )
               )
    end

    test "health_changed treats a nil endpoint as absence, not a destination" do
      # A health grade disappearing (item entered a phase without
      # health enrichment) is not a transition worth narrating.
      assert %TimelineEntry{summary: "Checking or moving the files", detail: nil} =
               from_event(
                 event(
                   kind: "health_changed",
                   payload: %{
                     "from_state" => "downloading",
                     "to_state" => "other",
                     "from_health" => "warming_up",
                     "to_health" => nil
                   }
                 )
               )
    end

    test "health_changed normalizes legacy \"nil\" string payloads" do
      # Rows written before the stringification fix carry the literal
      # string "nil"; they must render like real nils, not as the word.
      assert %TimelineEntry{summary: "Checking or moving the files", detail: nil} =
               from_event(
                 event(
                   kind: "health_changed",
                   payload: %{
                     "from_state" => "downloading",
                     "to_state" => "other",
                     "from_health" => "warming_up",
                     "to_health" => "nil"
                   }
                 )
               )
    end

    test "health_changed elides the no-change axis" do
      assert %TimelineEntry{summary: "Download stalled", detail: nil} =
               from_event(
                 event(
                   kind: "health_changed",
                   payload: %{
                     "from_state" => "downloading",
                     "to_state" => "stalled",
                     "from_health" => "healthy",
                     "to_health" => "healthy"
                   }
                 )
               )
    end

    test "auto_cancelled humanizes the reason and reads as a warning" do
      assert %TimelineEntry{summary: "Release abandoned — no seeders", severity: :warning} =
               from_event(event(kind: "auto_cancelled", payload: %{"reason" => "zero_seeders"}))
    end

    test "auto_cancelled for a failed download carries the client's message as the detail" do
      assert %TimelineEntry{
               summary: "Release abandoned — download failed",
               detail: "Repair failed, not enough repair blocks",
               severity: :warning
             } =
               from_event(
                 event(
                   kind: "auto_cancelled",
                   payload: %{
                     "reason" => "download_failed",
                     "detail" => "Repair failed, not enough repair blocks"
                   }
                 )
               )
    end

    test "auto_cancelled for a grab the client never took says so" do
      assert %TimelineEntry{summary: "Release abandoned — your download client never took it"} =
               from_event(event(kind: "auto_cancelled", payload: %{"reason" => "never_taken"}))
    end

    test "a unit that gave up on failed hand-offs says which" do
      assert %TimelineEntry{summary: "Gave up — your download client did not take two releases in a row"} =
               from_event(event(kind: "pursuit_exhausted", payload: %{"reason" => "never_taken"}))
    end

    test "auto_cancelled without a reason stays generic" do
      assert %TimelineEntry{summary: "Release abandoned"} =
               from_event(event(kind: "auto_cancelled", payload: %{}))
    end

    test "unknown kind falls back to the kind string" do
      assert %TimelineEntry{summary: "some_new_kind"} =
               from_event(event(kind: "some_new_kind"))
    end

    test "legacy pursuit_re_searched kind still renders" do
      assert %TimelineEntry{summary: "Searched again"} =
               from_event(event(kind: "pursuit_re_searched"))
    end
  end

  describe "severity classification" do
    test "warning for stall/zero-seeders" do
      assert %TimelineEntry{severity: :warning} =
               from_event(event(kind: "stall_confirmed"))

      assert %TimelineEntry{severity: :warning} =
               from_event(event(kind: "zero_seeders_confirmed"))
    end

    test "error for identity mismatch and exhaustion" do
      assert %TimelineEntry{severity: :error} =
               from_event(event(kind: "identity_mismatch"))

      assert %TimelineEntry{severity: :error} =
               from_event(event(kind: "pursuit_exhausted"))
    end

    test "success for picked / verified / satisfied" do
      for kind <- ~w(release_picked identity_verified pursuit_satisfied) do
        assert %TimelineEntry{severity: :success} = from_event(event(kind: kind))
      end
    end

    test "info by default" do
      assert %TimelineEntry{severity: :info} =
               from_event(event(kind: "download_started"))
    end
  end

  describe "detail sub-line" do
    test "release_picked uses indexer • quality when both present" do
      assert %TimelineEntry{detail: "Indexer A • 1080p"} =
               from_event(
                 event(
                   kind: "release_picked",
                   payload: %{"indexer" => "Indexer A", "quality" => "1080p"}
                 )
               )
    end

    test "pursuit_started uses denormalized title with 'for:' prefix" do
      assert %TimelineEntry{detail: "for: Sample Show S01E03"} =
               from_event(
                 event(
                   kind: "pursuit_started",
                   denormalized_pursuit_title: "Sample Show S01E03"
                 )
               )
    end

    test "user_decision_requested uses the prompt" do
      assert %TimelineEntry{detail: "Stalled for 24+ hours — pick an alternative."} =
               from_event(
                 event(
                   kind: "user_decision_requested",
                   payload: %{"prompt" => "Stalled for 24+ hours — pick an alternative."}
                 )
               )
    end

    test "target_changed carries no sub-line — the pursuit title is not the release abandoned" do
      assert %TimelineEntry{summary: "Switched to another release", detail: nil} =
               from_event(
                 event(
                   kind: "target_changed",
                   denormalized_pursuit_title: "Sample.Show.S01E01.x264"
                 )
               )
    end

    test "no detail for events without payload context" do
      assert %TimelineEntry{detail: nil} =
               from_event(event(kind: "stall_confirmed"))
    end
  end

  defp from_event(event), do: TimelineEntry.from_event(event, Resolver.empty())

  describe "subjects and release — the target the event names" do
    defp resolver do
      Resolver.new([
        {%{id: "t-1", release_title: "Sample.Show.S04E01.1080p", torrent_hash: "hash-1"},
         [%{season_number: 4, episode_number: 1}]},
        {%{id: "t-pack", release_title: "Sample.Show.S04.1080p", torrent_hash: nil},
         [%{season_number: 4, episode_number: 2}, %{season_number: 4, episode_number: 3}]},
        {%{id: "t-q", release_title: "Sample.Movie.2010", torrent_hash: nil},
         [%{season_number: nil, episode_number: nil, label: "Sample Movie 2010"}]}
      ])
    end

    test "a target_id payload names its episodes and release" do
      assert %TimelineEntry{subjects: ["S04E02", "S04E03"], release: "Sample.Show.S04.1080p"} =
               TimelineEntry.from_event(
                 event(kind: "target_changed", payload: %{"target_id" => "t-pack"}),
                 resolver()
               )
    end

    test "a download_started infohash reaches the target through its torrent hash" do
      assert %TimelineEntry{subjects: ["S04E01"], release: "Sample.Show.S04E01.1080p"} =
               TimelineEntry.from_event(
                 event(
                   kind: "download_started",
                   payload: %{"client" => "sabnzbd", "infohash" => "hash-1"}
                 ),
                 resolver()
               )
    end

    test "a query-door unit reads as its label" do
      assert %TimelineEntry{subjects: ["Sample Movie 2010"]} =
               TimelineEntry.from_event(
                 event(
                   kind: "auto_cancelled",
                   payload: %{"reason" => "download_failed", "target_id" => "t-q"}
                 ),
                 resolver()
               )
    end

    test "an event naming nothing, or a target the resolver does not know, has no subject" do
      assert %TimelineEntry{subjects: [], release: nil} =
               TimelineEntry.from_event(event(kind: "pursuit_started"), resolver())

      assert %TimelineEntry{subjects: [], release: nil} =
               TimelineEntry.from_event(
                 event(kind: "target_changed", payload: %{"target_id" => "gone"}),
                 resolver()
               )
    end
  end
end
