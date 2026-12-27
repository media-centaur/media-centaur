# Pipeline Architecture

The media manager processes video files through three Broadway pipelines: **Discovery**, **Import**, and **Image**. All cross-pipeline communication uses PubSub events — no direct function calls.

For the data format produced at the end of the pipeline, see [`DATA-FORMAT.md`](../specs/DATA-FORMAT.md). For image handling, see [`IMAGE-CACHING.md`](../specs/IMAGE-CACHING.md).

---

## Overview

```
Watcher                      Discovery Pipeline              Import Pipeline
────────                     ──────────────────              ───────────────
detects files via            parse → search                  fetch_metadata → ingest
inotify + scan               high confidence → matched       → publish entity event
  ↓                          low confidence → needs_review    → Library.Inbound creates records
"pipeline:input"         →  "pipeline:matched"           →  "pipeline:publish"
                                                               ↓
                             Review UI                      Image Pipeline
                             ─────────                      ──────────────
                             approve/search/dismiss         download → resize → write
                               ↓                              ↓
                             "pipeline:matched"             "pipeline:publish"
                                                            → Library.Inbound creates Image records
```

---

## PubSub Event Flow

| Topic | Producer | Consumer | Payload |
|-------|----------|----------|---------|
| `pipeline:input` | Watcher | Discovery.Producer | `{:file_detected, %{path, media_dir}}` |
| `pipeline:matched` | Discovery, Review | Import.Producer | `{:file_matched, %{file_path, media_dir, tmdb_id, tmdb_type}}` — the match's identity; Import reads the season and episode the name claims from its own parse |
| `pipeline:publish` | Import (Ingest stage) | Library.Inbound | `{:entity_published, event}` |
| `pipeline:images` | Library.Inbound; `ImageQueue.enqueue/3` (ImageRefresh); ImageRepair; RetryScheduler | Pipeline.Image.Intake, Pipeline.Image.Producer | `{:enqueue_images, %{entity_id, media_dir, images}}` from Library.Inbound, which cannot call the pipeline — `Intake` queues them through `ImageQueue.enqueue/3`, whether or not artwork downloads are on; `{:images_pending, %{entity_id, media_dir}}` — a nudge for rows already stored |
| `tmdb:titles` | TMDB.Store | Pipeline.TmdbProjection (and ReleaseTracking.TmdbListener) | `{:tmdb_title_changed, {tmdb_id, media_type}}` — an owned title's TMDB fields, season episode lists and episode details are re-applied from the store (ADR-071) |
| `review:intake` | Discovery | Review.Intake | `{:needs_review, attrs}` |
| `review:updates` | `Review.Events` | LiveViews, ShellBadges | `{:file_added, _}` (entered or returned to the queue), `{:files_approved, _}`, `{:file_reviewed, _}` (left the queue) |
| `episode_mapping:updates` | `EpisodeMapping` | LiveViews, ShellBadges | `{:episode_mapping_updated}` |
| `library:updates` | Library.Inbound, Watcher | LiveViews, Channels | `{:entities_changed, entity_ids}` |
| `library:file_events` | Library.Inbound, Import, Watcher, AbsenceSweeper, Rescan | Review.FileEventHandler, EpisodeMapping.FileEventHandler, Library.FileEventHandler | `{:file_linked, path}`, `{:file_parked, path}`, `{:file_not_linked, %{file_path, media_dir, reason, match}}` — the link outcome, one per published match (see *Review Flow*); `{:files_removed, paths}` |

---

## Payload

`MediaCentaur.Pipeline.Payload` is the data structure that flows through all pipeline stages:

| Field | Set by | Purpose |
|-------|--------|---------|
| `file_path` | Producer | Absolute path to the video file |
| `media_directory` | Producer | Media directory the file was found in |
| `parsed` | Parse stage | `%Parser.Result{}` with title, year, type, season, episode |
| `tmdb_id` | Search stage (or Import Producer for review-resolved files) | TMDB ID of the matched entity |
| `tmdb_type` | Search stage (or Import Producer) | `:movie` or `:tv` |
| `confidence` | Search stage | Match confidence score (0.0–1.0) |
| `match_title` / `match_year` / `match_poster_path` / `candidates` | Search stage | Display-oriented match fields + scored candidate list, used when the file falls out to review |
| `metadata` | FetchMetadata stage | Full TMDB metadata mapped to domain attributes |
| `entity_id` | Ingest stage (via `Library.Inbound.ingest/1`) | UUID of the created/found library entity |
| `ingest_status` | Ingest stage | `:new`, `:new_child`, or `:existing` |
| `pending_images` | Ingest stage | List of images to download |

