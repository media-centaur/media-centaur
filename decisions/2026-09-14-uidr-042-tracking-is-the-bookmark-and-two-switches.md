supersedes: 2026-09-07-uidr-036-one-control-per-title in part: rules 1, 4 (its bookmark exception) and 5

# Tracking is the bookmark and two switches over one record

Converted on 2026-12-28 from UIDR-042, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-04. It is cited by that number in the code.

> **Amendment 2026-11-08.** The card (rule 4) and its Caught up row (the 2026-11-04 amendment) render for a title the library does not hold only (`Detail.Logic.tracking_card?/1`). An owned title's modal is the watch stage (UIDR-057): it carries the bookmark in its action row and no card, whatever its rung. Track release dates, Auto-grab and the caught-up point of an owned series are set on the Watchlist page, whose rows change the rung in place and carry Caught up (UIDR-050 amended) and whose *Series you've watched* group lists an owned series before it is on the list. The one acquisition setting an owned title keeps on its modal, the lower-quality acceptance, stays behind the cog. Rule 3's "any title the library does not own outright" and the Consequences' "auto-grab is set per title" stand; `TrackingControls` lost its `owned?` and `complete?` attributes with the owned case. Consequence: the caught-up point of an owned series can be set to the latest aired episode from its row but not moved back — the season and episode selects exist only on the unowned title's card, and an owned series' files already count as had.

> **Amendment 2026-11-04 (campaign `discovery.md`, M16, decision 6).** The card (rule 4) gains a third row for a followed series: **Caught up through**, the person's position in the show as a season and an episode — two glass selects bounded by TMDB's latest aired episode, and a **Caught up** button that sets the point to it (`Components.ReleaseTracking.CaughtUp`). Everything at or before the point is *had*: no want opens for it and no surface counts it as out. Follow sets the point to the latest aired episode on its own — Follow means caught up as of now — so the row shows what the switch assumed and lets the person correct it; the earlier episodes are the Download button's business. A movie has no row.

> **Amendment 2026-10-03.** The Ignored rung (rule 5) has two exits, not one: a rung at List or above replaces it, and the tracking controls' ignored form carries **Stop ignoring**, which sets the title Off through `set_rung`. A search result on Incoming carries no "Ignored" marker; the rung is a stance about the Feed and reads as an acquisition state in that list. Campaign `social-and-watchlist`, Phase 4.

Supersedes UIDR-036 rules 1, 4 (its bookmark exception) and 5. Design: `docs/superpowers/specs/2026-09-14-tracking-controls-design.md`.

> **Amendment 2026-10-02 (UIDR-050).** The Follow switch's label is *Track release dates*, and its line says the next release shows on the watchlist; where rule 2 and the Consequences name Coming up, read the watchlist row.

## Context and Problem Statement

The seven-way strip (Ignore · Off · List · Follow · Ask · Grab · Default) put three questions on one control and offered two exits as if they were levels. List restated what the bookmark already said; Off and Ignore were exits, not answers; Follow meant nothing for a title already out; and Ask, Grab and Default were three spellings of one per-title policy that already existed globally as the Download button's planning mode.

## Decision Outcome

Chosen option: "three controls for three questions", because a person's intent about a title is on my list / keep its calendar / plan its releases, in that order, and who commits a plan is one preference.

1. **The bookmark is membership.** It lists a title and removes it at any rung. Removal deletes the record and the calendar derived from it; re-listing derives it again.
2. **Notify you via Coming up is Follow.** A compact switch, shown only while a release is ahead: an unreleased movie, or any series. Its line names the dates Coming up will carry.
3. **Auto-grab is Grab.** A switch shown for any title the library does not own outright. Its line says whether a drop downloads or parks for approval, as the person's planning mode says.
4. **The switches sit beside the release dates readout** in one card: what the app knows of the title's dates, from the live release window or the calendar, replacing the release timeline.
5. **The ladder is Ignored · List · Follow · Grab.** No per-title grab policy; `PlanningMode.approval_policy/1` stamps every plan. The global "When a release appears" setting is deleted.
6. **Ignore belongs to the Feed.** It stays the Feed card's verb and leaves the title view.

### Consequences

* Good, because each control reads as a yes/no the person recognises, and the Download button and auto-grab ask first under the same rule.
* Good, because two global answers to one question became one.
* Bad, because the global setting can no longer move every title at once; auto-grab is set per title.
* Bad, because nothing notifies on a tracked release — Coming up is the surface. A follow-up pill source is scheduled in the spec.
