import { describe, expect, test } from "bun:test"
import { actionForId, initialInputMethod, inputSources, remotePlayer, shellLeave } from "../index"
import { Action } from "../core/index.js"
import { inputConfig } from "../config"
import { scrollGlider } from "../../scroll_glider"
import { Context, buildNavGraph, resolveCursorStart } from "../core/index"

describe("App config", () => {
  test("has all required context selectors", () => {
    expect(inputConfig.contextSelectors[Context.GRID]).toBeDefined()
    expect(inputConfig.contextSelectors[Context.MODAL]).toBeDefined()
    expect(inputConfig.contextSelectors[Context.TOOLBAR]).toBeDefined()
    expect(inputConfig.contextSelectors.sidebar).toBeDefined()
    expect(inputConfig.contextSelectors.sections).toBeDefined()
    expect(inputConfig.contextSelectors[Context.ZONE_TABS]).toBeDefined()
  })

  // The page's scroll motion has one owner. The DOM writer glides toward
  // the focused card with this instance; the scroll row hook glides on an
  // arrow press with the same one, so the orchestrator's wheel rule
  // (cancel every glide) reaches both and a cursor key mid-glide retargets
  // rather than races.
  test("hands the page's one glider to the DOM writer", () => {
    expect(inputConfig.glider).toBe(scrollGlider)
    expect(typeof scrollGlider.glide).toBe("function")
    expect(typeof scrollGlider.cancelAll).toBe("function")
  })

  test("has layouts for all zones", () => {
    expect(inputConfig.layouts.library).toBeDefined()
    expect(inputConfig.layouts.settings).toBeDefined()
    expect(inputConfig.layouts.status).toBeDefined()
    expect(inputConfig.layouts.guide).toBeDefined()
  })

  test("has cursor start priority for all zones", () => {
    expect(inputConfig.cursorStartPriority.library).toBeDefined()
    expect(inputConfig.cursorStartPriority.settings).toBeDefined()
    expect(inputConfig.cursorStartPriority.status).toBeDefined()
  })

  test("setup tour is a sidebar-less wizard that starts in the step card", () => {
    expect(inputConfig.layouts.setup).toBeDefined()
    expect(inputConfig.layouts.setup.grid).toBeDefined()
    expect(inputConfig.layouts.setup.sidebar).toBeUndefined()
    expect(inputConfig.cursorStartPriority.setup[0]).toBe("grid")
  })

  test("setup behavior resolves and does not activate on focus", () => {
    const behavior = inputConfig.createBehavior("setup")
    expect(behavior).not.toBeNull()
    expect(behavior.activateOnFocus ?? []).toEqual([])
  })

  test("has primaryMenu set", () => {
    expect(inputConfig.primaryMenu).toBe("sidebar")
  })

  test("settings behavior has activateOnFocus for sections", () => {
    const behavior = inputConfig.createBehavior("settings")
    expect(behavior.activateOnFocus).toContain("sections")
  })

  test("has instanceTypes for sidebar and sections", () => {
    expect(inputConfig.instanceTypes.sidebar).toBe(Context.MENU)
    expect(inputConfig.instanceTypes.sections).toBe(Context.MENU)
  })

  test("guide behavior + chapter/outline menus resolve", () => {
    const behavior = inputConfig.createBehavior("guide")
    expect(behavior).not.toBeNull()
    expect(behavior.activateOnFocus).toContain("guide_chapters")
    expect(inputConfig.instanceTypes.guide_chapters).toBe(Context.MENU)
    expect(inputConfig.instanceTypes.guide_outline).toBe(Context.MENU)
    expect(inputConfig.cursorStartPriority.guide).toBeDefined()
    expect(inputConfig.alwaysPopulated).toContain("guide_chapters")
  })

  // The sidebar is counted, not assumed: the profile door and the setup tour
  // render none, and its absence is what tells BACK there is no menu to enter.
  test("the sidebar is counted, the settings sections are always there", () => {
    expect(inputConfig.alwaysPopulated).not.toContain("sidebar")
    expect(inputConfig.alwaysPopulated).toContain("sections")
  })

  test("has activeMarkers", () => {
    expect(inputConfig.activeMarkers.length).toBeGreaterThan(0)
  })

  test("has createBehavior function", () => {
    expect(typeof inputConfig.createBehavior).toBe("function")
  })

  test("createBehavior returns library behavior", () => {
    const behavior = inputConfig.createBehavior("library")
    expect(behavior).not.toBe(null)
    expect(typeof behavior.onClear).toBe("function")
  })

  test("createBehavior returns settings behavior", () => {
    const behavior = inputConfig.createBehavior("settings")
    expect(behavior).not.toBe(null)
  })

  test("createBehavior returns status behavior", () => {
    const behavior = inputConfig.createBehavior("status")
    expect(behavior).not.toBe(null)
  })

  test("createBehavior returns null for unknown", () => {
    expect(inputConfig.createBehavior("unknown")).toBe(null)
  })

  test("context selectors keys match cursor start priority contexts", () => {
    for (const zone of Object.keys(inputConfig.cursorStartPriority)) {
      for (const context of inputConfig.cursorStartPriority[zone]) {
        expect(inputConfig.contextSelectors[context]).toBeDefined()
      }
    }
  })
})

