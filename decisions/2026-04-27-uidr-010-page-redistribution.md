# Page redistribution: Watch / System sidebar groups + dedicated Home, Library, Upcoming, History

Converted on 2026-12-28 from UIDR-010, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-18. It is cited by that number in the code.

> **Amendment 2026-11-18 (campaign `search-page.md`, M1; UIDR-060).** Rule 2's Watch group reads **Home, Library, Search, Watchlist, Downloads, Social, Apps**: the Discovery entry is **Search** (`/search`, the magnifying glass), present while its feature is on. *M2, same day (ADR-081 amended):* **Search** is unconditional, the product's own page; **Downloads** is the downloads feature's entry, present while that is on.
>
> **Amendment 2026-11-03 (campaign `discovery.md`, M15; UIDR-057 amended).** Rule 2's Watch group gains **Watchlist** (`/watchlist`, the bookmark icon) between Discovery and Downloads, unconditional: **Home, Library, Discovery, Watchlist, Downloads, Social, Apps**. The page is the inventory of every title intent, managed in place (UIDR-050 amended); it is not a feature, so it has no flag.
>
> **Amendment 2026-11-02 (campaign `discovery.md`, M14; UIDR-057).** Rule 2's Watch group reads in stage order with the side views between: **Home, Library, Discovery, Downloads, Social, Apps**. Incoming is Downloads (UIDR-015 amended); Discovery is an optional feature (ADR-081), on by default, its entry present while the flag is on. Rule 3's `?zone=upcoming` redirect is removed with the page it pointed at; `?zone=library` still redirects.
>
> **Amendment 2026-11-01 (campaign `discovery.md`, M5 and M12).** Rule 1's "the one assembled cinematic page" and the consequence "the only page that does" widen to **two assembled pages**, each about titles: Home, where you watch what you own, and Discovery (`/discovery`), where you choose what you do not own yet — a hero and shelves over TMDB, Activities and the watchlist, composed from the same kit (`HeroCard`, `ShelfHead`, `PosterRow`). Every other page stays single-purpose. The Watch group gains Discovery between Library and Incoming while the feature is on.
>
> **Amendment 2026-10-03 (UIDR-051).** The Watch group's Discovery entry (rule 2) is **Social**, the Social page at `/social`.

## Context and Problem Statement

The original `/` did three jobs behind a `?zone=` param: a Continue Watching strip, the catalog grid, and an upcoming-releases zone. Those are three mental modes (resume, browse, anticipate) on one page. Watch History existed at `/history` but was hidden, and the sidebar mixed viewing surfaces with operator surfaces in one flat list.

## Decision Outcome

1. **Each mental mode is its own page.** `/` is Home, the one assembled cinematic page (hero, Continue Watching, shelves). `/library` is the catalog browser alone. `/history` is Watch History. Upcoming became its own page and was later merged with Downloads into Incoming ([UIDR-015](2026-07-11-uidr-015-incoming-page.md)).
2. **The sidebar has two groups.** **Watch** carries the viewing pages at full weight (Home, Library, Discovery, Incoming, Apps today); **System** (Status, Review, Settings) is demoted with `.sidebar-link-system`, smaller and dimmer. *(Amended 2026-11-07: Review moves to the Watch group, at full weight, just above Downloads, on the owner's request: it appears only while imported files wait on a decision, and among the dimmed System entries at the bottom of the rail it went unnoticed. System is now the profile switcher, Status and Settings.)* *(Amended 2026-12-03: Review and Downloads move to the top of the System group, in that order and still at full weight, on the owner's request; the Watch group keeps the viewing pages. System is now Review, Downloads, the profile switcher, Status and Settings. Watch reads Home, Library, Watchlist, Search, Apps, Social: what you watch first, then finding more, other ways to watch, and other people.)*
3. **Old zone URLs redirect.** `HomeLive.handle_params/3` sends `?zone=library` to `/library` and `?zone=upcoming` to `/incoming`, forwarding any other params; other zone values stay on Home.

### Consequences

* Home assembles data from several contexts and is the only page that does; every other page is single-purpose.
* Two sidebar link weights to maintain.
