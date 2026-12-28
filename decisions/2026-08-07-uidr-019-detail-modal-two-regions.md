# The detail modal navigates as two regions, and BACK peels containment

Converted on 2026-12-28 from UIDR-019, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-04. It is cited by that number in the code.

## Context and Problem Statement

The detail modal carries Play, More info and Manage above the body of the title (seasons and episodes, a collection's films, extras). It navigated as one flat list of every focusable element in DOM order: reaching an episode meant stepping past the buttons and every row, leaving the list meant closing the modal, left and right were spent on "up" and "step into the row", and BACK closed the modal from anywhere.

## Decision Outcome

1. **Two regions, two nav zones.** `detail_actions` is the command row (Play / More info / Manage; left and right move between them and stop at the ends). `detail_list` is the body. Declared in the markup with `data-nav-zone`.
2. **Down enters the body at its highlighted item**: seeded from the episode Play would play (`[data-resume-target]`), thereafter wherever the cursor was last left. The memory is scoped to one opening.
3. **BACK leaves the region you are in.** From anywhere in the body one press lands on Play; from Play the next closes the modal. BACK is answered once, by walking containment: an overlay region's declared `back` edge → sub-focus exit → overlay dismissal → primary-menu exit → nothing.
4. **In the body, left and right are depth.** `aria-expanded` is the disclosure signal and a `data-nav-group` ancestor marks the disclosure's extent.

   | Cursor on | RIGHT | LEFT |
   |---|---|---|
   | Collapsed season | expand | — |
   | Expanded season | — | collapse |
   | Episode | step into its controls | collapse the season, landing on its header |
   | An episode's controls | next control | previous, then out to the row |

5. **UP at the top of a body region follows a graph `up` edge** (amended 2026-08-08): the episode tree climbs through `manage_tools` when Manage shows, else to the action row; the cast grid (`detail_cast`, a spatial SHELF) climbs the same way. BACK stays the one-press way out; UP is the one-row way up.
6. **Manage has its own regions** (amended 2026-08-08): `manage_tools` is a TOOLBAR (Delete all, Rematch, Refresh artwork, ID links; left/right along it, down past it, up to the action row) and the folder ledger is its own `manage_list` TREE, separate from `detail_list` so ledger activity never overwrites the episode list's remembered position.
7. **An overlay declares its navigation model or stays a flat list.** `data-nav-overlay="detail"` names the input-config entry carrying the regions; the overlay's topology is merged over the page's while open. A confirm dialog or small form keeps the flat behaviour.
8. **One overlay for every title** (amended 2026-09-14, UIDR-043): the `detail` overlay serves the unified title detail on every page. An unowned title's Download control opens a glass menu inside the action row — `detail_menu`, a TREE present only while open: DOWN from the row enters it ahead of any body, UP and BACK return to the row, and the list's `data-nav-dismiss-event` closes it. The former `title_detail` overlay is gone. Below the root view, BACK pushes the modal's declared `data-dismiss-event` like the flat path, rather than a hard-coded event.

### Consequences

* ~~The list-wide "Show details" toggle is deliberately not a nav item (mouse only); it belongs with the other list-wide controls in Manage and is still to move.~~ Amended 2026-11-04 (input-coverage campaign): the toggle is the episode list's first item. A control a keyboard, remote or gamepad cannot reach was the larger fault; in Manage its effect would show only on the other view. The body still enters on the resume episode (rule 2), so the toggle is a stop only when climbing out of the first season.
* Amended 2026-11-04: the Cast view's filter input is its own region, `detail_cast_filter` (a TOOLBAR), between the action row and the cast grid — the grid climbs to it, it climbs to the row.
* Amended 2026-11-04: an unowned title's action row enters on the Download split's menu toggle (`entryDefaults.detail_actions`), so a stray SELECT opens a menu rather than starting a download; Manage's `manage_tools` enters on Refresh from TMDB rather than Delete all.
* The `data-nav-*` attributes must be right in the template for the modal to navigate at all; `library_live_test.exs` asserts them.

## Amendment 2026-11-04 — rules 3 and 5 as built

Rule 3's chain no longer ends at "nothing": past the primary-menu exit, BACK
from content enters the main menu (UIDR-028) and, in the TV app, BACK in the
main menu or on a page without one leaves the app (UIDR-028, amendment
2026-10-25). `backStep()` in the focus machine states the step; the gamepad
hint bar labels B with it.

Rule 5's first clause is wrong as built: the episode tree (`detail_list`)
climbs to the collection rail or the action row; it never coexists with
`manage_tools`. Only the folder ledger (`manage_list`) climbs to the Manage
toolbar. The action row also gained neighbours above it — the social capsule
(`detail_social`) and the finish prompt (`detail_finish`, the first entry
candidate while shown) — and the collection rail (`detail_rail`) below it.
