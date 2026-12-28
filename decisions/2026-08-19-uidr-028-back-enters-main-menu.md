# Back enters the main menu; left stays in the page

Converted on 2026-12-28 from UIDR-028, a user-interface record in MADR form, with the status `accepted`. It is cited by that number in the code.

Supersedes UIDR-007 ("Left wall enters sidebar", retired).

## Context and Problem Statement

UIDR-007 made Left at the left edge of any content row enter the sidebar, so one key meant both "move one item left" and, at an edge the user cannot see from the keyboard, "leave the page for the main menu". Overshooting a horizontal row silently changed the focused page context. BACK (Escape, gamepad B) was a no-op in every content context.

## Decision Outcome

1. BACK's containment peeling (UIDR-019) gains a final rung: after overlay regions, sub-focus, overlay dismissal, and primary-menu exit, a content context enters the sidebar. Pressing BACK again from the sidebar returns to where you were.
2. No zone layout declares a `left: ["sidebar"]` edge. Left and right are lateral movement within the page only; genuine lateral edges between content zones are unaffected.
3. Pages without a sidebar (the setup tour) declare no sidebar node in their layout, so BACK stays a no-op there. The node's presence in the nav graph is the capability check.
4. The sidebar collapse toggle is a nav item with deferred activation: reachable by cursor, toggled only by explicit SELECT.

### Consequences

* Keyboard users lose the spatial "the sidebar is to the left" gesture and must learn Escape or B; the gamepad hint bar advertises B → Menu in content contexts.

## Amendment 2026-10-25 — the collapse toggle is gone

Rule 4 is void: the sidebar is a fixed 52px icon rail with no expand or
collapse control. Each entry is an icon-only link named by `aria-label`;
the Tooltip hook shows the name beside the rail on hover and on
keyboard/gamepad focus. The profile switcher keeps its deferred
activation (UIDR-053 rule 3).

## Amendment 2026-10-25 — on the TV app, BACK from the main menu leaves the app

Rules 1 and 3 hold in a browser. In the TV app (a remote player's WebView,
`campaigns/remote-players.md`) the app itself is the outermost container:
BACK in the main menu, and BACK on a page without one, leaves the app, as
the platform's BACK does and as Google Play's TV review requires (TV-DB).
The shell offers the capability (`MediaCentaurTV.leave()`, a WebView
JavaScript interface); the input system takes it as `leaveApp` and the
focus machine answers `leave_app` where it would otherwise return to
content or do nothing (`focus_context.js`, `_backTransition`). A page
without the input system (the pairing page) is left by the shell on the
first BACK.

## Amendment 2026-11-04 — the switcher, and a menu-less page

The 2026-10-25 amendment's last sentence is wrong as built: the profile
switcher activates on focus like every sibling, and nothing in the app uses
deferred activation any more (`data-nav-defer-activate` was removed).

"The page has a main menu" is decided by the sidebar being on the page: the
nav graph has a node only for a context with items, so the profile door and
the setup tour, which render none, never enter an absent menu. The hint bar
labels B from the same step BACK takes (Menu, Back, Close, Exit), on every
context rather than the few its CSS once listed.
