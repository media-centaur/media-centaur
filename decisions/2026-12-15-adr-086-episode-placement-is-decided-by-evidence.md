rests-on: 2026-07-12-adr-059-cuts-vs-renditions

# Episode placement is decided once, by evidence

Converted on 2026-12-28 from ADR-086, an architecture record in MADR form, with the status `accepted`. It is cited by that number in the code.

Amends the import consequence of ADR-059 and retires the "display-only"
premise of `Library.FileMediaInfo` and `Library.MediaProbe`.

## Context and Problem Statement

A file only claims to be an episode. Until this record, import linked a
TV file to the season and episode in its name whenever TMDB listed that
season, and the episode-mapping engine weighed evidence only for the
files import could not place. A name that stated its season kept its
number even past the end of TMDB's episode list, on the premise that the
list lags an airing show.

A 7-episode season showed the cost. All seven files came from one
release group whose source counts a special as episode 1. Every file
linked one episode late, the release's eighth file linked as an episode
the season does not have, and nothing noticed. The evidence that settled
it by hand was each file's probed duration against TMDB's runtime: one
file ran twice its episode's length, another a quarter of it. That
evidence existed at import and was declared unusable: the probe ran after
the link, and its result was "display-only by design".

## Decision Outcome

Chosen option: "one function decides, from all the evidence there is",
because a rule that reads only the name is the fault, and a second place
to decide would repeat it.

* `EpisodeMapping.Engine.place/3` decides every TV file import brings
  in. The file links to the episode its name claims when that episode is
  on the spine and nothing contradicts it. It waits in the
  episode-mapping queue when the name gives no position, when the spine
  has no such season or episode, or when evidence contradicts the claim.
  No caller links a file on its name alone.
* Evidence that contradicts: the file's duration under 60% or over 150%
  of the episode's runtime (`EpisodeMapping.Runtime`), and an episode
  title in the name that identifies a different episode
  (`Models.TitleMatch`). Inside the band runtime says nothing. The band
  was measured on a real library on 2026-12-14: 209 of 230 comparable
  files were within five minutes of the runtime, and one whole season
  ran 27% short because TMDB lists its broadcast slot.
* Missing evidence is not a contradiction. A file that could not be
  probed, an episode with no runtime, or an episode list that could not
  be read leaves the file to link on its name.
* A second file for an episode that already has one is judged the same
  way and links as another file of that episode (ADR-059's rendition).
* A number past the season's list waits, stated season or not. Import
  fetches the season fresh for an episode the library lacks, so the list
  it judges against is TMDB's current one.
* Import probes each file before it places it, once. The stored result
  serves placement and the More-info pane. `FileMediaInfo.height` and
  `duration_seconds` are evidence; the container title stays display
  only.
* The queue never links without a person. `Resolution.auto?`, computed
  and never acted on, is removed; `Engine.resolve/3` drops every
  placement a file's length contradicts before it recommends.

### Consequences

* Good, because a file whose length contradicts its name waits for a
  person instead of linking wrong.
* Good, because the page that asks the person says why, from the same
  function that sent the file there.
* Bad, because an episode TMDB has not listed yet waits in the queue
  until someone confirms it. A queued file is not judged again when the
  list catches up.
* Bad, because runtime cannot see a release shifted by one across
  episodes of equal length. That needs the release's other files, which
  the queue and acquisition read in the campaign's later milestones.

## Amendment 2026-12-16: acquisition asks the engine

A single-episode release candidate is an artifact too. `Search.Assessment`
has a numbering gate (`:numbering`): it calls `Engine.place/3` with the
release's claim and the stored episode list (`Criteria.spine`, stamped by
`Acquisition.StoredFacts`), and fails when an episode title in the name
identifies another episode than the number does. An automatic grab never
takes such a release; where a person chooses, it is listed and marked. A
candidate has no length, so title is its only evidence, and a pack is
read by `Search.ReleaseCoverage` as before.

Not built: a release group's other listings as evidence (an episode
numbered past the season's end). The owner left it out on 2026-12-16:
names carry no extracted group, and the same evidence was refused for
files, where the extra number is as often a special. A shifted release
of equal-length, untitled episodes is therefore caught only once enough
of its files are in the library for a length to contradict
(`Models.Shift`).

## Amendment 2026-12-20: the probe runs in Discovery, and a film is weighed too

"Import probes each file before it places it" no longer holds. A user
reported an automatically grabbed fake: a download named for a film,
holding a real video of 24 minutes against a film of about 150. A
film has no position, so a file far from a film's length is evidence
about which title the file is, and that is decided in Discovery
(`Pipeline.Stages.Search`), before import.

* Discovery probes each file once, after parsing it. Import reads the
  stored duration and does not probe; a file with none is placed on its
  name.
* `Search` weighs a match that would be imported with no person against
  the matched film's runtime, with the same band
  (`EpisodeMapping.Runtime.verdict/2`). A contradiction sends the file
  to Review with both lengths (`Review.reason/1`: `:length_mismatch`).
  A bonus feature and a series match are not weighed there.
* A person's approval in Review adds the file. Import does not weigh a
  film's length.
* Movies already in the library are not judged again (owner,
  2026-12-20).

## Amendment 2026-12-26: a file is placed on an episode range

A position is an episode range, `{season, first, count}`
(`EpisodeMapping.Placement`), and one episode is a range of one
([ADR-087]). Placement, import, the queue and the page name no other kind.

* `Parser.episode_range/1` is the one reader of a range in a name, for a
  file and for a release.
* A name that gives a range links the file to every episode of it, or
  waits whole. Every covered episode must be on the list; the length is
  judged against their runtimes together; the title of any of them agrees.
* The engine never links a file to more episodes than its name says. For
  a file named for one part of a multi-part episode and long enough for
  the parts together, it proposes them all (`Models.PartTitles`) and a
  person confirms. Length alone proposes nothing: a file of twice an
  episode's length can begin or end at the one its name gives.
* `season.episodes` on the published event states every covered episode
  with its own details and still.
* Files of the same episodes can be confirmed onto one range. Their watch
  progress becomes one row per profile: the latest, watched when any was.

[ADR-087]: 2026-12-20-adr-087-a-playable-item-covers-an-episode-range.md
