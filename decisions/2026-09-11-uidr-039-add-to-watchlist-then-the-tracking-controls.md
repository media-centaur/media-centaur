rests-on: 2026-09-07-uidr-036-one-control-per-title

# Add to watchlist first, then the tracking controls

Converted on 2026-12-28 from UIDR-039, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-01. It is cited by that number in the code.

> **Amendment 2026-11-01 (campaign `discovery.md`, decision 16).** Rule 5 is retired and rule 1's last sentence narrowed: Ignore for an unlisted title lives wherever an uninvited title is shown — the Feed entry, a Discovery tile's toolbar, and the tracking block of the title detail, which for a title with no record that the library does not hold offers **Ignore** (`TrackingControls.control_form/1`'s `:ignore` form; an owned title has no tracking block at all — UIDR-042, amended 2026-11-08). The ignored title's line says the Feed and Discovery hide it. The verbs are the title detail host's events (UIDR-038 rule 4, amended the same day).

Amends UIDR-036: the bookmark is the listing verb on every title surface, and the tracking controls appear only once it has been used. UIDR-040 (2026-09-12) is folded in.

## Context and Problem Statement

Adding a title to the watchlist and enabling release tracking are two acts, in that order, and the second happens only on the watchlist. The seven-way control was mounted on every title view, so a search result or a Feed entry reached Grab in one click without the title ever being listed. A rule by opening surface was considered and rejected: the title view would need to know which page opened it.

## Decision Outcome

The form follows the rung, wherever the title was opened.

1. **A title not on the list offers one verb: the bookmark** (`Components.Title.WatchlistToggle`), beside Download. Outline off the list, solid on it; accessible name *Add to watchlist*. A click sets List for a title with no record or an ignored one, and Off for a title still at List. At Follow and above it is a marker with no click: Off lives in the tracking controls, which state that they delete. The tracking block is empty for a title with no record; an ignored title's block says the Feed hides it.
2. **A title on the list shows the tracking controls** of UIDR-036. Off empties the bookmark and the block again. Review (the pencil-square icon, UIDR-040) sits beside the bookmark.
3. **The rule is the rung.** From a search result: open, bookmark, then the controls appear. From the Watchlist tab or Coming up the title is by definition listed. In the Library an owned series nobody listed offers the bookmark first.
4. **A download never moves a rung.** No download scope, picker checkbox, or handoff from a plan's missing units. `ReleaseTracking.set_rung/3` stays the one write path.
5. **Ignore for an unlisted title lives on the Feed entry only** (UIDR-038).

*Tracking controls* and *Add to watchlist* are the user-facing names; "ladder" and "rung" name nothing user-facing.

### Consequences

* Raising an unlisted title to Grab is two clicks where it was one. That is the point.
