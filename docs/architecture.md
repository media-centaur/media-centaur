# Architecture

Media Centaur Backend is a Phoenix/Elixir application that watches directories for video files, enriches them with TMDB metadata and artwork, and serves the library through a LiveView web UI.

> **Architecture** · [Watcher](watcher.md) · [Pipeline](pipeline.md) · [TMDB](tmdb.md) · [Playback](playback.md) · [Library](library.md) · [Input System](input-system.md)

- [System Overview](#system-overview)
- [Bounded Contexts](#bounded-contexts)
- [Data Flow](#data-flow)
- [Supervision Tree](#supervision-tree)
- [PubSub Topics](#pubsub-topics)
- [Key Principles](#key-principles)
- [Specifications](#specifications)
- [Module Reference](#module-reference)

## System Overview

```mermaid
graph TB
    subgraph Backend["Backend (Elixir/Phoenix)"]
        subgraph Web["Web Layer"]
            LiveViews[LiveViews<br/>Library, Status, Settings, Review,<br/>Console, WatchHistory, Acquisition]
        end

        subgraph Core["Core Subsystems"]
            Watcher[Watcher<br/>inotify per directory]
            Pipeline[Broadway Import Pipeline]
            ImagePipeline[Pipeline.Image<br/>Broadway artwork pipeline]
            TMDB[TMDB Client<br/>rate-limited]
            Library[Library<br/>Ecto + SQLite]
            Playback[Playback<br/>mpv IPC]
            Review[Review<br/>pending files]
            ReleaseTracking[ReleaseTracking]
            Acquisition[Acquisition<br/>Prowlarr + DL client]
            WatchHistory[WatchHistory]
            Console[Console<br/>log buffer]
            Settings[Settings<br/>k/v store]
            SelfUpdate[SelfUpdate]
        end

        PubSub[Phoenix PubSub]
    end

    subgraph External
        TMDBAPI[TMDB API]
        Prowlarr[Prowlarr]
        DLClient[Download client]
        FS[File System<br/>inotify]
        MPV[mpv player]
        GitHub[GitHub Releases]
    end

    LiveViews <--> PubSub
    Watcher --> PubSub
    PubSub --> Pipeline
    Pipeline --> TMDB
    Pipeline --> ImagePipeline
    TMDB --> TMDBAPI
    Pipeline --> Library
    Watcher --> FS
    Playback --> MPV
    Library --> PubSub
    Review --> PubSub
    Acquisition --> Prowlarr
    Acquisition --> DLClient
    SelfUpdate --> GitHub
```

## Bounded Contexts

The backend is organised into the bounded contexts below plus a TMDB adapter, all enforced at compile time by the [Boundary](https://hex.pm/packages/boundary) library. Read the `use Boundary` declaration at the top of each context's facade module for the canonical inter-context dependency list.

| Context | Owns | Notes |
|---------|------|-------|
| `MediaCentaur.Library` | `library_*` tables, entity facade, file-presence ownership (FilePresence + AbsenceSweeper, per ADR-045) | Type-specific schemas: Movie, TVSeries, MovieSeries, VideoObject, Season, Episode, Extra, Image, ExternalId, PlayableItem, WatchProgress, ExtraProgress, SeriesWatchPosition, WatchedFile, ExtraFile, FilePresence, FileMediaInfo, PlaybackOverride, ChangeEntry, Person. |
| `MediaCentaur.Pipeline` | `pipeline_*` tables, Broadway import + image pipelines | Mediator that orchestrates parse → search → fetch → ingest. ETS-backed in-flight set in `Pipeline.Discovery.InflightSet` dedupes duplicate file-detected events — file discovery in the pipeline, unrelated to the `MediaCentaur.Watchlist` context below. |
| `MediaCentaur.Review` | `review_*` table | Holds low-confidence matches awaiting human decision. |
| `MediaCentaur.Watcher` | inotify supervision + filesystem observer, drive-mount detection, exclude-dir handling | No DB tables — pure filesystem observer that emits `{:file_detected, ...}` events. Library owns the presence record (ADR-045). |
| `MediaCentaur.Settings` | `settings_*` table (key/value entries) | Shared infrastructure: any context may write its own keys via a declared `Settings` dep. |
| `MediaCentaur.ReleaseTracking` | `release_tracking_*` tables | Tracked titles and their release calendars, rebuilt from the TMDB store when a title changes (ADR-071). |
| `MediaCentaur.Watchlist` | `title_intents` table | The watchlist — one title intent per title, carrying the rung (Ignored, List, Follow, Grab) that says what the app should do about the title's releases; drawn on Search by release stage (Out Now, In Theaters · Coming Up). Broadcasts `{:title_intent_changed, %RungChanged{}}` on `watchlist:updates`. Named `Search` until 2026-10-03 (ADR-075). |
| `MediaCentaur.Social` | `relays`, `contacts`, `relay_members` and `social_profiles` tables, `{data_dir}/images/social/` (the avatar files, `Social.AvatarStore`), this install's Nostr identity in the sensitive `nostr_secret_key` config key, one live `Nostr.Connection` per relay | The friend network's configuration: `Social.Identity` (one secp256k1 keypair, minted by `Social.save_profile/3` when the reader creates their profile in Settings, or by a first review; opening the section mints nothing), `Relay` (each under the reader's follow rule), `Contact` (one row per key the reader has a view of; a friend when added by hand), `RelayMember` (the keys seen publishing on a members-rule relay), `Profile` (what a key published about itself), `Person` (a followed key as the reader sees it, `people/0`), and `Connections` (Registry + DynamicSupervisor + owner). Broadcasts on `social:updates`, and re-broadcasts every connection's messages on `social:connections`. See [docs/social.md](social.md). |
| `MediaCentaur.RelaySync` | No tables; one GenServer over `social:connections` and `social:updates` | The loop that keeps stored rows in step with the relays (ADR-074): on every connect it subscribes the activity kinds and the profile kind, ingests what arrives through the owning context (`Activities.ingest/1`, `Social.ingest_profile/1`), and publishes every own activity, deletion and profile a relay lacks. Sits above `Activities` and `Social`, since neither may depend on the other. Background work: not started in an instance without `background_services` (`Settings.Config`), the test env included. See [docs/social.md](social.md). |
| `MediaCentaur.Activities` | `activities` table | What this install told its friends and what they told it: signed activity events — a title reviewed (kind 32164), watched (32161), listed (32163) — translated into rows (`Translation`), kept one per author + kind + title, synced with the relays by `RelaySync`; `Activities.Publisher` turns watch completions and rung moves onto List into activities behind the sharing toggles. Knows nothing about the watchlist — the web layer joins those. Broadcasts on `activities:updates`. See [docs/social.md](social.md). |
| `MediaCentaur.Playback` | mpv session supervision, progress broadcasts | No DB tables — in-memory sessions. |
| `MediaCentaur.Console` | `console_lines_per_component` + `console_filter` settings + one in-memory ring per log component + journal source | Drives the `/console` page (no sidebar entry; reached from each Status drill-in, optionally scoped by `?subsystem=`), the Status drill-in log previews, and the Status → System journal panel. |
| `MediaCentaur.Acquisition` | `acquisition_*` tables, Prowlarr + download-client drivers, Oban jobs. **Sub-namespace `Acquisition.Pursuits`** introduces a goal-level aggregate with append-only event log and a hybrid-autonomy decision pipeline (`Snapshot → Policy → Action → Command`); workers (`Pursuits.Watcher`, `Pursuits.IdentityVerifier`) orchestrate, commands execute. See [ADR-039](../decisions/architecture/2026-05-07-039-acquisition-pursuits.md). | Optional — gated by `MediaCentaur.Capabilities`. |
| `MediaCentaur.WatchHistory` | `watch_history_*` table | Append-only stream of playback events, each a profile's (`profile_id`, ADR-078). Readers take a scope — a profile id, or `:all` for the install-wide Status view. Declared kept-forever via a `:forever` retention policy. |
| `MediaCentaur.SelfUpdate` | GitHub release polling, in-app updater | Disabled in dev. |
| `MediaCentaur.TimeSeries` | Round-robin time-series store (ETS), fold into window columns, snapshot file beside the database | Mechanism only; tenants own the series (`HttpClient.Traffic` for requests per upstream). Durable outside the database by ADR-070. |
| `MediaCentaur.Retention` | `retention_runs` table, policy registry, daily `SweepJob` | Data-hygiene orchestrator. Contexts declare policies in `RetentionPolicies` provider modules registered under `:retention_policy_providers` (runtime-resolved IoC, same shape as `:diagnostics_contributors`), so contexts may depend on `Retention` to record runs without cycles. Policies + observed pruning surface per subsystem on `/status`. |
| `MediaCentaur.TMDB` | TMDB HTTP adapter + rate limiter + the TMDB store (`tmdb_titles`, `tmdb_seasons` — one record per title, ADR-071) | Cross-cutting adapter, not a bounded context owner. The store is the only detail caller (Credo MC0038); its checks run from `TMDB.CheckJob`. |
| `MediaCentaur.TmdbArtwork` | `{data_dir}/images/tmdb/` cache — temporary artwork for TMDB identities not (yet) in the library | Referenced tier of the artwork promotion ladder: entries are held alive by the references `MediaCentaur.TMDB.References` collects (`:tmdb_reference_providers` — tracked items, non-terminal pursuits) and swept 7 days after last use once unheld. |
| `MediaCentaur.NewReleases` | `new_release_members` table; `RefreshJob`, enqueued by `Scheduler` under the `:new_releases` feature's runtime (at start, then daily) | The New Releases shelf (campaign `discovery.md`): TMDB's answer to one discover query — the ordered movie ids that recently became available at home in the US and the digital date each qualified with — kept as the store keeps TMDB's answer per title. The refresh rewrites it whole and ensures each member's record and artwork; `TmdbReferences` keeps members alive and scheduled while the new releases feature is on. Broadcasts `{:new_releases_changed}` on `new_releases:updates`. Above TMDB and TmdbArtwork, since the artwork tier depends on TMDB. |
| `MediaCentaur.Features` | Pure query layer over Settings; `Features.Runtime` under the app supervisor | The feature registry (ADR-081): every optional part of the product and its one flag (`feature:<id>`). `Features.Runtime` starts a feature's children when the flag is on and stops them when it goes off; `Application` hands it each feature's list (Social: `Social.Connections`, `RelaySync`, `Activities.Publisher`; remote players: `Players.Pairing`; Search: `NewReleases.Scheduler`). The web reads the enabled set through `Live.FeaturesAware`. |
| `MediaCentaur.Capabilities` | Pure query layer over Settings | Predicates that gate features on a passing connection test. Reads `Settings`, owns no state; the persisted test is written by `IntegrationHealth`. |
| `MediaCentaur.Settings.Controls` | Compile-time keybinding catalog + persisted overrides | Used by Settings → Controls UI. |
| `MediaCentaur.Downloads` | Download-client drivers (`qBittorrent`, `SABnzbd`) behind one `@behaviour`, queue monitor, client health | Two-slot model — see [docs/download-clients.md](download-clients.md). |
| `MediaCentaur.Search` | Indexer search providers (Prowlarr) + query expansion | Feeds Acquisition; gated by `Capabilities`. |
| `MediaCentaur.Subtitles` | `subtitles_*` table, embedded + sidecar track detection | Written by Library: both kinds when a file is linked, sidecar records again whenever the watcher sees a sidecar change or scans (`Library.Sidecars`). Read by Playback. |
| `MediaCentaur.EpisodeMapping` | `episode_mapping_awaiting_files`, the placement engine and its models | Decides which episode on TMDB's list a file of a known series is. |
| `MediaCentaur.ErrorReports` | `incidents` table, error buckets, public-issue submission | Drives the Status page's report modal. |
| `MediaCentaur.IntegrationHealth` | The connection state owner: per-integration `configured? × test_state` in ETS for the four `Capabilities` subjects | Runs every connection test (`verify/1`), persists an explicit verify's result through `Capabilities`, seeds from the persisted test at boot and probes nothing on its own; serves Settings and the Setup tour (UIDR-041). No DB tables. |
| `MediaCentaur.Diagnostics` | Read-side aggregator over ErrorReports + Playback | Composition only, owns no state. |
| `MediaCentaur.Status` | Read-side aggregator for the Status page | Composes tiles from subsystem reads. The two hot reads (library overview, storage) are `Status.Views` projections over `status:views`; every other tile reads its subsystem directly and re-renders on that subsystem's own topic. Owns no domain state. |
| `MediaCentaur.Guide` | Markdown guide book rendering | Static content; no DB tables. |
| `MediaCentaur.Setup` | First-run tour state + probes | Reads Capabilities and IntegrationHealth. |
| `MediaCentaur.Apps` | `apps` table, app launcher (Steam discovery, fire-and-forget spawn), `{data_dir}/images/apps/` art cache | Uniform App rows filled by add-time importers; artwork is disk-as-ledger, same idiom as TmdbArtwork. The Apps feature (ADR-081): entry, page and launcher exist while its flag is on. |
| `MediaCentaur.Profiles` | `profiles` table, `{data_dir}/images/profiles/` (one WebP master per profile, `Profiles.PictureStore`) | The people who watch on this install (ADR-078): a name, a hue, a picture, picked on the screen (`/profiles`, UIDR-053). The watching rows — progress, extra progress, playback overrides, watch history — hang off a profile by a plain `profile_id` column and go with it on removal (`ON DELETE CASCADE`); the owning contexts take the id as a parameter and never depend on `Profiles`. `Profiles.owner/0` is the oldest profile, the one the upgrade created. No deps; broadcasts on `profiles:updates`. |
| `MediaCentaur.Players` | `players` table, the one open pairing code (`Players.Pairing`) | The devices on the LAN admitted to this install by pairing (`campaigns/remote-players.md`): a `Player` row per device, whose id the device's browser session holds beside the profile (ADR-078); the gate `MediaCentaurWeb.RemoteAccess` reads the row back per request. The host is admitted by address and is no row. No deps; broadcasts on `players:updates`. |
| `MediaCentaur.Nostr` | Nostr protocol only: keys (`Keys`), NIP-01 events (`Event`), subscription filters (`Filter`), one relay WebSocket per URL (`Connection`, NIP-01 + NIP-42) | Pure protocol library — no context deps, no DB tables, no domain meaning. Crypto via `bitcoinex` (pure Elixir, no NIF). See [docs/social.md](social.md). |

## Data Flow

```mermaid
flowchart LR
    A[File System] -->|inotify| B[Watcher]
    B -->|PubSub: file_detected| C[Pipeline]
    C -->|Parse| D[Parser]
    C -->|Search| E[TMDB]
    C -->|FetchMetadata| E
    C -->|Ingest| G[Library]
    G -->|enqueue artwork| I[Pipeline.Image]
    I -->|download + resize| F[TMDB CDN]
    G -->|PubSub: entities_changed| H[LiveViews]

    J[Review UI] -->|PubSub: review_resolved| C
```

## Supervision Tree

The tree is the one statement of what runs (campaign `supervision-tree.md`,
2026-11-10). A setting decides whether a child is *started*: processes that
run while a flag is on are a `MediaCentaur.FlagSupervisor`'s children,
absent from the tree while it is off — the service start flags
(`Settings.Services.start?/1`) for the watchers and the two pipelines, the
feature flags under `Features.Runtime` (ADR-081). Bootstrap runs in tree
order, before Oban and every subsystem. Each subsystem with two or more
processes has its own supervisor and restart budget.

```mermaid
graph TD
    App[MediaCentaur.Supervisor<br/>one_for_one]

    App --> Telemetry[Telemetry]
    App --> DatabaseUpgrade[Application.DatabaseUpgrade<br/>snapshot, schema + data migrations, :ignore]
    App --> Repo[Repo<br/>SQLite]
    App --> PubSub[Phoenix.PubSub]
    App --> TaskSup[TaskSupervisor]
    App --> ConsoleSup[Console.Supervisor<br/>Buffer, JournalSource]
    App --> Bootstrap[Application.Bootstrap<br/>config overlay + orphan rescue, :ignore]
    App --> Oban[Oban<br/>acquisition queue paused from the flag]
    App --> ErrorReportsSup[ErrorReports.Supervisor<br/>Buckets, ShutdownMonitor*]
    App --> SettingsCaches[Settings, Capabilities, Controls<br/>Cache.Workers]
    App --> IntegrationHealth[IntegrationHealth]
    App --> LibrarySup[Library.Supervisor<br/>6 view workers, Progress.Worker, Coalescer,<br/>MediaFileAvailability, AbsenceSweeper, FileEventHandler, Inbound*]
    App --> ReleaseTrackingSup[ReleaseTracking.Supervisor<br/>ComingUp worker, LibraryListener*, TmdbListener*]
    App --> WatchHistorySup[WatchHistory.Supervisor<br/>Summary worker, Recorder*]
    App --> StatusSup[Status.Supervisor<br/>Overview, Storage workers]
    App --> HttpSup[HttpClient.Supervisor<br/>Cache.Coordinator, TimeSeries.Store, Traffic]
    App --> TmdbSup[TMDB.Supervisor<br/>RateLimiter, MetadataStats]
    App --> WatcherSup[Watcher.Supervisor<br/>rest_for_one]
    App --> Features[Features.Runtime<br/>one FlagSupervisor per feature]
    App --> PipelineSup[Pipeline.Supervisor<br/>rest_for_one]
    App --> ImagePipelineSup[Pipeline.Image.Supervisor<br/>rest_for_one]
    App --> BootHeal[BootHeal*<br/>:ignore]
    App --> SelfUpdateSup[SelfUpdate.Supervisor<br/>Updater, AutoApply]
    App --> ReviewSup[Review.Supervisor<br/>Intake*, FileEventHandler*]
    App --> AcquisitionSup[Acquisition.Supervisor<br/>Reactor*, Pursuits listeners*]
    App --> Listeners[EpisodeMapping.FileEventHandler*<br/>Downloads.QueueMonitor*]
    App --> PlaybackSup[Playback.Supervisor<br/>rest_for_one]
    App --> WebSup[MediaCentaurWeb.Supervisor<br/>rest_for_one: ShellBadges worker, SearchSession, Endpoint]

    WatcherSup --> ScanStats[ScanStats]
    WatcherSup --> WatcherRegistries[Watcher.Registry, DirMonitor.Registry]
    WatcherSup --> IgnoreRules[IgnoreRulesListener]
    WatcherSup --> WatcherFlag[Watcher.FlagSupervisor<br/>start_watchers]
    WatcherFlag --> Dirs[Watcher.Dirs<br/>rest_for_one]
    Dirs --> DirDynSups[two DynamicSupervisors]
    Dirs --> DirsController[Dirs.Controller<br/>one watcher per media dir]
    DirDynSups --> W1[Watcher per dir, DirMonitor per outside image dir]

    PipelineSup --> PipelineStats[Stats]
    PipelineSup --> Inflight[Discovery.InflightSet]
    PipelineSup --> TmdbProjection[TmdbProjection*]
    PipelineSup --> PipelineFlag[Pipeline.FlagSupervisor<br/>start_pipeline]
    PipelineFlag --> Broadway[Discovery, Import<br/>Broadway]

    ImagePipelineSup --> ImageStats[Image.Stats]
    ImagePipelineSup --> ImageIntake[Image.Intake*]
    ImagePipelineSup --> ImageFlag[Pipeline.Image.FlagSupervisor<br/>start_image_pipeline]
    ImageFlag --> ImageBroadway[Image Broadway, RetryScheduler]

    PlaybackSup --> SessionRegistry[SessionRegistry, PlayerRegistry]
    PlaybackSup --> SessionSup[SessionSupervisor]
    PlaybackSup --> Watchdog[SessionWatchdog*, recovery task*]
    SessionSup --> MpvSession[MpvSession per viewing]
```

`*` = only in an instance that runs background services (`Settings.Config`
`background_services`; off in `:test`). Cache workers are not started under
`:test` either (`MediaCentaur.Cache.workers_run?/0`): a worker's
own-process read has no sandbox connection, so the cached read paths fall
through to a live query. The Oban cron jobs (`TMDB.CheckJob`,
`ReleaseTracking.SweepJob`, the pursuit watcher, the sweeps) run only when a
test performs them — tests call the public functions directly.

## PubSub Topics

The canonical taxonomy — every topic, its owning context, and the message
shape it carries — lives in the `MediaCentaur.Topics` moduledoc
(`lib/media_centaur/topics.ex`), next to the functions that produce the
strings. It is deliberately **not** duplicated here: this section used to
carry its own table and had drifted 13 topics behind the module, missing
the entire derived-views family that ADR-041 introduced.

Three roles in the taxonomy (see `MediaCentaur.Cache` for how they compose):

* **Source topics** carry canonical events about the truth
  (`library:updates`, `watch_history:events`, `playback:events`, …). Only
  the source-of-truth context broadcasts on these.
* **Derived topics** (`library:views`, `release_tracking:views`,
  `status:views`, `watch_history:views`) carry `{:*_view_updated, view_id}`
  after a projection rebuild. **LiveViews subscribe to derived topics,
  never to source topics for cache-driven data** (ADR-041). The Status
  page is the one deliberate exception: only its overview and storage
  tiles are projected; its other tiles are cold reads that re-run on the
  owning subsystem's source topic, because none of them is hot enough
  to earn a projection.

A LiveView process subscribes to any of these through one door,
`MediaCentaurWeb.Live.Subscriptions.subscribe/2`, which subscribes a
topic once per process whichever consumer declares it — a page for its
rows, a mounted trait, the title detail host (`Live.TitleDetailHost`,
the one host of the title detail modal on Home, Library, Search, Social
and Downloads) for the open modal. Credo MC0011 refuses a direct `subscribe/0`
call under `live/`.

## Key Principles

- **Ecto is the data interface.** All persistence goes through context modules that wrap `Ecto.Repo` and broadcast `{:entities_changed, ids}` on `library:updates` for every mutation. Raw SQL is reserved for SQLite-specific features (e.g. `json_extract`).
- **Ecto schemas are the data spec.** Field names, types, and associations are defined in the schema modules under `lib/media_centaur/library/`. See [`specs/DATA-FORMAT.md`](../specs/DATA-FORMAT.md) for the entry shape returned to LiveViews.
- **UUIDs are permanent.** Entity IDs never change once assigned — they double as image directory names.
- **PubSub for cross-context communication.** Contexts don't call into each other's internals; cross-context wiring is enforced by Boundary.
- **Pipeline is a mediator.** The pipeline actively orchestrates — domain resources don't trigger pipeline behavior through state changes.
- **Capability gating.** UI surfaces that depend on TMDB / Prowlarr / the download client only appear once the integration's most recent Test Connection succeeded. See `MediaCentaur.Capabilities`.
- **One outbound HTTP seam.** Every `Req` client is built through `MediaCentaur.HttpClient.new/2`, which names the request's upstream, emits one telemetry event per request (the Status page's Connections tile), and attaches an origin-freshness response cache where asked. Credo MC0029 enforces it. See [ADR-064](../decisions/architecture/2026-09-04-064-outbound-http-seam.md).
- **Artwork is warm before it is asked for.** The root layout prefetches the first-screen posters and the page hero backdrops at launch (`MediaCentaurWeb.ArtworkWarmup`), and `app.js` pre-decodes the heroes into a JavaScript-owned `ImageBitmap` cache that survives live navigation; `Components.HeroBackdrop` paints them onto a canvas in the mount frame. Every URL on both sides comes from one function per surface (`poster_src/1`, `hero_backdrop_src/1`) so the hints and the pages can never disagree. See [UIDR-012](../decisions/user-interface/2026-05-20-012-desktop-app-rendering-defaults.md) and [UIDR-032](../decisions/user-interface/2026-09-06-032-page-hero-backdrops-paint-from-a-decoded-bitmap-cache.md).
- **Durable work follows the cost of losing it.** Work that carries out a person's decision, or that a stored row says is owed, is carried by a stored record that survives a crash: an Oban job inserted in the transaction that writes the decision (`Targets.start_seeking/1`, `Targets.start_grabbing/4`, `Plans` with `RunPlan` / `GatePlan`, `ReleaseTracking.set_rung/4` with `DeriveJob`, `Review.RematchJob`, `Plans.plan_title/2`), or — where a boundary rules a job out — the stored row plus a scheduled pass that carries it out (`Review.settle_with_library/1`, `Activities.withdraw_stale_listings/0`, `ReleaseTracking.detach_dangling_containers/0`, `ModeReconciler`). Re-derivable work stays on PubSub and Broadway; notifications on PubSub; page-owned loads in `start_async`. `MediaCentaur.Jobs` logs every job failure and rescues jobs orphaned by the last run at boot. See [ADR-076](../decisions/architecture/2026-09-29-076-durability-follows-the-cost-of-losing-the-work.md) and [ADR-077](../decisions/architecture/2026-09-29-077-a-durable-job-is-recorded-with-the-decision-that-owes-it.md).
- **Three-pillar state segregation.** Every state-bearing module belongs to exactly one of three pillars: long-term durable storage (DB), short-term in-memory state (ETS / `:persistent_term` / GenServer), or real-time PubSub coordination. LiveView read paths go through Pillar-2 projections that subscribe to source topics, refresh in-memory state, and emit derived `*_view_updated` broadcasts; LiveViews consume only the derived topics, never the DB on render. `MediaCentaur.Cache` is the unified container for the three Pillar-2 flavours; `Library.Progress.Worker` is the canonical GenServer-with-debounced-flush example. See [ADR-041](../decisions/architecture/2026-05-10-041-in-memory-projection-architecture.md).

## Specifications

Protocol specifications live in [`specs/`](../specs/):

| Spec | Governs |
|------|---------|
| [DATA-FORMAT.md](../specs/DATA-FORMAT.md) | Entity types, library entry shape, and pointer to the canonical Ecto schemas |
| [IMAGE-CACHING.md](../specs/IMAGE-CACHING.md) | Image storage conventions and the shared `MediaCentaur.ImageFiles` facade |

## Module Reference

| Module | Description | Path |
|--------|-------------|------|
| `MediaCentaur.Application` | OTP application, supervision tree | `lib/media_centaur/application.ex` |
| `MediaCentaur.Settings.Config` | Bootstrap TOML loader (`database_path`, `port`, `media_dirs` seed) + DB-backed runtime config | `lib/media_centaur/settings/config.ex` |
| `MediaCentaur.Topics` | Single source of truth for PubSub topic strings | `lib/media_centaur/topics.ex` |
| `MediaCentaur.Capabilities` | Predicates gating features on Test Connection results | `lib/media_centaur/capabilities.ex` |
| `MediaCentaur.Settings.Controls` | Keybinding catalog + persisted overrides | `lib/media_centaur/settings/controls.ex` |
| `MediaCentaur.ImageFiles` | Shared image download + libvips resize service | `lib/media_centaur/image_files.ex` |
| `MediaCentaur.Log` | Component-tagged thinking-log macros | `lib/media_centaur/log.ex` |
| `MediaCentaur.Storage` | Disk usage measurement | `lib/media_centaur/storage.ex` |
| `MediaCentaur.Maintenance` | Operator-run library maintenance (clear DB, rebuild/repair artwork, credits backfill) | `lib/media_centaur/maintenance.ex` |
| `MediaCentaur.BootHeal` | Boot-time idempotent backfills (extra names, ExtraFile rows, media-info probe) | `lib/media_centaur/boot_heal.ex` |
