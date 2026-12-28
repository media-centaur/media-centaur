# Follow-up pill and condition dot — the sidebar's two badge idioms

Converted on 2026-12-28 from UIDR-030, a user-interface record in MADR form, with the status `accepted`. It is cited by that number in the code.

## Context and Problem Statement

The sidebar rendered one idea three ways: the Status count cleared on visit, the Review count persisted until the files were handled, and Incoming showed nothing even with a draft plan waiting for approval.

## Decision Outcome

1. **Follow-up pill** — a count of items on that page waiting on a decision from the user. It persists until the items are handled, and each source defines handling: approve or discard a plan, review a file, look at an incident. One component (`Components.FollowUpPill`), one variant (error), one size, one placement: the row's end in the expanded rail, the icon's top-right corner in the collapsed rail. Sources: Incoming (plans in `ready`), Review (pending files and mappings), Status (unseen incidents).
2. **Condition dot** — something is wrong right now; persists until resolved. Status only (error buckets), at the icon's bottom-right so it never overlaps the pill.
3. The pill is domain state, not attention tracking: it counts what is waiting regardless of which page or modal is open. A new page with pending decisions adds a source to `MediaCentaurWeb.ShellBadges` and one `relevant?/1` clause, never new chrome.

### Consequences

* The Review count changed from blue to red. If it proves too loud, the remedy is one non-error variant for all three sources, never a second colour.

## Amendment 2026-10-25 — one placement

The rail no longer expands, so rule 1 has one placement: the icon's
top-right corner.

## Amendment 2026-10-28 — the pill is primary; red is the dot's

The consequence above came due: with the pill and the dot both error
red, "waiting for you" and "something is wrong" read alike, against the
house rule that colour marks problems. Rule 1's one variant is now
**primary** for all three sources; red belongs to the condition dot
alone. The pill is also a 14px chip at the link box's corner rather than
daisyUI's 16px `badge-xs`, which covered the whole top of the 20px icon
it annotates. The rail's entries are `Components.SidebarLink` (story:
`/storybook/navigation/sidebar_link`).

## Amendment 2026-12-27 — the Downloads pill counts everything that waits on a person

Rule 1 named one source for Downloads (then "Incoming"): plans in
`ready`. A download that gave up, or that stopped to ask which release
to take, waited on the person just as much and showed nothing in the
rail. The Downloads pill is now one count of three things
(`Acquisition.WaitingOnPerson`): plans to approve, downloads with an
open question, and downloads in the Activity tab's Failed group. Each
leaves the count when it is handled: approved or discarded; picked,
kept or skipped; dismissed, searched again, or arrived. A failure is
not a condition dot: the dot says something is wrong with the system
now, and stays Status's alone (rule 2).