describe("Downloads page nav (real config)", () => {
  // One tab's content renders at a time: the zone tabs route down into
  // whichever content zone the active tab populated.
  const activityView = { zone_tabs: 3, drafts: 1, pursuits: 3, other_downloads: 2, sidebar: 4 }

  test("Activity view: the tabs top the page and route into drafts → pursuits → other downloads", () => {
    const graph = buildNavGraph("downloads", activityView, inputConfig)
    expect(graph.zone_tabs.up).toBeUndefined()
    expect(graph.zone_tabs.down).toBe("drafts")
    expect(graph.drafts.down).toBe("pursuits")
    expect(graph.pursuits.down).toBe("other_downloads")
    expect(graph.other_downloads.up).toBe("pursuits")
    expect(resolveCursorStart("downloads", activityView, inputConfig)).toBe("pursuits")
  })

  test("History view: tabs route into the ledger; sidebar falls through to it", () => {
    const counts = { zone_tabs: 3, ledger: 5, sidebar: 4 }
    const graph = buildNavGraph("downloads", counts, inputConfig)
    expect(graph.zone_tabs.down).toBe("ledger")
    expect(graph.ledger.up).toBe("zone_tabs")
    expect(graph.sidebar.right).toBe("ledger")
  })

  test("Release search view: the tabs route into the search box, the box into its results", () => {
    const counts = { zone_tabs: 3, omnibox: 3, grid: 8, sidebar: 4 }
    const graph = buildNavGraph("downloads", counts, inputConfig)
    expect(graph.zone_tabs.down).toBe("omnibox")
    expect(graph.omnibox.up).toBe("zone_tabs")
    expect(graph.omnibox.down).toBe("grid")
    expect(graph.grid.up).toBe("omnibox")
    expect(resolveCursorStart("downloads", counts, inputConfig)).toBe("zone_tabs")
  })

  test("nothing in flight: the sidebar enters the tabs, the cursor starts there", () => {
    const counts = { zone_tabs: 3, sidebar: 4 }
    const graph = buildNavGraph("downloads", counts, inputConfig)
    expect(graph.sidebar.right).toBe("zone_tabs")
    expect(resolveCursorStart("downloads", counts, inputConfig)).toBe("zone_tabs")
  })

  test("no downloads context has a left edge — the sidebar is BACK's job", () => {
    const counts = {
      omnibox: 2, zone_tabs: 2, grid: 2,
      drafts: 1, pursuits: 3, ledger: 5, other_downloads: 1, sidebar: 4,
    }
    const graph = buildNavGraph("downloads", counts, inputConfig)
    for (const context of [
      "omnibox",
      "zone_tabs",
      "grid",
      "drafts",
      "pursuits",
      "ledger",
      "other_downloads",
    ]) {
      expect(graph[context].left).toBeUndefined()
    }
    // The node BACK checks for is still declared
    expect(graph.sidebar).toBeDefined()
  })
})

