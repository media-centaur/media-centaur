rests-on: 2026-10-03-uidr-051-the-discovery-page-is-the-social-page

# Features are flagged

Converted on 2026-12-28 from ADR-081, an architecture record in MADR form, with the status `accepted`. It is cited by that number in the code.

Campaign: `campaigns/discovery.md` (M3). Amends UIDR-051 (the Social switch) and the `show_apps` pattern it copied.

## Context and Problem Statement

Two switches gated optional parts of the app, and neither did the whole job. `show_social` hid the Social sidebar entry and the Review control while the Social page, the Social section, the relay connections, relay sync, the activity publisher and an hourly job ran on. `show_apps` hid the Apps entry while `/apps` stayed reachable. Each was a `BooleanSetting` module of its own, an `on_mount` of its own, a layout attribute threaded through fourteen LiveViews, and a row wherever its author put it (Preferences; later Settings → Social). A third feature, Discovery, was about to copy the pattern. There was no word for what these switches were, so there was no rule for what "off" meant.

## Decision Outcome

A **feature** is a named, optional capability of the product with its own surface — a page, a Settings section, affordances on other surfaces, runtime work — that an install can run without. Its **flag** is the one fact about it. Everything that exists for the feature derives from that fact.

1. **One registry declares every feature.** `MediaCentaur.Features` holds the list: id, name, one-line description, default, stage. Nothing else names a feature's existence; a surface that gates on a feature reads the registry's id.
2. **Off means off.** While a feature's flag is off: no sidebar entry; its Settings section is not listed, and its URL draws the off state; its affordances on other surfaces are absent (the Review control for Social); its routes draw the off state in place of their content; its processes do not run (`Features.Runtime` starts a feature's supervision children when the flag is on and stops them when it goes off, live, as the Services toggles already stop the pipeline); its Oban jobs return without work; nothing off the host is admitted while remote players is off.
3. **The flag is a preference**, stored in Settings under `feature:<id>` with the boolean-setting shape, read through the cached Settings layer, not scoped to an environment. Its row is under **Settings → Feature Flags**, one per registry entry, and nowhere else.
4. **The stage says why a row exists.** `:development` — unfinished; the row says "In development." — or `:optional` — finished, and a user may still not want it. A feature in development ships default off behind its row. The stage is about the feature; the input system's WIP notice is about a page's navigation, a different fact.
5. **One reader each.** `Live.FeaturesAware` assigns the enabled set to every LiveView, follows the flag's broadcast and owns the turn-on action; the layout takes the set as one attribute; `Components.FeatureOff` is the one drawing of a feature that is off; `Features.Runtime` is the one owner of feature processes, fed each feature's children by `Application`.
6. **Not a feature.** A *capability* (`MediaCentaur.Capabilities`) is an integration configured and tested; a feature can need one, and a feature on with its capability missing shows the capability-gap empty state (UIDR-034). A *service start flag* (`Settings.Services`) pauses core background work and hides nothing. A *preference* changes how a feature behaves, not whether it exists. The library, playback, TMDB, acquisition, watch history and profiles are the product, not features.

First application: Social (optional, default on), remote players (optional, default on), Apps (optional, default off). `show_social` and `show_apps` are not read; no data migration, as UIDR-051 did (Social keeps its default; a user who had turned Apps on turns it on once more).

### Consequences

* Good, because a new feature is one registry entry, a gated route, and its children in the runtime map; the sidebar, Settings and Status follow without a line each.
* Good, because "off" is checkable: a test turns a flag off and asserts nothing of the feature runs or shows.
* Bad, because a test that turns a feature off restarts singletons through the sandbox's reset; the sandbox judges a registered name by presence, not pid, for that reason.
* Bad, because a feature's Oban cron still ticks while off; the job is where the flag is asked.

## Amendment 2026-11-10 — the runtime is an instance of a shared mechanism

`Features.Runtime` was a GenServer that started its own `DynamicSupervisor`
in `init/1` and matched `{:ok, _}` on every feature's start, so one feature
whose child failed to start crashed the runtime and, with it, every other
feature's processes. Decision 2's "live, as the Services toggles already stop
the pipeline" also pointed at a mechanism this record did not want copied:
the pipeline toggle stopped a started child with `Supervisor.terminate_child/2`.

Both now run on one mechanism, `MediaCentaur.FlagSupervisor`: a supervisor
whose children are started while a flag is on and absent while it is off,
reconciled on the flag's broadcast. `Features.Runtime` is a Supervisor of one
FlagSupervisor per feature with the same public API as before; the service
start flags (`Settings.Services`) use the same module (campaign
`supervision-tree.md`). A flag decides whether a child is *started*; no
child is stopped to express a setting. A feature's start failure is logged
and leaves that feature not running; the others are untouched.

## Amendment 2026-11-18 — downloads is a feature, and a feature may require another

Decision 6 listed acquisition among "the product, not features". It is now a
feature, `:acquisition`, displayed "Downloads", on by default: an install can
be a library and a player with nothing that fetches. Off: no Downloads entry or
page, no Download control or Auto-grab choice on any title surface (the title
detail, a Search tile or hero, a Social feed row, a Watchlist row), no
Acquisition settings section, no Auto-grab row under Services, no Downloads
tile on Status.

The `:discovery` flag is gone (campaign `search-page.md`, M2 and M4). It
gated the Search page and the New Releases refresh together. The **Search
page is the product's own**, like Watchlist, and has no flag: finding a title
and listing it needs TMDB alone. The refresh became its own feature,
`:new_releases`, displayed "New releases on Search": the daily retrieval and
the page's New Releases shelf and hero. The stored `feature:discovery` value is
not read and not migrated.

A feature may **require** another (`Feature.requires`). `:local_api`, every
route of which searches for or fetches a release, requires `:acquisition`. A
feature is on only while what it requires is on: `Features.enabled?/1` and
`enabled/0` answer that, so no reader asks two flags. Its Feature Flags row is
listed only then, and turning it on from an off state turns on what it requires
(`Features.turn_on/1`). `Features.Runtime` reconciles every feature on any
feature flag's change, since a requirement's flag moves its dependants.

Two points where the downloads feature does not follow decision 2 to the
letter:

* **Its jobs wait; they do not return.** A grab, a pursuit or a plan in the
  queue carries a download someone asked for. Returning `:ok` while off would
  drop it, so `Acquisition.Readiness` treats off as it treats an unconfigured
  Prowlarr: the job snoozes and resumes when the feature is back on.
* **Its event listeners stay started.** `Acquisition.Supervisor`'s listeners
  and `Downloads.QueueMonitor` are not under `Features.Runtime`. While off they
  ask no indexer and no download client; they keep stored pursuits consistent
  with the watchlist and the library, which remain (a title removed from the
  watchlist still cancels its pursuit). Moving them under the runtime needs a
  catch-up for every event missed while off, and is not done here.

The flag and the capability stay separate facts: with the feature on and
Prowlarr missing, Downloads shows the capability-gap state as before.
