# Durable process design

Converted on 2026-12-28 from ADR-023, an architecture record in MADR form, with the status `accepted`, last amended in place on 2026-09-12. It is cited by that number in the code.

## Context and Problem Statement

A restart-resilience audit found stateful processes that lost in-flight work, dropped debounce buffers, or missed events that arrived while they were down: the Watcher re-subscribed to inotify without rescanning, the pipeline producer held its queue in memory, deferred writes were discarded on crash. The shared cause was volatile in-memory state with no restart strategy.

## Decision Outcome

Every stateful process satisfies one of two properties:

* **Resumable** — it reconnects to existing external state (a running mpv process via a stable socket path) and continues.
* **Idempotent restart** — it re-derives its state from durable sources (database, filesystem, config), so restarting from scratch reaches the same outcome as never stopping.

Requirements:

1. An in-memory queue has a durable backstop: it can be rebuilt from a database query or a filesystem scan. The queue is an optimisation, not the source of truth.
2. An OS process spawned by the application (mpv, ffmpeg) uses a stable, deterministic identifier — a well-known socket path or PID file — so the application can find it again after a restart.
3. A process that watches real-time events (inotify, PubSub) reconciles on startup, in `handle_continue/2`, to catch what changed while it was down.
4. A debounce buffer flushes synchronously in `terminate/2` rather than dropping its contents.
5. A process that defers database writes persists them in `terminate/2`. This needs `trap_exit`.

**Amendment 2026-09-12.** This record originally claimed that a restart orphaned a still-playing mpv, which `MediaCentaur.Playback.SessionRecovery` would reconnect to. That premise was never true on the development machine: the dev unit shipped `KillMode=mixed`, so every restart killed the whole cgroup, mpv included, and the recovery path never fired. Measured 2026-09-12, mpv survives a restart under `KillMode=process`, which both units now ship. The resumable design of `MediaCentaur.Playback.MpvSession` stands; only the factual claim was wrong.

**Amendment 2026-11-07.** Recovery has a third trigger. A session that crashes leaves its mpv playing exactly as a restart does — on a remote player with no on-screen controls, on the host with no progress saved — so `MediaCentaur.Playback.SessionWatchdog` watches every session and, when one crashes, recovers its player through the same `Sessions.recover/1`. A second crash on the same player within a minute stops that player's orphaned mpv instead (`Sessions.abandon/1`), so a crash loop ends with nothing playing. Recovery now also leaves alone an mpv a live session holds, and stops an orphan it cannot reattach: nothing plays without a session.

### Consequences

* Startup reconciliation adds latency to process init; running it in `handle_continue/2` keeps `init/1` non-blocking.
* Flush-on-terminate requires `trap_exit` in every process with deferred persistence.
