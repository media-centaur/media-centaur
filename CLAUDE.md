> **Internal contributor guide.** High-level orientation for working *on* the codebase (human or AI). End users: see [README.md](README.md).
>
> Read [`AGENTS.md`](AGENTS.md) for Elixir/Phoenix/LiveView/Ecto/CSS/JS conventions. Read [`docs/architecture.md`](docs/architecture.md) for the architectural deep-dive (bounded contexts, PubSub topics, supervision tree, key principles).

## Names are scoped to their bounded context

A name conflict matters only **within one bounded context**. The same word meaning different things in two contexts is not a conflict: `Review` (the file-identity queue) and a social review (`Activities`) are different contexts, so neither gets renamed. Split a name only when two meanings live inside the same context. Do not rename, qualify or coin a term to disambiguate across contexts, and do not flag such a pair as a terminology problem.

A context itself is named for the capability it provides, as the short form of its one-sentence purpose, and agrees with its UI surface — see [ADR-075](decisions/2026-09-29-adr-075-bounded-context-naming.md).

Phoenix Storybook in this repo pins **component contracts** (typed attrs + their state matrix) and is enforced by `mix precommit`: every function component under `lib/media_centaur_web/components/**` must have a story (Credo check MC0009) and every story must compile + render in `storybook_compile_test` / `storybook_render_test`. When you change a component's attrs, default state, or variation matrix, update the story in the same change — the precommit will tell you if you didn't.

Stories are a **typed coupling check** and a **state-matrix forcing function**, not a guarantee of visual correctness in the app and not a substitute for integration testing. They render in isolation with attribute fixtures; they do not exercise click handlers, PubSub, or LiveView state machines. Interaction bugs (event → assign update → re-render) live in `*_live_test.exs`, not in stories. Don't oversell the storybook to yourself: if a regression is in the wiring rather than the render, no story will catch it.

You are free to design new visual surfaces directly in storybook (the isolated render is genuinely useful for iterating on a card or panel without booting the whole page), but you are not required to. Designing against the running app is fine as long as the story lands in the same commit and the variations cover the states the app exercises.

## The TV app is the performance floor

The host's pages also render in the TV app's Android WebView on far weaker hardware than a desktop ([UIDR-056](decisions/2026-10-25-uidr-056-the-tv-app-is-the-performance-floor.md)). A change touching CSS, layout, images, animation, scrolling or the input system's motion is done when it holds on the TV: measure it against its base, interleaved, with `~/scripts/agents/mc-tv-smooth`, and follow the standing rules in [`docs/tv-performance.md`](docs/tv-performance.md) (no backdrop blur on a remote player, no fixed-attachment backgrounds, compositor-only animation, nothing added to a scroll frame, images no larger than the display). The TV is also this machine's display: run only when the owner says it is free, and never reboot it.

## Compose from the kit; never re-draw what a component draws

Before writing markup for anything the app already draws — a button, a badge, a label over a control, a settings row or field, a form footer, a switch, a menu, a modal, a tile — find the component that draws it and compose from it. The catalog is the `user-interface` skill's Component Inventory and the storybook at `/storybook`; a Settings section composes from `Components.Settings` (UIDR-041), a content surface from the family under `lib/media_centaur_web/components/`. An idiom that exists nowhere yet becomes a component with a story, not inline classes on one surface — the second surface would otherwise copy them, and the two drift. Credo enforces the button and badge cases (MC RawButtonClass, RawBadgeClass); everything else is this rule. A plan that prescribes hand-rolled markup is wrong at the plan, not at the keyboard: fix the plan.

## Features are flagged

A **feature** is a named, optional part of the product with its own surface (a page, a Settings section, runtime work) that an install can run without. Every feature is one entry in the registry, `MediaCentaur.Features`, and its flag is the one fact about it: off means no sidebar entry, no Settings section, no affordances elsewhere, no processes or jobs running ([ADR-081](decisions/2026-10-31-adr-081-features-are-flagged.md)). A new feature is built behind its flag from the first commit: register it (stage `:development`, default off), gate its route with `Components.FeatureOff`, tag its Settings section with `feature:`, and hand its processes to `Features.Runtime` through `Application`'s runtime map. Never a `show_x` preference, a `:if` on a module name, or a child in the top-level supervision tree for something a user can switch off. A capability (`Capabilities`), a service start flag (`Settings.Services`) and a preference are not features; the ADR says which is which.