---

## Discovery Pipeline

**Module:** `MediaCentaur.Pipeline.Discovery`

Identifies what a file is — parses the filename, searches TMDB, and decides if it's a confident match or needs human review.

**Configuration:**
- Producer: `Discovery.Producer` (PubSub subscriber to `"pipeline:input"`)
- Processors: 10 concurrent, partitioned by file path
- Batcher: 1, batch size 10, timeout 5s

**Processing flow:**
1. **Dedup check** — query `library_watched_files` directly (not through Library context) to skip already-linked files
2. **Parse** — extract title, year, type, season, episode from the file path
3. **Probe** — read the file's duration and stream facts once (`Library.MediaInfo.probe_file/2`); the stored row is what Import and the More-info pane read
4. **Search** — a name a person answered in Review before takes that answer (`Review.remembered_match/3`, see *Remembered matches*); otherwise search TMDB and score confidence. Either way the match is weighed against what can contradict it (see *What can contradict a match*). When the search cannot decide — nothing found, a tie, a guess below the threshold — and the file came from a grab of ours, the grab's identity answers, unless the search found a different title instead
   - High confidence, or a remembered match → batcher emits `{:file_matched, ...}` to `"pipeline:matched"`
   - Low confidence → broadcast `{:needs_review, attrs}` to `"review:intake"`, stop

**Files wait for TMDB.** The producer queues a detected file only while TMDB is available (`IntegrationAvailability.available?(:tmdb)`: a key is stored, its last connection test passed, and no request has seen TMDB rejecting or failing since). A file detected at any other time is not queued and makes no request; its presence row, written by the watcher before the announcement, is its record. The producer announces every such file again (`Watcher.Rescan.rescan_unlinked/0`) when the TMDB connection test passes (`IntegrationHealth`) or TMDB answers again after an outage (`IntegrationAvailability`). A file already queued when TMDB goes down fails in the processor and returns the same way. No LiveView triggers this.

---

## Import Pipeline

**Module:** `MediaCentaur.Pipeline.Import`

Fetches full metadata for a matched file and publishes the entity event for Library to create records.

**Configuration:**
- Producer: `Import.Producer` (PubSub subscriber to `"pipeline:matched"`)
- Processors: 5 concurrent, partitioned by file path
- No batcher — each message acks after `handle_message`; a failed message reaches `handle_failed/2`, which reports its link outcome

**Processing flow:**
1. **Parse** — parse the file path via `Parser.parse/2` for what the match does not say: bonus feature or not, its parent, and the season and episode the name claims
2. **Disk space check** — aborts with `{:error, :insufficient_disk_space}` if the image directory's filesystem has less than 100 MB free
3. **FetchMetadata** — read the title's TMDB details from `TMDB.Store`: first contact for a title the app has never held, the whole answer with credits (`Store.fetch_full/2`) for one the library is about to create, the stored copy for one it owns; the collection detail is still fetched directly. For a TV file it also decides whether the file's **position** resolves — see *Where a position is decided*
4. **Ingest** — broadcast `{:entity_published, event}` to `"pipeline:publish"`

After ingest, `Library.Inbound` subscribes and handles: entity creation/linking, child records (seasons, episodes, movies, extras), external ID creation, WatchedFile linking, and image queue population.

`Library.Inbound` then reports the file's **link outcome** on `"library:file_events"`: `{:file_linked, path}`, `{:file_parked, path}` (parked in the episode-mapping queue, no link by design), or `{:file_not_linked, %{file_path, media_dir, reason, match}}` (`{:ingest_failed, _}` — `{:ingest_failed, :no_link}` for an ingest that linked nothing — or `:crashed`). An import that fails before publishing never reaches the library, so `Import.handle_failed/2` reports `{:file_not_linked, %{reason: {:import_failed, reason}}}` itself. `match` is the `%{tmdb_id, tmdb_type}` the file was imported under. Every match ends in exactly one outcome.

### What can contradict a match

