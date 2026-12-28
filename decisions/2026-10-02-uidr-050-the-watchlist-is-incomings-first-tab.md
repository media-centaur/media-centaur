rests-on: 2026-09-07-uidr-035-two-title-surfaces
rests-on: 2026-09-14-uidr-042-tracking-is-the-bookmark-and-two-switches
supersedes: 2026-07-11-uidr-015-incoming-page in part: the Coming up tab (rule 3)

# The watchlist is Incoming's first tab, and the schedule is on its rows

Converted on 2026-12-28 from UIDR-050, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-04. It is cited by that number in the code.

> **Amendment 2026-11-04 (campaign `discovery.md`, M16).** Three changes to the 2026-11-03 amendment's page. The state block of a followed series reads its calendar through the person's **caught-up point** (`ReleaseTracking.Calendar.read/3`): *N episodes out* counts only episodes after the point and not in the library, with a **Caught up** button beside it; with nothing out the block leads with *Caught up through S01E28* and puts the next episode or TMDB's word beneath. The **Ignored** group is a disclosure (`Components.Disclosure`), closed on every visit, opened by its head or held open while a search is on; its rows draw no poster and the page's title count leaves them out. And Discovery's Out Now (the 2026-11-02 amendment) places a followed series by the same calendar reading — out while an episode after the point is not in the library, Coming Up at the next date, otherwise off the shelves — never by its first air date; a List-only series keeps the first-episode reading.

> **Amendment 2026-11-03 (campaign `discovery.md`, M15).** The inventory the tab was has a page of its own: **Watchlist** at `/watchlist`, in the sidebar between Discovery and Downloads, unconditional — the bookmark is on every title whatever is on, so the list is never without a surface, and the page is not a feature (ADR-081). One record, two reads: Discovery draws the list by release stage (the 2026-11-02 amendment stands) to answer *what can I get*; the page draws it by **rung** — Auto-grab, Tracking, On your list, Ignored — to answer *what have I told the app to do*. Rules 2–3 return there, rebuilt: one row per record (`Components.Watchlist.Row`), owned titles included and marked, Ignored records included (their one surface), with a **state block** at the right — a followed series' aired episodes not had, its next dated episode, or TMDB's word (Between seasons, Ended); a movie's or a List-only title's release stage with its date — and the **rung as a glass select** on the row, with Ignore and Remove, writing through the one path the detail's switches use. Rows order by urgency within a group; a type filter and a search over the names narrow them. Rule 4 stands (no cap). Rule 5 stands as amended. Rule 6 stands.
>
> **Amendment 2026-11-02 (campaign `discovery.md`, M14 cutover) — superseded in the main.** The Watchlist tab is gone with Incoming (UIDR-015, amended): the watchlist's home is **Discovery**, by release stage — the **Out Now** shelf and the **In Theaters · Coming Up** grouped row (`PosterRow.grouped_poster_row/1`, `TMDB.ReleaseStages`), every listed title once, a poster tile with its marker chip and date chip (campaign decisions 13–15). Rules 1–4 are retired: there is no row, no next-release column and no In pursuit pill; a tracked title's next release and its status are read in its title detail (`Components.ReleaseTracking.ReleaseDates`), reached from the tile, and the pursuit's row is on Downloads' Activity tab. `Title.Row` keeps the title, the markers, the notes and the social glyphs, as a media-search result; its next-release block, `UpcomingFeed.next_per_title/1`, `landed_per_title/1` and `Components.Incoming.StatusPill` are removed. Rule 5 stands as amended below (Home's Coming Up marquee answers *when*; Discovery's group, *what*). Rule 6 stands.
>
> **Amendment 2026-10-03 (UIDR-051).** The Discovery page named below is the Social page at `/social`.
>
> **Amendment 2026-11-01 (campaign `discovery.md`, decision 13).** Rule 5's reservation of the words *Coming up* for Home's shelf is narrowed: Discovery's Watchlist row (`PosterRow.grouped_poster_row/1`) also names its group of unreleased listed titles **Coming Up**, beside **In Theaters**, with **Out Now** a row of its own — the watchlist by release stage (`TMDB.ReleaseStages`). The two answer different questions: Home's marquee, *when* (tracked releases on a calendar); Discovery's group, *what* (every listed title still ahead). Rule 5's first sentence stands: Home's shelf is unchanged.
>
> **Amendment 2026-10-03 (owner).** Rules 2–3, two changes. A followed title's row shows the release that just landed as well as the next one still to come: a quiet line above the next release — the episode, how long ago, the Landed pill — while the feed still keeps it (seven days, `UpcomingFeed.landed_per_title/1`); the next-release rule itself stands. And the In pursuit pill is a button that switches to the Activity tab, where the pursuit's row is (no scroll); the shelf-era anchor stays retired.

Amends UIDR-015 (the Coming up tab), UIDR-035 rule 5 (three lists) and UIDR-042 rule 2 (the Follow switch's label). Campaign: `campaigns/social-and-watchlist.md`, Phase 1; plan: `docs/superpowers/plans/2026-10-02-watchlist-on-incoming.md`.

## Context and Problem Statement

The watchlist was a tab of the Discovery page and Coming up a tab of Incoming. Both listed title intents: the watchlist every one at List or above, Coming up the followed ones by date. One record, two lists on two pages — and the watchlist was reachable only while the social preference was on.

## Decision Outcome

1. **Incoming's tabs are Watchlist (default), Activity, History.** `/discovery/watchlist` is gone; the Discovery page keeps the Feed and Friends.
2. **One row per title at List or above**, the `Title.Row`: poster, markers, social glyphs. A followed title's row carries its **next release** at the right — date label, the release, and its status in the `StatusPill` vocabulary; an in-pursuit pill carries the percent; the pursuit row itself is on the Activity tab (UIDR-015 §6's anchor is retired with the shelf).
3. **Order:** titles with a dated next release nearest first, then followed titles TMDB has not dated, then listed-only titles newest first. A title's next release is its next one still to come: a release the app is still searching for counts as still to come; a release already in the library leads the row, as Landed, only while nothing else is scheduled for the title.
4. **No cap.** The list is the list.
5. **Home's Coming up shelf is unchanged.** The words *Coming up* name that shelf only.
6. **The Follow switch reads *Track release dates*.** It no longer names a tab.

### Consequences

* Good, because the watchlist is always reachable and one record is listed once.
* Bad, because a long watchlist puts listed-only titles below the fold; the omnibox above is the way to a specific title.
