# Versions split into cuts (PlayableItem) and renditions (WatchedFile)

Converted on 2026-12-28 from ADR-059, an architecture record in MADR form, with the status `accepted`. It is cited by that number in the code.

## Context and Problem Statement

Users want more than one version of a movie or episode — an HDR and an SDR
copy, a theatrical and a director's cut. A second file for a known entity is
silently appended as another `WatchedFile`, nothing surfaces it, and two
playback read paths pick a copy by different orderings. "Version" needs a
model before any pick policy, acquisition affordance or UI can be designed.

## Decision Outcome

Two concepts, mapped onto the shapes
[ADR-047](2026-05-17-adr-047-playable-item-reification.md) already reified. The
user-meaningful difference is whether the content differs or only the
encoding.

1. **Cut** — different content (theatrical vs director's cut, a two-part
   edit): a second `PlayableItem` on the same container, labelled through the
   existing `name` override. Each cut has its own `WatchProgress`.
2. **Rendition** — same content, different encoding (HDR vs SDR, 2160p vs
   1080p, remux vs web): a second `WatchedFile` on the same `PlayableItem`.
   Renditions share watch progress.
3. **Pick policy.** The highest-quality rendition plays by default, by a
   deterministic ranking over rendition metadata. The user may select an
   active version per playable item in the entity's Manage view; a persisted
   override beats the default, and clearing it returns to highest quality. An
   unwanted duplicate is a rendition the user deletes from the same surface.
4. **Rendition metadata** (resolution, dynamic range, codec, source, size) is
   derived data per [ADR-057](2026-06-14-adr-057-derived-data-is-recomputable.md):
   from filename parse plus file probe, never hand-maintained.

Implementation state: none of this is built. `lib/` contains no rendition
model, ranking or Manage control; the schema needs no change, and the
decision stands as the design for that work.

### Consequences

* Import must classify an incoming second file as rendition or cut;
  edition-marker parsing is ambiguous and needs a review path.
* Every playback-adjacent read path must honour one pick function; the two
  divergent paths collapse to it.

## Amendment 2026-12-15

Two of the consequences above are now built, by other records' rules:

* The one pick function is `Library.Files.by_playing_order/1` (highest
  resolution, then largest, then earliest linked). Every read of an
  item's files goes through it.
* A second file for an episode that already has one is judged like any
  other file, by `EpisodeMapping.Engine.place/3` (ADR-086): it links as a
  rendition unless its length or title contradicts the episode. Telling
  a cut from a rendition by an edition marker is still not built.

## Amendment 2026-12-20

A two-part story delivered as one file is not a cut. It is one playable
item that covers both episodes (an episode range, ADR-087), and a second
copy of it is a rendition of that item. A cut is still a second item on
the same container with different content; a combined edit kept beside
the separate episodes is one, as an item of a different count on the
same first episode. "A two-part edit" as an example of a cut in the
decision above predates that distinction.
