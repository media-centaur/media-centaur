// Screenshot tour — navigates to a curated set of UI surfaces under the
// showcase instance and saves PNGs into docs-site/assets/screenshots/.
//
// Manually invoked via scripts/screenshot-tour. NOT regenerated on every
// deploy; run when the catalog or UI changes warrant refreshed marketing
// imagery. The runner script injects the detail stops' entity ids
// (MOVIE_ID, TV_ID, PIONEER_ONE_ID, freshly queried from
// priv/showcase/media-centaur.db) so this file never needs updating
// after a reseed.
const { test, expect } = require("@playwright/test")
const path = require("node:path")

const fs = require("node:fs")

const REPO_ROOT = path.resolve(__dirname, "..", "..")
const OUT_BASE = path.join(REPO_ROOT, "docs-site", "assets", "screenshots")

// Injected by scripts/screenshot-tour via sqlite3 lookup before each run.
const MOVIE_ID = process.env.MOVIE_ID || ""
const TV_ID = process.env.TV_ID || ""
const PIONEER_ONE_ID = process.env.PIONEER_ONE_ID || ""

// A title's detail opens over its page from `?entity=<uuid>`, which the
// page turns into the title's own address (`TitleDetailHost`).
const DETAIL_OPEN = "#detail-modal[data-state='open']"

/**
 * @typedef {object} Stop
 * @property {string} name       Output filename (no extension).
 * @property {string} url        Path or full URL to navigate to.
 * @property {string} [waitFor]  Optional selector to wait for before capturing.
 * @property {boolean} [required] The stop fails when `waitFor` never appears.
 *   For a stop whose subject is that element: without it, a detail stop
 *   whose title did not open captures the page behind and passes.
 * @property {number} [settleMs] Extra pause (ms) after navigation/mount.
 * @property {(page: import("@playwright/test").Page) => Promise<void>} [action]
 *   Optional per-stop action that runs after waitFor and before the
 *   final settle + screenshot (click, scroll, focus, etc.).
 */

