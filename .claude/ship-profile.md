# Media Centaur ship profile

Consumed by the user-level `ship` skill. Only what is local to Media Centaur lives here.

**Audience:** media-center users, not engineers. Notes land on the GitHub release page
AND in the in-app updater (`Changelog.for_version/1` reads `CHANGELOG.md`).

The updater shows each version's body from `CHANGELOG.md` as markdown
(`MediaCentaur.SelfUpdate.Changelog`); only the `## v<version> — <date>` header is
parsed, and `scripts/ship release` writes that. What goes in the body is the
`writing-copy` skill's *Release notes* section.

**Version source of truth:** `mix.exs`. The release workflow rejects a tag/`mix.exs`
mismatch, so never tag by hand.

**Prerequisite:** `mix precommit`.

**`scripts/ship check` runs** `scripts/preflight` — a production build. Takes minutes.

**`verify` expects:** both platform tarballs + `SHA256SUMS`. A release is published
only when both builds are done. When GitHub assigns no macOS runner, the build job is
cancelled with no steps run; `.github/workflows/retry-no-runner.yml` re-runs it every
30 minutes for 24 hours, and `verify` keeps waiting meanwhile (`scripts/run-retry-state`
is the one classification both use). A `verify` that times out in that state is not a
failed release: run `scripts/ship verify <version>` again later.

## Judgment gates

- **`Settings.Entry` / `update.*` keys touched** → `--allow-settings-change`.
  Overridable when no `update.*` key the updater reads is renamed or dropped.
  Otherwise in-app update hydration breaks on end users' machines.
- **Installer script touched** (`rel/platforms/*/bin/media-centaur-install`) →
  `--allow-installer-change`. The PREVIOUS release's updater executes this file.
  Overridable when the argv contract (default install path, `--update` flag) is intact.

Pending migrations are a hard failure, not a judgment gate.

Two more hard failures, with no override:

- **The `prowlarr-stack` checkout beside this repo differs from its remote** (unpushed
  commits or uncommitted changes). `mix precommit` tests against that checkout and CI
  against the public repo, so a difference makes the local run say nothing about CI.
  Ship or push `prowlarr-stack` first.
- **The latest CI run on `main` did not pass, or has not finished.** Fix `main`, or
  re-run a job GitHub dropped, then run `check` again.

## Opt-in: multi-repo fan-out

`/ship` here may span sibling repos. If CWD has `.git/`, operate on it alone;
otherwise operate on each immediate subdirectory that has one. Zero repos → stop.
More than eight → ask whether this is the right directory.

A failed push still stops rather than continuing to the next repo — a locked key or
being offline will fail for the remaining repos too, and a partial ship is worse than
a clean halt.

**Fan-out applies to plain `/ship` only.** A release ship (`/ship major|minor|patch`)
always operates on this repo alone: the version, changelog and tag are Media
Centaur's. A sibling repo that needs its own release has its own profile and its own
`scripts/ship`.

So a release ship invoked where fan-out would otherwise trigger — CWD has no `.git/`
— has no target. **Stop** and ask the user to run it from the repo they mean to
release. Do not guess a subdirectory.

## Extra steps

After `verify`: run `scripts/sync-wiki-docs` (copies pages whose canonical source is
this repo, e.g. `docs/social-protocol.md` → *Social Protocol*), then update any
`../media-centaur.wiki/` pages the release makes stale.

Which pages: the ones documenting behaviour this release's notes describe as new or
changed. If the release is fixes only, there is usually nothing to do — say so rather
than inventing edits.

If `../media-centaur.wiki/` is not cloned, skip the wiki step and report it; do not
clone it as a side effect of shipping. If the wiki push fails, report it and stop —
the release itself is already published and is not affected.
