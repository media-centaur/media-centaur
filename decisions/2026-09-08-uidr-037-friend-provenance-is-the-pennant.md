rests-on: 2026-09-07-uidr-035-two-title-surfaces

# Friend provenance is the pennant, on every title surface

Converted on 2026-12-28 from UIDR-037, a user-interface record in MADR form, with the status `superseded`, last amended in place on 2026-09-27. It is cited by that number in the code.

Superseded 2026-09-28 by UIDR-049: the pennant and its rose are removed; the title surfaces draw what people did as social glyphs, and the title detail as the social capsule.

Extends UIDR-035 and UIDR-038; UIDR-040 (2026-09-12) is folded in.

Note (UIDR-046, 2026-09-27): the pennant is a form for the title surfaces — named flags flying inward from a hero's edge, with a tooltip. The person card takes the act glyphs with the same glyphs and order (`Title.Flag`) because its job differs: a glyph centred above a 96px poster, no name; there the grade owns the colour (gold at two friends, the heart matte), and whether the pennant takes the grade is a later decision. A person card's strip flies flags on posters because there the poster is the act; the Library grid and Home's rails carry none.

## Context and Problem Statement

The pennant said who recommended a title, on every surface. Every other friend act showed only as a provenance line under the title detail's hero, only when the modal was opened from that activity, and from the watchlist it narrated the reader's own broadcast.

## Decision Outcome

1. **Six flags, in mast order: love, like, dislike, reviewed, watched, listing** (`Components.Title.Pennant`). A review flies its sentiment, or the reviewed flag (speech bubble) when it gives none; love keeps the rose fill. A friend's act of any kind flies on every title surface, however opened.
2. **One feed behind the mast.** `Activities.friend_activity_for/1` returns every live act by a current friend on the given titles, plus the reader's own reviews. Own reviews fly ("You"); own watching and listing never do.
3. **The Feed entry is the one title surface without a mast** (UIDR-038).
4. **The provenance line is gone.** A friend's review text leads the body attributed by nickname.
5. **Delete survives only on an own activity the modal was opened from** (the You card).

### Consequences

* The watched pennant carries no episode; the Friends card keeps that detail.