/** @type {Stop[]} */
const TOUR = [
  // ─── Home ────────────────────────────────────────────────────────────
  // The cinematic landing page. Each section is gated by `:if` on
  // assigned data, so the seeded showcase DB needs Continue Watching
  // and Coming Up populated for these shots to render. See
  // lib/media_centaur/showcase.ex.
  {
    name: "home",
    url: "/",
    waitFor: "section[data-row='continue-watching']",
    settleMs: 400,
  },
  {
    name: "home-coming-up",
    url: "/",
    waitFor: "section[data-row='coming-up']",
    action: async (page) => {
      await page
        .locator("section[data-row='coming-up']")
        .scrollIntoViewIfNeeded({ timeout: 5_000 })
        .catch(() => {})
    },
    settleMs: 400,
  },

  // ─── Library ─────────────────────────────────────────────────────────
  { name: "library-grid", url: "/library", settleMs: 400 },
  {
    name: "library-detail-movie",
    url: `/library?entity=${MOVIE_ID}`,
    waitFor: DETAIL_OPEN,
    required: true,
    settleMs: 800,
  },
  {
    name: "library-detail-tv",
    url: `/library?entity=${TV_ID}`,
    waitFor: DETAIL_OPEN,
    required: true,
    settleMs: 800,
  },
  {
    name: "library-detail-tv-pioneer",
    url: `/library?entity=${PIONEER_ONE_ID}`,
    waitFor: DETAIL_OPEN,
    required: true,
    settleMs: 800,
  },

  // ─── Watchlist ───────────────────────────────────────────────────────
  // Release tracking as a page: each listed title with how far the
  // library is caught up, the next date, and whether it is grabbed
  // automatically. The seed lists the tracked titles
  // (lib/media_centaur/showcase.ex).
  { name: "watchlist", url: "/watchlist", settleMs: 500 },

  // No Search stop: its hero and New Releases shelf draw a stored TMDB
  // membership of current releases, which the showcase cannot hold (every
  // title it shows is public domain or Creative Commons), so the page
  // there is the search box over one watchlist shelf.

  // ─── Review ──────────────────────────────────────────────────────────
  { name: "review-queue", url: "/review" },
  // Matching: the release-folder scenario's six episodes ticked by their
  // title divider, the match bar showing the show its search found
  // (`MediaCentaur.Showcase.ReviewScenarios`). The file keeps its old name,
  // which the wiki's Review page embeds.
  {
    name: "review-detail",
    url: "/review",
    action: async (page) => {
      await page
        .locator("[data-nav-zone='review-rows'] [data-nav-item]", { hasText: "6 files" })
        .first()
        .click({ timeout: 5_000 })
      const result = page.locator("[data-nav-zone='review-results'] [data-nav-item]").first()
      await result.waitFor({ timeout: 5_000 })
      // The bar sits under the rows, below the fold at the tour's size.
      await result.scrollIntoViewIfNeeded()
    },
    settleMs: 600,
  },

  // ─── History (Watch History) ────────────────────────────────────────
  // /history is `WatchHistoryLive` — heatmap + stats + rewatch badges.
  // (The pre-redistribution `history.png` shot meant download-history;
  //  see `download-activity` below for that surface.)
  { name: "history-heatmap", url: "/history", settleMs: 500 },

  // ─── Status ──────────────────────────────────────────────────────────
  // The Connections drill-in, not the bare board: the board alone is
  // eight tiles on an empty page, and the request charts are the thing
  // worth showing. Its history comes from
  // MediaCentaur.Showcase.SyntheticTraffic, which backfills relative to
  // boot — so this shot is honest about layout and shape without
  // depending on when the instance was seeded.
  {
    name: "status-connections",
    url: "/status?subsystem=http",
    waitFor: "[data-testid='strip-chart-traffic']",
    settleMs: 2500,
  },
  {
    name: "download-activity",
    url: "/downloads?filter=all",
    settleMs: 800,
  },
  {
    name: "download-search",
    url: "/downloads?zone=release-search",
    action: async (page) => {
      // Type a public-domain title into the search input and submit.
      // In showcase mode, Prowlarr is stubbed (see
      // MediaCentaur.Showcase.Stubs) — the stub returns fixture
      // release candidates regardless of the query string, so any
      // submission populates the results card.
      // The omnibox forms are buttonless by design (see media_omnibox.ex)
      // — Enter is the only submit path.
      const input = page.locator("input[name='query']").first()
      await input.fill("Night of the Living Dead")
      await input.press("Enter")
      // Wait for the results to appear. The DownloadsLive template
      // only renders the results section when the session's groups are
      // non-empty, so a presence-check on the section heading is
      // enough to know the async search returned.
      await page
        .waitForFunction(
          () =>
            document.body.innerText.includes("Night of the Living Dead") &&
            document.querySelector("input[name='query']")?.value,
          null,
          { timeout: 5_000 },
        )
        .catch(() => {})
      // Scroll to the first result group so the screenshot captures
      // the results rather than the queue card at the top.
      await page
        .locator("[data-nav-zone='results'], [data-nav-zone='sections']")
        .first()
        .scrollIntoViewIfNeeded({ timeout: 2_000 })
        .catch(() => {})
    },
    settleMs: 1500,
  },

  // ─── Settings ────────────────────────────────────────────────────────
  { name: "settings-overview", url: "/settings" },
  { name: "settings-library", url: "/settings?section=library", settleMs: 300 },
  { name: "settings-tmdb", url: "/settings?section=tmdb", settleMs: 300 },
  // One stop for the Acquisition section: Prowlarr and the download
  // clients sit in one screenful, so a stop for each wrote the same shot
  // twice.
  { name: "settings-download-clients", url: "/settings?section=acquisition", settleMs: 300 },

  // ─── A11y / input system ────────────────────────────────────────────
  {
    name: "keyboard-focus",
    url: "/library",
    action: async (page) => {
      // The focus ring is gated by `<html data-input="keyboard">` (set at
      // runtime by input/core/dom_adapter.js when keyboard activity is
      // detected). Playwright's .focus() doesn't trigger that detection,
      // so set it explicitly before focusing a nav item — otherwise the
      // focus outline is suppressed (mouse-input styling).
      await page.evaluate(() => {
        document.documentElement.dataset.input = "keyboard"
      })
      // Skip past sidebar/tab bar — first library card is the meaningful
      // subject of this shot. Grid zone wraps the library cards.
      await page.locator("[data-nav-zone='grid'] [data-nav-item]").first().focus()
    },
    settleMs: 300,
  },

  // ─── Known gaps (omitted stops) ──────────────────────────────────────
  // playback-overlay: mpv renders the overlay, not the browser;
  //   Playwright can't capture it.
  // first-run: requires an empty DB, which conflicts with the populated
  //   showcase. Capture manually if needed.
]

