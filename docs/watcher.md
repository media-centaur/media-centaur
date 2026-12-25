# Watcher

The watcher subsystem monitors configured directories for video file additions and removals using Linux inotify. One `Watcher` GenServer runs per directory, coordinated by a shared supervisor.

> [Architecture](architecture.md) · **Watcher** · [Pipeline](pipeline.md) · [TMDB](tmdb.md) · [Playback](playback.md) · [Library](library.md) · [Input System](input-system.md)

- [Architecture](#architecture)
- [Key Concepts](#key-concepts)
- [Configuration](#configuration)
- [How It Works](#how-it-works)
- [PubSub Events](#pubsub-events)
- [Module Reference](#module-reference)

## Architecture

```mermaid
graph TD
    Config[Config.get :media_dirs] --> Sup

    subgraph Sup["Watcher.Supervisor (one_for_all)"]
        Registry[Watcher.Registry<br/>unique keys by dir]
        DynSup[DynamicSupervisor]
    end

    DynSup --> W1["Watcher /mnt/media"]
    DynSup --> W2["Watcher /mnt/videos"]

    W1 -->|inotify| FS1[FileSystem]
    W2 -->|inotify| FS2[FileSystem]

    W1 -->|"PubSub: file_detected"| Pipeline[Pipeline Producer]
    W2 -->|"PubSub: file_detected"| Pipeline
    W1 -->|"PubSub: files_removed"| FT[FileTracker]
    W2 -->|"PubSub: files_removed"| FT
```

## Key Concepts

**Supported video extensions:** `.mkv`, `.mp4`, `.avi`, `.mov`, `.wmv`, `.m4v`, `.ts`, `.m2ts`

**Watcher states:**

```mermaid
stateDiagram-v2
    [*] --> initializing
    initializing --> watching : directory accessible
    initializing --> unavailable : directory missing
    watching --> unavailable : unmount / inaccessible
    unavailable --> watching : health check passes + auto-scan
```

- `:initializing` — starting up, not yet watching
- `:watching` — inotify active, detecting files
- `:unavailable` — directory missing or unmounted (e.g., removable drive disconnected)

**File stability check:** When a file is created or modified, the watcher polls its size twice at 5-second intervals. Only after the size stabilizes is the file broadcast as detected. This handles in-progress downloads and copies.

**Sidecar subtitles:** A subtitle file beside a video (`.srt`, `.vtt`, `.ass`, `.ssa`, `.sub`) is not library content, but it decides what a linked file's sidecar track records should say, and it can arrive long after the import: a subtitle fetcher writes it minutes or days later, a user drops one in by hand. The watcher reports both moments it can observe. An event on a sidecar path buffers its directory, and after one quiet second the buffered directories go to `Library.Sidecars.refresh_directories/1`. Every scan ends with `Library.Sidecars.refresh_media_dir/1`, which covers what changed while nothing was watching. Both are direct calls, as presence stamping is: the fact has one consumer. See [Sidecar Changes](#sidecar-changes).

**Deletion debouncing:** File removals are buffered with a 3-second sliding window. All deletions in the window are flushed together in one PubSub broadcast.

## Configuration

- `media_dirs` — directories to monitor (see [configuration.md](configuration.md))
- `exclude_dirs` — **path rules**: an absolute path, and everything under it, that is not library content
- `skip_dirs` — **name rules**: a directory name that is not library content wherever it appears

All three are DB-managed since v0.14.0 / v0.15.0 — edits happen in **Settings → Library** and flow through `Settings` to the watchers without a restart. The TOML holds only bootstrap state: `database_path`, `port`, and the initial `media_dirs` seed (imported once on first boot, managed in the UI thereafter).

### Ignore rules

`exclude_dirs` and `skip_dirs` are one idea with two matching modes — the same distinction gitignore draws between patterns with and without a slash — and they are compiled into one value by `Watcher.IgnoreRules`. `IgnoreRules.library_content?/2` is the single admission predicate: a recognised video extension, and no rule covering the path. Every boundary where a path enters the library asks it:

| Boundary | Call |
|---|---|
| inotify event (`Watcher.interesting?/2`) | `library_content?/2` |
| directory scan (`Watcher.Walk.walk/2`) | `ignored_dir?/2` to prune, then `library_content?/2` per file |
| recovery re-emit (`Watcher.Rescan.rescan_unlinked/0`) | `library_content?/2` |

`IgnoreRules.load/1` adds rules the user does not configure: `.staging` as a name rule (the download-client assembly contract), and the media directory's own image-cache and image-staging roots as path rules.

**Invariant: no linked file's path may sit under an ignore rule.** Settings rejects a rule that would cover imported titles, naming the count. Without it, ignoring such a directory would stop the scan re-stamping those `FilePresence` rows and `Library.AbsenceSweeper` would purge them — running the deletion cascade — once the absence TTL elapsed, for files still sitting on disk.

**Adding a rule retracts what is recorded under it.** Until 2026-09-15 a rule only filtered future work: rows already under it stayed, `rescan_unlinked/0` re-fed them to the pipeline on every boot (two TMDB searches each, for files that could never match), and their review-queue entries sat there for content the user had said was not library content. `Rescan.retract_ignored/0` reconciles the two, broadcasting `{:files_removed, paths}` — the one representation of "the library no longer has these paths", consumed by `Library.FileEventHandler` (presence rows) and `Review.FileEventHandler` (queue rows). Files on disk are untouched. An imported file under a rule is reported, never retracted.

### Runtime config updates

When media dirs or ignore rules change, `Settings` broadcasts `:config_updated` on the `config:updates` topic. Each running `Watcher` reloads its own cached rule set from that broadcast, in place — no supervisor restart, no inotify teardown. This is what makes v0.21.0's "changes to your excluded-directory list take effect immediately" work; before 2026-09-15 only `exclude_dirs` refreshed, so a `skip_dirs` edit went unseen by the event filter until the next restart.

Two listeners handle the once-per-change, cross-directory halves. `Watcher.Dirs.Controller` reconciles the running watcher set (and the image-dir monitors) on a `media_dirs` change; `Watcher.IgnoreRulesListener` runs `Rescan.retract_ignored/0` on either ignore-rule key.

Watching is on while the `start_watchers` flag is (`Settings.Services.start?/1`): `Watcher.Supervisor` holds a `MediaCentaur.FlagSupervisor` whose children — `Watcher.Dirs`: the per-dir DynamicSupervisors and the controller — exist only then. So with watchers off a media-dir edit starts nothing, because nothing is listening; turning them back on (`Watcher.Supervisor.set_enabled/1`, the Settings toggle) starts the controller, which reads the current dirs. Retraction is **not** gated that way: the rule was saved, so the database must match it either way, which is why its listener sits beside the FlagSupervisor rather than among the flag's children.

The v0.21.0 crash fix lives in the same path: previously, creating or modifying an excluded directory could trip an unhandled message and kill the watcher; the handler now treats events for excluded paths as no-ops.

## How It Works

### File Detection

1. inotify reports a create/modify event for a file with a video extension
2. Watcher starts size stability polling (2 checks, 5 seconds apart)
3. Once stable, broadcasts `{:file_detected, %{path, media_dir}}` to `"pipeline:input"`
4. Pipeline Producer picks it up for processing

### File Removal

1. inotify reports a delete event
2. Path is buffered in the deletion queue
3. After 3 seconds with no new deletions, all buffered paths are flushed
4. Broadcasts `{:files_removed, [paths]}` to `"library:file_events"`
5. FileTracker handles cleanup

**UI-initiated deletions** bypass inotify entirely. `Library.Removal` calls `File.rm`/`File.rm_rf` and then invokes `FileTracker.cleanup_removed_files/1` directly. If the watcher's inotify also fires for the same paths (single-file deletes), the second cleanup is a no-op because `cleanup_removed_files` is idempotent. For folder deletions, `rm -rf` typically only generates a directory-level inotify event (not per-file), which the watcher ignores.

### Sidecar Changes

1. inotify reports a create, modify or delete event for a path with a subtitle extension that no ignore rule covers
2. The path's directory is buffered; each further sidecar event restarts a one-second timer
3. When the timer fires, `Library.Sidecars.refresh_directories/1` runs on a supervised task: for each linked file sitting directly in those directories, `Subtitles.refresh_sidecars/1` lists the directory and replaces the file's `:sidecar` records if they differ. Embedded records are untouched and ffprobe does not run
4. Titles whose records changed are broadcast as `EntitiesChanged`, which rebuilds their detail rows; remote playback and the media endpoint read the records on the next play

There is no size-stability poll: a record holds the sidecar's name and language, never its content. A file whose video is not on disk keeps its records, so an unmounted drive does not clear them. Changes buffered at shutdown are dropped; the scan at the next start reconciles every linked file.

### Mount Recovery

1. Health check runs every 30 seconds
2. The watcher captures the path's device id (`{major_device, minor_device}` from `File.stat/1`) when it starts watching
3. Each tick re-stats the path and feeds the result through `Watcher.MountStatus.action/3`:
   - directory disappeared → transition to `:unavailable`
   - device id changed under `:watching` (drive mounted onto an existing empty mountpoint, or a different filesystem swapped in) → tear down the inotify watcher and re-init with `was_unavailable: true` so the recovery scan re-broadcasts entities for image re-resolution
   - directory accessible after `:unavailable` → re-init
4. Auto-scan runs after re-init to detect any files added while the directory was unavailable or while inotify was attached to a stale inode, and to reconcile sidecar records
5. State change broadcast to `"watcher:state"` PubSub topic

Why device-id tracking matters: inotify watches inodes, not paths. If a watcher attaches to an empty mountpoint at startup and a drive is mounted on top later, no inotify events ever fire — the watch is on the now-shadowed pre-mount inode. The device-id check is the only kernel-level signal that a remount happened.

### Manual Scan

The dashboard provides a "Scan directories" button that calls `Watcher.Rescan.scan/0`. This walks all watched directories recursively, detecting video files not yet tracked in the database. Each new file enters the pipeline normally.

## PubSub Events

| Topic | Event | Payload |
|-------|-------|---------|
| `pipeline:input` | `:file_detected` | `%{path: string, media_dir: string}` |
| `library:file_events` | `:files_removed` | `[path, ...]` |
| `watcher:state` | `:watcher_state_changed` | `{dir, new_state}` |

## Module Reference

| Module | Description | Path |
|--------|-------------|------|
| `MediaCentaur.Watcher` | Per-directory GenServer, inotify + PubSub. Stamps `Library.FilePresence` on detection; broadcasts `{:files_removed, paths}` on inotify delete; hands sidecar changes to `Library.Sidecars` | `lib/media_centaur/watcher.ex` |
| `MediaCentaur.Watcher.Supervisor` | The subsystem's supervisor and operational facade: `set_enabled/1`, `running?/0`, `suspend/1`, statuses | `lib/media_centaur/watcher/supervisor.ex` |
| `MediaCentaur.Watcher.Dirs` | The `start_watchers` flag's children: the two DynamicSupervisors and the controller, alive only while watching is on | `lib/media_centaur/watcher/dirs.ex` |
| `MediaCentaur.Watcher.Dirs.Controller` | Starts a watcher per configured dir and an image-dir monitor per outside image dir; reconciles both on a media-dir change | `lib/media_centaur/watcher/dirs/controller.ex` |
| `MediaCentaur.Watcher.Rescan` | On-demand `scan/0`, `rescan_unlinked/0` (walks `library_file_presences` for present-but-unlinked files) and `retract_ignored/0` (`scan` and `retract_ignored` have an `_async` form); `reconcile/0` is the boot pass that runs all three | `lib/media_centaur/watcher/rescan.ex` |
| `MediaCentaur.Watcher.IgnoreRulesListener` | Subscribes to `config:updates`; retracts recorded files on an ignore-rule change, watching on or off | `lib/media_centaur/watcher/ignore_rules_listener.ex` |
| `MediaCentaur.Watcher.IgnoreRules` | The rule set and the single `library_content?/2` admission predicate. Exported from the boundary — Settings validates a new rule against the same matcher | `lib/media_centaur/watcher/ignore_rules.ex` |
| `MediaCentaur.Watcher.Walk` | Recursive scan traversal; returns library content, pruning ignored directories | `lib/media_centaur/watcher/walk.ex` |
| `MediaCentaur.Watcher.DirMonitor` | Supervises image-dir availability monitors | `lib/media_centaur/watcher/dir_monitor.ex` |
| `MediaCentaur.Watcher.DirValidator` | Dialog-time path validation (exists / readable / not nested) | `lib/media_centaur/watcher/dir_validator.ex` |
| `MediaCentaur.Watcher.Reconciler` | Startup reconciliation against persisted state | `lib/media_centaur/watcher/reconciler.ex` |
| `MediaCentaur.Watcher.MountStatus` | Pure decision logic for the health check (device-id tracking) | `lib/media_centaur/watcher/mount_status.ex` |

> Presence storage and TTL purge moved out of `Watcher` in the library-presence-unification campaign (ADR-045). See `MediaCentaur.Library.FilePresence` and `MediaCentaur.Library.AbsenceSweeper`. The legacy `Watcher.KnownFile` / `Watcher.FilePresence` / `Watcher.AbsencePolicy` modules and the `watcher_files` table no longer exist.