## Skills-First Development

**Always invoke the appropriate thinking skill BEFORE exploring code or writing implementation.** Skills contain paradigm-shifting insights that guide what patterns to look for and what anti-patterns to avoid.

| Area | Skill |
|------|-------|
| General Elixir implementation, refactoring, architecture | `elixir-thinking` |
| LiveView, PubSub, components, mount | `phoenix-thinking` |
| Ecto, schemas, changesets, contexts, migrations | `ecto-thinking` |
| GenServer, Supervisor, Task, ETS, concurrency | `otp-thinking` |
| Oban, background jobs, workflows, scheduling | `oban-thinking` |
| Broadway pipeline, producers, processors, batchers | `broadway` |
| Phoenix web layer, controllers, views, routing | `phoenix-framework` |
| Keyboard/gamepad nav, focus context, nav graphs, page behaviors | `input-system` |
| **ANY implementation** — features, bug fixes, refactors (test-first is mandatory) | `automated-testing` |
| General coding standards, naming, structure | `coding-guidelines` |
| Production debugging, service health, runtime logs | `troubleshoot` |
| UI work — components, CSS, styling, layout, modals, cards, themes | `user-interface` |
| Adding/changing a function component or writing a story | `storybook` |
| mpv Lua scripts, overlays, key bindings, playback UI | `mpv-extensions` |

Invoke the skill **first**, then explore the codebase, then write code.

# Media Centaur — Backend

Phoenix/Elixir application managing the Media Centaur media library. **Write-side** of the system: it creates and edits entity records, scrapes metadata from external APIs, and downloads artwork. The LiveView UI provides library browsing, review, playback control, and administration.

Map of contributor docs:

| Topic | File |
|---|---|
| Architecture, bounded contexts, PubSub topics, key principles | [`docs/architecture.md`](docs/architecture.md) |
| Pipeline (Broadway: discovery, import, image) | [`docs/pipeline.md`](docs/pipeline.md) |
| Library data model (type-specific schemas, file tracking, deletion) | [`docs/library.md`](docs/library.md) |
| Download clients (two-slot model, prowlarr-stack handoff, add-a-client checklist) | [`docs/download-clients.md`](docs/download-clients.md) |
| Other domains | [`docs/watcher.md`](docs/watcher.md), [`docs/tmdb.md`](docs/tmdb.md), [`docs/playback.md`](docs/playback.md), [`docs/social.md`](docs/social.md), [`docs/social-protocol.md`](docs/social-protocol.md) (wire contract; wiki copy generated by `scripts/sync-wiki-docs`), [`docs/input-system.md`](docs/input-system.md), [`docs/mpv.md`](docs/mpv.md) |
| Component catalog (Phoenix Storybook, dev-only) | [`docs/storybook.md`](docs/storybook.md) |
| Configuration keys and precedence | [`docs/configuration.md`](docs/configuration.md) |
| Strip charts (time-series store, Connections drill-in, adding a tenant, browser verification) | [`docs/strip-charts.md`](docs/strip-charts.md) |
| TV performance — the floor every UI change meets (the device, the rules, measuring with `mc-tv-smooth` / `mc-tv-trace`) | [`docs/tv-performance.md`](docs/tv-performance.md) |
| Local API (scripts and agents; the contract is `priv/api/openapi.json`, wiki copy of the guide generated by `scripts/sync-wiki-docs`) | [`docs/local-api.md`](docs/local-api.md) |
| Context map (schemas by context, boundary crossings, verdicts) | [`docs/context-map.md`](docs/context-map.md) |
| Prowlarr / acquisition setup | [`docs/acquisition/`](docs/acquisition/) |
| Protocol specs (data format, image caching) | [`specs/`](specs/) |
| Decisions and rules (one file each; earlier records cited as ADR-NNN and UIDR-NNN) | [`decisions/`](decisions/), [`rules/`](rules/), § Decisions and Rules |