// Marketing shots should show what someone using a mouse sees.
//
// The app boots in keyboard mode — root.html.heex renders
// `<html data-input="keyboard">` — and leaves it only when the
// orchestrator detects real pointer movement. An automated browser never
// touches the mouse, so every stop was captured with the cursor seeded on
// the page's first nav item and a focus ring drawn round it: an amber
// outline on the status board's first tile, a blue one on the first
// library card. Nothing was wrong with the app; the shots were of a
// keyboard session.
//
// Drive the real detection rather than forcing the attribute, so the
// capture reflects a state the app can actually be in. Two moves are
// needed: the first only records a baseline position (no prior reading
// means no delta), the second carries the delta that flips the method.
// The corner is chosen to hover nothing.
async function useMouseInput(page) {
  const viewport = page.viewportSize() ?? { width: 1400, height: 900 }
  const corner = { x: viewport.width - 2, y: viewport.height - 2 }

  // Keep nudging until the app reports mouse mode. A single pair of moves
  // is a race: the orchestrator attaches its mousemove listener when the
  // LiveView hook mounts, which is after the socket joins, and moves that
  // land before then are simply not heard. Losing that race silently put
  // the focus ring back in some runs and not others.
  for (let attempt = 0; attempt < 30; attempt++) {
    await page.mouse.move(attempt % 2 === 0 ? 2 : corner.x, attempt % 2 === 0 ? 2 : corner.y)

    const mouseMode = await page
      .evaluate(() => document.documentElement.dataset.input === "mouse")
      .catch(() => false)

    if (mouseMode) return

    await page.waitForTimeout(100)
  }

  // Not fatal: a page with no nav items never leaves keyboard mode, and
  // has no ring to suppress either.
}

async function waitForLiveView(page) {
  // `phx-connected` lands on the socket root once the channel join
  // completes — the only signal that hooks have mounted. `[data-phx-main]`
  // is in the first paint's HTML, so accepting it means "connected" can be
  // true before any JS has run; that is what let the mouse-mode nudge
  // arrive before anything was listening for it. Fall back to the looser
  // check so a page that never connects still gets captured rather than
  // failing the run.
  await page
    .waitForFunction(() => document.querySelector(".phx-connected") !== null, null, {
      timeout: 15_000,
    })
    .catch(() =>
      page.waitForFunction(
        () => document.querySelector("[data-phx-main]") !== null,
        null,
        { timeout: 5_000 },
      ),
    )
}

for (const stop of TOUR) {
  test(`tour: ${stop.name}`, async ({ page }, testInfo) => {
    await page.goto(stop.url, { waitUntil: "domcontentloaded" })
    await waitForLiveView(page)

    if (stop.waitFor && stop.required) {
      await page.waitForSelector(stop.waitFor, { timeout: 10_000 })
    } else if (stop.waitFor) {
      await page
        .waitForSelector(stop.waitFor, { timeout: 5_000 })
        .catch(() => {
          /* missing is fine — capture whatever rendered. */
        })
    }

    // Before the stop's own action, so `keyboard-focus` — the one shot
    // whose subject IS the focus ring — can put the page back into
    // keyboard mode and have it stick.
    await useMouseInput(page)

    if (stop.action) {
      await stop.action(page)
    }

    await page.waitForLoadState("networkidle").catch(() => {})
    await page.waitForTimeout(stop.settleMs ?? 400)

    // Project metadata chooses the output subdir — "" for web, "4k" for
    // supersampled. See screenshot-tour.config.js.
    const subdir = testInfo.project.metadata?.outSubdir ?? ""
    const outDir = path.join(OUT_BASE, subdir)
    fs.mkdirSync(outDir, { recursive: true })
    const outPath = path.join(outDir, `${stop.name}.png`)
    await page.screenshot({ path: outPath, fullPage: false })

    // Missing-image guard — if >50% of /media-images/* tags on this stop
    // are not served (the image server 404s a file that is not on disk),
    // the seed almost certainly didn't produce real images (bad
    // TMDB_API_KEY, network, etc.) and the marketing screenshot is a wall
    // of broken tiles. Fail the stop rather than silently ship a
    // visually-broken capture.
    const audit = await page.evaluate(async () => {
      const imgs = Array.from(document.querySelectorAll('img[src^="/media-images/"]'))
      const results = await Promise.all(
        imgs.map(async (img) => {
          try {
            const resp = await fetch(img.src, { method: "HEAD", cache: "no-store" })
            return { src: img.src, placeholder: !resp.ok }
          } catch {
            return { src: img.src, placeholder: true }
          }
        }),
      )
      return {
        total: results.length,
        placeholders: results.filter((r) => r.placeholder).length,
        placeholderSrcs: results.filter((r) => r.placeholder).map((r) => r.src),
      }
    })

    if (audit.total > 0) {
      const realCount = audit.total - audit.placeholders
      const realRatio = realCount / audit.total
      const firstOffenders = audit.placeholderSrcs.slice(0, 3).join("\n    ")
      expect(
        realRatio,
        `${stop.name}: only ${realCount}/${audit.total} images are real files — need >50% to pass. ` +
          `TMDB_API_KEY set? First missing srcs:\n    ${firstOffenders}`,
      ).toBeGreaterThan(0.5)
    }
  })
}
