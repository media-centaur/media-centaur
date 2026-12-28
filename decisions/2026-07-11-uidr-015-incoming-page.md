# Merge Upcoming and Downloads into one "Incoming" page

Converted on 2026-12-28 from UIDR-015, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-18. It is cited by that number in the code.

> **Amendment 2026-11-18 (campaign `search-page.md`, M1; UIDR-060).** Downloads has three tabs: **Activity**, **History** and **Release search** (`?zone=release-search`). The tab row is the top of the page and never recedes; the search-owns-the-page rule is removed. The sidebar's remembered URL never holds the Release search tab. *M2, same day (ADR-081 amended):* the page and its sidebar entry belong to the downloads feature; off, `/downloads` draws the feature's off state. With the feature on and Prowlarr missing, rule 7's capability-gap state stands.
>
> **Amendment 2026-11-02 (campaign `discovery.md`, M14 cutover) — the page is Downloads.** The collection-growth story this record merged into one page is split again by stage (UIDR-057): *choose* on Discovery, *get* here. The page is **Downloads** at `/downloads`, the *get* stage: release search (its own field, UIDR-014 amended), download plans, the pursuits in flight and the history of what landed. Rule 1's name and route are superseded (`/incoming` is gone, no redirect). Rule 2's omnibox is the release search alone; media search left for Discovery. The Watchlist tab (UIDR-050) is gone: the watchlist lives on Discovery as the Out Now shelf and the In Theaters · Coming Up grouped row, and a listed title's next release is read in its title detail. The tabs are **Activity** (default, the bare path) and **History** (`?zone=history`); the smart default is retired with the third tab. Rule 3's row vocabulary and the `StatusPill` weld (rule 6's two zoom levels) are retired with the rows: the pursuit rows draw their own state. Rule 7 is amended: without acquisition capability the page renders its diagnosed empty state (UIDR-034) — searching and downloading need Prowlarr, with the one action, Settings → Acquisition — under the sidebar's still-unconditional entry; the forecast it fell back to is Discovery's now. Rules 4 and 5 stand.
>
> **Amendment 2026-10-02 — superseded in part by UIDR-050.** The Coming up tab (rule 3, and the 2026-08-02 amendment's tab list) is the Watchlist tab: every listed title once, the schedule on the followed rows. Rule 6's anchor is retired: the watchlist row and the pursuit row are on different tabs, so the in-pursuit pill carries the percent and, since 2026-10-03, is a button that switches to the Activity tab (UIDR-050's amendment). Rules 1, 2, 4, 5 and 7 stand; rule 7's forecast-only page is now the search box and the Watchlist.

## Context and Problem Statement

Upcoming (`/upcoming`) and Downloads (`/download`) were two thin, rarely visited pages telling one story split at release day: tracked release → pursuit and torrent → history → in library. Both were visited with the same intent, growing the collection. Of three mocked paradigms (time spine, split canvas, intent-first hub) the hub won: the merge's justification is an intent statement.

## Decision Outcome

1. The page is **Incoming** at `/incoming`, in the Watch group; `/upcoming` and `/download` are gone.
2. **Hero omnibox**, always present: "What do you want to watch?", TMDB title search or direct release search. While a search owns the page the sections recede behind the flat results.
3. **Coming up**: the schedule, one compact date-led row per tracked title in nearness order, statuses through the shared `StatusPill` vocabulary, overflow growing in place ("Show all N"). An empty forecast renders nothing.
4. **In flight**: draft plans, every live pursuit paired with its torrent rows, and client downloads matching no pursuit. Operational chrome appears only here.
5. **History**: the one history surface, an archive with lifecycle chips and title search, a bounded window plus "Show earlier", and the calm storage foot line.
6. A Coming up row and its torrent row are two zoom levels of one object: the row's "In pursuit · N%" pill anchors to `#pursuit-<id>`.
7. Without acquisition capability the page renders forecast-only: no tab bar, no in-flight or history content, nothing implying grabbing is possible.

Amended 2026-08-02: the sections below the hero became three zone tabs, **Coming up** (default), **Activity** (drafts, in flight, other downloads) and **History**.

### Consequences

* Time is a label on the rows, not the skeleton; there is no month-shaped view.
* The same pursuit appears twice by design; the shared pill vocabulary must hold.