Historical design specs and implementation plans live under `docs/plans/`, `docs/superpowers/` and `plans/` **on the owner's machine only** — local working notes, gitignored like `campaigns/` (§ Campaigns), not part of the repository. They record what was decided at the time and are **not** maintained against the current code. `docs/getting-started.md` and `docs/installation.md` are pointer stubs to the wiki.

## Version Control (Git)

This repository uses **git** directly.

- After completing a feature: `git commit -m "type: short description"` (conventional commits: `feat:`, `fix:`, `refactor:`)
- For follow-up fixes before pushing, `git commit --amend` is acceptable; after pushing, create a new commit.
- Start unrelated features on a new branch with `git switch -c <branch-name>`.

## Build & Run

```bash
mix setup              # install deps, create DB, run migrations, build assets
mix phx.server         # start dev server (http://localhost:2160 via the dev TOML; bare fallback 1080)
mix test               # run tests
mix precommit          # compile + format + credo + boundaries + test-sweep + hex.audit + sobelow + test
```

> Use `MIX_OS_DEPS_COMPILE_PARTITION_COUNT=8` to parallelize compilation.

> **In an agent shell, never run `mix` directly — run `scripts/agent-mix`** (from the repo root; arguments pass to `mix` verbatim).
> `media-centaur-dev` is the always-on daily driver and compiles into this
> checkout's `_build/dev`. A second `mix` in the same checkout writes those
> `.beam` files under the running VM; the server's code reloader then reloads
> synchronously on the next request, and a large enough reload leaves GenServers
> without their modules long enough that the OTP application shuts down. Since
> OTP 28 that is easy to trigger — a compiled regex carries a per-VM reference,
> so two Mix processes disagree about identical compile-time config and Mix
> force-rebuilds everything (see `03f164fa`). `agent-mix` points `MIX_BUILD_ROOT`
> at `~/.cache/agent-mix-build/<repo>`, outside the checkout so the dev server's
> recursive inotify watcher never sees it either. `mix compile --force` against
> the shared `_build` is what took the service down on 2026-09-07.
>
> Release builds (`scripts/preflight`, `scripts/ship`) are the exception: they
> read `_build/prod/rel/...` by hard-coded path, so a different build root puts
> the release where they don't look. Run those the normal way. They are mostly
> `:prod` and so mostly don't race the `:dev` server — but `preflight` does end
> with a dev-env `mix assets.build` to undo its own `assets.deploy`, which does
> touch `_build/dev`. That step is a no-op when dev is already in sync, and
> `MIX_START_PERMANENT=1` now makes the bad case self-heal in ~20s.

**Run `mix precommit` before finishing any change** and fix everything it reports. **Zero warnings policy** — every warning is a bug, including unused vars/aliases and log output indicating misconfigured stubs.

### Config overrides (isolated dev/demo instances)

`MEDIA_CENTAUR_CONFIG_OVERRIDE` points at a TOML file that fully replaces the default (`~/.config/media-centaur/media-centaur.toml`). It carries its own port, database path, and media dirs, so a misconfigured command can't clobber the real DB. Single mechanism for running dev + demo side-by-side with the installed release.

**One instance per database** ([ADR-084](decisions/2026-11-18-adr-084-one-instance-per-database.md)). Every service starts by default and its start flag is stored once per database, so two instances on one file both watch, import and download. A second instance always gets its own database through an override; never start one against the daily driver's.

| TOML | Purpose | Binds |
|------|---------|-------|
| `defaults/media-centaur-showcase.toml` | Demo instance, public-domain media | :4003 |
| `defaults/media-centaur-e2e.toml` | The Playwright suite's instance (`scripts/e2e-server`), same seed, disposable | :49001 |

