rests-on: 2026-05-17-adr-047-playable-item-reification
rests-on: 2026-07-12-adr-059-cuts-vs-renditions

# A playable item covers an episode range

Converted on 2026-12-28 from ADR-087, an architecture record in MADR form, with the status `accepted`. It is cited by that number in the code.

Amends ADR-047 (the shape of `PlayableItem`) and ADR-059 (what a second
item on a container means).

## Context and Problem Statement

An episode is TMDB's unit: what exists, what is wanted, what counts as
watched. A playable item is what is played: one piece of content with
its files and its progress (ADR-047). The schema allowed one direction
between them, several items on one episode (cuts, ADR-059), and assumed
the other never happens: every item belonged to exactly one episode.

A two-part story delivered as one file breaks that. A 22-episode season
had episodes 6 and 7 as one 42-minute file, twice, from two sources. One
copy was named for episode 6 and linked there, the other for episode 7
and linked there. Each episode showed a file twice its length, the two
copies kept separate progress, finishing one left the other episode
unwatched, and the library could only ever say "this file is the wrong
length".

## Decision Outcome

Chosen option: "the item carries the count of episodes it covers",
because the range is a fact about what is played, and one stored fact
with one derived relation leaves every existing reader of an item's
container valid.

* A playable item of an episode covers an **episode range**: a run of
  consecutive episodes of one season. `container_id` names the first
  and `episode_count` says how many; a single episode is a range of one.
  A movie's or a video object's item always has a count of one.
* **Coverage**, which items cover which episodes, is derived from that
  pair in one place: the view `library_episode_coverage`, read as
  `Library.EpisodeCoverage`. Nothing else restates it.
* Anything asked from an episode's side reads coverage: the episode has
  a file when an item covering it has one, is watched when an item
  covering it carries the watched mark, and is played by the first
  covering item in choice order (`PlayableItems.in_choice_order/2`: the
  episode's own items, then items that started earlier).
* `container_id` on its own is read from the item's side only: to climb
  to the item's season and series, and as the start of its range.
* Files, progress and the watched mark belong to the item. Nothing
  about a covered episode is stored a second time.
* Every covered episode has a library row, made when the item is
  (`PlayableItems.find_or_create_for_range/2`) and deleted when no item
  covers it any longer (`Library.Deletion`).
* Two files of the same range are renditions of one item. An item of a
  different count on the same first episode is another item: a combined
  edit can sit beside the separate episodes.
* Nothing creates an item of more than one episode until every reader
  of an item's episode handles one. This record lands the model and the
  Library's readers; playback, the title page, acquisition, watch
  history and placement follow, in that order.

Rejected: a second item on the later episode pointing at the same file
(two progress records for one viewing); a pointer from an episode to the
one it continues (it cannot hold a combined edit beside separate files);
a relation table in place of the container pair (the same model with a
second stored copy of the range to keep in step).

### Consequences

* Good, because a multi-episode file has one item, one progress record
  and one watched mark, and every covered episode is present and
  watched with it.
* Good, because the readers that only climb from an item to its series
  did not change.
* Bad, because coverage is a range join. Bounded by the largest count
  stored, it measured 3 ms for a 1500-episode season's items and 50 µs
  for one episode; unbounded it was 395 ms.
* Bad, because "the first episode covered" and "an episode covered" are
  both reached through `container_id`, and no static check can tell a
  wrong use from a right one. The rule is stated in the `PlayableItem`
  and `EpisodeCoverage` moduledocs and each episode-side reader has a
  test with a range item.
