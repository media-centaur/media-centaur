defmodule MediaCentaur.Acquisition.ViewModels.PursuitStatus do
  @moduledoc """
  Display contract for the pursuit detail page.

  Built by `MediaCentaur.Acquisition.Pursuits.status_from/2` — joins the
  pursuit row with its unit, the unit's current target, and any
  matching download-client queue item, then routes through the pure
  `derive/7` function to produce `current_action`, `next_step`, and
  `available_actions`. The unit carries the attempt thread (ADR-055);
  the modal shows the sole unit's thread until the multi-unit
  drill-down lands.

  `derive/7` owns *copy*, not lifecycle logic: `Pursuits.Stage` decides where
  the download has got to and this module says it in words. Adding a status
  line means adding a stage there, not another clause here.
  """

  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, Stage, StatusContext, Unit}
  alias MediaCentaur.Acquisition.Pursuits.State
  alias MediaCentaur.Acquisition.Target
  alias MediaCentaur.Format

  alias MediaCentaur.Acquisition.ViewModels.{
    CurrentAction,
    DownloadProgress,
    NextStep
  }

  alias MediaCentaur.Acquisition.ViewModels.UnitBoard.Fold

  alias MediaCentaur.Downloads.{Phase, QueueItem}

  @enforce_keys [
    :pursuit_id,
    :state,
    :origin,
    :current_action,
    :available_actions,
    :staleness
  ]
  defstruct [
    :pursuit_id,
    :state,
    :origin,
    :current_action,
    :next_step,
    :download,
    :staleness,
    :last_activity_at,
    # Loaded pursuit + unit + target structs, the units with their current
    # targets, the fold, and the page-level `StatusContext`, are stashed so
    # the queue-tick refresh path (`Pursuits.refresh_status_download/2`) can
    # re-derive the dynamic fields against a fresh queue snapshot without a
    # DB round-trip. Not consumed by the template — purely a memoisation
    # handle for the refresh path. Identity (title, recipe, criteria) is the
    # header's.
    :pursuit,
    :unit,
    :target,
    :units,
    :targets,
    :fold,
    :context,
    available_actions: [],
    downloads: [],
    search_queries: []
  ]

  @type action :: :cancel | :request_decision | :search_again
  @type staleness :: :fresh | :stale | :very_stale

  @type t :: %__MODULE__{
          pursuit_id: Ecto.UUID.t(),
          state: State.t(),
          origin: :auto | :manual,
          # The searching thread's literal indexer queries; the Activity card
          # lists them beside a searching verb.
          search_queries: [String.t()],
          current_action: CurrentAction.t(),
          next_step: NextStep.t() | nil,
          download: DownloadProgress.t() | nil,
          downloads: [%{download: DownloadProgress.t(), release_title: String.t() | nil}],
          staleness: staleness(),
          last_activity_at: DateTime.t() | nil,
          available_actions: [action()],
          pursuit: Pursuit.t() | nil,
          unit: Unit.t() | nil,
          target: Target.t() | nil,
          units: [Unit.t()] | nil,
          targets: %{Ecto.UUID.t() => Target.t()} | nil,
          fold: Fold.t() | nil,
          context: StatusContext.t() | nil
        }

  @doc """
  Pure mapping from a pursuit and its download position to the dynamic display
  fields. No DB, no PubSub, no Settings — every system-level fact arrives on
  the `StatusContext`.

  Precedence, highest first:

  1. The pursuit's own terminal outcome (satisfied / partial / exhausted /
     cancelled) — nothing about the download matters once it is over.
  2. A pending user decision. The unit is still active in lifecycle terms, but
     the user-visible status is "we're blocked on your pick", and that outranks
     an integration hold: the pick is the user's to make either way.
  3. A global hold on a down Prowlarr, which only bites before the search.
  4. A grab that reached Prowlarr but not the download client behind it — an
     outage, not a bad release.
  5. `Stage.of/4`, mapped to copy.

  The unit carries the attempt thread (decision flag, releases tried — ADR-055);
  the target carries the per-release facts; the `fold` carries the board's
  counts (`UnitBoard.Fold`), which the terminal and partial branches speak.
  The one recovery a person can take from here is `:request_decision` — the
  release picker; the board's swap fires the same.
  """
  @spec derive(
          Pursuit.t(),
          Unit.t() | nil,
          Target.t() | nil,
          QueueItem.t() | nil,
          Stage.location(),
          StatusContext.t(),
          Fold.t()
        ) :: {CurrentAction.t(), NextStep.t() | nil, [action()]}
  def derive(pursuit, unit, target, queue_item, location, context, fold)

  def derive(
        %Pursuit{state: "satisfied"} = pursuit,
        _unit,
        _target,
        _qi,
        _location,
        _context,
        %Fold{} = fold
      ) do
    {
      %CurrentAction{verb: "Done", description: done_description(pursuit, fold), severity: :success},
      nil,
      []
    }
  end

  def derive(
        %Pursuit{state: "partial"} = pursuit,
        _unit,
        _target,
        _qi,
        _location,
        _context,
        %Fold{} = fold
      ) do
    {
      %CurrentAction{
        verb: "Partly done",
        description: partial_description(pursuit, fold),
        severity: :warning
      },
      %NextStep{description: search_again_next(pursuit, fold)},
      [:search_again]
    }
  end

  def derive(
        %Pursuit{state: "exhausted"} = pursuit,
        unit,
        target,
        _qi,
        _location,
        _context,
        %Fold{} = fold
      ) do
    {
      %CurrentAction{
        verb: "Gave up",
        description: gave_up_description(pursuit, unit, target, fold),
        severity: :error
      },
      %NextStep{description: search_again_next(pursuit, fold)},
      [:search_again]
    }
  end

  def derive(
        %Pursuit{state: "cancelled"} = pursuit,
        _unit,
        _target,
        _qi,
        _location,
        _context,
        %Fold{} = fold
      ) do
    {
      %CurrentAction{
        verb: "Cancelled",
        description: cancelled_description(pursuit, fold),
        severity: :info
      },
      nil,
      []
    }
  end

  def derive(
        %Pursuit{state: "active"},
        unit,
        target,
        queue_item,
        location,
        %StatusContext{} = context,
        %Fold{} = fold
      ) do
    stage = Stage.of(target, queue_item, location, context)

    cond do
      awaiting_decision?(unit) -> decision_action(target)
      held_before_the_search?(stage, context) -> held_action(context.held_integration)
      handoff_outage?(stage, target) -> outage_action(target)
      stage == :at_client -> at_client_action(queue_item)
      stage == :seeking -> searching_action(target, fold)
      true -> stage_action(stage, target, unit)
    end
  end

  # ─── The fold in words ───

  defp done_description(_pursuit, %Fold{wanted: wanted}) when wanted <= 1,
    do: "File landed and identity verified."

  defp done_description(pursuit, %Fold{wanted: wanted}),
    do: "All #{wanted} #{things(pursuit, wanted)} landed."

  defp partial_description(pursuit, %Fold{} = fold) do
    "#{fold.landed} of #{fold.wanted} #{things(pursuit, fold.wanted)} landed. " <>
      missing_sentence(fold) <> tried_sentence(fold)
  end

  # Why a unit gave up is on its last target (`Commands.Exhaust`). A unit
  # that gave up before 2026-12-26 stopped at a limit of four releases, and
  # its last target carries the release's own failure.
  defp gave_up_description(_pursuit, unit, target, %Fold{wanted: wanted}) when wanted <= 1,
    do: gave_up_sentence(target && target.cancelled_reason, tried(unit))

  defp gave_up_description(pursuit, _unit, _target, %Fold{} = fold),
    do: "None of the #{fold.wanted} #{things(pursuit, fold.wanted)} landed." <> tried_sentence(fold)

  defp gave_up_sentence("no_release_left", 1), do: "The only release failed."
  defp gave_up_sentence("no_release_left", tried), do: "All #{tried} releases failed."

  defp gave_up_sentence("outside_quality", tried),
    do: "#{releases(tried)} failed, and the ones left are outside your quality settings."

  defp gave_up_sentence("grab_refused", _tried),
    do: "Prowlarr refused the last two releases, so the indexer may be limiting grabs."

  defp gave_up_sentence("only_a_pack", _tried), do: "Only a pack has this episode."

  defp gave_up_sentence("never_taken", _tried),
    do: "Your download client did not take the last two releases."

  defp gave_up_sentence(_earlier_limit, tried), do: "Gave up after #{releases(tried)}."

  defp tried(nil), do: 0
  defp tried(%Unit{} = unit), do: Unit.releases_tried(unit)

  defp releases(1), do: "1 release"
  defp releases(tried), do: "#{tried} releases"

  defp cancelled_description(_pursuit, %Fold{wanted: wanted}) when wanted <= 1,
    do: "This download was cancelled."

  defp cancelled_description(pursuit, %Fold{} = fold) do
    "#{fold.landed} of #{fold.wanted} #{things(pursuit, fold.wanted)} had landed when it was cancelled." <>
      tried_sentence(fold)
  end

  defp missing_sentence(%Fold{gave_up: gave_up, cancelled: cancelled}) do
    parts =
      Enum.reject(
        [
          gave_up > 0 && "#{gave_up} gave up",
          cancelled > 0 && "#{cancelled} #{if cancelled == 1, do: "was", else: "were"} cancelled"
        ],
        &(&1 == false)
      )

    case parts do
      [] -> ""
      parts -> Enum.join(parts, " and ") <> "."
    end
  end

  defp tried_sentence(%Fold{releases_tried: tried}) when is_integer(tried) and tried > 1,
    do: " #{tried} releases were tried in all."

  defp tried_sentence(_fold), do: ""

  # Search again's next step; an Auto-grab goal also keeps looking on its own.
  defp search_again_next(%Pursuit{origin: origin}, %Fold{} = fold) do
    base =
      case Fold.missing(fold) do
        missing when missing > 1 ->
          "Search again plans the #{missing} that didn't land, skipping every release already tried."

        _one_or_none ->
          "Search again looks for releases not tried yet."
      end

    if origin == "auto", do: base <> " Auto-grab keeps looking on its own.", else: base
  end

  defp things(%Pursuit{tmdb_type: type}, n) when type in ["tv", :tv],
    do: if(n == 1, do: "episode", else: "episodes")

  defp things(%Pursuit{tmdb_type: type}, n) when type in ["movie", :movie],
    do: if(n == 1, do: "film", else: "films")

  defp things(_pursuit, n), do: if(n == 1, do: "item", else: "items")

  defp awaiting_decision?(%Unit{awaiting_decision_at: %DateTime{}}), do: true
  defp awaiting_decision?(_unit), do: false

  # The hold is global and only bites before the grab: once Prowlarr has
  # accepted a release, Prowlarr being down changes nothing about the download
  # in flight.
  defp held_before_the_search?(stage, %StatusContext{held_integration: integration})
       when stage in [:seeking, :grabbing], do: not is_nil(integration)

  defp held_before_the_search?(_stage, _context), do: false

  # The last grab reached Prowlarr but not the download client behind it — an
  # outage, not a bad release. The worker snoozed briefly without charging an
  # attempt; say so, or the user reaches for an alternative release that cannot
  # help.
  defp handoff_outage?(stage, %Target{last_attempt_outcome: "download_client_unavailable"})
       when stage in [:seeking, :grabbing], do: true

  defp handoff_outage?(_stage, _target), do: false

  defp decision_action(target) do
    {
      %CurrentAction{
        verb: "Decision needed",
        description: decision_description(target),
        severity: :warning
      },
      %NextStep{description: "Use the decision card below to pick or skip."},
      [:cancel]
    }
  end

  defp decision_description(%Target{status: "failed", failure_reason: reason}) when is_binary(reason),
    do: "The last release failed: #{reason}. Pick another below."

  defp decision_description(_target), do: "Pick a release below."

  # Held before the search: no clock, because it resumes on recovery rather
  # than on a timer, and no decision to request — that would need the same
  # integration.
  defp held_action(integration) do
    {
      %CurrentAction{
        verb: "Waiting",
        description: held_description(integration),
        severity: :warning
      },
      nil,
      [:cancel]
    }
  end

  defp outage_action(%Target{} = target) do
    {
      %CurrentAction{
        verb: "Waiting",
        description: outage_description(target),
        severity: :warning
      },
      %NextStep{
        description: "Check that the download client is running. The same release will be retried."
      },
      [:cancel, :request_decision]
    }
  end

  defp searching_action(%Target{} = target, %Fold{last_failure: last_failure}) do
    {
      %CurrentAction{
        verb: "Searching",
        description: after_failure(last_failure) <> searching_description(target),
        severity: :info
      },
      %NextStep{description: "It grabs the best release not tried yet, or gives up when none is left."},
      [:cancel, :request_decision]
    }
  end

  defp stage_action(:no_target, _target, _unit) do
    {
      %CurrentAction{
        verb: "Unknown",
        description: "No release is being tried. Pick a release to begin.",
        severity: :warning
      },
      nil,
      [:cancel, :request_decision]
    }
  end

  # A release is chosen — by a person, a plan or the search — and the job that
  # hands it to Prowlarr has not yet done so.
  defp stage_action(:grabbing, _target, _unit) do
    {
      %CurrentAction{
        verb: "Grabbing",
        description: "Sending the chosen release to your download client.",
        severity: :info
      },
      %NextStep{description: "If it's refused, we'll search for another release."},
      [:cancel]
    }
  end

  # Grabbed, and the download client has not shown it to us yet. Prowlarr
  # accepting a grab is a hand-off, not a download: without this stage the row
  # read "Downloaded — Finished downloading" for the seconds between the grab
  # and the client registering the release.
  defp stage_action(:handed_off, _target, _unit) do
    {
      %CurrentAction{
        verb: "Grabbed",
        description: "Waiting for your download client to pick it up.",
        severity: :info
      },
      %NextStep{description: "It'll say so here if your client never takes it."},
      [:cancel]
    }
  end

  defp stage_action(:missing, _target, _unit) do
    {
      %CurrentAction{
        verb: "Not at your client",
        description: "Your download client never took it.",
        severity: :warning
      },
      %NextStep{description: "A different release will be tried automatically."},
      [:cancel, :request_decision]
    }
  end

  defp stage_action(:in_review, _target, _unit) do
    {
      %CurrentAction{
        verb: "In review",
        description: "Downloaded — waiting for you to approve the match in Review.",
        severity: :info
      },
      %NextStep{description: "Approve it in the Review queue to finish importing."},
      [:cancel]
    }
  end

  defp stage_action(:left_client, _target, _unit) do
    {
      %CurrentAction{
        verb: "Downloaded",
        description: "Finished at your download client. Importing, or already in your library.",
        severity: :info
      },
      %NextStep{
        description:
          "It may still be importing or already be in your library; pick a different release to grab another."
      },
      [:cancel, :request_decision]
    }
  end

  defp stage_action(:done, _target, _unit) do
    {
      %CurrentAction{
        verb: "Done",
        description: "File landed and identity verified.",
        severity: :success
      },
      nil,
      []
    }
  end

  defp stage_action(:failed, %Target{}, _unit) do
    {
      %CurrentAction{
        verb: "Stopped",
        description: "The release failed.",
        severity: :warning
      },
      %NextStep{description: "Pick a different release."},
      [:cancel, :request_decision]
    }
  end

  defp stage_action(:cancelled, _target, _unit) do
    {
      %CurrentAction{
        verb: "Stopped",
        description: "The release was cancelled.",
        severity: :warning
      },
      %NextStep{description: "Pick a different release to restart."},
      [:cancel, :request_decision]
    }
  end

  # A search runs once. One with a next attempt on it was held by a Prowlarr
  # error mid-search and runs again at that time.
  defp searching_description(%Target{next_attempt_at: nil}), do: "Looking for an acceptable release."

  defp searching_description(%Target{next_attempt_at: %DateTime{} = at}),
    do: "Prowlarr did not answer the search. Next attempt #{Format.relative_in(at)}."

  # A search that replaces a failed release says so first; otherwise the page
  # reads as if nothing had been tried.
  defp after_failure(nil), do: ""
  defp after_failure(reason), do: "The last release failed: #{reason}. "

  defp outage_description(%Target{next_attempt_at: nil}),
    do: "Prowlarr could not reach your download client."

  defp outage_description(%Target{next_attempt_at: %DateTime{} = at}),
    do: "Prowlarr could not reach your download client. Next attempt #{Format.relative_in(at)}."

  # Held on a down Prowlarr: no countdown, because the work resumes on
  # recovery rather than on a timer. Same verb and severity as the outage copy — to the user it is
  # the same wait.
  defp held_description(:prowlarr), do: "Prowlarr is unreachable. Resumes when it answers again."

  defp at_client_action(%QueueItem{state: :downloading} = qi) do
    {
      %CurrentAction{
        verb: "Downloading",
        description: download_description(qi),
        severity: :info
      },
      %NextStep{description: "When complete, the file watcher matches the title."},
      [:cancel]
    }
  end

  defp at_client_action(%QueueItem{state: :queued}) do
    {
      %CurrentAction{
        verb: "Queued",
        description: "Waiting for a slot at the download client.",
        severity: :info
      },
      %NextStep{description: "Will start when a slot frees up."},
      [:cancel]
    }
  end

  defp at_client_action(%QueueItem{state: :stalled}) do
    {
      %CurrentAction{
        verb: "Stalled",
        description: "Download client can't make progress.",
        severity: :warning
      },
      %NextStep{description: "Pick a different release, or wait."},
      [:cancel, :request_decision]
    }
  end

  defp at_client_action(%QueueItem{state: :paused}) do
    {
      %CurrentAction{
        verb: "Paused",
        description: "Paused at the download client.",
        severity: :info
      },
      %NextStep{description: "Resume it in your download client."},
      [:cancel]
    }
  end

  # SABnzbd's post-download pipeline: verify → repair → unpack → move.
  # All healthy, all hands-off — offering the release picker here invites
  # abandoning a download that is seconds-to-minutes from landing.
  defp at_client_action(%QueueItem{state: state} = qi)
       when state in [:verifying, :repairing, :extracting, :moving] do
    {
      %CurrentAction{
        verb: postprocessing_verb(state),
        description: postprocessing_description(qi),
        severity: :info
      },
      %NextStep{description: "The finished file lands in the library when this completes."},
      [:cancel]
    }
  end

  defp at_client_action(%QueueItem{state: :completed}) do
    {
      %CurrentAction{
        verb: "Verifying",
        description: "Download finished — waiting for the file to be matched.",
        severity: :info
      },
      %NextStep{description: "InboundListener picks it up next."},
      [:cancel]
    }
  end

  # A failure detail means the client declared the download
  # unrecoverable (SABnzbd's "Repair failed, not enough repair blocks" /
  # "Unpacking failed") — show the client's own words, and set the
  # expectation that the Watcher pivots to a different release on its
  # own. Without a detail (qBittorrent's ambiguous error states) the
  # recovery is manual.
  defp at_client_action(%QueueItem{state: :error, failure_message: message} = qi)
       when is_binary(message) do
    {
      %CurrentAction{
        verb: "Failed",
        description: "#{qi.download_client || "Download client"}: #{message}",
        severity: :error
      },
      %NextStep{description: "A different release will be tried automatically."},
      [:cancel, :request_decision]
    }
  end

  defp at_client_action(%QueueItem{state: :error}) do
    {
      %CurrentAction{
        verb: "Failed",
        description: "Download client reported an error.",
        severity: :error
      },
      %NextStep{description: "Check your download client or pick a different release."},
      [:cancel, :request_decision]
    }
  end

  defp at_client_action(%QueueItem{}) do
    {
      %CurrentAction{
        verb: "Waiting",
        description: "Download client state unrecognized.",
        severity: :info
      },
      %NextStep{description: "Pick a different release."},
      [:cancel, :request_decision]
    }
  end

  @doc """
  Composite-download presentation (UIDR-029 follow-up): finished entries
  (progress at 100%) leave the per-file list — the header carries their
  count — and a multi-file "Downloading" header aggregates ("N of M
  finished • From <client>") instead of narrating one file's telemetry.
  Single-download pursuits keep their per-file description; non-download
  verbs are never rewritten. Returns `{action, active_entries}`.
  """
  @spec compose_downloads(CurrentAction.t(), [map()]) ::
          {CurrentAction.t(), [map()]}
  def compose_downloads(%CurrentAction{} = action, downloads) when is_list(downloads) do
    {done, active} = Enum.split_with(downloads, &finished_entry?/1)
    total = length(downloads)

    action =
      if action.verb == "Downloading" and total > 1 do
        %{action | description: composite_description(length(done), total, downloads)}
      else
        action
      end

    {action, active}
  end

  defp finished_entry?(%{download: download}), do: DownloadProgress.finished?(download)
  defp finished_entry?(_entry), do: false

  defp composite_description(done, total, downloads) do
    base = "#{done} of #{total} finished"

    case Enum.find_value(downloads, fn %{download: %DownloadProgress{client: client}} -> client end) do
      nil -> base
      client -> base <> " • From " <> client
    end
  end

  @doc """
  The pursuit's quality-bound snapshot in user copy — never raw
  `key: value` dumps for the known bounds ("floor" and storage labels
  are internal vocabulary). Unknown keys fall back to `key: value`
  rather than disappearing.
  """
  @spec criteria_summary(map() | nil) :: String.t() | nil
  def criteria_summary(nil), do: nil
  def criteria_summary(map) when map_size(map) == 0, do: nil

  def criteria_summary(map) when is_map(map) do
    map
    |> Enum.sort_by(fn {key, _value} -> criterion_order(key) end)
    |> Enum.map_join(", ", &describe_criterion/1)
  end

  defp criterion_order("min_quality"), do: 0
  defp criterion_order("max_quality"), do: 1
  defp criterion_order(_other), do: 2

  defp describe_criterion({"min_quality", "any"}), do: "lower quality accepted"
  defp describe_criterion({"min_quality", "hd_1080p"}), do: "1080p or better"
  defp describe_criterion({"min_quality", "uhd_4k"}), do: "4K only"
  defp describe_criterion({"max_quality", "hd_1080p"}), do: "up to 1080p"
  defp describe_criterion({"max_quality", "uhd_4k"}), do: "up to 4K"
  defp describe_criterion({key, value}), do: "#{key}: #{value}"

  defp postprocessing_description(%QueueItem{} = qi) do
    case Phase.of(qi).figure do
      figure when is_number(figure) ->
        "#{round(figure * 100)}% through this step at the download client."

      nil ->
        "Post-processing at the download client."
    end
  end

  defp postprocessing_verb(:verifying), do: "Verifying"
  defp postprocessing_verb(:repairing), do: "Repairing"
  defp postprocessing_verb(:extracting), do: "Unpacking"
  defp postprocessing_verb(:moving), do: "Moving"

  defp download_description(%QueueItem{} = qi) do
    bits =
      []
      |> maybe_prepend(qi.timeleft, &"ETA #{&1}")
      # `qi.progress` is already a 0..100 percentage (see QueueItem) — do
      # not re-scale by 100.
      |> maybe_prepend(qi.progress, &"#{round(&1)}%")
      |> maybe_prepend(qi.download_client, &"From #{&1}")

    case bits do
      [] -> "Downloading."
      parts -> parts |> Enum.reverse() |> Enum.join(" • ")
    end
  end

  defp maybe_prepend(list, nil, _fmt), do: list
  defp maybe_prepend(list, value, fmt), do: [fmt.(value) | list]
end