```bash
MEDIA_CENTAUR_CONFIG_OVERRIDE=defaults/media-centaur-showcase.toml mix ecto.create
MEDIA_CENTAUR_CONFIG_OVERRIDE=defaults/media-centaur-showcase.toml mix ecto.migrate
MEDIA_CENTAUR_CONFIG_OVERRIDE=defaults/media-centaur-showcase.toml mix seed.showcase
MEDIA_CENTAUR_CONFIG_OVERRIDE=defaults/media-centaur-showcase.toml mix phx.server
scripts/screenshot-tour    # capture marketing screenshots (manual only)
```

`mix seed.showcase` refuses to run without `MEDIA_CENTAUR_CONFIG_OVERRIDE` — that guarantee is why the earlier profile mechanism collapsed into this single lever.

Both TOMLs set `showcase_mode`: Prowlarr, qBittorrent and the TMDB API are answered by stand-ins (`MediaCentaur.Showcase.Stubs`), TMDB from the committed recording under `priv/showcase/tmdb/`, so seeding needs no key (re-record after a catalog change: `scripts/reseed-showcase --record`). The seed also lays down every Review state through the real pipeline (`MediaCentaur.Showcase.ReviewScenarios`): to see or change the Review page against them, `scripts/e2e-server --reset` and open `http://127.0.0.1:49001/review`.

### Dev service (optional persistent server)

```bash
scripts/install-dev                              # install systemd user service
systemctl --user start media-centaur-dev         # start
journalctl --user -u media-centaur-dev -f        # logs
iex --name repl@127.0.0.1 --remsh media_centaur_dev@127.0.0.1   # remote REPL (Ctrl+\ to detach)
```

### Release + deployment

Shipping is tagging — nothing installed by hand. All release mechanics are deterministic in `scripts/ship` (`prepare` / `check` / `release` / `verify` — run with no args for usage); `scripts/preflight` is the prod build it gates on:

1. `/ship <major|minor|patch>` — commits pending work, runs `scripts/ship prepare` + `check` (upgrade-safety gate incl. preflight), drafts the user-facing CHANGELOG entry (the only non-mechanical step), then `scripts/ship release` bumps `mix.exs`, commits, tags `v<version>` from `mix.exs`, pushes. The tag triggers `.github/workflows/release.yml`; `scripts/ship verify` confirms the published assets.
2. **Local production catches up via Settings → *Update now***, same path as any end user. There is no `scripts/install`.

First-time install on a new machine uses the public installer (`curl … install.sh | sh`); every subsequent update uses the in-app button.

## Static Analysis

`mix precommit` runs format (with the **Quokka** plugin auto-rewriting many Credo violations), `credo --strict`, JS dependency-cruiser via `mix boundaries`, `scripts/test-sweep check` (tests whose assertions look like they pin a removal or a markup detail, against the owner's keeps in `test/sweep-keeps.md`; see the `automated-testing` skill), `hex.audit` (Hex's own advisory feed against `mix.lock`; the `mix_audit` mirror lagged it by two weeks), `sobelow`, `bun audit` on the Playwright dependencies under `test/e2e`, and `test`. Tool configs: `.credo.exs`, `.sobelow-conf`, `.formatter.exs`, `.dependency-cruiser.cjs`. Each tuned/disabled check carries a comment explaining why.

**Custom Credo checks** live in `credo_checks/` — each `.ex` file's moduledoc explains its rule. **Boundary** is enforced as a Mix compiler — read each context's `use Boundary, deps: [...]` declaration as the canonical inter-context dependency list (see [ADR-029](decisions/2026-03-26-adr-029-data-decoupling.md)).

When you add a new house rule that fits a static check, prefer adding a custom Credo check over prose in this file — code-as-spec keeps it enforced.

## Observability for Debugging

Every system must be designed so Claude Code can get diagnostic feedback at runtime. Tests passing while the app is broken means the observability gap is the first problem to solve.

