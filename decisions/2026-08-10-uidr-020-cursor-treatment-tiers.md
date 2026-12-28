# Cursor treatment tiers — ring by default, soft fill where the ring collides

Converted on 2026-12-28 from UIDR-020, a user-interface record in MADR form, with the status `accepted`, last amended in place on 2026-10-03. It is cited by that number in the code.

## Context and Problem Statement

The keyboard/gamepad cursor is one visual idea everywhere: a 2 px primary outline, offset 2 px, whose value is regularity. It works on boxed controls and bare typography alike. The zone tabs broke it: their active state is a primary underline directly in the ring's path, and every ring variant tried produced two parallel primary strokes reading as one smeared line.

## Decision Outcome

1. **The ring is the cursor**, on boxed controls and bare text alike. Re-tinting and radius tuning are ring variations within this tier.
2. **Soft fill is the secondary cursor type**, used only where the ring would visually collide with an element of the surface itself, such as a stroke-based active marker in its path: a flat low-opacity neutral fill behind the content (`base-content` at ~11 %, negative-inset pseudo, no layout shift) with the focused text brightened. Fill = where the cursor is; primary colour = what is active.
3. **Minimise tier 2.** A new tier-2 surface must name the concrete collision the ring cannot escape. "The ring looks heavy here" and "it's just text" are not sufficient.

Current tier-2 surfaces: the zone tab strips (`.zone-tab`) on Incoming, Review and Discovery (the Social page since UIDR-051, 2026-10-03).

Rejected: tuned rings (each rebuilt the collision elsewhere), corner brackets (a third cursor shape), a second underline (not couch-visible), spotlight glow (least calm, invites over-application).

### Consequences

* Two cursor types exist; the user learns a quieter second "you are here" signal, bounded by rule 3.

## Amendment 2026-11-04 — tier-2 surfaces

The tier-2 list above is stale. `.zone-tab` (the `TabStrip` component) is
used today by Downloads, Review and Episode mapping, and Social; Incoming no
longer exists and Discovery has no tab strip.