Whichever way `Stages.Search` answered (a remembered match, the search, the grab's identity), the match is weighed before it is approved:

| Evidence | Contradiction | The review item's reason |
|---|---|---|
| The identity a grab of ours asked for (`Acquisition.GrabProvenance`) | the match is a different title of the same type | `:grab_conflict`, naming the title the grab wanted (`wanted_title`) |
| The file's probed duration against the matched film's runtime (`EpisodeMapping.Runtime`, `TMDB.Store`) | under 60% or over 150% of the runtime | `:length_mismatch`, with both lengths (`file_duration_seconds`, `match_runtime_seconds`) |

A contradicted match is `{:needs_review, …}`. Length is weighed only for a match that would otherwise be imported with no person, and only for a film: a bonus feature is short by nature and an episode's length is weighed at import. A file that could not be probed, a film with no runtime, or a detail TMDB cannot give says nothing. A person's approval in Review is the answer, and Import does not weigh a film's length again.

### Where a position is decided

A match has two parts: the **identity** (TMDB type and id) and, for a TV file, the **position** (season and episode on TMDB's episode list). Discovery and Review decide identity only. Discovery probes the file once, after parsing it (`Library.MediaInfo.probe_file/2`); Import reads the stored duration and does not probe. FetchMetadata gathers what the file's name claims, the file's duration and the claimed season's episode list, then asks `EpisodeMapping.Engine.place/3` ([ADR-086](../decisions/architecture/2026-12-15-086-episode-placement-is-decided-by-evidence.md)). FetchMetadata decides nothing itself:

| The file | Outcome |
|---|---|
| claims an episode TMDB lists, or an episode range (`S01E05-06`, `Parser.episode_range/1`) whose every episode TMDB lists, and nothing contradicts it | placed there, a range on all of its episodes. A file that could not be probed, or an episode with no runtime, has nothing to contradict it |
| claims an episode TMDB lists, but runs under 60% or over 150% of its runtime (for a name with an episode range, `S01E05-06`, of the runtimes of the episodes it covers together), or carries the title of a different episode | **parked** in the episode-mapping queue (`EpisodeMapping.divert/1`) with its claims; the library creates the series and links nothing |
| claims no season, no episode, a season TMDB does not list, or a number past the season's list, the end of a range included | **parked**, as above |
| claims an episode number, no season, on a one-season show | season 1 is implied (`Parser.implied_season/1`), then judged as above; parked claiming no season when it does not link |
| is a bonus feature | no position — it belongs to the series |

The season is fetched fresh from TMDB for an episode the library does not have. When that fetch fails, the show's own episode count still refuses a number past the season's end; with no count either, the file links on its name.

`EpisodeMapping` decides a parked file's position: its engine proposes placements from the claims (`GapFill` by order, `TitleMatch` by episode title, `YearMatch` by the year a yearly special is named for, `PartTitles` a file as long as the marked parts of one episode on all of them), never one the file's length contradicts, and a person confirms them at `/episode-mapping`. The page says why each file waits from the same `place/3` verdict.

A link import made is judged again as the rest of a show arrives (`EpisodeMapping.rejudge/1`, after every link or park for that show and for the whole library at boot, from the seasons the TMDB store holds). Only a link the file's name made is judged. One that does not hold up gets a pending queue row while the file stays linked: its own length or title contradicts it, its season has no such episode, or the season read whole is a release numbered ahead of or behind the list (`Models.Shift`). Confirming moves the file and removes an episode the move leaves empty (`Library.Deletion.prune_emptied_episodes/1`); dismissing keeps the link and stops the question.

---

## Image Pipeline

**Module:** `MediaCentaur.Pipeline.Image`

Downloads and processes artwork asynchronously after entity creation.

**Configuration:**
- Producer: `Pipeline.Image.Producer`, PubSub subscriber to `"pipeline:images"`; dispatches queue entries as Broadway messages
- Processors: **8 concurrent** (TMDB's CDN tolerates well above core count; bumped from 4 in v0.18.1 to roughly halve backfill time)
- Batcher: 1, batch size 20, timeout 5s (collects completed downloads for one `library:updates` broadcast per batch)

**Processing flow:**
1. Producer pulls pending entries from `pipeline_image_queue` on `{:images_pending, ...}` events
2. Processor downloads and resizes in one step via `Pipeline.ImageProcessor.download_and_resize/3` (target dimensions per role: poster, backdrop, logo, thumb). The download itself is delegated to `MediaCentaur.ImageFiles`, the shared download+resize facade — see [`specs/IMAGE-CACHING.md`](../specs/IMAGE-CACHING.md).
3. Writes the resized image to disk under the entity's image directory
4. Batcher, in one transaction, marks queue entries `:complete` and records each image (`Library.Images.ready/1` creates/updates its `Library.Image` row), then calls `Library.broadcast_entities_changed/1` so LiveViews see the new artwork

**Failure handling:** `handle_failed/2` classifies failures as `:permanent` (4xx responses, malformed URLs — marks the queue entry `:permanent`, never retries) or `:transient` (network errors, 5xx — delegates to `ImageQueue.mark_failed/1`, which `Pipeline.Image.RetryScheduler` picks up on its next tick).

**Queue table:** `pipeline_image_queue` tracks source URL, owner metadata, retry state. Rows are created by `ImageQueue.enqueue/3` — called by the artwork refresh directly, and by `Pipeline.Image.Intake` for the `{:enqueue_images, …}` `Library.Inbound` broadcasts after entity creation. `Intake` runs beside the `start_image_pipeline` flag's children, not under them, so an import made while artwork downloads are off still stores its rows; they wait as `pending`. A stored row is what `RetryScheduler` re-sends, so a lost nudge costs a tick, not the image.

---

## Pipeline Stages

All stages are pure-function modules in `lib/media_centaur/pipeline/stages/`. Each takes a `%Payload{}` and returns `{:ok, payload}`, `{:needs_review, payload}`, or `{:error, reason}`.

| Stage | Module | Used by | Purpose |
|-------|--------|---------|---------|
| Parse | `Stages.Parse` | Discovery, Import | Extracts title, year, type from file path via `Parser` |
| Search | `Stages.Search` | Discovery | Takes a remembered match, or searches TMDB and scores confidence; weighs the match against what can contradict it (the grab's identity, a film's runtime against the file's length); decides approve/review |
| FetchMetadata | `Stages.FetchMetadata` | Import | Reads TMDB details from the store (first contact for a new title), maps to domain metadata |
| Ingest | `Stages.Ingest` | Import | Broadcasts entity event to `"pipeline:publish"` |

---

## Supervision

```
MediaCentaur.Supervisor
├── Pipeline.Supervisor (:rest_for_one)
│   ├── Pipeline.Stats (telemetry)
│   ├── Pipeline.Discovery.InflightSet (ETS dedup table — above Discovery so it outlives a producer crash)
│   ├── Pipeline.Discovery (Broadway)
│   └── Pipeline.Import (Broadway)
├── Pipeline.Image.Supervisor (:rest_for_one)
│   ├── Pipeline.Image.Stats (telemetry — separate from Pipeline.Stats)
│   ├── Pipeline.Image (Broadway)
│   └── Pipeline.Image.RetryScheduler
└── ...
```

If Stats crashes, the pipelines in its supervisor restart (clean telemetry re-attach). Pipeline crashes do not affect Stats.

`Pipeline.Image.RetryScheduler` periodically retries transient image download failures (network errors, CDN hiccups). Permanent failures (4xx responses, invalid URLs) are marked once and never retried — see `handle_failed/2` in `Pipeline.Image`.

Watchers and the two pipelines run while their service start flags are on (`start_watchers`, `start_pipeline`, `start_image_pipeline` — `Settings.Services.start?/1`, persisted by the Settings toggles, on until a toggle turns one off); each is a `MediaCentaur.FlagSupervisor`'s children, absent from the tree while off.

**Startup reconciliation (ADR-023):** When `Discovery.Producer` starts, it sends itself `:recover` and, if watching is on, triggers `Watcher.Rescan.scan()` under the Task.Supervisor. This re-detects files that appeared while the pipeline was down so no work is lost across restarts.

---

## Idempotency & Concurrency Safety

- **Already-settled check:** before parsing anything, Discovery asks whether the file has already been decided, and skips it if so. Three states, each answered by the context that owns the table:
  - **linked** — `Library.Files.linked?/1`, true when either presence table (`library_watched_files` for playable items, `library_extra_files` for bonus features) owns the path. Shares its definition with `Library.Files.linked_paths_subquery/0`, which is what `Watcher.Rescan.rescan_unlinked/0` composes against, so the two cannot disagree.
  - **dismissed** — `Review.dismissed?/1`, true when a person decided in review that the file is not library content. `Review.add_pending_file/1` keys on `file_path` regardless of status, so a dismissed row can never be replaced by a fresh pending one: any match computed for that path afterwards is discarded. Stopping here is what makes the decision free instead of costing a parse and two TMDB searches on every scan and restart.

  - **in episode mapping** — `EpisodeMapping.awaiting?/1`, true when the file has an awaiting row, pending or dismissed. Its identity is settled; searching it again could only put it back in Review beside its mapping entry, which every restart did until 2026-09-29.

  A `:pending` Review row is deliberately **not** settled — it is an open question, and `rescan_unlinked/0` exists to re-run those once a transient failure (a rejected TMDB key) is resolved. The skip reason is logged rather than collapsed to a bare "skipped", because the Console line is the only place a dismissal is visible at runtime.
- **Entity deduplication:** `Library.Inbound` looks up existing entities by TMDB ID via `Library.ExternalId`, which has a unique constraint on `(source, external_id)`
- **Race-loss recovery:** If two processors create entities for the same TMDB ID, the `ExternalId` insert detects the race; the loser destroys its orphan entity
- **Find-or-create patterns:** Season, Episode, Movie, and Extra creation uses find-or-create — existing records are returned without modification
- **DB-level constraints:** `library_images` has a per-owner-type unique index on `(owner_id, role)` for each of the five owner types — `movie_id`, `episode_id`, `tv_series_id`, `movie_series_id`, `video_object_id`. The two older indexes (`images_unique_movie_role_index`, `images_unique_episode_role_index`) carry legacy names from before the `:images` → `:library_images` rename in 2026-03-26; they are functionally identical to the later `library_images_unique_*_role_index` entries. Episode-number uniqueness within a season is enforced by find-or-create in code.
- **Image queue dedup:** Queue entries track owner + role; duplicates are prevented at insert

---

## Extras (Bonus Features)

Extras (featurettes, behind-the-scenes, deleted scenes) are detected by the Parser when a file's parent directory matches one of the configured **extras names**.

That list comes from `Settings.Config.extras_dirs/0` — one accessor, read by every site that parses a *path*: `Stages.Parse` (discovery), `Pipeline.Import`, `Review.add_files_for_review/1` (rematch intake) and `Pipeline.ExtraRederive`. They parse the same file at different stages, so a second source would let the same path be a title to one and a bonus feature to another; two of them fell through to `Parser`'s own literal list until 2026-09-16, which no user can change.

`Parser`'s literal list stays the fallback for callers parsing a bare release name (`Search.TitleMatcher`, `Pursuits.Commands.StartFromPick`), where there are no path components to match and no setting to read. It intentionally differs from the configured default by including `sample`/`samples`, which the append-only parser corpus depends on (`parser_test.exs` "extra — sample files"); both spellings are default **name rules**, so no admitted path can contain one and the difference is unreachable for a real file.

**Flow:** Parse sets `type: :extra` → Search routes to the parent movie match → FetchMetadata fetches parent metadata → Ingest creates the parent record (Movie / TVSeries / MovieSeries, without `content_url`) plus an `Extra` row linked via the type-specific FK → the parent record's `content_url` is never set to the extra's file path.

---

## Review Flow

Files with low-confidence TMDB matches stop at Discovery. Discovery broadcasts `{:needs_review, attrs}` to `"review:intake"`. `Review.Intake` creates a PendingFile for human review. Review decides a file's **identity** only; a TV file whose position its name does not settle is parked for episode mapping on import (*Where a position is decided*).

The `/review` UI is a bulk list (UIDR-058): every open item from `Review.list_queue/0`, sorted by parsed title, year, season and episode, with a divider where the parsed title changes. Nothing groups files automatically — a group keyed on the top-level folder split one show's episodes into one group per release folder. The reviewer ticks rows (one, a divider's block, or every row the filter shows) and acts on the ticked ids:

1. **Match** — `Review.match/2`, synchronous: each ticked `:pending` item takes the chosen TMDB title, is approved and sent as `{:file_matched, ...}` to `"pipeline:matched"`, then `FilesApproved` is broadcast. There is no staged match: pressing a search result is the approval. A title without an id or type is refused whole (`:no_identity`)
2. **Accept best guess** — `Review.approve/1`: each ticked item approved under its own best guess; one without a guess is skipped
3. **Dismiss** — `Review.dismiss/1` flips the items to `:dismissed`. Discovery skips a dismissed path before parsing or searching — see the already-settled check above
4. **Restore** — the Dismissed view; `Review.restore/1` returns items to `:pending` with the match they had
5. **Delete** — the ticked files from disk, each release folder judged on its own by `DeleteTargets` (the whole folder when safe), then their rows (`Review.delete_files/1`, `Review.destroy_pending_files/1`)

Match and accept also **remember** the answer (below).

### Remembered matches

A person's answer is kept for the name the files were read as (`Review.RememberedMatch`): the parsed title in `Search.TitleForm.compare/1` form, the type it is searched as (`Parser.effective_media_type/1`) and the parsed year — a name with a year is often a remake. One row per name, the latest answer replacing an earlier one. Discovery's Search stage takes it before searching TMDB, so a release name TMDB cannot find (a broadcaster's tag, an odd spelling) is answered once, not once per episode or per week. The answer is still checked against grab provenance like any match.

Settings → Media Import lists them, each with Forget. A rematch forgets the remembered matches for the names its released files are read as under the current parser (`Review.add_files_for_review/1`) — the only names discovery will look those files up by; left in place, one would import the files to the same wrong title on the next rescan.

### One row per path

`file_path` carries a unique index, so a path has at most one queue row. `Review.add_pending_file/1` (discovery's hand-off) acts on an existing row by its status: a `:pending` row is refreshed with the fresh parse and best guess, so a parser fix reaches the queue on the next rescan — a not-added row keeps the match the person chose and its reason, taking only the fresh parse; `:approved` (an import outstanding) and `:dismissed` (a decision that keeps blocking) are left alone. `Review.reopen_for_review/1` is the override the re-match path uses (`Review.RematchJob` putting an entity's files back in the queue): a re-match is an explicit act on files the user owns, so it supersedes any earlier decision.

### Membership follows the library

Every read of the queue leaves out files the library has linked (`Library.Files.linked_paths_subquery/0`). A dropped link outcome therefore never leaves a linked file listed. The episode-mapping queue leaves out a file linked as anything other than an episode of the row's own show; a row of a file linked under that show is a link in question (below). An approved item stays in the queue, shown as importing, until the library reports what became of its file. `Review.FileEventHandler` routes the outcome:

| Outcome | Review item |
|---|---|
| `{:file_linked, path}` | row deleted (`Review.file_linked/1`) — storage cleanup; the queue already stops listing a linked file |
| `{:file_parked, path}` | row deleted (`Review.file_parked/1`) — the episode-mapping queue owns the file |
| `{:file_not_linked, %{reason: r, match: m}}` | back to `:pending` with the reason in `error_message`, the chosen match kept; a file with no item is queued with the reason and the match it was imported under, so approving it again is the retry (`Review.file_not_linked/1`) |

### Startup recovery

PubSub has no replay, so a listener not subscribed at that instant loses a message. `Review.settle_with_library/0` runs first in startup recovery (composed in `Discovery.Producer`, the boundary that can see both contexts), while nothing is in flight: rows whose file is linked are deleted (broadcasting `FileReviewed`, so the badge follows), and an `:approved` item whose file is not linked is re-sent to Import — the stored approval is the durable record, and this pass carries it out. `Review.SettleJob` runs the same pass every five minutes, leaving approvals younger than fifteen minutes alone as possibly in flight, so an import lost to a crash mid-flight resumes within minutes rather than at the next restart. Discovery treats an approved file as settled, so `Watcher.Rescan.recover/0` does not import it a second time.

**Rematch:** From the Library UI, a user can rematch an entity. `Review.Rematch` records it as a `Review.RematchJob`, which in one transaction releases the entity (`Library.Rematch.release/1` — its watched files and cascade destroyed, its files returned) and puts those files back in the review queue. The files are never left unlinked and in no queue.

All Pipeline ↔ Review ↔ Library communication uses PubSub — no direct cross-context function calls.