- **Elixir/OTP:** use `MediaCentaur.Log` (component-tagged macros). Captured into `MediaCentaur.Console.Buffer`, which holds one capped ring **per component** — so a chatty component can't evict a quiet one's history. Three ways to read it: each Status subsystem drill-in previews that subsystem's latest lines (`:info` and above); **`/console`** is the firehose with level/component/search filtering — the shell does not link it, but each drill-in's log preview opens it scoped to that subsystem (`/console?subsystem=<name>`); and `~/scripts/agents/mc-eval` reads the ring directly off the dev node. The tilde drawer was retired in v1.32.0. The systemd journal lives on Status → System. See `MediaCentaur.Log` and `MediaCentaur.Console` moduledocs; production access via the `troubleshoot` skill.
- **JavaScript:** the input system has `debug()` from `assets/js/input/core/debug.js` — toggle `window.__inputDebug = true`, read via Chrome DevTools MCP. Pattern: toggle-gated function, never bare `console.log`. See the `input-system` skill.
- **New systems:** if it's not obvious how to surface runtime diagnostics back to Claude Code, stop and consult the user before fixing. The feedback loop is a prerequisite — don't guess.

## Testing

Load the `automated-testing` skill before writing any test or implementation. It covers test-first workflow, factories, TMDB/image stubs, page smoke tests, JS bun tests, Playwright E2E, and policies (zero flakes, [ADR-027](decisions/2026-03-07-adr-027-regression-tests-append-only.md) regression-tests-are-append-only).

### Test and example content (no real show titles)

Anything we author into the codebase — test queries, fixture titles, `@doc`/`@moduledoc` examples, comment examples, seed data, story descriptions — uses **generic placeholders** (`Sample Show`, `Movie A`, `Sample.Show.S01E01.1080p.WEB-DL.mkv`) or public-domain / Creative Commons titles. No exemptions. The parser's regression filenames keep the *shape* of a release name (tokens, years, groups, separators, episode codes) under a placeholder title, which is what the parser is tested against. When a real case drives a change, describe it by its shape ("a 30-episode series, three episodes failing 48 times"), never by name.

## Public-facing documentation

End-user docs live across three surfaces:

| Surface | Location | Audience |
|---|---|---|
| README | `README.md` | GitHub visitors |
| GitHub Pages | `docs-site/index.html` (auto-deployed via `.github/workflows/pages.yml`) | Marketing landing |
| GitHub Wiki | `../media-centaur.wiki/` (git, sibling repo) | Fleshed-out user docs |

**Internal contributor docs** (`docs/`) stay in this repo. The two user-facing entry points under `docs/` — `getting-started.md` and `installation.md` — are pointer stubs to the wiki; everything else in `docs/` is written for contributors.

**Keep the wiki in sync with user-visible changes** — same unit of work as the code. New setting → `Settings-Reference.md`; new config key → `Configuration-File.md`; keybinding change → `Keyboard-and-Gamepad.md`; new UI flow → corresponding *Using Media Centaur* page; new download driver → `Prowlarr-Integration.md` / `Download-Clients.md`; new failure mode → `Troubleshooting.md`; non-obvious behaviour decision → `FAQ.md`.

```sh
cd ~/src/media-centaur/media-centaur.wiki
# edit the relevant page(s)
git add -A
git commit -m "wiki: <short summary>"
git push
```

If a feature is WIP and the user-visible shape hasn't settled, note the wiki update as a follow-up — but don't mark the feature done without it.

`docs-site/index.html` auto-deploys on any push to `main` that touches `docs-site/**`.

## Decisions and Rules

A **decision** is one Markdown file directly in `decisions/`, named `YYYY-MM-DD-words.md`; the name without `.md` is its identifier. A file may begin with its links, one to a line, ended by an empty line: `creates:`, `changes:`, `removes:` or `cites:` a rule, and `rests-on:` or `supersedes:` an earlier decision. The rest is the decision's text. A **rule** is one file in `rules/` that holds the rule's statement and nothing else: what must hold in this repository now. This is the form the owner's `integrate` service reads and writes.

**Read and record through the `integrate` tools when the session has them:** `rules_list` and `rule_history` before changing what a rule governs, `decisions_list` and `decision_read` for the record, and `decision_record` to record a decision with the change it makes to the rules. `decision_record` writes the files and commits nothing. Each result's `problems` says what does not hold between the files. Without the tools, write the file by hand in the same form. This repository is public: a decision's text is written to be published.

