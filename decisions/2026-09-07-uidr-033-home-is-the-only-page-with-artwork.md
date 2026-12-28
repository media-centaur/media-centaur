supersedes: 2026-09-06-uidr-032-page-hero-backdrops-paint-from-a-decoded-bitmap-cache in part: the Library and Incoming halves

# Home is the only page that carries artwork

Converted on 2026-12-28 from UIDR-033, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-11-01. It is cited by that number in the code.

> **Amendment 2026-11-01 (campaign `discovery.md`, M12).** Rule 1 widens to the two assembled pages: `.page-backdrop` is the page-artwork surface of **Home and Discovery**, each painting its hero's backdrop through the UIDR-032 canvas, whose decoded-bitmap cache now holds **two** slots so moving between the pages keeps both. Discovery's hero is a TMDB identity whose backdrop the referenced artwork tier holds on disk; the canvas never decodes a hotlink. Rule 2 stands for every other page. The title of this record names the state before the amendment.

Supersedes the Library and Incoming halves of UIDR-032.

Note (UIDR-046, 2026-09-27): Discovery (the Social page since UIDR-051, 2026-10-03) carries `.page-side-dim` like every page but Home — it had shipped without it, which is part of why its ground read lighter than the app's. A row's own title artwork is that row's subject and not page artwork: the Feed's row carries its title's poster, a person card its acts' posters; the Feed carries no backdrop. Rule 2 is unchanged.

## Context and Problem Statement

Home's backdrop is the artwork of its hero, the title the page offers. Library and Incoming had no hero: they showed a band of some other title's backdrop, picked by rotation, as decoration, with a slot allocator, two preference toggles, extra scrim ramps, and a launch warmup decoding three 4K masters to support it.

## Decision Outcome

1. `.page-backdrop` on Home is the app's one page-artwork surface, with the UIDR-032 canvas and a single cache slot.
2. Every other page carries `.page-side-dim` only, the subject-free scrim that gives the shell depth, or `.page-side-dim-calm` where the standard ramp reads as a band (Settings, Status, Incoming).
3. `.page-atmosphere`, `.page-side-dim-high`, both backdrop preferences and their toggles are removed; hero selection is `HomeLive.Logic.select_hero/2`.

Artwork on a page means "this is what the page is about". One rule.

### Consequences

* Installs that had the bands lose them with no way back; re-introducing the feature means re-introducing the decision.