describe("Guide page nav (real config)", () => {
  const populated = { guide_chapters: 22, guide_outline: 4, sidebar: 7 }

  test("chapters: right to outline; outline left to chapters; no sidebar edge", () => {
    const graph = buildNavGraph("guide", populated, inputConfig)
    expect(graph.guide_chapters.right).toBe("guide_outline")
    expect(graph.guide_chapters.left).toBeUndefined()
    expect(graph.guide_outline.left).toBe("guide_chapters")
  })

  test("sidebar enters the chapter list; cursor starts there", () => {
    const graph = buildNavGraph("guide", populated, inputConfig)
    expect(graph.sidebar.right).toBe("guide_chapters")
    expect(resolveCursorStart("guide", populated, inputConfig)).toBe("guide_chapters")
  })

  test("no outline (short chapter / below xl): right from chapters has no target", () => {
    const counts = { guide_chapters: 22, guide_outline: 0, sidebar: 7 }
    const graph = buildNavGraph("guide", counts, inputConfig)
    expect(graph.guide_chapters.right).toBeUndefined()
    expect(resolveCursorStart("guide", counts, inputConfig)).toBe("guide_chapters")
  })
})

// The detail modal's body swaps per sub-view: the episode list is a tree, but
// the Cast view is a photo grid, so it navigates as its own SHELF-typed region
// (geometry answers adjacency across the grid sections and the Show more
// button). Only one body zone is in the DOM at a time; the candidate lists in
// the overlay layout route DOWN to whichever one is populated.
describe("Detail overlay cast region (real config)", () => {
  const openDetail = counts =>
    buildNavGraph("library", counts, {
      ...inputConfig,
      overlayLayout: inputConfig.overlays.detail.layout,
    })

  test("the tracking block is a toolbar under the detail list: DOWN from the list enters it, UP climbs back (UIDR-035)", () => {
    expect(inputConfig.instanceTypes.detail_tracking).toBe(Context.TREE)
    expect(inputConfig.contextSelectors.detail_tracking).toBe("[data-nav-zone='detail_tracking'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).toContain("detail_tracking")
    const graph = openDetail({ detail_actions: 3, detail_list: 8, detail_tracking: 5, grid: 12, sidebar: 7 })
    expect(graph.detail_list.down).toBe("detail_tracking")
    expect(graph.detail_tracking.up).toBe("detail_list")
    expect(graph.detail_tracking.back).toBe("detail_actions")
  })

  test("the Caught up row's open list is a tree nested in the tracking card: DOWN enters it, UP and BACK return to the card", () => {
    expect(inputConfig.instanceTypes.detail_tracking_menu).toBe(Context.TREE)
    expect(inputConfig.contextSelectors.detail_tracking_menu).toBe("[data-nav-zone='detail_tracking_menu'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).not.toContain("detail_tracking_menu")
    const graph = openDetail({ detail_actions: 3, detail_tracking: 5, detail_tracking_menu: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_tracking.down).toBe("detail_tracking_menu")
    expect(graph.detail_tracking_menu.up).toBe("detail_tracking")
    expect(graph.detail_tracking_menu.back).toBe("detail_tracking")
  })

  test("a film's Letterboxd ratings are a stop between the action row and what is below, both ways", () => {
    const graph = openDetail({ detail_actions: 3, detail_letterboxd: 1, detail_cast: 24, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_letterboxd")
    expect(graph.detail_letterboxd.down).toBe("detail_cast")
    expect(graph.detail_cast.up).toBe("detail_letterboxd")
    expect(graph.detail_letterboxd.up).toBe("detail_actions")
    expect(graph.detail_letterboxd.back).toBe("detail_actions")
  })

  test("the cast filter sits between the action row and the cast grid", () => {
    expect(inputConfig.instanceTypes.detail_cast_filter).toBe(Context.TOOLBAR)
    expect(inputConfig.contextSelectors.detail_cast_filter).toBe("[data-nav-zone='detail_cast_filter'] [data-nav-item]")
    const graph = openDetail({ detail_actions: 3, detail_cast_filter: 1, detail_cast: 24, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_cast_filter")
    expect(graph.detail_cast_filter.down).toBe("detail_cast")
    expect(graph.detail_cast.up).toBe("detail_cast_filter")
    expect(graph.detail_cast_filter.up).toBe("detail_actions")
    expect(graph.detail_cast_filter.back).toBe("detail_actions")
  })

  test("the cast body is a shelf-typed region of the detail overlay", () => {
    expect(inputConfig.instanceTypes.detail_cast).toBe(Context.SHELF)
    expect(inputConfig.contextSelectors.detail_cast).toBe("[data-nav-zone='detail_cast'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).toContain("detail_cast")
  })

  test("cast view showing: down from the action row enters the cast grid, BACK climbs out", () => {
    const graph = openDetail({ detail_actions: 3, detail_list: 0, detail_cast: 24, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_cast")
    expect(graph.detail_cast.back).toBe("detail_actions")
  })

  // Unlike the tree — where up at the top deliberately stays put and BACK is
  // the way out — a spatial grid has a geometric "above": the action row. UP
  // from the top row climbs to it.
  test("cast view showing: up from the top row climbs to the action row", () => {
    const graph = openDetail({ detail_actions: 3, detail_list: 0, detail_cast: 24, grid: 12, sidebar: 7 })
    expect(graph.detail_cast.up).toBe("detail_actions")
  })

  test("episode list showing: down still enters the tree", () => {
    const graph = openDetail({ detail_actions: 3, detail_list: 20, detail_cast: 0, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_list")
  })

  // An unowned title's Download control opens a glass menu inside the action
  // row (UIDR-043): the list is its own tree region, present only while
  // open. DOWN from the row enters it ahead of any body; BACK returns to the
  // row (the list's dismiss event closes it); when it is closed the candidate
  // lists fall through to the body as before.
  test("the open download menu is a tree region nested in the action row: DOWN enters it, BACK climbs out", () => {
    expect(inputConfig.instanceTypes.detail_menu).toBe(Context.TREE)
    expect(inputConfig.contextSelectors.detail_menu).toBe("[data-nav-zone='detail_menu'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).toContain("detail_menu")
    const graph = openDetail({ detail_actions: 3, detail_menu: 2, detail_tracking: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_menu")
    expect(graph.detail_menu.up).toBe("detail_actions")
    expect(graph.detail_menu.down).toBe("detail_tracking")
    expect(graph.detail_menu.back).toBe("detail_actions")
  })

  test("with the menu closed, DOWN from the action row falls through to the tracking card", () => {
    const graph = openDetail({ detail_actions: 3, detail_menu: 0, detail_tracking: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_tracking")
  })

  // The social capsule sits in the hero's upper right, above the action
  // row: UP from the row reaches it, DOWN and BACK return to the row. While
  // the social panel is open, its zone's dismiss event closes it on BACK.
  // It is never the entry: the modal opens on the action row.
  test("the social capsule is a toolbar region above the action row", () => {
    expect(inputConfig.instanceTypes.detail_social).toBe(Context.TOOLBAR)
    expect(inputConfig.contextSelectors.detail_social).toBe("[data-nav-zone='detail_social'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).not.toContain("detail_social")
    const graph = openDetail({ detail_social: 1, detail_actions: 3, detail_tracking: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.up).toBe("detail_social")
    expect(graph.detail_social.down).toBe("detail_actions")
    expect(graph.detail_social.back).toBe("detail_actions")
  })

  test("with no capsule, UP from the action row goes nowhere", () => {
    const graph = openDetail({ detail_social: 0, detail_actions: 3, detail_tracking: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.up).toBeUndefined()
  })

  // The finish prompt (UIDR-052) sits between the hero and the action row
  // after a finished movie, and is where a modal opened by one lands. It
  // has no `back` edge: BACK from it closes the modal.
  test("the finish prompt is the entry toolbar between the capsule and the action row", () => {
    expect(inputConfig.instanceTypes.detail_finish).toBe(Context.TOOLBAR)
    expect(inputConfig.contextSelectors.detail_finish).toBe("[data-nav-zone='detail_finish'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry[0]).toBe("detail_finish")
    const graph = openDetail({ detail_social: 1, detail_finish: 3, detail_actions: 3, detail_tracking: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.up).toBe("detail_finish")
    expect(graph.detail_finish.up).toBe("detail_social")
    expect(graph.detail_finish.down).toBe("detail_actions")
    expect(graph.detail_finish.back).toBeUndefined()
    expect(graph.detail_social.down).toBe("detail_finish")
  })

  test("without the finish prompt, the capsule and the action row meet as before", () => {
    const graph = openDetail({ detail_social: 1, detail_finish: 0, detail_actions: 3, detail_tracking: 4, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.up).toBe("detail_social")
    expect(graph.detail_social.down).toBe("detail_actions")
  })
})

// The plan modal (UIDR-029 as amended 2026-11-06; campaign plan-modal):
// on the board, the head (the verdict's controls) over the lines — the
// manifest, a TREE whose items are lines with their controls and cells as
// sub-items — with the actions in the frame's foot, a TOOLBAR pinned at
// the panel's bottom, outside the scroll. Nothing but the picker's open
// menu declares a `back` edge: BACK dismisses the modal from anywhere
// else. The other stages (targeting, movie confirm) put their controls in
// `plan_body` and their Cancel + Download in the foot; the error stage's
// one Close is in the body. The board opens on its lines — the first
// line's own control commits nothing.
describe("Plan overlay regions (real config)", () => {
  const openPlan = counts =>
    buildNavGraph("downloads", counts, {
      ...inputConfig,
      overlayLayout: inputConfig.overlays.plan.layout,
    })

  test("head, lines and body are trees, the foot a toolbar; entry prefers the lines, then body, head, foot", () => {
    expect(inputConfig.instanceTypes.plan_head).toBe(Context.TREE)
    expect(inputConfig.instanceTypes.plan_lines).toBe(Context.TREE)
    expect(inputConfig.instanceTypes.plan_body).toBe(Context.TREE)
    expect(inputConfig.instanceTypes.plan_foot).toBe(Context.TOOLBAR)
    expect(inputConfig.instanceTypes.plan_grid).toBeUndefined()
    expect(inputConfig.overlays.plan.entry).toEqual(["plan_lines", "plan_body", "plan_head", "plan_foot"])
    expect(inputConfig.contextSelectors.plan_lines).toBe("[data-nav-zone='plan_lines'] [data-nav-item]")
    expect(inputConfig.contextSelectors.plan_foot).toBe("[data-nav-zone='plan_foot'] [data-nav-item]")
  })

  test("the board: down from the head enters the lines, down from the lines the foot, and back up", () => {
    const graph = openPlan({ plan_head: 1, plan_lines: 4, plan_foot: 2, sidebar: 7 })
    expect(graph.plan_head.down).toBe("plan_lines")
    expect(graph.plan_lines.down).toBe("plan_foot")
    expect(graph.plan_foot.up).toBe("plan_lines")
    expect(graph.plan_lines.up).toBe("plan_head")
  })

  test("a head with no control (nothing accepted) hands the foot straight to the lines", () => {
    const graph = openPlan({ plan_head: 0, plan_lines: 4, plan_foot: 2, sidebar: 7 })
    expect(graph.plan_lines.up).toBeUndefined()
    expect(graph.plan_foot.up).toBe("plan_lines")
  })

  test("the picker: body over foot, no head or lines", () => {
    const graph = openPlan({ plan_head: 0, plan_lines: 0, plan_body: 6, plan_foot: 2, sidebar: 7 })
    expect(graph.plan_body.down).toBe("plan_foot")
    expect(graph.plan_foot.up).toBe("plan_body")
  })

  // The picker's Download is a split button (spec 2026-09-23 follow-up) in
  // the foot: its open menu is a tree region nested in the foot, present
  // only while open — DOWN from the foot enters it, BACK returns to the foot
  // and, through the list's dismiss event, closes it. The one back edge.
  test("the picker's open Download menu is a tree region nested in the foot: DOWN enters it, BACK climbs out", () => {
    expect(inputConfig.instanceTypes.plan_menu).toBe(Context.TREE)
    expect(inputConfig.contextSelectors.plan_menu).toBe("[data-nav-zone='plan_menu'] [data-nav-item]")
    const graph = openPlan({ plan_head: 0, plan_lines: 0, plan_body: 6, plan_foot: 2, plan_menu: 1, sidebar: 7 })
    expect(graph.plan_foot.down).toBe("plan_menu")
    expect(graph.plan_menu.up).toBe("plan_foot")
    expect(graph.plan_menu.back).toBe("plan_foot")
  })

  test("no other region declares a back edge — BACK dismisses the modal from anywhere else", () => {
    const graph = openPlan({ plan_head: 1, plan_lines: 4, plan_foot: 2, plan_menu: 0, sidebar: 7 })
    expect(graph.plan_head.back).toBeUndefined()
    expect(graph.plan_lines.back).toBeUndefined()
    expect(graph.plan_foot.back).toBeUndefined()
    expect(graph.plan_foot.down).toBeUndefined()
  })
})

// The Manage sub-view's toolbar card is a horizontal strip (Delete all,
// Rematch, Refresh artwork, the ID links) — walking it vertically as tree
// items made DOWN step sideways. It is its own TOOLBAR-typed region: LEFT/
// RIGHT move along the card, DOWN drops past it into the folder ledger, UP
// climbs back to the action row (a toolbar is spatial — it has an "above").
// The region only exists while Manage is showing; empty, the candidate lists
// route DOWN straight to whichever body is populated, as before.
describe("Detail overlay Manage tools region (real config)", () => {
  const openDetail = counts =>
    buildNavGraph("library", counts, {
      ...inputConfig,
      overlayLayout: inputConfig.overlays.detail.layout,
    })

  test("the manage toolbar is a toolbar-typed region of the detail overlay", () => {
    expect(inputConfig.instanceTypes.manage_tools).toBe(Context.TOOLBAR)
    expect(inputConfig.contextSelectors.manage_tools).toBe("[data-nav-zone='manage_tools'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).toContain("manage_tools")
  })

  // The ledger is its OWN tree region, not a reuse of detail_list: per-context
  // cursor memory is keyed by context name, so sharing the name meant moving
  // through the Manage ledger overwrote the episode list's remembered
  // position — coming back to Episodes then entered at the ledger's index
  // instead of the resume episode.
  test("the manage ledger is a tree-typed region distinct from the episode list", () => {
    expect(inputConfig.instanceTypes.manage_list).toBe(Context.TREE)
    expect(inputConfig.contextSelectors.manage_list).toBe("[data-nav-zone='manage_list'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).toContain("manage_list")
  })

  test("the toolbar enters on Refresh from TMDB, never on Delete all", () => {
    expect(inputConfig.entryDefaults.manage_tools).toBe("#manage-refresh-from-tmdb")
  })

  test("manage showing: down from the action row lands on the toolbar, then the ledger", () => {
    const graph = openDetail({ detail_actions: 3, manage_tools: 5, manage_list: 12, detail_list: 0, detail_cast: 0, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("manage_tools")
    expect(graph.manage_tools.down).toBe("manage_list")
  })

  test("manage showing: up and BACK climb from the toolbar to the action row", () => {
    const graph = openDetail({ detail_actions: 3, manage_tools: 5, manage_list: 12, detail_list: 0, detail_cast: 0, grid: 12, sidebar: 7 })
    expect(graph.manage_tools.up).toBe("detail_actions")
    expect(graph.manage_tools.back).toBe("detail_actions")
  })

  test("other sub-views: with no toolbar, down falls through to the body", () => {
    const graph = openDetail({ detail_actions: 3, manage_tools: 0, manage_list: 0, detail_list: 20, detail_cast: 0, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_list")
  })

  // UP from a tree's top row climbs to whatever sits spatially above it:
  // the ledger to the Manage toolbar card, the episode list to the action row.
  test("up from a tree top climbs to what sits above it", () => {
    const manage = openDetail({ detail_actions: 3, manage_tools: 5, manage_list: 12, detail_list: 0, detail_cast: 0, grid: 12, sidebar: 7 })
    expect(manage.manage_list.up).toBe("manage_tools")
    expect(manage.manage_list.back).toBe("detail_actions")

    const episodes = openDetail({ detail_actions: 3, manage_tools: 0, manage_list: 0, detail_list: 20, detail_cast: 0, grid: 12, sidebar: 7 })
    expect(episodes.detail_list.up).toBe("detail_actions")
  })
})

// The collection modal's poster rail (UIDR-023) is the picker between the
// action row and the body: a horizontal strip of member tiles, so it is a
// TOOLBAR-typed region — LEFT/RIGHT walk it, DOWN drops past it into
// whichever body is populated (a collection's body is its extras list), UP
// and BACK climb to the action row. The region only exists for collections;
// empty, every candidate list falls through past it.
describe("Detail overlay collection rail region (real config)", () => {
  const openDetail = counts =>
    buildNavGraph("library", counts, {
      ...inputConfig,
      overlayLayout: inputConfig.overlays.detail.layout,
    })

  test("the rail is a toolbar-typed region of the detail overlay", () => {
    expect(inputConfig.instanceTypes.detail_rail).toBe(Context.TOOLBAR)
    expect(inputConfig.contextSelectors.detail_rail).toBe("[data-nav-zone='detail_rail'] [data-nav-item]")
    expect(inputConfig.overlays.detail.entry).toContain("detail_rail")
  })

  test("collection showing: down from the action row lands on the rail, then the extras body", () => {
    const graph = openDetail({ detail_actions: 4, detail_rail: 3, detail_list: 2, detail_cast: 0, manage_tools: 0, manage_list: 0, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_rail")
    expect(graph.detail_rail.down).toBe("detail_list")
    expect(graph.detail_rail.up).toBe("detail_actions")
    expect(graph.detail_rail.back).toBe("detail_actions")
  })

  test("cast view showing: up from the cast grid climbs to the rail before the action row", () => {
    const graph = openDetail({ detail_actions: 4, detail_rail: 3, detail_list: 0, detail_cast: 24, manage_tools: 0, manage_list: 0, grid: 12, sidebar: 7 })
    expect(graph.detail_cast.up).toBe("detail_rail")
    expect(graph.detail_actions.down).toBe("detail_rail")
  })

  test("no rail (non-collection): every list falls through past it", () => {
    const graph = openDetail({ detail_actions: 4, detail_rail: 0, detail_list: 20, detail_cast: 0, manage_tools: 0, manage_list: 0, grid: 12, sidebar: 7 })
    expect(graph.detail_actions.down).toBe("detail_list")
    expect(graph.detail_list.up).toBe("detail_actions")
  })

  test("the rail enters at the selected member's tile", () => {
    expect(inputConfig.entryDefaults.detail_rail).toBe("[data-selected]")
  })

  test("an unowned title's action row enters on the Download menu toggle, never on Download", () => {
    expect(inputConfig.entryDefaults.detail_actions).toBe("#detail-download-toggle")
  })
})

// The one copy of the catalog's ids outside Elixir, kept as a pin: a binding
// the catalog carries but this mapping lacks would bind silently to nothing.
describe("actionForId", () => {
  test("maps every catalog id to an action", () => {
    expect(
      Object.fromEntries(
        [
          "navigate_up", "navigate_down", "navigate_left", "navigate_right",
          "select", "back", "clear", "zone_next", "zone_prev", "play",
          "play_pause", "seek_forward", "seek_back", "track_menu",
        ].map(id => [id, actionForId(id)])
      )
    ).toEqual({
      navigate_up: Action.NAVIGATE_UP,
      navigate_down: Action.NAVIGATE_DOWN,
      navigate_left: Action.NAVIGATE_LEFT,
      navigate_right: Action.NAVIGATE_RIGHT,
      select: Action.SELECT,
      back: Action.BACK,
      clear: Action.CLEAR,
      zone_next: Action.ZONE_NEXT,
      zone_prev: Action.ZONE_PREV,
      play: Action.PLAY,
      play_pause: Action.PLAY_PAUSE,
      seek_forward: Action.SEEK_FORWARD,
      seek_back: Action.SEEK_BACK,
      track_menu: Action.MENU,
    })
    expect(actionForId("nope")).toBe(null)
  })
})

describe("shellLeave", () => {
  test("is the TV shell's leave when the page runs inside the TV app", () => {
    let left = 0
    const leave = shellLeave({ MediaCentaurTV: { leave: () => { left++ } } })
    leave()
    expect(left).toBe(1)
  })

  test("is absent in a browser, which has no shell to leave", () => {
    expect(shellLeave({})).toBeUndefined()
  })
})

describe("remotePlayer", () => {
  test("is true on a page served to a remote player (the TV app)", () => {
    expect(remotePlayer({ dataset: { player: "remote" } })).toBe(true)
  })

  test("is false on the host, whose page carries no player", () => {
    expect(remotePlayer({ dataset: {} })).toBe(false)
  })
})

// The device a page is served to says which input sources the page starts.
// A remote player (the TV app) has no gamepad, so its page starts no gamepad
// source: no `gamepadconnected` listener, and so no Chromium gamepad polling
// thread beside the glide (tv-performance campaign, decision 6).
describe("initialInputMethod", () => {
  test("a touch screen starts with the pointer", () => {
    expect(initialInputMethod(() => ({ matches: true }))).toBe("mouse")
  })

  test("any other screen starts with the keyboard's cursor", () => {
    expect(initialInputMethod(() => ({ matches: false }))).toBe("keyboard")
  })
})

describe("inputSources", () => {
  const keyboard = () => "keyboard"
  const gamepad = () => "gamepad"

  test("a remote player's page starts the keyboard source alone", () => {
    expect(inputSources(true, { keyboard, gamepad })).toEqual([keyboard])
  })

  test("the host's page starts both", () => {
    expect(inputSources(false, { keyboard, gamepad })).toEqual([keyboard, gamepad])
  })
})