**A decision is never edited** (`rules/a-decision-is-never-edited.md`). It records what was decided, and what was believed true, on its date. Read it for rationale, never as present-tense fact: verify any claim about how the system behaves against the code before relying on it. When a decision no longer holds, record a new one that `supersedes` it, whole or in the part it states, and put the enforceable truth where it will be met — a rule, a moduledoc, a Credo check, a test — not prose alone. A rule changes only by a decision that changes it.

**The 106 records written before 2026-12-28 were converted** from MADR files in `decisions/architecture/` (cited as **ADR-NNN**) and `decisions/user-interface/` (cited as **UIDR-NNN**). Each keeps its number in its name, so a citation in the code resolves: ADR-029 is `decisions/2026-03-26-adr-029-data-decoupling.md`, found with `ls decisions/*-adr-029-*`. The two series numbered independently, so `ADR-012` and `UIDR-012` are different records. Gaps in the numbers are records that were deleted, and the dated amendments inside a converted record were made in place; both were the convention then. No new number is given: a new decision is cited by its identifier.

**Prefer moduledocs for technical concepts.** Document module-internal contracts (syntax, parsing behavior, struct shape, format details) in the relevant `@moduledoc`. Reserve a decision for a choice that applies repository-wide or supersedes an earlier decision. Test: would a contributor want to read this looking at the module, or while browsing `decisions/`? Former → moduledoc; latter → decision.

## Campaigns

`campaigns/` holds one markdown per long-running, multi-session initiative (3+ sessions, definable end state, resumable context). Decisions capture the *choice*; campaigns capture the *rollout*. See [ADR-042](decisions/2026-05-10-adr-042-multi-session-campaigns.md) for the full convention and `campaigns/README.md` for the active list.

**Campaign files are local and never committed.** The directory is gitignored: the owner keeps the campaign history beside the code, accepts that a disk failure may lose it, and does not want the reasoning behind every change in a public repository (ADR-042, amended 2026-11-05). Never stage, commit or push anything under `campaigns/`; a closed campaign moves to `campaigns/retired/` instead of being deleted, since git history is no longer its archive. Permanent documents name a campaign file in backticks and never link it.

**Reconciliation rule:** when resuming a campaign, the first action is to read the campaign file, reconcile it against `git log` and the current code, and update Status / Decisions / Next steps **before** writing any new code. Drift makes the file worse than nothing.

## Defaults

`defaults/` contains git-tracked starter configs — seed values shipped with the repo, **never overwritten at runtime**. `defaults/media-centaur.toml` carries **only bootstrap state** — `database_path`, `port`, and the initial `media_dirs` seed (the values the app needs before its database is reachable). Every runtime preference lives in the Settings database and is set in-app; TOML is no longer read for those keys (see the `MediaCentaur.Settings.Config` moduledoc). Keep every bootstrap key present in the file with a comment and a logical default — commented out where the built-in default is right, but always shown, so a user editing the file can see the key's shape without reading the source. The file must always be valid TOML.

`defaults/` also holds `media-centaur-showcase.toml` and `media-centaur-profile.toml` (config overrides, above) plus the `media-centaur*.service` systemd units.

<!-- usage-rules-start -->
<!-- usage_rules-start -->
## usage_rules usage
_A config-driven dev tool for Elixir projects to manage AGENTS.md files and agent skills from dependencies_

[usage_rules usage rules](deps/usage_rules/usage-rules.md)
<!-- usage_rules-end -->
<!-- usage_rules:elixir-start -->
## usage_rules:elixir usage
[usage_rules:elixir usage rules](deps/usage_rules/usage-rules/elixir.md)
<!-- usage_rules:elixir-end -->
<!-- usage_rules:otp-start -->
## usage_rules:otp usage
[usage_rules:otp usage rules](deps/usage_rules/usage-rules/otp.md)
<!-- usage_rules:otp-end -->
<!-- usage-rules-end -->
