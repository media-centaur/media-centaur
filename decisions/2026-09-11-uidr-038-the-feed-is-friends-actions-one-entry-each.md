rests-on: 2026-09-07-uidr-036-one-control-per-title
rests-on: 2026-09-08-uidr-037-friend-provenance-is-the-pennant

# The Feed is friends' actions, one entry each

Converted on 2026-12-28 from UIDR-038, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-01. It is cited by that number in the code.

> **Amendment 2026-11-01 (campaign `discovery.md`, decision 16).** Rule 4's toolbar is no longer the Feed's alone: its three positions are one model, `Components.Title.ToolbarSlots`, and its verbs are the title detail host's events (`title_list`, `title_download`, `title_ignore`, with `ignore_undo`), which the Feed row, the person page's row and a Discovery poster tile all send by the title's ref. Ignore lives wherever an uninvited title is shown — the Feed, the Discovery shelves, and the title detail for an unlisted title the library does not hold (UIDR-039 rule 5, amended the same day).
>
> **Amendment 2026-10-03 (UIDR-051).** The Discovery page named below is the Social page: `/discovery` is `/social`, `/discovery/friends` is `/social/friends`, and `Components.Discovery` is `Components.Social`.

Supersedes UIDR-031 (retired); its Friends card and You card rules are carried here. Amends UIDR-036 (Ignore and the bookmark move into the entry's toolbar) and UIDR-037 (the feed has no mast). UIDR-040 (2026-09-12) is folded in.

Amended by UIDR-045 (2026-09-24): own actions join the Feed under an author scope; rules 1, 3, 4, 6 and 10 read as UIDR-045 states them, and the entry's glass card becomes a row in one list surface.

Amended by UIDR-046 (2026-09-27): rules 7–10 are the person card's at both widths — one card per person, You first, the name as the head, the key in the opened card's foot, no clock (7); no presence line, the acts strip is the presence (8); the body is the strip of posters under their act glyphs, the text rows in the opened card (9); the You card is own acts like anyone's, the modal the place to withdraw (10). Rule 3's "no avatar" and *social-network chrome* admit the identity tile as the app's one drawing of a person; handles, counts and reactions stay banned. *Wall of watching* is bent in the rail and the card only: watching as a person's presence, replaced on the next act, never a timeline.

## Context and Problem Statement

The retired UIDR-031 split the social surface into Recommendations (one row per title) and Friends (one card per person), reasoning that only a recommendation is a message while watching and tracking are shelf state. With a small roster the Recommendations tab was nearly empty, and a friend listing a title, the one forward-looking act besides reviewing, was buried as a text row on their card. The row was title-first; who did what was its smallest text.

## Decision Outcome

A feed shows what changed; a profile shows what is.

### The Feed (`/discovery`, the default)

1. **Two actions.** An entry is a friend's **review** ("reviewed", the sentiment glyph when given, nothing when not) or **listing** ("wants to watch"). Watched actions stay on the Friends card; own actions on the You card; former friends' actions are not shown.
2. **One entry per action**, newest first, flat. No grouping, day dividers or re-sorting.
3. **An entry shows the friend's name, the action, and the title** (poster, name, year) plus the review text and the time. The sentence is the first line. No pennants, state markers, synopsis, type badge or avatar.
4. **Verbs and state share a toolbar** (`Discovery.FeedEntryCard`), shown only on hover or cursor, in a fixed seat so the entry's height never changes: List (bookmark; "Listed"; "Following" as a marker), Download (the one-click plan; "Downloading" or "In library" as state), Ignore (with Undo). The entry itself opens the title modal.
5. **Withdrawal removes the entry**: a deleted review, or a title dropped below List.
6. **A window, then Show older.**

### The Friends tab (`/discovery/friends`)

7. **One card per person** (`Discovery.PersonCard`), sorted by latest activity, You first. The name is the card's title; the key is a footer fact, never beside the name.
8. **The header's right side is the presence line**: the person's latest act in the feed's verbs.
9. **The body is a Recently watched strip** of up to five posters with an "all N" tile that grows in place, then *Wants to watch* and *Reviewed* text rows, Reviewed carrying the glyph. Nothing shared collapses to header and footer.
10. **The You card is the audit view of own sharing** and the only place to withdraw a broadcast. It shows what has been broadcast, never a second Watch History or Coming up.

### Consequences

* "A second friend agrees", every friend's flag on one title, leaves the feed with the pennants; it stays on the title modal and the Watchlist row.
* A friend who lists many titles produces many one-line entries.

## Anti-patterns

* **Wall of watching** — watched actions never appear as a timeline.
* **Title-first row** — reads as a list annotated with names.
* **Grouped rows** — one row per title, re-sorted on the next friend.
* **State as decoration** — badges, chips, markers or pennants on the entry body.
* **Social-network chrome** — avatars, handles, replies, reposts, reactions, counts; the npub never sits beside the name.
* **Hover jump** — a toolbar that changes the entry's height.
* **Day dividers** — the sort order is the time axis.
