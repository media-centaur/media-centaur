defmodule MediaCentaur.Acquisition.CancelReasons do
  @moduledoc """
  The closed set of strings stored in `acquisition_targets.cancelled_reason`
  and surfaced in pursuit timeline events.

  Inline string literals at call sites drift — different pages have used
  different reasons for the same action ("user_disabled" vs "user_request"
  for a manual cancel). This module is the single source of truth.

  Every constant below names its write site, and
  `CancelReasonsTest` asserts the set covers each one. That guard is the
  point: between the ADR-056 cutover and 2026-09-17 this module described the
  retired seeker's vocabulary while the Pursuits commands wrote their own
  literals, and nothing noticed — the declared set and the stored set had no
  value in common.

  | constant                 | written by                                      |
  |--------------------------|-------------------------------------------------|
  | `user_request`           | `DownloadsLive` — user cancelled the pursuit      |
  | `item_removed`           | `Reactor`, `ModeReconciler` — item untracked      |
  | `auto_grab_disabled`     | `ModeReconciler` — auto-grab switched off        |
  | `pursuit_cancelled`      | `Commands.Cancel` — in-flight targets closed     |
  | `pursuit_satisfied`      | `Commands.Satisfy` — losing targets closed       |
  | `replaced_by_pick`       | `Commands.PickTarget` — user picked another      |
  | `orphan_target`          | `Jobs.PursueTarget` — no owning pursuit          |
  | `no_release_left`        | `Commands.Exhaust` — the search found none untried |
  | `outside_quality`        | `Commands.Exhaust` — those left miss the quality bounds |
  | `only_a_pack`            | `Commands.Exhaust` — a person declined the pack that has it |
  | `download_failed`        | `Commands.FailTarget` — `Policy` rule 2          |
  | `zero_seeders`           | `Commands.FailTarget` — `Policy` rule 3          |
  | `grab_refused`           | `Commands.FailTarget` — Prowlarr refused it      |
  | `never_taken`            | `Commands.FailTarget` — the client never took it |

  **Historical values.** Old rows may carry reasons no longer declared here —
  `superseded_by_plans` (legacy seeker, system-cancelled at the ADR-056
  cutover), `user_cancelled` (showcase seed data), `replaced_by_user_pivot`
  (a command removed 2026-12-25) and `exhausted` (the search's attempt
  budget, removed 2026-12-26). They are
  deliberately absent: nothing can write them again. `TimelineEntry`
  underscore-strips any unrecognised reason, so old rows still read cleanly.
  """

  @user_request "user_request"
  @item_removed "item_removed"
  @auto_grab_disabled "auto_grab_disabled"
  @pursuit_cancelled "pursuit_cancelled"
  @pursuit_satisfied "pursuit_satisfied"
  @replaced_by_pick "replaced_by_pick"
  @orphan_target "orphan_target"
  @no_release_left "no_release_left"
  @outside_quality "outside_quality"
  @only_a_pack "only_a_pack"
  @download_failed "download_failed"
  @zero_seeders "zero_seeders"
  @grab_refused "grab_refused"
  @never_taken "never_taken"

  @all [
    @user_request,
    @item_removed,
    @auto_grab_disabled,
    @pursuit_cancelled,
    @pursuit_satisfied,
    @replaced_by_pick,
    @orphan_target,
    @no_release_left,
    @outside_quality,
    @only_a_pack,
    @download_failed,
    @zero_seeders,
    @grab_refused,
    @never_taken
  ]

  @type t :: String.t()

  @spec user_request() :: t()
  def user_request, do: @user_request

  @spec item_removed() :: t()
  def item_removed, do: @item_removed

  @spec auto_grab_disabled() :: t()
  def auto_grab_disabled, do: @auto_grab_disabled

  @spec pursuit_cancelled() :: t()
  def pursuit_cancelled, do: @pursuit_cancelled

  @spec pursuit_satisfied() :: t()
  def pursuit_satisfied, do: @pursuit_satisfied

  @spec replaced_by_pick() :: t()
  def replaced_by_pick, do: @replaced_by_pick

  @spec orphan_target() :: t()
  def orphan_target, do: @orphan_target

  @spec no_release_left() :: t()
  def no_release_left, do: @no_release_left

  @spec outside_quality() :: t()
  def outside_quality, do: @outside_quality

  @spec only_a_pack() :: t()
  def only_a_pack, do: @only_a_pack

  @doc """
  The stored reason for a target whose search ended its unit
  (`Commands.Exhaust`): nothing acceptable is left untried, or what is left
  misses the quality bounds.
  """
  @spec for_give_up(:no_release_left | :outside_quality | :only_a_pack) :: t()
  def for_give_up(:no_release_left), do: @no_release_left
  def for_give_up(:outside_quality), do: @outside_quality
  def for_give_up(:only_a_pack), do: @only_a_pack

  @spec grab_refused() :: t()
  def grab_refused, do: @grab_refused

  @spec never_taken() :: t()
  def never_taken, do: @never_taken

  @doc """
  The reasons that say a hand-off failed: Prowlarr refused the release, or
  the download client never took it. `Pursuits.Policy` counts them alike.
  """
  @spec failed_handoffs() :: [t()]
  def failed_handoffs, do: [@grab_refused, @never_taken]

  @spec download_failed() :: t()
  def download_failed, do: @download_failed

  @spec zero_seeders() :: t()
  def zero_seeders, do: @zero_seeders

  @doc """
  The stored reason for a failed release (`Commands.FailTarget`).

  Callers decide in atoms and this column stores strings. Mapping them here,
  rather than with `Atom.to_string/1` at the write site, keeps a new kind of
  failure from silently minting a reason outside this set.
  """
  @spec for_failure(:download_failed | :zero_seeders | :grab_refused | :never_taken) :: t()
  def for_failure(:download_failed), do: @download_failed
  def for_failure(:zero_seeders), do: @zero_seeders
  def for_failure(:grab_refused), do: @grab_refused
  def for_failure(:never_taken), do: @never_taken

  # `all/0` and `valid?/1` have no production caller and are kept deliberately:
  # they are the surface `CancelReasonsTest` asserts the vocabulary through,
  # and that test is the only thing that would have caught this module
  # describing a set the database never held. Deleting them would remove the
  # guard, not dead weight.

  @doc "Returns every recognised cancel reason string."
  @spec all() :: [t()]
  def all, do: @all

  @doc "True when `value` is one of the recognised reasons."
  @spec valid?(term()) :: boolean()
  def valid?(value), do: value in @all
end
