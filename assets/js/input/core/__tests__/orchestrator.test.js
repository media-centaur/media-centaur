import { describe, expect, test, beforeEach, mock } from "bun:test"
import { Orchestrator } from "../orchestrator"
import { KeyboardSource } from "../keyboard"
import { Context } from "../focus_context"
import { Action } from "../actions"

// Test config — provides all config the orchestrator needs. Mirrors the app
// config's topology: no content context has a left edge to the sidebar
// (reaching the main menu is BACK's job), but every zone still declares the
// sidebar node BACK checks for.
const TEST_LAYOUTS = {
  watching: {
    zone_tabs: { down: ["grid"] },
    grid:      { up: ["zone_tabs"] },
    sidebar:   { right: ["grid", "zone_tabs"] },
  },
  library: {
    zone_tabs: { down: ["toolbar", "grid"] },
    toolbar:   { up: ["zone_tabs"],          down: ["grid"] },
    grid:      { up: ["toolbar", "zone_tabs"] },
    sidebar:   { right: ["grid", "toolbar", "zone_tabs"] },
  },
  upcoming: {
    zone_tabs: { down: ["upcoming"] },
    upcoming:  { up: ["zone_tabs"] },
    grid:      { up: ["upcoming", "zone_tabs"], left: ["upcoming"] },
    sidebar:   { right: ["upcoming", "grid", "zone_tabs"] },
  },
  settings: {
    sections:  { right: ["grid"] },
    grid:      { left: ["sections"] },
    sidebar:   { right: ["sections", "grid"] },
  },
  home: {
    hero:      { down: ["continue", "recently", "coming_up"] },
    continue:  { up: ["hero"], down: ["recently", "coming_up"] },
    recently:  { up: ["continue", "hero"], down: ["coming_up"] },
    coming_up: { up: ["recently", "continue", "hero"] },
    sidebar:   { right: ["hero", "continue", "recently", "coming_up"] },
  },
}

const TEST_CONFIG = {
  contextSelectors: {
    grid: "[data-nav-zone='grid'] [data-nav-item]",
    toolbar: "[data-nav-zone='toolbar'] [data-nav-item]",
    zone_tabs: "[data-nav-zone='zone-tabs'] [data-nav-item]",
    sidebar: "[data-nav-zone='sidebar'] [data-nav-item]",
    sections: "[data-nav-zone='sections'] [data-nav-item]",
    upcoming: "[data-nav-zone='upcoming'] > [data-nav-item]",
    hero: "[data-nav-zone='hero'] [data-nav-item]",
    continue: "[data-nav-zone='continue'] [data-nav-item]",
    recently: "[data-nav-zone='recently'] [data-nav-item]",
    coming_up: "[data-nav-zone='coming_up'] [data-nav-item]",
    modal: "[data-detail-mode='modal'] [data-nav-item]",
  },
  instanceTypes: {
    sidebar: "menu", sections: "menu", upcoming: "menu",
    hero: "shelf", continue: "shelf", recently: "shelf", coming_up: "shelf",
  },
  primaryMenu: "sidebar",
  layouts: TEST_LAYOUTS,
  cursorStartPriority: {
    watching:  ["grid", "zone_tabs", "sidebar"],
    library:   ["grid", "toolbar", "zone_tabs", "sidebar"],
    upcoming:  ["upcoming", "grid", "zone_tabs", "sidebar"],
    settings:  ["sections", "grid", "sidebar"],
    home:      ["hero", "continue", "recently", "coming_up", "sidebar"],
  },
  alwaysPopulated: ["sidebar", "sections"],
  activeMarkers: [".sidebar-link-active", ".zone-tab-active", ".menu-item-active", ".segmented-control [aria-pressed='true']"],
}

/**
 * Mock DomReader — returns controllable values for all reader methods.
 */
function createMockReader(overrides = {}) {
  return {
    getZone: () => "watching",
    getPresentation: () => null,
    getSortOrder: () => null,
    getGridColumnCount: () => 4,
    getItemCount: () => 8,
    getFocusedIndex: () => 0,
    getCurrentFocusedItem: () => null,
    getActiveZoneTabIndex: () => 0,
    getActiveItemIndex: () => -1,
    getZoneTabCount: () => 2,
    getPageBehavior: () => null,
    getCurrentFocusedSubItem: () => null,
    getItemAt: () => null,
    hasForeignFocus: () => false,
    isDetailNested: () => false,
    originOf: () => null,
    // Default geometry: one horizontal row of evenly spaced tiles. Shelf
    // navigation is spatial, so every shelf test needs rects, and a row is the
    // shape every shelf but the Coming Up mosaic actually has.
    getItemRects(context) {
      return rowRects(this.getItemCount(context))
    },
    ...overrides,
  }
}

/** A horizontal row of `n` equally sized tiles — the default shelf shape. */
function rowRects(n) {
  return Array.from({ length: n }, (_, i) => ({ x: i * 100, y: 0, width: 90, height: 60 }))
}

/**
 * Mock DomWriter — records all calls for assertion.
 */
function createMockWriter() {
  const calls = []
  const writer = new Proxy({}, {
    get(_, prop) {
      return (...args) => {
        calls.push({ method: prop, args })
      }
    },
  })
  return { writer, calls }
}

/**
 * Mock globals (document, sessionStorage, requestAnimationFrame).
 */
function createMockGlobals() {
  const listeners = {}
  const storage = {}
  const rafCallbacks = []

  return {
    document: {
      hidden: false,
      addEventListener(type, fn) {
        listeners[type] = listeners[type] || []
        listeners[type].push(fn)
      },
      removeEventListener(type, fn) {
        if (listeners[type]) {
          listeners[type] = listeners[type].filter(f => f !== fn)
        }
      },
    },
    sessionStorage: {
      getItem(key) { return storage[key] ?? null },
      setItem(key, value) { storage[key] = value },
      removeItem(key) { delete storage[key] },
    },
    requestAnimationFrame(fn) { rafCallbacks.push(fn) },
    // Test helpers
    _listeners: listeners,
    _storage: storage,
    _rafCallbacks: rafCallbacks,
    _flushRAF() {
      const cbs = rafCallbacks.splice(0)
      cbs.forEach(fn => fn())
    },
    _dispatchKeyDown(key, opts = {}) {
      const event = {
        key,
        target: opts.target || { closest: () => null, tagName: "DIV" },
        ctrlKey: false,
        metaKey: false,
        altKey: false,
        preventDefault: mock(() => {}),
        stopPropagation: mock(() => {}),
        ...opts,
      }
      for (const fn of (listeners.keydown || [])) {
        fn(event)
      }
      return event
    },
    _dispatchMouseMove(x, y) {
      const event = { clientX: x, clientY: y }
      for (const fn of (listeners.mousemove || [])) {
        fn(event)
      }
      return event
    },
    _dispatchClick(target) {
      const event = { target }
      for (const fn of (listeners.click || [])) {
        fn(event)
      }
      return event
    },
    _dispatchWheel() {
      const event = { deltaY: 120 }
      for (const fn of (listeners.wheel || [])) {
        fn(event)
      }
      return event
    },
    _dispatchVisibilityChange() {
      for (const fn of (listeners.visibilitychange || [])) {
        fn()
      }
    },
  }
}

/** Mock behavior factory for tests that need behavior detection */
function mockCreateBehavior(name) {
  if (name === "library") {
    return {
      onAttach() {},
      onDetach() {},
      onClear: () => {},
      onSyncState: () => ({ clearGridMemory: false }),
    }
  }
  if (name === "settings" || name === "status" || name === "review") {
    return { onAttach() {}, onDetach() {} }
  }
  // Some behaviors (watch-history) deliberately omit onAttach/onDetach — the
  // mock must offer one so start() exercises the optional-hook path.
  if (name === "hookless") {
    return { onZoneChanged() {} }
  }
  return null
}

/**
 * Default source factory: creates a KeyboardSource wired to the orchestrator.
 * This mirrors the real app wiring — keyboard source driven by globals.document.
 */
function defaultSources() {
  return [
    (callbacks, globals) => new KeyboardSource({ document: globals.document, ...callbacks }),
  ]
}

function setup(readerOverrides = {}, configOverrides = {}) {
  const reader = createMockReader(readerOverrides)
  const { writer, calls } = createMockWriter()
  const globals = createMockGlobals()
  const system = new Orchestrator({
    reader,
    writer,
    globals,
    sources: defaultSources(),
    ...TEST_CONFIG,
    createBehavior: mockCreateBehavior,
    ...configOverrides,
  })
  return { system, reader, writer, calls, globals }
}

describe("Orchestrator", () => {
  describe("action routing", () => {
    test("arrow down in grid navigates to correct index", () => {
      const { system, reader, calls, globals } = setup({
        getFocusedIndex: () => 0,
        getItemCount: () => 8,
        getGridColumnCount: () => 4,
      })
      system.start({})
      calls.length = 0

      globals._dispatchKeyDown("ArrowDown")

      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args).toEqual([Context.GRID, 4])
    })

    test("Enter activates the focused element via click", () => {
      const clicked = mock(() => {})
      const mockElement = { click: clicked, dataset: {} }
      const { system, calls, globals } = setup({
        getCurrentFocusedItem: () => mockElement,
      })
      system.start({})
      calls.length = 0

      globals._dispatchKeyDown("Enter")
      expect(clicked).toHaveBeenCalled()
    })

    test("Escape in modal pushes close_detail event", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const { system, globals } = setup({
        getPresentation: () => "modal",
      })
      system.start(hookEl)

      globals._dispatchKeyDown("Escape")
      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
    })
  })

  describe("text input mode", () => {
    test("Enter on text input activates edit mode in keyboard source", () => {
      const { system, globals } = setup()
      system.start({})

      const input = { tagName: "INPUT", value: "", closest: () => null }
      const event = globals._dispatchKeyDown("Enter", { target: input })

      expect(event.preventDefault).toHaveBeenCalled()
      // Edit state is now in the keyboard source
      expect(system._sources[0]._inputEditing).toBe(true)
    })

    test("Escape on text input with value clears it", () => {
      const dispatchEvent = mock(() => {})
      const input = { tagName: "INPUT", value: "hello", closest: () => null, dispatchEvent }

      const { system, globals } = setup()
      system.start({})

      globals._dispatchKeyDown("Escape", { target: input })

      expect(input.value).toBe("")
      expect(dispatchEvent).toHaveBeenCalled()
    })
  })

  describe("context memory", () => {
    test("saves grid entity ID when navigating away", () => {
      const focusedCard = { dataset: { entityId: "abc-123" } }
      const { system, globals } = setup({
        getCurrentFocusedItem: () => focusedCard,
        getFocusedIndex: () => 0,
        getItemCount: () => 8,
        getGridColumnCount: () => 4,
      })
      system.start({})

      // Navigate up to hit the wall → triggers save
      globals._dispatchKeyDown("ArrowUp")

      expect(system._lastGridEntityId).toBe("abc-123")
    })
  })

  describe("sidebar persistence", () => {
    test("destroy persists sidebar context to sessionStorage", () => {
      const { system, globals } = setup()
      system.start({})
      system.focusMachine.forceContext("sidebar")
      system.destroy()

      expect(globals._storage["inputSystem:resumeSidebar"]).toBe("true")
    })

    test("start resumes sidebar context from sessionStorage", () => {
      const { system, calls, globals } = setup({
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 1 : -1,
      })
      globals.sessionStorage.setItem("inputSystem:resumeSidebar", "true")

      system.start({})

      expect(system.focusMachine.context).toBe("sidebar")
      expect(globals.sessionStorage.getItem("inputSystem:resumeSidebar")).toBe(null)

      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.some(c => c.args[0] === "sidebar" && c.args[1] === 1)).toBe(true)
    })

    test("destroy does not persist when not in sidebar", () => {
      const { system, globals } = setup()
      system.start({})
      system.destroy()
      expect(globals._storage["inputSystem:resumeSidebar"]).toBeUndefined()
    })

    test("destroy persists input method to sessionStorage", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, globals } = setup({}, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      system.start({})
      onInputCallback("gamepadbutton")
      system.destroy()

      expect(globals._storage["inputSystem:inputMethod"]).toBe("gamepad")
    })

    // A touch screen has no parked cursor to show: its page starts with
    // the pointer owning focus, so no ring is drawn before the first tap.
    test("start takes the configured initial input method", () => {
      const { system, calls } = setup({}, { initialInputMethod: "mouse" })

      system.start({})

      expect(system.inputDetector.current).toBe("mouse")
      expect(calls.some(c => c.method === "setInputMethod" && c.args[0] === "mouse")).toBe(true)
    })

    test("a method carried over from the previous page wins over the initial one", () => {
      const { system, globals } = setup({}, { initialInputMethod: "mouse" })
      globals.sessionStorage.setItem("inputSystem:inputMethod", "gamepad")

      system.start({})

      expect(system.inputDetector.current).toBe("gamepad")
    })

    test("start restores input method from sessionStorage", () => {
      const { system, calls, globals } = setup()
      globals.sessionStorage.setItem("inputSystem:inputMethod", "gamepad")

      system.start({})

      expect(system.inputDetector.current).toBe("gamepad")
      expect(globals.sessionStorage.getItem("inputSystem:inputMethod")).toBe(null)

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.some(c => c.args[0] === "gamepad")).toBe(true)
    })

    test("start with sidebar resume writes correct nav context", () => {
      const { system, calls, globals } = setup({
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 1 : -1,
      })
      globals.sessionStorage.setItem("inputSystem:resumeSidebar", "true")
      system.start({})

      // The last setNavContext call should be "sidebar", not "grid"
      const navCalls = calls.filter(c => c.method === "setNavContext")
      expect(navCalls.length).toBeGreaterThan(0)
      expect(navCalls[navCalls.length - 1].args[0]).toBe("sidebar")
    })

    test("gamepad detection during start does not write stale nav context", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls, globals } = setup({
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 1 : -1,
      }, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      globals.sessionStorage.setItem("inputSystem:resumeSidebar", "true")
      system.start({})

      // Simulate gamepad input detected after start (should not write stale "grid")
      onInputCallback("gamepadbutton")

      const navCalls = calls.filter(c => c.method === "setNavContext")
      // No setNavContext("grid") should appear after the final "sidebar"
      const lastSidebarIdx = navCalls.findLastIndex(c => c.args[0] === "sidebar")
      const staleGridAfter = navCalls.slice(lastSidebarIdx + 1).some(c => c.args[0] === "grid")
      expect(staleGridAfter).toBe(false)
    })

    test("context change from action syncs nav context", () => {
      const { system, calls, globals } = setup()
      system.start({})

      // Clear calls from start
      calls.length = 0

      // BACK from the grid enters the sidebar.
      globals._dispatchKeyDown("Escape")

      const navCalls = calls.filter(c => c.method === "setNavContext")
      expect(navCalls.some(c => c.args[0] === "sidebar")).toBe(true)
    })
  })

  describe("modal/drawer lifecycle", () => {
    test("modal appearing switches to modal context", () => {
      const { system, reader } = setup()
      system.start({})

      // Simulate modal appearing
      reader.getPresentation = () => "modal"
      system.onViewChanged()

      expect(system.focusMachine.context).toBe(Context.MODAL)
    })

    test("modal closing restores to grid and triggers origin focus restore", () => {
      const { system, reader, calls, globals } = setup()
      system.start({})

      // Simulate modal open
      reader.getPresentation = () => "modal"
      system.onViewChanged()
      expect(system.focusMachine.context).toBe(Context.MODAL)

      // Set an origin entity
      system._originEntityId = "origin-123"

      // Simulate modal close
      reader.getPresentation = () => null
      system.onViewChanged()

      expect(system.focusMachine.context).toBe(Context.GRID)
      // Origin focus restore is queued via rAF
      expect(globals._rafCallbacks.length).toBeGreaterThan(0)
    })
  })

  describe("zone cycling", () => {
    test("bracket keys cycle zone tabs", () => {
      const { system, calls, globals } = setup({
        getZoneTabCount: () => 3,
        getActiveZoneTabIndex: () => 0,
      })
      system.start({})
      calls.length = 0

      globals._dispatchKeyDown("]")

      const clickCalls = calls.filter(c => c.method === "clickZoneTab")
      expect(clickCalls.length).toBe(1)
      expect(clickCalls[0].args).toEqual([1])
    })
  })

  describe("page behavior integration", () => {
    test("detects and attaches page behavior from reader", () => {
      const { system } = setup({
        getPageBehavior: () => "library",
      })
      system.start({})

      expect(system._behavior).not.toBe(null)
      expect(system._behaviorName).toBe("library")
    })

    test("no behavior when reader returns null", () => {
      const { system } = setup({
        getPageBehavior: () => null,
      })
      system.start({})

      expect(system._behavior).toBe(null)
    })

    test("a viewing layer that appears after start is found by the next key, with no patch callback", () => {
      const { system, globals } = setup({
        getPageBehavior: () => null,
        hasViewing: () => false,
      })
      system.start({})
      expect(system._behaviorKey).toBe("null|false")

      // The layer arrives by a server push: nothing told the orchestrator.
      system.reader.hasViewing = () => true
      globals._dispatchKeyDown("ArrowLeft")

      expect(system._behaviorKey).toBe("null|true")
    })

    test("escape in a content context enters the sidebar — behaviors get no escape hook", () => {
      let escapeCalled = false
      const { system, globals } = setup({
        getPageBehavior: () => "library",
      })
      system.start({})

      // Even a behavior that still defines onEscape is ignored — BACK's
      // containment peeling is the state machine's, not the behavior's.
      system._behavior = {
        onEscape: () => { escapeCalled = true; return "sidebar" },
        onSyncState: () => ({ clearGridMemory: false }),
      }

      globals._dispatchKeyDown("Escape")

      expect(escapeCalled).toBe(false)
      expect(system.focusMachine.context).toBe("sidebar")
    })

    test("escape in modal still dismisses", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const { system, globals } = setup({
        getPageBehavior: () => "library",
        getPresentation: () => "modal",
      })
      system.start(hookEl)

      globals._dispatchKeyDown("Escape")
      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
    })

    test("syncState delegates to behavior for grid memory clear", () => {
      const { system } = setup({
        getPageBehavior: () => "library",
      })
      system.start({})

      system._behavior = {
        onSyncState: () => ({ clearGridMemory: true }),
      }
      system._lastGridEntityId = "should-clear"
      system._contextMemory[Context.GRID] = 5

      system.onViewChanged()

      expect(system._lastGridEntityId).toBe(null)
      expect(system._contextMemory[Context.GRID]).toBeUndefined()
    })

    test("behavior detached on destroy", () => {
      let detached = false
      const { system } = setup({
        getPageBehavior: () => "library",
      })
      system.start({})
      system._behavior = {
        onDetach: () => { detached = true },
        onSyncState: () => ({ clearGridMemory: false }),
      }

      system.destroy()
      expect(detached).toBe(true)
    })
  })

  describe("exit sidebar uses forceContext", () => {
    test("exit sidebar restores to pre-sidebar context", () => {
      const { system, calls } = setup({
        getItemCount: (ctx) => ctx === Context.TOOLBAR ? 5 : 8,        getActiveItemIndex: (ctx) => ctx === Context.TOOLBAR ? 2 : -1,
      })
      system.start({})

      // Set up: currently in sidebar, came from toolbar
      system.focusMachine.forceContext("sidebar")
      system._preSidebarContext = Context.TOOLBAR
      calls.length = 0

      system._executeExitSidebar()

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
      // Rail width is the user's preference — nav never touches it
      const sidebarCalls = calls.filter(c => c.method === "setSidebarState")
      expect(sidebarCalls.length).toBe(0)
    })

    test("BACK in the sidebar leaves the app when the shell can leave", () => {
      let left = 0
      const { system, globals } = setup({}, { leaveApp: () => { left++ } })
      system.start({})
      system.focusMachine.forceContext("sidebar")

      globals._dispatchKeyDown("Escape")

      expect(left).toBe(1)
      expect(system.focusMachine.context).toBe("sidebar")
    })

    test("BACK in the sidebar returns to content when the shell cannot leave", () => {
      const { system, globals } = setup({ getItemCount: () => 8 })
      system.start({})
      system.focusMachine.forceContext("sidebar")
      system._preSidebarContext = Context.GRID

      globals._dispatchKeyDown("Escape")

      expect(system.focusMachine.context).toBe(Context.GRID)
    })

    test("exit sidebar stays in sidebar when no content", () => {
      const { system } = setup({
        getItemCount: () => 0,
      })
      system.start({})
      system.focusMachine.forceContext("sidebar")

      system._executeExitSidebar()

      expect(system.focusMachine.context).toBe("sidebar")
    })

    test("exit sidebar goes to toolbar when grid is empty", () => {
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 3,        getActiveItemIndex: (ctx) => ctx === Context.TOOLBAR ? 0 : -1,
      })
      system.start({})
      system.focusMachine.forceContext("sidebar")
      system._preSidebarContext = null
      calls.length = 0

      system._executeExitSidebar()

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
    })
  })

  describe("empty context safety", () => {
    test("start with empty grid falls back to toolbar in library zone", () => {
      const { system } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 3,
      })
      system.start({})

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
    })

    test("start with empty grid falls back to zone_tabs in watching zone", () => {
      const { system } = setup({
        getZone: () => "watching",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 3,
      })
      system.start({})

      expect(system.focusMachine.context).toBe(Context.ZONE_TABS)
    })

    test("down from toolbar blocked when grid is empty", () => {
      const { system, calls, globals } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 3,
        getFocusedIndex: () => 0,
      })
      system.start({})
      system.focusMachine.forceContext(Context.TOOLBAR)
      calls.length = 0

      globals._dispatchKeyDown("ArrowDown")

      // Should stay in toolbar — no focus calls to grid
      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
      const gridFocusCalls = calls.filter(c =>
        (c.method === "focusFirst" && c.args[0] === Context.GRID) ||
        (c.method === "focusByIndex" && c.args[0] === Context.GRID)
      )
      expect(gridFocusCalls.length).toBe(0)
    })

    test("down from zone_tabs blocked when grid is empty in watching zone", () => {
      const { system, calls, globals } = setup({
        getZone: () => "watching",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 3,
        getFocusedIndex: () => 0,
      })
      system.start({})
      system.focusMachine.forceContext(Context.ZONE_TABS)
      calls.length = 0

      globals._dispatchKeyDown("ArrowDown")

      expect(system.focusMachine.context).toBe(Context.ZONE_TABS)
    })

    test("onViewChanged with newly empty grid falls back", () => {
      const itemCounts = { grid: 8, toolbar: 3, zone_tabs: 2, sidebar: 4, sections: 0, drawer: 0, modal: 0 }
      const { system, reader } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => itemCounts[ctx] ?? 0,
      })
      system.start({})
      expect(system.focusMachine.context).toBe(Context.GRID)

      // Simulate grid becoming empty (e.g., filter applied)
      itemCounts.grid = 0
      system.onViewChanged()

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
    })

    test("a newly empty context yields to the nav item the pointer focused", () => {
      // Search: a click puts focus in the search box while the cursor
      // sits on the hero; the results replace the hero. The cursor joins the
      // box instead of seizing focus for the cursor start (the results' clear
      // button), where the next Backspace would be CLEAR.
      const itemCounts = { grid: 8, toolbar: 3, zone_tabs: 2, sidebar: 4, sections: 0, drawer: 0, modal: 0 }
      const tab = { id: "clicked-tab" }
      let focused = null
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => itemCounts[ctx] ?? 0,
        getCurrentFocusedItem: () => focused,
        getFocusedIndex: (ctx) => (focused && ctx === "zone_tabs" ? 1 : -1),
      })
      system.start({})
      expect(system.focusMachine.context).toBe(Context.GRID)

      focused = tab
      itemCounts.grid = 0
      calls.length = 0
      system.onViewChanged()

      expect(system.focusMachine.context).toBe(Context.ZONE_TABS)
      expect(calls.filter(c => c.method.startsWith("focus"))).toEqual([])
    })
  })

  describe("BACK enters the sidebar; left walls stay walls", () => {
    test("left at index 0 in zone tabs stays put; BACK enters the sidebar", () => {
      const { system, calls, globals } = setup({
        getFocusedIndex: () => 0,
        getItemCount: () => 3,
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 0 : -1,
      })
      system.start({})
      system.focusMachine.forceContext(Context.ZONE_TABS)
      calls.length = 0

      system._handleAction(Action.NAVIGATE_LEFT)
      expect(system.focusMachine.context).toBe(Context.ZONE_TABS)

      system._handleAction(Action.BACK)
      expect(system.focusMachine.context).toBe("sidebar")
      expect(system._preSidebarContext).toBe(Context.ZONE_TABS)
    })

    test("left at index 0 in a home shelf stays put; BACK enters the sidebar", () => {
      const { system } = setup({
        getZone: () => "home",
        getFocusedIndex: () => 0,
        getItemCount: (ctx) => ctx === "sidebar" ? 4 : 3,
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 0 : -1,
      })
      system.start({})
      system.focusMachine.forceContext("continue")

      system._handleAction(Action.NAVIGATE_LEFT)
      expect(system.focusMachine.context).toBe("continue")

      system._handleAction(Action.BACK)
      expect(system.focusMachine.context).toBe("sidebar")
      expect(system._preSidebarContext).toBe("continue")
    })
  })

  describe("upcoming mini-month (TOOLBAR companion to the rail)", () => {
    // The mini-month is a TOOLBAR instance to the RIGHT of the rail, so up/down
    // and left-wall must follow its OWN graph edges rather than the standard
    // top-left-toolbar assumptions (up→zone_tabs, down→grid, left→sidebar).
    const upcomingConfig = {
      instanceTypes: {
        ...TEST_CONFIG.instanceTypes,
        rail: "menu", stragglers: "menu", actions: "menu", "mini-month": "toolbar",
      },
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        rail: "[data-nav-zone='rail'] [data-nav-item]",
        stragglers: "[data-nav-zone='stragglers'] [data-nav-item]",
        actions: "[data-nav-zone='actions'] [data-nav-item]",
        "mini-month": "[data-nav-zone='mini-month'] [data-nav-item]",
      },
      layouts: {
        ...TEST_LAYOUTS,
        upcoming: {
          actions:      { down: ["rail", "stragglers"], left: ["sidebar"] },
          rail:         { up: ["actions"], down: ["stragglers"], right: ["mini-month"], left: ["sidebar"] },
          stragglers:   { up: ["rail", "actions"], right: ["mini-month"], left: ["sidebar"] },
          "mini-month": { up: ["actions"], down: ["stragglers"], left: ["rail", "stragglers", "sidebar"] },
          sidebar:      { right: ["rail", "stragglers", "mini-month", "actions"] },
        },
      },
      cursorStartPriority: {
        ...TEST_CONFIG.cursorStartPriority,
        upcoming: ["rail", "stragglers", "mini-month", "actions", "sidebar"],
      },
    }

    function inMiniMonth(readerOverrides = {}) {
      const { system, calls, globals } = setup({
        getZone: () => "upcoming",
        getFocusedIndex: () => 0,
        getItemCount: (ctx) => ctx === "sidebar" ? 4 : 2,
        getActiveItemIndex: () => -1,
        ...readerOverrides,
      }, upcomingConfig)
      system.start({})
      system.focusMachine.forceContext("mini-month")
      calls.length = 0
      return { system, calls, globals }
    }

    test("left at the first chevron returns to the rail, not the sidebar", () => {
      const { system } = inMiniMonth()
      system._handleAction(Action.NAVIGATE_LEFT)
      expect(system.focusMachine.context).toBe("rail")
    })

    test("up reaches the actions zone via the instance's own graph edge", () => {
      const { system } = inMiniMonth()
      system._handleAction(Action.NAVIGATE_UP)
      expect(system.focusMachine.context).toBe("actions")
    })

    test("down reaches the stragglers via the instance's own graph edge", () => {
      const { system } = inMiniMonth()
      system._handleAction(Action.NAVIGATE_DOWN)
      expect(system.focusMachine.context).toBe("stragglers")
    })

    test("left falls through to the sidebar when the rail and stragglers are empty", () => {
      const { system } = inMiniMonth({
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : ctx === "mini-month" ? 2 : 0),
      })
      system._handleAction(Action.NAVIGATE_LEFT)
      expect(system.focusMachine.context).toBe("sidebar")
    })
  })

  describe("home shelf navigation", () => {
    function homeShelves(focusedContext) {
      const { system, reader, calls, globals } = setup({
        getZone: () => "home",
        getFocusedIndex: () => 1,
        getItemCount: (ctx) => ctx === "sidebar" ? 4 : 5,
      })
      system.start({})
      system.focusMachine.forceContext(focusedContext)
      calls.length = 0
      return { system, reader, calls, globals }
    }

    test("down moves to the next shelf and focuses it", () => {
      const { system, calls } = homeShelves("continue")

      system._handleAction(Action.NAVIGATE_DOWN)

      expect(system.focusMachine.context).toBe("recently")
      const focusCalls = calls.filter(c =>
        (c.method === "focusFirst" || c.method === "focusByIndex") && c.args[0] === "recently"
      )
      expect(focusCalls.length).toBeGreaterThan(0)
    })

    test("right navigates within the shelf (no context change)", () => {
      const { system, calls } = homeShelves("continue")

      system._handleAction(Action.NAVIGATE_RIGHT)

      expect(system.focusMachine.context).toBe("continue")
      const focusCalls = calls.filter(c => c.method === "focusByIndex" && c.args[0] === "continue")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args[1]).toBe(2) // index 1 → 2
    })

    test("select in a shelf records origin context for modal restore", () => {
      const { system, reader } = homeShelves("continue")
      reader.getCurrentFocusedItem = () => ({
        dataset: { entityId: "abc-123" },
        hasAttribute: () => false,
        click() {},
      })

      system._handleAction(Action.SELECT)

      expect(system._originEntityId).toBe("abc-123")
      expect(system._originContext).toBe("continue")
    })
  })

  // The Coming Up marquee with one column (two or three shows): the lead tile
  // on the left and a stacked column on the right. Adjacency is answered by
  // geometry; where the layout has no spatial answer the shelf falls back to
  // its sequence (right = next tile), which is what makes RIGHT from the top
  // tile of the last column reach the one below it.
  const MOSAIC_RECTS = [
    { x: 0, y: 0, width: 1040, height: 360 },     // 0 — large tile, full height
    { x: 1056, y: 0, width: 610, height: 175 },   // 1 — top secondary
    { x: 1056, y: 185, width: 610, height: 175 }, // 2 — bottom secondary
  ]

  describe("Coming Up mosaic navigation", () => {
    function mosaic(focusedIndex) {
      const { system, reader, calls, globals } = setup({
        getZone: () => "home",
        getFocusedIndex: () => focusedIndex,
        getItemCount: (ctx) =>
          ctx === "coming_up" ? MOSAIC_RECTS.length : ctx === "sidebar" ? 4 : 5,
        getItemRects: (ctx) => (ctx === "coming_up" ? MOSAIC_RECTS : rowRects(5)),
      })
      system.start({})
      system.focusMachine.forceContext("coming_up")
      calls.length = 0
      return { system, reader, calls, globals }
    }

    /** The index the mosaic focused, or null if it focused nothing. */
    function focusedIndexAfter(calls) {
      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "coming_up"
      )
      return focusCalls.length > 0 ? focusCalls[focusCalls.length - 1].args[1] : null
    }

    test("right from the large tile goes to the TOP secondary, not the nearest by centre", () => {
      // The large tile spans the full height, so both secondaries are equally
      // "in line" with it — the bottom one is even marginally closer by centre
      // distance. Perfectly aligned candidates tie, and ties break by sequence.
      const { system, calls } = mosaic(0)

      system._handleAction(Action.NAVIGATE_RIGHT)

      expect(system.focusMachine.context).toBe("coming_up")
      expect(focusedIndexAfter(calls)).toBe(1)
    })

    test("left from the bottom secondary returns to the large tile", () => {
      const { system, calls } = mosaic(2)

      system._handleAction(Action.NAVIGATE_LEFT)

      expect(system.focusMachine.context).toBe("coming_up")
      expect(focusedIndexAfter(calls)).toBe(0)
    })

    test("up from the bottom secondary goes to the top secondary, not out of the shelf", () => {
      const { system, calls } = mosaic(2)

      system._handleAction(Action.NAVIGATE_UP)

      expect(system.focusMachine.context).toBe("coming_up")
      expect(focusedIndexAfter(calls)).toBe(1)
    })

    test("down from the top secondary goes to the bottom secondary", () => {
      const { system, calls } = mosaic(1)

      system._handleAction(Action.NAVIGATE_DOWN)

      expect(system.focusMachine.context).toBe("coming_up")
      expect(focusedIndexAfter(calls)).toBe(2)
    })

    test("right from the top secondary follows the sequence to the bottom secondary", () => {
      // Nothing is spatially to the right, and the shelf has no right edge in
      // the nav graph — so the sequence answers.
      const { system, calls } = mosaic(1)

      system._handleAction(Action.NAVIGATE_RIGHT)

      expect(system.focusMachine.context).toBe("coming_up")
      expect(focusedIndexAfter(calls)).toBe(2)
    })

    // The sequence fallback is reading order, and reading order is horizontal.
    // Applied to DOWN it moved the cursor from the large tile to the top
    // secondary — up and to the RIGHT of where it started, which is the exact
    // thing adjacency-is-geometry exists to prevent.
    test("down from the large tile does not slide sideways into the stack", () => {
      const { system, calls } = mosaic(0)

      system._handleAction(Action.NAVIGATE_DOWN)

      expect(system.focusMachine.context).toBe("coming_up")
      expect(focusedIndexAfter(calls)).toBeNull()
    })

    test("up from the large tile leaves the mosaic for the shelf above", () => {
      const { system } = mosaic(0)

      system._handleAction(Action.NAVIGATE_UP)

      expect(system.focusMachine.context).toBe("recently")
    })

    test("up from the top secondary leaves the mosaic for the shelf above", () => {
      const { system } = mosaic(1)

      system._handleAction(Action.NAVIGATE_UP)

      expect(system.focusMachine.context).toBe("recently")
    })

    test("left from the large tile is a wall — BACK is the way to the sidebar", () => {
      const { system } = mosaic(0)

      system._handleAction(Action.NAVIGATE_LEFT)
      expect(system.focusMachine.context).toBe("coming_up")

      system._handleAction(Action.BACK)
      expect(system.focusMachine.context).toBe("sidebar")
    })
  })

  // The marquee at a 1798px row: the lead tile, a full column of three, and a
  // second column holding one tile and See all. Columns sit side by side, so
  // RIGHT moves between them and UP/DOWN within one.
  const MARQUEE_RECTS = [
    { x: 0, y: 0, width: 1018, height: 360 },     // 0 — lead tile
    { x: 1034, y: 0, width: 599, height: 113 },   // 1 — column 1, top
    { x: 1034, y: 123, width: 599, height: 113 }, // 2 — column 1, middle
    { x: 1034, y: 246, width: 599, height: 114 }, // 3 — column 1, bottom
    { x: 1649, y: 0, width: 599, height: 175 },   // 4 — column 2, top
    { x: 1649, y: 185, width: 599, height: 175 }, // 5 — column 2, See all
  ]

  describe("Marquee navigation across columns", () => {
    function marquee(focusedIndex) {
      const { system, calls } = setup({
        getZone: () => "home",
        getFocusedIndex: () => focusedIndex,
        getItemCount: (ctx) =>
          ctx === "coming_up" ? MARQUEE_RECTS.length : ctx === "sidebar" ? 4 : 5,
        getItemRects: (ctx) => (ctx === "coming_up" ? MARQUEE_RECTS : rowRects(5)),
      })
      system.start({})
      system.focusMachine.forceContext("coming_up")
      calls.length = 0
      return { system, calls }
    }

    function focusedIndexAfter(calls) {
      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "coming_up"
      )
      return focusCalls.length > 0 ? focusCalls[focusCalls.length - 1].args[1] : null
    }

    test("right from a column's top tile goes to the next column's top tile", () => {
      const { system, calls } = marquee(1)
      system._handleAction(Action.NAVIGATE_RIGHT)
      expect(focusedIndexAfter(calls)).toBe(4)
    })

    test("right from a column's bottom tile goes to the See all beside it", () => {
      const { system, calls } = marquee(3)
      system._handleAction(Action.NAVIGATE_RIGHT)
      expect(focusedIndexAfter(calls)).toBe(5)
    })

    test("down within a column stays in the column", () => {
      const { system, calls } = marquee(4)
      system._handleAction(Action.NAVIGATE_DOWN)
      expect(focusedIndexAfter(calls)).toBe(5)
    })

    test("left from the second column returns to the first", () => {
      const { system, calls } = marquee(4)
      system._handleAction(Action.NAVIGATE_LEFT)
      expect(focusedIndexAfter(calls)).toBe(1)
    })
  })

  describe("entering a shelf lands on the edge you crossed", () => {
    function crossInto(fromContext, comingUpMemory) {
      const { system, reader, calls, globals } = setup({
        getZone: () => "home",
        getFocusedIndex: () => 1,
        getItemCount: (ctx) =>
          ctx === "coming_up" ? MOSAIC_RECTS.length : ctx === "sidebar" ? 4 : 5,
        getItemRects: (ctx) => (ctx === "coming_up" ? MOSAIC_RECTS : rowRects(5)),
      })
      system.start({})
      system.focusMachine.forceContext(fromContext)
      if (comingUpMemory != null) system._contextMemory["coming_up"] = comingUpMemory
      calls.length = 0
      return { system, reader, calls, globals }
    }

    test("crossing down into the mosaic never lands on the bottom secondary", () => {
      // The bottom secondary does not touch the mosaic's top edge, so it is not
      // a candidate when you arrive from above — no matter what memory says.
      const { system, calls } = crossInto("recently", 2)

      system._handleAction(Action.NAVIGATE_DOWN)

      expect(system.focusMachine.context).toBe("coming_up")
      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "coming_up"
      )
      expect(focusCalls.length).toBeGreaterThan(0)
      expect(focusCalls[focusCalls.length - 1].args[1]).not.toBe(2)
    })

    test("crossing down into the mosaic keeps memory that IS on the top edge", () => {
      const { system, calls } = crossInto("recently", 1)

      system._handleAction(Action.NAVIGATE_DOWN)

      expect(system.focusMachine.context).toBe("coming_up")
      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "coming_up"
      )
      expect(focusCalls[focusCalls.length - 1].args[1]).toBe(1)
    })

    test("crossing down into a single-row shelf keeps memory (every tile is on the edge)", () => {
      const { system, calls } = crossInto("continue", null)
      system._contextMemory["recently"] = 3

      system._handleAction(Action.NAVIGATE_DOWN)

      expect(system.focusMachine.context).toBe("recently")
      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "recently"
      )
      expect(focusCalls[focusCalls.length - 1].args[1]).toBe(3)
    })
  })

  describe("hero entry anchor", () => {
    test("up from a shelf always lands on the hero's primary action", () => {
      // The hero's whole job is "press play". Nearest-neighbour would pick
      // More info when arriving from a right-ward card, and plain memory would
      // pick whichever CTA was last touched — both wrong.
      const { system, calls } = setup({
        getZone: () => "home",
        getFocusedIndex: () => 4,
        getItemCount: (ctx) => (ctx === "hero" ? 2 : ctx === "sidebar" ? 4 : 5),
      }, { entryAnchors: { hero: 0 } })
      system.start({})
      system.focusMachine.forceContext("continue")
      system._contextMemory["hero"] = 1
      calls.length = 0

      system._handleAction(Action.NAVIGATE_UP)

      expect(system.focusMachine.context).toBe("hero")
      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "hero"
      )
      expect(focusCalls.length).toBeGreaterThan(0)
      expect(focusCalls[focusCalls.length - 1].args[1]).toBe(0)
    })

    test("a post-patch reconcile does not drag focus back to the anchor", () => {
      // The anchor is an ENTRY rule. _reconcileFocus re-asserts focus after a
      // LiveView patch, which is not an entry — yanking More info back to Play
      // on every re-render would make the second CTA unusable.
      const { system, calls } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => (ctx === "hero" ? 2 : ctx === "sidebar" ? 4 : 5),
        getCurrentFocusedItem: () => null,
      }, { entryAnchors: { hero: 0 } })
      system.start({})
      system.focusMachine.forceContext("hero")
      system._contextMemory["hero"] = 1
      calls.length = 0

      system._reconcileFocus()

      const focusCalls = calls.filter(
        c => c.method === "focusByIndex" && c.args[0] === "hero"
      )
      expect(focusCalls.length).toBeGreaterThan(0)
      expect(focusCalls[focusCalls.length - 1].args[1]).toBe(1)
    })
  })

  describe("modal opened from a home shelf restores focus to that shelf", () => {
    test("closing modal restores origin context and focuses the originating card", () => {
      const { system, reader, calls, globals } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => ctx === "sidebar" ? 4 : 5,
      })
      system.start({})

      // Open a modal from the "recently" shelf
      system.focusMachine.forceContext("recently")
      system._originContext = "recently"
      system._originEntityId = "poster-9"
      reader.getPresentation = () => "modal"
      system.onViewChanged()
      expect(system.focusMachine.context).toBe(Context.MODAL)
      calls.length = 0

      // Close the modal
      reader.getPresentation = () => null
      system.onViewChanged()
      globals._flushRAF()

      expect(system.focusMachine.context).toBe("recently")
      const restoreCalls = calls.filter(c => c.method === "focusByEntityId" && c.args[0] === "recently")
      expect(restoreCalls.length).toBeGreaterThan(0)
      expect(restoreCalls[0].args[1]).toBe("poster-9")
    })
  })

  // A mouse click that opens the modal must record the same origin SELECT
  // records — without it, Escape's dismissal falls back to cursor-start
  // seeding instead of re-asserting the card the user came from.
  describe("mouse click records overlay-restore origin", () => {
    function homeWithCard() {
      const card = {}
      const { system, reader, calls, globals } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => ctx === "grid" ? 0 : ctx === "sidebar" ? 4 : 5,
        originOf: (target) => target === card ? { context: "continue", entityId: "movie-7" } : null,
      })
      return { card, system, reader, calls, globals }
    }

    test("a click on a shelf card records the origin, exactly as SELECT does", () => {
      const { card, system, globals } = homeWithCard()
      system.start({})

      globals._dispatchClick(card)

      expect(system._originEntityId).toBe("movie-7")
      expect(system._originContext).toBe("continue")
    })

    test("Escape after a mouse-opened modal restores the clicked card, not the page top", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const { card, system, reader, calls, globals } = homeWithCard()
      system.start(hookEl)

      // Real mouse session: prime the position, then move.
      globals._dispatchMouseMove(100, 100)
      globals._dispatchMouseMove(200, 200)

      // The click opens the modal (LiveView patch flips the presentation).
      globals._dispatchClick(card)
      reader.getPresentation = () => "modal"
      system.onViewChanged()
      expect(system.focusMachine.inOverlay).toBe(true)
      calls.length = 0

      globals._dispatchKeyDown("Escape")
      globals._flushRAF()

      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
      expect(system.focusMachine.context).toBe("continue")
      const restores = calls.filter(c => c.method === "focusByEntityId" && c.args[0] === "continue")
      expect(restores.length).toBeGreaterThan(0)
      expect(restores[0].args[1]).toBe("movie-7")
    })

    test("backdrop-click dismissal in mouse mode re-asserts the origin without revealing", () => {
      const { card, system, reader, calls, globals } = homeWithCard()
      system.start({})
      globals._dispatchMouseMove(100, 100)
      globals._dispatchMouseMove(200, 200)
      globals._dispatchClick(card)
      reader.getPresentation = () => "modal"
      system.onViewChanged()
      calls.length = 0

      // Backdrop click: the patch removes the overlay. No key was pressed,
      // so the method is still mouse and the viewport must not move.
      reader.getPresentation = () => null
      system.onViewChanged()
      globals._flushRAF()

      const restores = calls.filter(c => c.method === "focusByEntityId" && c.args[0] === "continue")
      expect(restores.length).toBeGreaterThan(0)
      expect(restores[0].args[2]).toEqual({ reveal: false })
    })

    test("a click inside an open overlay does not overwrite the origin", () => {
      const { card, system, reader, globals } = homeWithCard()
      system.start({})
      globals._dispatchClick(card)
      reader.getPresentation = () => "modal"
      system.onViewChanged()

      const castCard = {}
      reader.originOf = (target) => target === castCard ? { context: "recently", entityId: "other-1" } : null
      globals._dispatchClick(castCard)

      expect(system._originEntityId).toBe("movie-7")
      expect(system._originContext).toBe("continue")
    })

    test("a click on a menu item records no origin", () => {
      const { system, reader, globals } = homeWithCard()
      system.start({})

      const menuItem = {}
      reader.originOf = (target) => target === menuItem ? { context: "sidebar", entityId: "x-1" } : null
      globals._dispatchClick(menuItem)

      expect(system._originEntityId).toBe(null)
      expect(system._originContext).toBe(null)
    })
  })

  describe("home zone cursor start", () => {
    test("start does not throw when the page behavior has no onAttach hook", () => {
      // Regression: start() called this._behavior?.onAttach() (guarding only
      // the behavior, not the method). A behavior without onAttach (e.g.
      // watch-history) threw a TypeError that aborted start() before
      // _ensureCursorStart — leaving a grid-less page stuck in empty GRID.
      const { system } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 4,
        getPageBehavior: () => "hookless",
      })

      expect(() => system.start({})).not.toThrow()
      expect(system.focusMachine.context).toBe("hero")
    })

    test("start lands on hero when grid is empty (home has no grid)", () => {
      const { system } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => ctx === "grid" ? 0 : 4,
      })
      system.start({})

      expect(system.focusMachine.context).toBe("hero")
    })

    test("start skips empty hero to the first populated shelf", () => {
      const { system } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => (ctx === "grid" || ctx === "hero") ? 0 : 4,
      })
      system.start({})

      expect(system.focusMachine.context).toBe("continue")
    })
  })

  describe("source lifecycle", () => {
    test("sources are started when orchestrator starts", () => {
      let started = false
      const mockSource = {
        start() { started = true },
        stop() {},
      }
      const { system } = setup({}, {
        sources: [() => mockSource],
      })
      system.start({})
      expect(started).toBe(true)
    })

    test("sources are stopped when orchestrator is destroyed", () => {
      let stopped = false
      const mockSource = {
        start() {},
        stop() { stopped = true },
      }
      const { system } = setup({}, {
        sources: [() => mockSource],
      })
      system.start({})
      system.destroy()
      expect(stopped).toBe(true)
    })

    // A live navigation destroys the orchestrator but not the page's scroll
    // containers — documentElement is the same element on the next page. A
    // reveal glide still in flight at destroy time would keep writing that
    // shared box's scroll offset forever (its target can lie beyond the new
    // page's scroll range, so it never arrives), yanking the next page's
    // scroll against every other writer. Destroy must stop all scroll motion.
    test("destroy stops in-flight scroll motion", () => {
      const { system, calls } = setup()
      system.start({})
      system.destroy()

      expect(calls.some(c => c.method === "cancelScrollMotion")).toBe(true)
    })

    test("multiple sources are all started and stopped", () => {
      const lifecycle = []
      const makeSource = (name) => ({
        start() { lifecycle.push(`${name}:start`) },
        stop() { lifecycle.push(`${name}:stop`) },
      })
      const { system } = setup({}, {
        sources: [
          () => makeSource("keyboard"),
          () => makeSource("gamepad"),
        ],
      })
      system.start({})
      system.destroy()
      expect(lifecycle).toEqual([
        "keyboard:start", "gamepad:start",
        "keyboard:stop", "gamepad:stop",
      ])
    })
  })

  describe("source-agnostic action routing", () => {
    test("actions from any source route through _handleAction", () => {
      let onActionCallback = null
      const mockSource = {
        start() {},
        stop() {},
      }
      const { system, calls } = setup({
        getFocusedIndex: () => 0,
        getItemCount: () => 8,
        getGridColumnCount: () => 4,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      calls.length = 0

      // Simulate an action from the source (like a gamepad would produce)
      onActionCallback(Action.NAVIGATE_DOWN)

      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args).toEqual([Context.GRID, 4])
    })

    test("input method updates from source callbacks", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({}, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      system.start({})
      calls.length = 0

      onInputCallback("gamepadbutton")

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(1)
      expect(methodCalls[0].args).toEqual(["gamepad"])
    })
  })

  describe("BACK action semantics", () => {
    test("BACK in grid enters the sidebar — a lingering behavior onEscape is ignored", () => {
      let escapeCalled = false
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getPageBehavior: () => "library",
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 2 : -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      // Ensure we're in grid context (not sidebar)
      expect(system.focusMachine.context).toBe(Context.GRID)

      system._behavior = {
        onEscape: () => { escapeCalled = true; return "sidebar" },
        onSyncState: () => ({ clearGridMemory: false }),
      }
      calls.length = 0

      onActionCallback(Action.BACK)

      expect(escapeCalled).toBe(false)
      expect(system.focusMachine.context).toBe("sidebar")
      // Rail stays at the user's chosen width — the collapsed rail labels
      // the focused icon via the Tooltip hook instead
      const sidebarCalls = calls.filter(c => c.method === "setSidebarState")
      expect(sidebarCalls.length).toBe(0)
      // Lands on the active item, and records where it came from for exit
      const focusCalls = calls.filter(c => c.method === "focusByIndex" && c.args[0] === "sidebar")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args[1]).toBe(2)
      expect(system._preSidebarContext).toBe(Context.GRID)
    })

    test("LEFT at the grid's left wall is a no-op — BACK is the way to the sidebar", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getZone: () => "library",
        getPageBehavior: () => "library",
        getItemCount: () => 8,
        getFocusedIndex: () => 0,
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 2 : -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)

      onActionCallback(Action.NAVIGATE_LEFT)

      expect(system.focusMachine.context).toBe(Context.GRID)
      expect(system._preSidebarContext).toBe(null)
    })

    test("BACK in non-primary menu enters the sidebar", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getZone: () => "settings",
        getPageBehavior: () => "settings",
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
        getActiveItemIndex: (ctx) => ctx === "sidebar" ? 0 : -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("sections")

      onActionCallback(Action.BACK)

      expect(system.focusMachine.context).toBe("sidebar")
      expect(system._preSidebarContext).toBe("sections")
    })

    test("BACK in sidebar exits", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPageBehavior: () => "library",
        getItemCount: () => 8,      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("sidebar")

      onActionCallback(Action.BACK)

      // Should have exited the sidebar
      expect(system.focusMachine.context).not.toBe("sidebar")
    })

    test("BACK in modal dismisses", () => {
      let onActionCallback = null
      const hookEl = { pushEvent: mock(() => {}) }
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPageBehavior: () => "library",
        getPresentation: () => "modal",
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start(hookEl)

      onActionCallback(Action.BACK)

      // Should dismiss the modal
      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
    })

    test("BACK on a nested detail view returns without leaving the overlay", () => {
      let onActionCallback = null
      const hookEl = { pushEvent: mock(() => {}) }
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPresentation: () => "modal",
        isDetailNested: () => true,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start(hookEl)

      onActionCallback(Action.BACK)

      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
      // Focus stays in the overlay; _syncState refocuses after the patch.
      expect(system.focusMachine.inOverlay).toBe(true)
    })

    test("BACK below the root view pushes the modal's declared dismiss event, like the flat path", () => {
      let onActionCallback = null
      const hookEl = { pushEvent: mock(() => {}) }
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPresentation: () => "modal",
        isDetailNested: () => true,
        getDismissEvent: () => "close_title",
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start(hookEl)

      onActionCallback(Action.BACK)

      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_title", {})
      expect(system.focusMachine.inOverlay).toBe(true)
    })

    test("BACK on the detail modal's root view dismisses, whichever view that is", () => {
      // The root view is not always "main": a movie with no extras has no
      // body tab, so it opens on More info and BACK there must close the
      // modal. The server owns which view is root — the client reading the
      // view *name* and comparing it to "main" got this wrong, leaving focus
      // trapped in an overlay the server had already dismissed.
      let onActionCallback = null
      const hookEl = { pushEvent: mock(() => {}) }
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPresentation: () => "modal",
        isDetailNested: () => false,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start(hookEl)

      onActionCallback(Action.BACK)

      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
      expect(system.focusMachine.inOverlay).toBe(false)
    })

    test("BACK in modal uses custom dismiss event when getDismissEvent is set", () => {
      let onActionCallback = null
      const hookEl = { pushEvent: mock(() => {}) }
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPresentation: () => "modal",
        getDismissEvent: () => "cancel_stop_tracking",
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start(hookEl)

      onActionCallback(Action.BACK)

      expect(hookEl.pushEvent).toHaveBeenCalledWith("cancel_stop_tracking", {})
    })

  })

  describe("CLEAR action delegates to behavior onClear", () => {
    test("CLEAR calls behavior onClear", () => {
      let clearCalled = false
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPageBehavior: () => "library",
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})

      system._behavior = {
        onClear: () => { clearCalled = true },
      }

      onActionCallback(Action.CLEAR)
      expect(clearCalled).toBe(true)
    })

    test("CLEAR is a no-op when behavior has no onClear", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({}, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})

      // No behavior — CLEAR should not throw
      system._behavior = null
      onActionCallback(Action.CLEAR)
      // If we get here without error, the test passes
    })

    test("Backspace key fires CLEAR action", () => {
      let clearCalled = false
      const { system, globals } = setup({
        getPageBehavior: () => "library",
      })
      system.start({})

      system._behavior = {
        onClear: () => { clearCalled = true },
      }

      globals._dispatchKeyDown("Backspace")
      expect(clearCalled).toBe(true)
    })

    test("CLEAR transitions focus to the target context when onClear returns a string", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getPageBehavior: () => "library",
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})

      // Move focus somewhere other than grid so we can see the transition.
      system.focusMachine.forceContext(Context.TOOLBAR)
      calls.length = 0

      system._behavior = {
        onClear: () => "grid",
      }

      onActionCallback(Action.CLEAR)

      expect(system.focusMachine.context).toBe(Context.GRID)
      const focusCalls = calls.filter((call) =>
        call.method === "focusFirst" || call.method === "focusByIndex"
      )
      expect(focusCalls.length).toBeGreaterThan(0)
    })

    test("CLEAR does not transition when onClear returns falsy", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getPageBehavior: () => "library",
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})

      system.focusMachine.forceContext(Context.TOOLBAR)

      system._behavior = {
        onClear: () => {},
      }

      onActionCallback(Action.CLEAR)

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
    })
  })

  describe("onAction behavior hook", () => {
    test("onAction returning true consumes the action", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getItemCount: () => 8,
        getCurrentFocusedItem: () => ({ dataset: { sectionType: "calendar" } }),
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system._behavior = {
        onAction: (action, context, focused) => {
          if (focused?.dataset?.sectionType === "calendar") return true
          return false
        },
      }
      calls.length = 0

      onActionCallback(Action.NAVIGATE_LEFT)

      // Action was consumed — no focus changes
      const focusCalls = calls.filter(c => c.method === "focusByIndex" || c.method === "focusFirst")
      expect(focusCalls.length).toBe(0)
    })

    test("onAction returning false lets framework handle it", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getItemCount: () => 8,
        getCurrentFocusedItem: () => ({ dataset: {} }),
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system._behavior = {
        onAction: () => false,
      }
      calls.length = 0

      onActionCallback(Action.NAVIGATE_DOWN)

      // Action was NOT consumed — framework handles it (grid navigate)
      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(1)
    })

    test("onAction returning transitionTo changes context and focuses it", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getItemCount: (ctx) => ctx === "upcoming" ? 5 : 8,
        getCurrentFocusedItem: () => ({ dataset: { sectionType: "tracking" } }),
        getFocusedIndex: () => 0,
        getActiveItemIndex: () => -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("upcoming")
      system._behavior = {
        onAction: (action) => {
          if (action === Action.SELECT) return { transitionTo: "GRID" }
          return false
        },
      }
      calls.length = 0

      onActionCallback(Action.SELECT)

      // Should transition to GRID context
      expect(system.focusMachine.context).toBe("GRID")
      // Should attempt to focus the grid
      const focusCalls = calls.filter(c => c.method === "focusFirst")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args).toEqual(["GRID", { reveal: true }])
    })

    test("onAction is not called when behavior has no onAction", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getItemCount: () => 8,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system._behavior = {
        // no onAction defined
      }
      calls.length = 0

      onActionCallback(Action.NAVIGATE_DOWN)

      // Should fall through to normal handling
      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(1)
    })
  })

  describe("onZoneChanged behavior callback", () => {
    test("onZoneChanged fires when context changes", () => {
      const zoneChanges = []
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getItemCount: (ctx) => ctx === "upcoming" ? 5 : 8,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system._behavior = {
        onZoneChanged: (ctx) => zoneChanges.push(ctx),
        onAction: (action) => {
          if (action === Action.SELECT) return { transitionTo: "GRID" }
          return false
        },
      }

      system.focusMachine.forceContext("upcoming")
      onActionCallback(Action.SELECT)

      // Should have recorded the transitions
      expect(zoneChanges).toContain("upcoming")
      expect(zoneChanges).toContain("GRID")
    })
  })

  describe("MENU up/down wall uses nav graph", () => {
    test("UP at top of non-primary menu transitions to nav graph up neighbor", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getZone: () => "upcoming",
        getItemCount: (ctx) => ctx === "upcoming" ? 5 : 3,
        getFocusedIndex: (ctx) => ctx === "upcoming" ? 0 : -1,
        getActiveItemIndex: () => -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("upcoming")
      calls.length = 0

      onActionCallback(Action.NAVIGATE_UP)

      // Should transition to zone_tabs (upcoming.up in nav graph)
      expect(system.focusMachine.context).toBe("zone_tabs")
    })

    test("DOWN at bottom of non-primary menu is a wall when no down edge", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getZone: () => "upcoming",
        getItemCount: (ctx) => ctx === "upcoming" ? 5 : 3,
        getFocusedIndex: (ctx) => ctx === "upcoming" ? 4 : -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("upcoming")
      calls.length = 0

      onActionCallback(Action.NAVIGATE_DOWN)

      // No down edge for upcoming — should stay in upcoming
      expect(system.focusMachine.context).toBe("upcoming")
    })

    test("UP wall on primary menu (sidebar) does NOT transition via nav graph", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getItemCount: () => 4,
        getFocusedIndex: (ctx) => ctx === "sidebar" ? 0 : -1,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("sidebar")
      calls.length = 0

      onActionCallback(Action.NAVIGATE_UP)

      // Primary menu has no up edge — should stay in sidebar
      expect(system.focusMachine.context).toBe("sidebar")
    })
  })

  describe("Settings → Controls: the bindings tree under the grid", () => {
    // The Controls section's binding table is a TREE zone nested under the
    // settings grid: DOWN off the grid's last control enters it, UP off its
    // first row returns, and LEFT inside it is depth, not a way to sections.
    const controlsConfig = {
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        bindings: "[data-nav-zone='bindings'] [data-nav-item]",
      },
      instanceTypes: { ...TEST_CONFIG.instanceTypes, bindings: "tree" },
      layouts: {
        ...TEST_LAYOUTS,
        settings: {
          sections: { right: ["grid"] },
          grid:     { left: ["sections"], down: ["bindings"] },
          bindings: { up: ["grid"] },
          sidebar:  { right: ["sections", "grid"] },
        },
      },
      cursorStartPriority: { ...TEST_CONFIG.cursorStartPriority, settings: ["sections", "grid", "bindings", "sidebar"] },
    }

    function controlsPage(focused) {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getZone: () => "settings",
        getItemCount: (ctx) => ({ grid: 4, bindings: 13, sections: 14, sidebar: 8 })[ctx] ?? 0,
        getFocusedIndex: (ctx) => ctx in focused ? focused[ctx] : -1,
        getGridColumnCount: () => 1,
        getActiveItemIndex: () => -1,
      }, {
        ...controlsConfig,
        sources: [(callbacks) => { onActionCallback = callbacks.onAction; return mockSource }],
      })
      system.start({})
      return { system, calls, press: (a) => onActionCallback(a) }
    }

    test("DOWN at the grid's last control enters the bindings tree", () => {
      const { system, press } = controlsPage({ grid: 3 })
      system.focusMachine.forceContext("grid")
      press(Action.NAVIGATE_DOWN)
      expect(system.focusMachine.context).toBe("bindings")
    })

    test("UP at the first binding row returns to the grid", () => {
      const { system, press } = controlsPage({ bindings: 0 })
      system.focusMachine.forceContext("bindings")
      press(Action.NAVIGATE_UP)
      expect(system.focusMachine.context).toBe("grid")
    })

    test("LEFT on a binding row stays in the tree — it is depth, not a way to the sections menu", () => {
      const { system, press } = controlsPage({ bindings: 5 })
      system.focusMachine.forceContext("bindings")
      press(Action.NAVIGATE_LEFT)
      expect(system.focusMachine.context).toBe("bindings")
    })
  })

  describe("sub-focus fallback", () => {
    test("RIGHT in modal falls back to linear nav when no sub-item exists", () => {
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      // Mock items with no sub-items (querySelector returns null)
      const mockItem = { querySelector: () => null, dataset: {} }
      const { system, calls } = setup({
        getPresentation: () => "modal",
        getItemCount: () => 2,
        getFocusedIndex: () => 0,
        getCurrentFocusedItem: () => mockItem,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("modal")
      calls.length = 0

      onActionCallback(Action.NAVIGATE_RIGHT)

      // Should fall back to linear navigation — focus next item (index 1)
      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args).toEqual(["modal", 1])
    })
  })

  describe("SELECT on menu activates and exits", () => {
    test("SELECT on primary menu exits sidebar without clicking (already activated on focus)", () => {
      const clicked = mock(() => {})
      const mockItem = { click: clicked, dataset: {}, hasAttribute: () => false }
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getCurrentFocusedItem: () => mockItem,
        getItemCount: () => 8,      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("sidebar")
      calls.length = 0

      onActionCallback(Action.SELECT)

      // Primary menu items activate on focus — no redundant click
      expect(clicked).not.toHaveBeenCalled()
      // Should have exited the sidebar (same as pressing RIGHT)
      expect(system.focusMachine.context).not.toBe("sidebar")
    })

    test("SELECT on non-primary menu clicks item and moves to right neighbor", () => {
      const clicked = mock(() => {})
      const mockItem = { click: clicked, dataset: {}, hasAttribute: () => false }
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls } = setup({
        getZone: () => "settings",
        getCurrentFocusedItem: () => mockItem,
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      system.focusMachine.forceContext("sections")
      calls.length = 0

      onActionCallback(Action.SELECT)

      expect(clicked).toHaveBeenCalled()
      // Should move to the right neighbor (grid, per settings layout)
      expect(system.focusMachine.context).toBe(Context.GRID)
    })

    test("SELECT on grid still activates without exit behavior", () => {
      const clicked = mock(() => {})
      const mockItem = { click: clicked, dataset: {} }
      let onActionCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system } = setup({
        getCurrentFocusedItem: () => mockItem,
      }, {
        sources: [
          (callbacks) => {
            onActionCallback = callbacks.onAction
            return mockSource
          },
        ],
      })
      system.start({})
      expect(system.focusMachine.context).toBe(Context.GRID)

      onActionCallback(Action.SELECT)

      expect(clicked).toHaveBeenCalled()
      // Should stay in grid — no menu exit behavior
      expect(system.focusMachine.context).toBe(Context.GRID)
    })
  })

  describe("expected presentation guards dismiss focus restoration", () => {
    test("_ensureCursorStart is a no-op when _expectedPresentation is set", () => {
      const { system } = setup({
        getItemCount: (ctx) => ctx === "grid" ? 0 : 3,
        getZone: () => "library",
      })
      system.start({})
      // Would normally fall back to toolbar since grid is empty
      system.focusMachine.forceContext(Context.GRID)
      system._expectedPresentation = null

      system._ensureCursorStart()

      // Guard prevented the fallback — still in GRID
      expect(system.focusMachine.context).toBe(Context.GRID)
    })

    test("_syncState skips presentation re-entry when _expectedPresentation is set", () => {
      const { system, reader } = setup({
        getPresentation: () => "modal",
      })
      system.start({})
      // Modal detected on start — context is now MODAL
      expect(system.focusMachine.context).toBe(Context.MODAL)

      // Dismiss sets expected presentation and restores to GRID
      system.focusMachine.presentationChanged(null, null, Context.GRID)
      system._expectedPresentation = null

      // DOM still shows modal (LiveView hasn't round-tripped)
      system.onViewChanged()

      // Should NOT re-enter MODAL — expected presentation guards it
      expect(system.focusMachine.context).toBe(Context.GRID)
    })

    test("_expectedPresentation clears when DOM confirms expected state", () => {
      const { system, reader } = setup({
        getPresentation: () => "modal",
      })
      system.start({})

      // Simulate dismiss
      system.focusMachine.presentationChanged(null, null, Context.GRID)
      system._expectedPresentation = null

      // DOM now confirms no presentation
      reader.getPresentation = () => null
      system.onViewChanged()

      expect(system._expectedPresentation).toBe(undefined)
    })

    test("full dismiss → onViewChanged with empty grid stays in GRID context", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const itemCounts = { grid: 8, toolbar: 3, zone_tabs: 2, sidebar: 4, sections: 0, drawer: 0, modal: 3 }
      let presentation = null
      const { system, reader, globals } = setup({
        getZone: () => "watching",
        getPresentation: () => presentation,
        getItemCount: (ctx) => itemCounts[ctx] ?? 0,
      })
      system.start(hookEl)

      // Open modal
      presentation = "modal"
      system.onViewChanged()
      expect(system.focusMachine.context).toBe(Context.MODAL)

      // Dismiss via Escape
      globals._dispatchKeyDown("Escape")
      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
      expect(system.focusMachine.context).toBe(Context.GRID)

      // LiveView round-trip: DOM still shows modal, grid transiently empty
      itemCounts.grid = 0
      system.onViewChanged()

      // Must stay in GRID — _expectedPresentation guards both _syncState and _ensureCursorStart
      expect(system.focusMachine.context).toBe(Context.GRID)

      // DOM catches up: modal gone, grid repopulated
      presentation = null
      itemCounts.grid = 8
      system.onViewChanged()

      // _expectedPresentation cleared, back to normal
      expect(system._expectedPresentation).toBe(undefined)
      expect(system.focusMachine.context).toBe(Context.GRID)
    })
  })

  describe("keyboard stopPropagation prevents dual Escape", () => {
    test("keyboard source calls stopPropagation on handled keys", () => {
      const { system, globals } = setup()
      system.start({})

      const stopPropagation = mock(() => {})
      const event = globals._dispatchKeyDown("Escape", { stopPropagation })

      expect(stopPropagation).toHaveBeenCalled()
    })

    test("keyboard source does not call stopPropagation for unhandled keys", () => {
      const { system, globals } = setup()
      system.start({})

      const stopPropagation = mock(() => {})
      // F5 is not mapped to any action
      globals._dispatchKeyDown("F5", { stopPropagation })

      expect(stopPropagation).not.toHaveBeenCalled()
    })
  })

  // A wheel scroll is the pointer claiming scroll authority. Reproduces the
  // load-time fight: the mount-time reveal glides the page back to the parked
  // cursor (e.g. after Chrome restores a previous scroll position) and, with
  // nothing observing wheel events, kept overriding the user's scrolling
  // every frame until the glide arrived.
  describe("wheel scrolling", () => {
    test("wheel input switches to mouse and cancels in-flight scroll motion", () => {
      const { system, calls, globals } = setup()
      system.start({})
      calls.length = 0

      globals._dispatchWheel()

      expect(calls.map(c => c.method)).toContain("cancelScrollMotion")
      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(1)
      expect(methodCalls[0].args).toEqual(["mouse"])
    })

    test("repeated wheel input cancels motion without re-setting the method", () => {
      const { system, calls, globals } = setup()
      system.start({})
      globals._dispatchWheel()
      calls.length = 0

      globals._dispatchWheel()

      expect(calls.map(c => c.method)).toContain("cancelScrollMotion")
      expect(calls.filter(c => c.method === "setInputMethod").length).toBe(0)
    })

    test("patch-driven focus restore does not scroll in mouse mode", () => {
      const { system, calls, globals } = setup({ getCurrentFocusedItem: () => null })
      system.start({})
      globals._dispatchWheel()
      calls.length = 0

      system.onViewChanged()

      const focusCalls = calls.filter(c =>
        ["focusFirst", "focusByIndex", "focusByEntityId", "focusElement"].includes(c.method))
      expect(focusCalls.length).toBeGreaterThan(0)
      for (const call of focusCalls) {
        expect(call.args.at(-1)).toEqual({ reveal: false })
      }
    })

    test("patch-driven focus restore still reveals in keyboard mode", () => {
      const { system, calls } = setup({ getCurrentFocusedItem: () => null })
      system.start({})
      calls.length = 0

      system.onViewChanged()

      const focusCalls = calls.filter(c =>
        ["focusFirst", "focusByIndex", "focusByEntityId", "focusElement"].includes(c.method))
      expect(focusCalls.length).toBeGreaterThan(0)
      for (const call of focusCalls) {
        expect(call.args.at(-1)).toEqual({ reveal: true })
      }
    })

    test("wheel listener is removed on destroy", () => {
      const { system, calls, globals } = setup()
      system.start({})
      system.destroy()
      calls.length = 0

      globals._dispatchWheel()

      expect(calls.length).toBe(0)
    })
  })

  // At mount the window still carries the previous page's scroll offset, and
  // LiveView writes the navigation's own scroll (reset to top on redirect,
  // restore on back/forward) one frame later. A reveal issued during start()
  // is therefore measured against a scroll state that is about to be
  // overwritten — and its glide chases that stale absolute target *after*
  // LiveView's write, parking the new page wherever the old one was scrolled
  // (home scrolled down → sidebar → Library → Library lands scrolled down).
  // Mount-time focus seeding must be scroll-neutral; the input system takes
  // scroll authority back with the first user action.
  describe("mount-time focus seeding is scroll-neutral", () => {
    test("focus seeding during start() never reveals, even in cursor modes", () => {
      const { system, calls } = setup({ getCurrentFocusedItem: () => null })

      system.start({})

      const focusCalls = calls.filter(c =>
        ["focusFirst", "focusByIndex", "focusByEntityId", "focusElement"].includes(c.method))
      expect(focusCalls.length).toBeGreaterThan(0)
      for (const call of focusCalls) {
        expect(call.args.at(-1)).toEqual({ reveal: false })
      }
    })

    test("sidebar resume after navigation focuses without revealing", () => {
      const { system, calls, globals } = setup({
        getCurrentFocusedItem: () => null,
        getActiveItemIndex: (context) => context === "sidebar" ? 1 : -1,
      })
      globals.sessionStorage.setItem("inputSystem:resumeSidebar", "true")

      system.start({})

      const sidebarFocus = calls.filter(c => c.method === "focusByIndex" && c.args[0] === "sidebar")
      expect(sidebarFocus.length).toBeGreaterThan(0)
      for (const call of sidebarFocus) {
        expect(call.args.at(-1)).toEqual({ reveal: false })
      }
    })

    test("cursor-start fallback during start() does not reveal", () => {
      // Empty grid and zone tabs — cursor start falls through to the sidebar.
      const { system, calls } = setup({
        getItemCount: (context) => context === "sidebar" ? 5 : 0,
        getCurrentFocusedItem: () => null,
      })

      system.start({})

      const focusCalls = calls.filter(c =>
        ["focusFirst", "focusByIndex"].includes(c.method))
      expect(focusCalls.length).toBeGreaterThan(0)
      for (const call of focusCalls) {
        expect(call.args.at(-1)).toEqual({ reveal: false })
      }
    })
  })

  describe("mouse position tracking", () => {
    test("first mousemove only primes position, does not switch method", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls, globals } = setup({}, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      system.start({})

      // Switch to gamepad
      onInputCallback("gamepadbutton")
      calls.length = 0

      // First mousemove — should only prime, not switch
      globals._dispatchMouseMove(100, 200)

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(0)
    })

    test("mousemove at same position does not switch to mouse", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls, globals } = setup({}, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      system.start({})

      // Prime mouse position, then switch to gamepad
      globals._dispatchMouseMove(100, 200)
      onInputCallback("gamepadbutton")
      calls.length = 0

      // Mousemove at same position (layout shift) — should not switch
      globals._dispatchMouseMove(100, 200)

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(0)
    })

    test("mousemove at new position switches to mouse", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls, globals } = setup({}, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      system.start({})

      // Switch to gamepad
      onInputCallback("gamepadbutton")
      calls.length = 0

      // Prime position, then move
      globals._dispatchMouseMove(100, 200)
      globals._dispatchMouseMove(105, 200)

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(1)
      expect(methodCalls[0].args).toEqual(["mouse"])
    })

    test("SELECT without data-nav-action still calls click", () => {
      const clickMock = mock(() => {})
      const focusedItem = {
        dataset: {},
        click: clickMock,
        hasAttribute: () => false,
        dispatchEvent: mock(() => {}),
      }
      const { system, calls, globals } = setup({
        getCurrentFocusedItem: () => focusedItem,
        getFocusedIndex: () => 0,
        getItemCount: () => 8,
      })
      system.start({})
      calls.length = 0

      globals._dispatchKeyDown("Enter")

      expect(clickMock).toHaveBeenCalledTimes(1)
    })

    test("layout shift mousemove after LiveView patch is ignored", () => {
      let onInputCallback = null
      const mockSource = { start() {}, stop() {} }
      const { system, calls, globals } = setup({}, {
        sources: [
          (callbacks) => {
            onInputCallback = callbacks.onInputDetected
            return mockSource
          },
        ],
      })
      system.start({})

      // Switch to gamepad, prime mouse position
      onInputCallback("gamepadbutton")
      globals._dispatchMouseMove(100, 200)
      calls.length = 0

      // LiveView patch triggers view update + layout shift mousemove
      system.onViewChanged()
      globals._dispatchMouseMove(100, 200) // same position

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(0)
    })
  })

  describe("Sub-focus", () => {
    test("RIGHT in modal with sub-item focuses the sub-item element", () => {
      const subItemFocus = mock(() => {})
      const subItem = {
        focus: subItemFocus,
        hasAttribute(attr) { return attr === "data-nav-sub-item" },
      }
      const parentRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector(sel) {
          return sel === "[data-nav-sub-item]" ? subItem : null
        },
        querySelectorAll(sel) {
          return sel === "[data-nav-sub-item]" ? [subItem] : []
        },
      }

      const { system, globals } = setup({
        getPresentation: () => "modal",
        getCurrentFocusedItem: () => parentRow,
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
      })
      system.start({})

      globals._dispatchKeyDown("ArrowRight")

      expect(subItemFocus).toHaveBeenCalled()
      expect(system._subFocusIndex).toBe(0)
    })

    test("RIGHT in modal without sub-item is noop and clears subFocus", () => {
      const parentRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector() { return null },
        querySelectorAll() { return [] },
      }

      const { system, globals } = setup({
        getPresentation: () => "modal",
        getCurrentFocusedItem: () => parentRow,
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
      })
      system.start({})

      globals._dispatchKeyDown("ArrowRight")

      expect(system.focusMachine.subFocus).toBe(false)
      expect(system._subFocusIndex).toBeNull()
    })

    test("LEFT in sub-focus refocuses the parent row via writer", () => {
      const subItemFocus = mock(() => {})
      const subItem = {
        focus: subItemFocus,
        hasAttribute(attr) { return attr === "data-nav-sub-item" },
      }
      const parentRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector(sel) {
          return sel === "[data-nav-sub-item]" ? subItem : null
        },
        querySelectorAll(sel) {
          return sel === "[data-nav-sub-item]" ? [subItem] : []
        },
      }

      const { system, calls, globals } = setup({
        getPresentation: () => "modal",
        getCurrentFocusedItem: () => parentRow,
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
      })
      system.start({})

      // Enter sub-focus
      globals._dispatchKeyDown("ArrowRight")
      expect(system._subFocusIndex).toBe(0)
      calls.length = 0

      // Exit sub-focus
      globals._dispatchKeyDown("ArrowLeft")
      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args).toEqual(["modal", 0, { reveal: true }])
      expect(system._subFocusIndex).toBeNull()
    })

    test("UP/DOWN in sub-focus navigates to adjacent row", () => {
      const subItemFocus = mock(() => {})
      const subItem = {
        focus: subItemFocus,
        hasAttribute(attr) { return attr === "data-nav-sub-item" },
      }
      const parentRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector(sel) {
          return sel === "[data-nav-sub-item]" ? subItem : null
        },
        querySelectorAll(sel) {
          return sel === "[data-nav-sub-item]" ? [subItem] : []
        },
      }

      const { system, calls, globals } = setup({
        getPresentation: () => "modal",
        getCurrentFocusedItem: () => parentRow,
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
      })
      system.start({})

      // Enter sub-focus
      globals._dispatchKeyDown("ArrowRight")
      calls.length = 0

      // DOWN exits sub-focus and navigates
      globals._dispatchKeyDown("ArrowDown")

      // Writer refocuses parent by index first, then navigates to next row
      expect(system._subFocusIndex).toBeNull()
      const focusCalls = calls.filter(c => c.method === "focusByIndex")
      expect(focusCalls.length).toBe(2) // restore parent + navigate
      expect(focusCalls[0].args).toEqual(["modal", 0]) // restore parent
      expect(focusCalls[1].args[1]).toBe(1) // next index
    })

    test("SELECT in sub-focus clicks the sub-item", () => {
      const subItemClick = mock(() => {})
      const subItemFocus = mock(() => {})
      const subItem = {
        click: subItemClick,
        focus: subItemFocus,
        hasAttribute(attr) { return attr === "data-nav-sub-item" },
        dataset: {},
      }
      const parentRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector(sel) {
          return sel === "[data-nav-sub-item]" ? subItem : null
        },
        querySelectorAll(sel) {
          return sel === "[data-nav-sub-item]" ? [subItem] : []
        },
      }

      // After entering sub-focus, getCurrentFocusedItem returns null
      // (sub-item has no data-nav-item), and getCurrentFocusedSubItem returns the sub-item
      let inSubFocus = false
      const { system, globals } = setup({
        getPresentation: () => "modal",
        getCurrentFocusedItem: () => inSubFocus ? null : parentRow,
        getCurrentFocusedSubItem: () => inSubFocus ? subItem : null,
        getItemCount: () => 3,
        getFocusedIndex: () => 0,
      })
      system.start({})

      // Enter sub-focus
      globals._dispatchKeyDown("ArrowRight")
      inSubFocus = true

      // SELECT activates the sub-item
      globals._dispatchKeyDown("Enter")
      expect(subItemClick).toHaveBeenCalled()
    })

    test("onViewChanged re-acquires sub-focus after morphdom patch", () => {
      const subItemFocus = mock(() => {})
      const subItem = {
        focus: subItemFocus,
        hasAttribute(attr) { return attr === "data-nav-sub-item" },
      }
      const parentRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector(sel) {
          return sel === "[data-nav-sub-item]" ? subItem : null
        },
        querySelectorAll(sel) {
          return sel === "[data-nav-sub-item]" ? [subItem] : []
        },
      }

      // After morphdom, getItemAt returns a fresh row with a fresh sub-item
      const freshSubItemFocus = mock(() => {})
      const freshSubItem = {
        focus: freshSubItemFocus,
        hasAttribute(attr) { return attr === "data-nav-sub-item" },
      }
      const freshRow = {
        hasAttribute(attr) { return attr === "data-nav-item" },
        dataset: {},
        querySelector(sel) {
          return sel === "[data-nav-sub-item]" ? freshSubItem : null
        },
        querySelectorAll(sel) {
          return sel === "[data-nav-sub-item]" ? [freshSubItem] : []
        },
      }

      const { system, globals } = setup({
        getPresentation: () => "modal",
        getCurrentFocusedItem: () => parentRow,
        getItemCount: () => 3,
        getFocusedIndex: () => 1,
        getItemAt: (context, index) => index === 1 ? freshRow : null,
      })
      system.start({})

      // Enter sub-focus on row at index 1
      globals._dispatchKeyDown("ArrowRight")
      expect(system._subFocusIndex).toBe(1)

      // Simulate LiveView patch
      system.onViewChanged()

      // Should have re-acquired: sub-item refocused from fresh DOM
      expect(system._subFocusIndex).toBe(1)
      expect(freshSubItemFocus).toHaveBeenCalled()
    })
  })

  describe("visibility change", () => {
    test("visibilitychange listener registered on start", () => {
      const reader = createMockReader()
      const { writer } = createMockWriter()
      const globals = createMockGlobals()

      const system = new Orchestrator({ ...TEST_CONFIG, reader, writer, globals })
      system.start({})

      expect(globals._listeners.visibilitychange?.length).toBe(1)
    })

    test("visibilitychange listener removed on destroy", () => {
      const reader = createMockReader()
      const { writer } = createMockWriter()
      const globals = createMockGlobals()

      const system = new Orchestrator({ ...TEST_CONFIG, reader, writer, globals })
      system.start({})
      system.destroy()

      expect(globals._listeners.visibilitychange?.length ?? 0).toBe(0)
    })

    test("sources are paused when document becomes hidden", () => {
      const reader = createMockReader()
      const { writer } = createMockWriter()
      const globals = createMockGlobals()

      const pauseCalls = []
      const mockSource = {
        start() {},
        stop() {},
        pause() { pauseCalls.push("paused") },
        resume() {},
      }

      const system = new Orchestrator({
        ...TEST_CONFIG,
        reader,
        writer,
        globals,
        sources: [() => mockSource],
      })
      system.start({})

      globals.document.hidden = true
      globals._dispatchVisibilityChange()

      expect(pauseCalls).toEqual(["paused"])
    })

    test("sources are resumed when document becomes visible", () => {
      const reader = createMockReader()
      const { writer } = createMockWriter()
      const globals = createMockGlobals()

      const resumeCalls = []
      const mockSource = {
        start() {},
        stop() {},
        pause() {},
        resume() { resumeCalls.push("resumed") },
      }

      const system = new Orchestrator({
        ...TEST_CONFIG,
        reader,
        writer,
        globals,
        sources: [() => mockSource],
      })
      system.start({})

      globals.document.hidden = false
      globals._dispatchVisibilityChange()

      expect(resumeCalls).toEqual(["resumed"])
    })

    test("sources without pause/resume are not affected", () => {
      const reader = createMockReader()
      const { writer } = createMockWriter()
      const globals = createMockGlobals()

      const minimalSource = {
        start() {},
        stop() {},
      }

      const system = new Orchestrator({
        ...TEST_CONFIG,
        reader,
        writer,
        globals,
        sources: [() => minimalSource],
      })
      system.start({})

      // Should not throw
      globals.document.hidden = true
      globals._dispatchVisibilityChange()
      globals.document.hidden = false
      globals._dispatchVisibilityChange()
    })

    test("keyboard actions suppressed while document is hidden", () => {
      const reader = createMockReader({ getItemCount: () => 8 })
      const { writer, calls } = createMockWriter()
      const globals = createMockGlobals()

      const system = new Orchestrator({
        ...TEST_CONFIG,
        reader,
        writer,
        globals,
        sources: [(callbacks, g) => new KeyboardSource({
          document: g.document,
          onAction: callbacks.onAction,
          onInputDetected: callbacks.onInputDetected,
        })],
      })
      system.start({})

      // Hide document — keyboard listener should be removed
      globals.document.hidden = true
      globals._dispatchVisibilityChange()

      // Key events should not produce actions
      const focusCallsBefore = calls.filter(c => c.method === "focusByIndex").length
      globals._dispatchKeyDown("ArrowDown")
      const focusCallsAfter = calls.filter(c => c.method === "focusByIndex").length
      expect(focusCallsAfter).toBe(focusCallsBefore)
    })
  })

  describe("grid focus survives dynamic library updates", () => {
    // Regression: a library mutation (e.g. a completed download) makes
    // LibraryLive call `stream(:grid, …, reset: true)`, which re-renders the
    // whole grid and drops focus to <body>. The orchestrator must re-grab the
    // focused card after the patch instead of leaving focus lost — otherwise
    // the next arrow press falls back to focusFirst (index 0) and a left press
    // from there exits to the sidebar.
    test("restores grid focus to the remembered card after a stream-reset patch", () => {
      const card = { dataset: { entityId: "entity-3" }, hasAttribute: () => false, click() {} }
      let focusLost = false
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 5),
        getGridColumnCount: () => 7,
        getCurrentFocusedItem: () => (focusLost ? null : card),
        getFocusedIndex: () => (focusLost ? -1 : 3),
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)

      // User is on a grid card; navigating records it as the grid focus memory.
      system._handleAction(Action.NAVIGATE_LEFT)

      // The stream reset re-rendered the grid: the focused card is gone and
      // focus has fallen to <body>.
      focusLost = true
      calls.length = 0
      system.onViewChanged()

      const restore = calls.filter(
        c => c.method === "focusByEntityId" && c.args[0] === Context.GRID,
      )
      expect(restore.length).toBe(1)
      expect(restore[0].args[1]).toBe("entity-3")
    })

    test("snapshots focus before the patch so the idle case restores the exact card", () => {
      const card = { dataset: { entityId: "entity-7" }, hasAttribute: () => false }
      let focusLost = false
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 9),
        getGridColumnCount: () => 7,
        getCurrentFocusedItem: () => (focusLost ? null : card),
        getFocusedIndex: () => (focusLost ? -1 : 6),
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)

      // User is idle on a card (no navigation since landing on it). The hook's
      // beforeUpdate fires right before morphdom patches the DOM.
      system.onBeforeViewChange()

      focusLost = true
      calls.length = 0
      system.onViewChanged()

      const restore = calls.filter(
        c => c.method === "focusByEntityId" && c.args[0] === Context.GRID,
      )
      expect(restore.length).toBe(1)
      expect(restore[0].args[1]).toBe("entity-7")
    })

    test("does not touch focus on a patch that preserves the focused card", () => {
      const card = { dataset: { entityId: "entity-2" }, hasAttribute: () => false, click() {} }
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 5),
        getGridColumnCount: () => 7,
        getCurrentFocusedItem: () => card,
        getFocusedIndex: () => 2,
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)
      system._handleAction(Action.NAVIGATE_LEFT)

      calls.length = 0
      system.onViewChanged()

      // Focus never left the card, so the orchestrator must not re-focus it.
      const refocus = calls.filter(
        c => c.method === "focusByEntityId" || c.method === "focusFirst" || c.method === "focusByIndex",
      )
      expect(refocus.length).toBe(0)
    })
  })

  describe("focus reconciliation generalizes across content/menu contexts", () => {
    // The grid was the reported case, but any content/menu context can lose its
    // focused element to a LiveView patch (a streamed home shelf reload, a
    // re-rendered toolbar). One reconciler covers them all, keyed on the
    // context's own identity (entity id for content, saved index for the rest).
    test("restores a home shelf's focus after a patch re-renders the row", () => {
      const card = { dataset: { entityId: "rec-2" }, hasAttribute: () => false }
      let focusLost = false
      const { system, calls } = setup({
        getZone: () => "home",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 6),
        getCurrentFocusedItem: () => (focusLost ? null : card),
        getFocusedIndex: () => (focusLost ? -1 : 2),
      })
      system.start({})
      system.focusMachine.forceContext("recently")

      // Snapshot focus, then a patch drops it.
      system.onBeforeViewChange()
      focusLost = true
      calls.length = 0
      system.onViewChanged()

      const restore = calls.filter(
        c => (c.method === "focusByIndex" || c.method === "focusFirst") && c.args[0] === "recently",
      )
      expect(restore.length).toBeGreaterThan(0)
    })

    test("restores toolbar focus after a patch drops it", () => {
      const item = { dataset: {}, hasAttribute: () => false }
      let focusLost = false
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 3),
        getCurrentFocusedItem: () => (focusLost ? null : item),
        getFocusedIndex: () => (focusLost ? -1 : 1),
      })
      system.start({})
      system.focusMachine.forceContext(Context.TOOLBAR)

      system.onBeforeViewChange()
      focusLost = true
      calls.length = 0
      system.onViewChanged()

      const restore = calls.filter(
        c => (c.method === "focusByIndex" || c.method === "focusFirst") && c.args[0] === Context.TOOLBAR,
      )
      expect(restore.length).toBeGreaterThan(0)
    })
  })

  describe("focus reconciler yields to focus it does not own", () => {
    // The reconciler re-asserts the focus the system OWNS after a patch. When
    // focus lives on an element outside every managed nav context — an
    // unmanaged overlay's input, button, or card (the Track-new-release modal
    // is a plain data-state overlay, invisible to the input system) — the
    // system does not own that focus and must cede: re-asserting nav focus
    // there yanks focus onto a page row mid-interaction, 1–2s after the user
    // clicked into the overlay. `hasForeignFocus()` is the signal. It is the
    // containment generalization of "is the user typing", so it protects the
    // overlay's non-editable controls too, not just its text field. See
    // ADR-053.
    test("reconciler does not restore content focus while foreign focus is active", () => {
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 5),
        getGridColumnCount: () => 7,
        // Focus is on an element outside all managed contexts, so the reader
        // reports no current nav item — same shape as focus-fell-to-body.
        getCurrentFocusedItem: () => null,
        hasForeignFocus: () => true,
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)

      calls.length = 0
      system.onViewChanged()

      const steal = calls.filter(
        c => c.method === "focusByEntityId" || c.method === "focusFirst" || c.method === "focusByIndex",
      )
      expect(steal.length).toBe(0)
    })

    test("cursor-start seeding does not steal foreign focus on an empty context", () => {
      const { system, calls } = setup({
        getZone: () => "library",
        // Current context (grid) is empty, so cursor-start would normally seed
        // focus into the toolbar — but foreign focus is active, so it must not.
        getItemCount: (ctx) => (ctx === "grid" ? 0 : 3),
        getCurrentFocusedItem: () => null,
        hasForeignFocus: () => true,
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)

      calls.length = 0
      system.onViewChanged()

      const steal = calls.filter(
        c => c.method === "focusByEntityId" || c.method === "focusFirst" || c.method === "focusByIndex",
      )
      expect(steal.length).toBe(0)
    })

    test("still restores when focus genuinely dropped to body (not foreign)", () => {
      // The complement: getCurrentFocusedItem() is null because a patch dropped
      // focus to <body>, NOT because focus moved to a foreign element. The
      // system OWNS this — it must restore, exactly as before the guard existed.
      // This pins that the guard does not over-broaden into normal nav.
      const card = { dataset: { entityId: "entity-4" }, hasAttribute: () => false, click() {} }
      let focusLost = false
      const { system, calls } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === "sidebar" ? 4 : 5),
        getGridColumnCount: () => 7,
        getCurrentFocusedItem: () => (focusLost ? null : card),
        getFocusedIndex: () => (focusLost ? -1 : 3),
        hasForeignFocus: () => false,
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)
      system._handleAction(Action.NAVIGATE_LEFT)

      focusLost = true
      calls.length = 0
      system.onViewChanged()

      const restore = calls.filter(
        c => c.method === "focusByEntityId" && c.args[0] === Context.GRID,
      )
      expect(restore.length).toBe(1)
      expect(restore[0].args[1]).toBe("entity-4")
    })
  })

  // An overlay's regions can populate after it opens: the plan modal opens on
  // a loading stage with no controls at all and grows its regions when the
  // targeting universe (or the board) lands. Entry is resolved against item
  // An overlay opened from one of a row's controls — the Watchlist row's
  // state line opening its caught-up panel — must not carry the row's
  // sub-focus with it: `_executeNavigate` re-focuses the remembered parent
  // index before moving, and inside the overlay that index names an
  // unrelated chip (measured: LEFT from the fifth chip landed on the first).
  describe("an overlay opened from a row's sub-item", () => {
    const PANEL_CONFIG = {
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        panel_chips: "[data-nav-zone='panel_chips'] [data-nav-item]",
      },
      instanceTypes: { ...TEST_CONFIG.instanceTypes, panel_chips: "shelf" },
      overlays: {
        panel: { entry: ["panel_chips"], layout: { panel_chips: {} } },
      },
    }

    test("drops the row's sub-focus so the first move starts from the entered chip", () => {
      const state = { presentation: null, overlay: null, chips: 0 }
      const rects = [0, 1, 2, 3, 4].map(i => ({ x: 50 * i, y: 0, width: 40, height: 20 }))
      let focusedChip = 4
      const { system, calls, globals } = setup({
        getPresentation: () => state.presentation,
        isModalOpen: () => state.presentation === "modal",
        getOverlayName: () => state.overlay,
        getItemCount: context => (context === "panel_chips" ? state.chips : 8),
        getFocusedIndex: context => (context === "panel_chips" ? focusedChip : 1),
        getItemRects: context => (context === "panel_chips" ? rects : []),
        getMatchingIndex: () => 4,
      }, PANEL_CONFIG)
      system.start({})
      globals._flushRAF()

      // RIGHT on the second row stepped onto its control; SELECT opened the panel.
      system._subFocusIndex = 1
      system._subItemIndex = 0
      system.focusMachine.beginSubFocus()

      Object.assign(state, { presentation: "modal", overlay: "panel", chips: 5 })
      system.onViewChanged()
      globals._flushRAF()

      expect(system.focusMachine.context).toBe("panel_chips")
      expect(system._subFocusIndex).toBeNull()
      expect(system._subItemIndex).toBeNull()

      calls.length = 0
      globals._dispatchKeyDown("ArrowLeft")
      const moves = calls.filter(c => c.method === "focusByIndex").map(c => c.args.slice(0, 2))
      expect(moves).toEqual([["panel_chips", 3]])
    })
  })

  // counts, so at open there is nothing to enter and the cursor is left in
  // the flat MODAL context — which would then walk every control in the
  // overlay, grid cells included, as one list. The orchestrator re-resolves
  // entry while the overlay is still flat and steps into the first region
  // that appears.
  describe("overlay regions that populate after opening", () => {
    const PLAN_CONFIG = {
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        plan_head: "[data-nav-zone='plan_head'] [data-nav-item]",
        plan_grid: "[data-nav-zone='plan_grid'] [data-nav-item]",
        plan_body: "[data-nav-zone='plan_body'] [data-nav-item]",
      },
      instanceTypes: { ...TEST_CONFIG.instanceTypes, plan_head: "tree", plan_grid: "shelf", plan_body: "tree" },
      overlays: {
        plan: {
          entry: ["plan_head", "plan_body", "plan_grid"],
          layout: {
            plan_head: { down: ["plan_grid", "plan_body"] },
            plan_grid: { up: ["plan_head"], down: ["plan_body"] },
            plan_body: { up: ["plan_grid", "plan_head"] },
          },
        },
      },
    }

    function openEmptyPlan() {
      const counts = { plan_head: 0, plan_grid: 0, plan_body: 0 }
      const result = setup({
        getPresentation: () => "modal",
        getOverlayName: () => "plan",
        isModalOpen: () => true,
        getItemCount: context => counts[context] ?? (context === "modal" ? 0 : 8),
      }, PLAN_CONFIG)
      return { ...result, counts }
    }

    test("opens flat while no region has items", () => {
      const { system, globals } = openEmptyPlan()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      expect(system.focusMachine.inOverlay).toBe(true)
      expect(Object.keys(PLAN_CONFIG.overlays.plan.layout)).not.toContain(system.focusMachine.context)
    })

    test("enters the first populated region when the stage lands", () => {
      const { system, calls, globals, counts } = openEmptyPlan()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      counts.plan_body = 6
      calls.length = 0
      system.onViewChanged()
      globals._flushRAF()

      expect(system.focusMachine.context).toBe("plan_body")
      const focused = calls.filter(c => c.method === "focusFirst").map(c => c.args[0])
      expect(new Set(focused)).toEqual(new Set(["plan_body"]))
    })

    test("once in a region, a later patch does not re-enter", () => {
      const { system, calls, globals, counts } = openEmptyPlan()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      counts.plan_body = 6
      system.onViewChanged()
      globals._flushRAF()

      // The board lands: head and grid appear above the body the cursor is in.
      counts.plan_head = 2
      counts.plan_grid = 22
      calls.length = 0
      system.onViewChanged()
      globals._flushRAF()

      // Re-entering would resolve entry afresh and land on the head.
      expect(system.focusMachine.context).toBe("plan_body")
      expect(calls.filter(c => c.method === "focusFirst" && c.args[0] !== "plan_body")).toEqual([])
    })
  })

  // A flat overlay can open with no item at all: the viewing layer (a
  // remote player's OSD, the page over the video) arrives by a server push
  // and its one nav item, the prompt pill, streams in afterwards. The page
  // beneath is hidden under the layer, so it is never where the cursor goes;
  // the layer keeps the cursor and the pill takes focus when it appears.
  describe("a flat overlay that opens empty", () => {
    function openEmptyLayer() {
      const counts = { modal: 0 }
      const result = setup({
        getPresentation: () => "modal",
        isModalOpen: () => true,
        getItemCount: context => counts[context] ?? 8,
      })
      return { ...result, counts }
    }

    test("keeps the cursor in the overlay rather than seeding the page beneath", () => {
      const { system, globals } = openEmptyLayer()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      expect(system.focusMachine.inOverlay).toBe(true)
      expect(system.focusMachine.context).toBe(Context.MODAL)
    })

    test("its item takes focus when it appears", () => {
      const { system, calls, globals, counts } = openEmptyLayer()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      counts.modal = 1
      calls.length = 0
      system.onViewChanged()
      globals._flushRAF()

      expect(system.focusMachine.context).toBe(Context.MODAL)
      const focused = calls.filter(c => c.method === "focusFirst").map(c => c.args[0])
      expect(focused).toEqual([Context.MODAL])
    })
  })

  // The viewing layer's track menu is a second overlay over the OSD: the
  // presentation stays "modal" while it opens and closes, so what changes is
  // the active overlay. Opening it enters it; BACK in it closes it alone (its
  // `data-detail-nested` keeps the OSD's overlay) and the cursor returns to
  // the OSD; the next BACK dismisses the OSD, which stops the viewing.
  describe("an overlay opening over another", () => {
    const MENU_CONFIG = {
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        viewing_audio: "[data-nav-zone='viewing_audio'] [data-nav-item]",
        viewing_subtitles: "[data-nav-zone='viewing_subtitles'] [data-nav-item]",
      },
      instanceTypes: { ...TEST_CONFIG.instanceTypes, viewing_audio: "menu", viewing_subtitles: "menu" },
      overlays: {
        viewing_menu: {
          entry: ["viewing_subtitles", "viewing_audio"],
          layout: {
            viewing_audio: { right: ["viewing_subtitles"] },
            viewing_subtitles: { left: ["viewing_audio"] },
          },
        },
      },
    }

    function openLayer() {
      const state = {
        overlay: null, nested: false, dismiss: "viewing_back",
        counts: { modal: 0, viewing_audio: 0, viewing_subtitles: 0 },
      }
      const hookEl = { pushEvent: mock(() => {}) }
      const result = setup({
        getPresentation: () => "modal",
        isModalOpen: () => true,
        getOverlayName: () => state.overlay,
        isDetailNested: () => state.nested,
        getDismissEvent: () => state.dismiss,
        getItemCount: context => state.counts[context] ?? 8,
      }, MENU_CONFIG)
      result.system.start(hookEl)
      result.globals._flushRAF()
      return { ...result, state, hookEl }
    }

    function openMenu({ system, globals, state }) {
      Object.assign(state, { overlay: "viewing_menu", nested: true, dismiss: "viewing_menu_close" })
      Object.assign(state.counts, { modal: 3, viewing_audio: 1, viewing_subtitles: 2 })
      system.onViewChanged()
      globals._flushRAF()
    }

    function closeMenu({ system, globals, state }) {
      Object.assign(state, { overlay: null, nested: false, dismiss: "viewing_back" })
      Object.assign(state.counts, { modal: 0, viewing_audio: 0, viewing_subtitles: 0 })
      system.onViewChanged()
      globals._flushRAF()
    }

    test("opening the menu enters its first region", () => {
      const t = openLayer()
      t.calls.length = 0
      openMenu(t)

      expect(t.system.focusMachine.context).toBe("viewing_subtitles")
      const focused = t.calls.filter(c => c.method === "focusFirst").map(c => c.args[0])
      expect(focused).toContain("viewing_subtitles")
    })

    test("BACK closes the menu and keeps the layer's overlay; the next BACK dismisses the layer", () => {
      const t = openLayer()
      openMenu(t)

      t.globals._dispatchKeyDown("Escape")
      expect(t.hookEl.pushEvent).toHaveBeenCalledWith("viewing_menu_close", {})
      expect(t.system.focusMachine.inOverlay).toBe(true)

      closeMenu(t)
      expect(t.system.focusMachine.context).toBe(Context.MODAL)

      t.globals._dispatchKeyDown("Escape")
      expect(t.hookEl.pushEvent).toHaveBeenCalledWith("viewing_back", {})
    })

    // LiveView refuses a push while its socket is down — after the host
    // restarts, the player's channel can be back before the page's socket
    // is. The overlay never left, so the cursor returns to it and the next
    // BACK dismisses it again (the first chaos run: every later BACK on that
    // viewing went nowhere).
    test("a dismiss LiveView refuses leaves the overlay entered; the next BACK dismisses it", async () => {
      const t = openLayer()
      t.hookEl.pushEvent = mock(() => Promise.reject(new Error("unable to push hook event. LiveView not connected")))

      t.globals._dispatchKeyDown("Escape")
      expect(t.hookEl.pushEvent).toHaveBeenCalledTimes(1)
      await Promise.resolve()
      t.globals._flushRAF()

      expect(t.system.focusMachine.inOverlay).toBe(true)
      t.globals._dispatchKeyDown("Escape")
      expect(t.hookEl.pushEvent).toHaveBeenCalledTimes(2)
      expect(t.hookEl.pushEvent).toHaveBeenLastCalledWith("viewing_back", {})
    })

    // The host answers a dismiss, and may answer it by keeping the overlay —
    // it judged the press a return to the root view where the page judged it
    // a close (a title that lost its files while Manage was showing). The
    // reply's patch has landed when the push resolves: an overlay still on
    // the page then was not closed, so the cursor goes back into it instead
    // of walking the page beneath.
    test("a dismiss the host answers by keeping the overlay leaves it entered", async () => {
      const t = openLayer()
      t.hookEl.pushEvent = mock(() => Promise.resolve({ reply: null, ref: 1 }))

      t.globals._dispatchKeyDown("Escape")
      expect(t.system.focusMachine.inOverlay).toBe(false)
      await Promise.resolve()
      t.globals._flushRAF()

      expect(t.system.focusMachine.inOverlay).toBe(true)
      t.globals._dispatchKeyDown("Escape")
      expect(t.hookEl.pushEvent).toHaveBeenCalledTimes(2)
    })
  })

  // The detail modal is two regions rather than one flat list: an action row
  // (Play / More info / Manage) over the body of the title. See UIDR-019.
  describe("detail overlay", () => {
    const OVERLAY_CONFIG = {
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        detail_actions: "[data-nav-zone='detail_actions'] [data-nav-item]",
        detail_list: "[data-nav-zone='detail_list'] [data-nav-item]",
      },
      instanceTypes: { ...TEST_CONFIG.instanceTypes, detail_actions: "toolbar", detail_list: "tree" },
      overlays: {
        detail: {
          entry: ["detail_actions", "detail_list"],
          layout: {
            detail_actions: { down: ["detail_list"] },
            detail_list: { back: ["detail_actions"] },
          },
        },
      },
      entryDefaults: { detail_list: "[data-resume-target]" },
    }

    /** A modal that is open, with `actions` buttons over `list` body rows. */
    function openModal({ actions = 3, list = 20, resumeIndex = -1, ...readerOverrides } = {}) {
      return setup({
        getPresentation: () => "modal",
        getOverlayName: () => "detail",
        isModalOpen: () => true,
        getItemCount: context =>
          ({ detail_actions: actions, detail_list: list })[context] ?? 8,
        getMatchingIndex: (context, selector) =>
          context === "detail_list" && selector === "[data-resume-target]" ? resumeIndex : -1,
        ...readerOverrides,
      }, OVERLAY_CONFIG)
    }

    test("opens on the action row, not the first item in the overlay", () => {
      const { system, calls, globals } = openModal()
      system.start({})
      calls.length = 0
      system.onViewChanged()
      globals._flushRAF()

      const focused = calls.filter(c => c.method === "focusFirst").map(c => c.args[0])
      expect(focused.length).toBeGreaterThan(0)
      expect(new Set(focused)).toEqual(new Set(["detail_actions"]))
      expect(system.focusMachine.context).toBe("detail_actions")
    })

    test("down enters the body on the episode Play would play", () => {
      const { system, calls, globals } = openModal({ resumeIndex: 7 })
      system.start({})
      system.onViewChanged()
      globals._flushRAF()
      calls.length = 0

      globals._dispatchKeyDown("ArrowDown")

      expect(system.focusMachine.context).toBe("detail_list")
      expect(calls).toContainEqual({ method: "focusByIndex", args: ["detail_list", 7, { reveal: true }] })
    })

    test("down returns to where the cursor was left, not the resume target", () => {
      const { system, reader, calls, globals } = openModal({ resumeIndex: 7 })
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      globals._dispatchKeyDown("ArrowDown")
      reader.getFocusedIndex = context => (context === "detail_list" ? 12 : 0)
      globals._dispatchKeyDown("Escape")
      calls.length = 0
      globals._dispatchKeyDown("ArrowDown")

      expect(calls).toContainEqual({ method: "focusByIndex", args: ["detail_list", 12, { reveal: true }] })
    })

    test("reopening re-seeds the body — memory is scoped to one opening", () => {
      const { system, reader, calls, globals } = openModal({ resumeIndex: 7 })
      system.start({})
      system.onViewChanged()
      globals._flushRAF()
      globals._dispatchKeyDown("ArrowDown")
      reader.getFocusedIndex = context => (context === "detail_list" ? 12 : 0)
      globals._dispatchKeyDown("Escape")

      // Close, then open again on another title.
      reader.getPresentation = () => null
      reader.isModalOpen = () => false
      system.onViewChanged()
      reader.getPresentation = () => "modal"
      reader.isModalOpen = () => true
      reader.getFocusedIndex = () => 0
      system.onViewChanged()
      globals._flushRAF()
      calls.length = 0

      globals._dispatchKeyDown("ArrowDown")
      expect(calls).toContainEqual({ method: "focusByIndex", args: ["detail_list", 7, { reveal: true }] })
    })

    test("back climbs to the action row, then closes the modal", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const { system, globals } = openModal({ resumeIndex: 0 })
      system.start(hookEl)
      system.onViewChanged()
      globals._flushRAF()

      globals._dispatchKeyDown("ArrowDown")
      expect(system.focusMachine.context).toBe("detail_list")

      globals._dispatchKeyDown("Escape")
      expect(system.focusMachine.context).toBe("detail_actions")
      expect(hookEl.pushEvent).not.toHaveBeenCalled()

      globals._dispatchKeyDown("Escape")
      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
    })

    // UP at the tree's top row follows the graph's `up` edge when the layout
    // declares one (the Manage toolbar card sits spatially above the folder
    // ledger — stopping dead under it read as a dead end; UIDR-019 amended).
    // Mid-tree UP still walks rows; the graph is consulted only at the wall.
    const UP_EDGE_CONFIG = {
      ...OVERLAY_CONFIG,
      overlays: {
        detail: {
          entry: ["detail_actions", "detail_list"],
          layout: {
            detail_actions: { down: ["detail_list"] },
            detail_list: { up: ["detail_actions"], back: ["detail_actions"] },
          },
        },
      },
    }

    function openModalWithUpEdge() {
      return setup({
        getPresentation: () => "modal",
        getOverlayName: () => "detail",
        isModalOpen: () => true,
        getItemCount: context => ({ detail_actions: 3, detail_list: 20 })[context] ?? 8,
        getMatchingIndex: () => -1,
      }, UP_EDGE_CONFIG)
    }

    test("up at the top of the tree climbs the nav graph's up edge", () => {
      const { system, reader, globals } = openModalWithUpEdge()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      globals._dispatchKeyDown("ArrowDown")
      expect(system.focusMachine.context).toBe("detail_list")

      reader.getFocusedIndex = context => (context === "detail_list" ? 0 : 0)
      globals._dispatchKeyDown("ArrowUp")
      expect(system.focusMachine.context).toBe("detail_actions")
    })

    test("up mid-tree walks rows without consulting the graph", () => {
      const { system, reader, calls, globals } = openModalWithUpEdge()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      globals._dispatchKeyDown("ArrowDown")
      reader.getFocusedIndex = context => (context === "detail_list" ? 5 : 0)
      calls.length = 0
      globals._dispatchKeyDown("ArrowUp")

      expect(system.focusMachine.context).toBe("detail_list")
      expect(calls).toContainEqual({ method: "focusByIndex", args: ["detail_list", 4] })
    })

    // Climbing out of the body is a departure, not just a focus move: the zone
    // entered gets the chance to rest its scroller (the action row declares
    // data-nav-enter-scroll-top, so the modal glides back to the hero). BACK
    // lands on the same row but is an escape hatch, not travel — the viewport
    // stays where the user left it. The declaration itself is the writer's
    // business; the orchestrator only distinguishes travelling from escaping.
    test("climbing up out of the tree offers the entered zone its resting scroll", () => {
      const { system, reader, calls, globals } = openModalWithUpEdge()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      globals._dispatchKeyDown("ArrowDown")
      reader.getFocusedIndex = context => (context === "detail_list" ? 0 : 0)
      calls.length = 0
      globals._dispatchKeyDown("ArrowUp")

      expect(system.focusMachine.context).toBe("detail_actions")
      expect(calls).toContainEqual({ method: "scrollZoneToTop", args: ["detail_actions"] })
    })

    test("BACK to the action row leaves the scroll where it is", () => {
      const { system, calls, globals } = openModalWithUpEdge()
      system.start({})
      system.onViewChanged()
      globals._flushRAF()

      globals._dispatchKeyDown("ArrowDown")
      calls.length = 0
      globals._dispatchKeyDown("Escape")

      expect(system.focusMachine.context).toBe("detail_actions")
      expect(calls.some(call => call.method === "scrollZoneToTop")).toBe(false)
    })

    // LEFT and RIGHT in the body are depth. What that means depends on what the
    // cursor is on, so these drive the real DOM predicates through fakes.
    describe("depth", () => {
      // An episode row carries two controls: the synopsis disclosure and the
      // watched toggle. `controls` is how many this row has.
      function fakeRow({ expanded = null, controls = 0, head = null } = {}) {
        const subItems = Array.from({ length: controls }, (_, i) => ({
          name: `control-${i}`,
          focus: mock(() => {}),
          hasAttribute: attr => attr === "data-nav-sub-item",
        }))
        return {
          subItems,
          click: mock(() => {}),
          focus: mock(() => {}),
          hasAttribute: attr => attr === "data-nav-item",
          getAttribute: name => (name === "aria-expanded" && expanded !== null ? expanded : null),
          querySelectorAll: sel => (sel === "[data-nav-sub-item]" ? subItems : []),
          querySelector: sel => (sel === "[data-nav-sub-item]" ? subItems[0] ?? null : null),
          closest: sel => (sel === "[data-nav-group]" ? { querySelector: () => head } : null),
        }
      }

      function inBody(focused) {
        const ctx = openModal({
          resumeIndex: 0,
          getCurrentFocusedItem: () => focused,
          getItemAt: () => focused,
        })
        ctx.system.start({})
        ctx.system.onViewChanged()
        ctx.globals._flushRAF()
        ctx.globals._dispatchKeyDown("ArrowDown")
        ctx.calls.length = 0
        return ctx
      }

      test("right expands a collapsed season", () => {
        const row = fakeRow({ expanded: "false" })
        const { globals } = inBody(row)
        globals._dispatchKeyDown("ArrowRight")
        expect(row.click).toHaveBeenCalled()
      })

      test("right steps into an episode's controls", () => {
        const row = fakeRow({ controls: 2 })
        const { system, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowRight")
        expect(system.focusMachine.subFocus).toBe(true)
        expect(row.subItems[0].focus).toHaveBeenCalled()
      })

      // A row carries more than one control, so RIGHT keeps meaning "deeper"
      // along them — otherwise the watched toggle, always second, is
      // unreachable without a mouse.
      test("right walks along the controls and stops at the last", () => {
        const row = fakeRow({ controls: 2 })
        const { system, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowRight")
        globals._dispatchKeyDown("ArrowRight")
        expect(row.subItems[1].focus).toHaveBeenCalled()

        row.subItems[1].focus.mockClear()
        globals._dispatchKeyDown("ArrowRight")
        expect(system.focusMachine.subFocus).toBe(true)
        expect(row.subItems[1].focus).not.toHaveBeenCalled()
      })

      test("left walks back along the controls before leaving the row", () => {
        const row = fakeRow({ controls: 2 })
        const { system, calls, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowRight")
        globals._dispatchKeyDown("ArrowRight")
        row.subItems[0].focus.mockClear()
        calls.length = 0

        globals._dispatchKeyDown("ArrowLeft")
        expect(row.subItems[0].focus).toHaveBeenCalled()
        expect(system.focusMachine.subFocus).toBe(true)

        globals._dispatchKeyDown("ArrowLeft")
        expect(system.focusMachine.subFocus).toBe(false)
        expect(calls).toContainEqual({ method: "focusByIndex", args: ["detail_list", 0, { reveal: true }] })
      })

      test("back leaves the list from inside a row's controls", () => {
        const row = fakeRow({ controls: 2 })
        const { system, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowRight")
        expect(system.focusMachine.subFocus).toBe(true)

        globals._dispatchKeyDown("Escape")
        expect(system.focusMachine.context).toBe("detail_actions")
        expect(system.focusMachine.subFocus).toBe(false)
      })

      test("right on a row with no controls does nothing — a leaf has no inside", () => {
        const row = fakeRow()
        const { system, calls, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowRight")
        expect(system.focusMachine.subFocus).toBe(false)
        expect(calls.filter(c => c.method === "focusByIndex")).toEqual([])
      })

      test("left collapses an expanded season", () => {
        const row = fakeRow({ expanded: "true" })
        const { globals } = inBody(row)
        globals._dispatchKeyDown("ArrowLeft")
        expect(row.click).toHaveBeenCalled()
      })

      test("left from an episode collapses its season and lands on the header", () => {
        const head = { click: mock(() => {}) }
        const row = fakeRow({ head })
        const { calls, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowLeft")

        expect(calls).toContainEqual({ method: "focusElement", args: [head] })
        expect(head.click).toHaveBeenCalled()
      })

      test("left on an already-collapsed season does nothing", () => {
        const row = fakeRow({ expanded: "false" })
        const { calls, globals } = inBody(row)
        globals._dispatchKeyDown("ArrowLeft")
        expect(row.click).not.toHaveBeenCalled()
        expect(calls.filter(c => c.method !== "setHints")).toEqual([])
      })
    })

    // The Cast sub-view swaps the body's tree for a photo grid. A grid's
    // arrangement carries the meaning, so its region is SHELF-typed and
    // resolved by geometry — the two sections (lead episode / other episodes)
    // and the trailing Show more button need no adjacency table.
    describe("cast body — a spatial region, not a tree", () => {
      const CAST_CONFIG = {
        ...OVERLAY_CONFIG,
        contextSelectors: {
          ...OVERLAY_CONFIG.contextSelectors,
          detail_cast: "[data-nav-zone='detail_cast'] [data-nav-item]",
        },
        instanceTypes: { ...OVERLAY_CONFIG.instanceTypes, detail_cast: "shelf" },
        overlays: {
          detail: {
            entry: ["detail_actions", "detail_list", "detail_cast"],
            layout: {
              detail_actions: { down: ["detail_list", "detail_cast"] },
              detail_list: { back: ["detail_actions"] },
              detail_cast: { up: ["detail_actions"], back: ["detail_actions"] },
            },
          },
        },
      }

      // A 3-column cast grid: two rows of cards, Show more underneath.
      const CAST_RECTS = [
        { x: 0, y: 0, width: 100, height: 140 },
        { x: 110, y: 0, width: 100, height: 140 },
        { x: 220, y: 0, width: 100, height: 140 },
        { x: 0, y: 150, width: 100, height: 140 },
        { x: 110, y: 150, width: 100, height: 140 },
        { x: 220, y: 150, width: 100, height: 140 },
        { x: 0, y: 300, width: 120, height: 32 }, // Show more
      ]

      /** The cast view is showing: the tree zone is not in the DOM at all. */
      function openCastModal(readerOverrides = {}) {
        return setup({
          getPresentation: () => "modal",
          getOverlayName: () => "detail",
          isModalOpen: () => true,
          getItemCount: context =>
            ({ detail_actions: 3, detail_list: 0, detail_cast: CAST_RECTS.length })[context] ?? 8,
          getItemRects: context => (context === "detail_cast" ? CAST_RECTS : []),
          getMatchingIndex: () => -1,
          ...readerOverrides,
        }, CAST_CONFIG)
      }

      test("down from the action row falls through the absent tree into the cast grid", () => {
        const { system, globals } = openCastModal()
        system.start({})
        system.onViewChanged()
        globals._flushRAF()

        globals._dispatchKeyDown("ArrowDown")

        expect(system.focusMachine.context).toBe("detail_cast")
      })

      test("down moves to the card below, not the next card in reading order", () => {
        const { system, reader, calls, globals } = openCastModal()
        system.start({})
        system.onViewChanged()
        globals._flushRAF()
        globals._dispatchKeyDown("ArrowDown")
        reader.getFocusedIndex = context => (context === "detail_cast" ? 1 : 0)
        calls.length = 0

        globals._dispatchKeyDown("ArrowDown")

        const focusCalls = calls.filter(c => c.method === "focusByIndex" && c.args[0] === "detail_cast")
        expect(focusCalls[focusCalls.length - 1].args[1]).toBe(4)
      })

      test("right moves along the row", () => {
        const { system, reader, calls, globals } = openCastModal()
        system.start({})
        system.onViewChanged()
        globals._flushRAF()
        globals._dispatchKeyDown("ArrowDown")
        reader.getFocusedIndex = context => (context === "detail_cast" ? 0 : 0)
        calls.length = 0

        globals._dispatchKeyDown("ArrowRight")

        const focusCalls = calls.filter(c => c.method === "focusByIndex" && c.args[0] === "detail_cast")
        expect(focusCalls[focusCalls.length - 1].args[1]).toBe(1)
      })

      test("up from the top row climbs to the action row", () => {
        const { system, reader, globals } = openCastModal()
        system.start({})
        system.onViewChanged()
        globals._flushRAF()
        globals._dispatchKeyDown("ArrowDown")
        reader.getFocusedIndex = context => (context === "detail_cast" ? 1 : 0)

        globals._dispatchKeyDown("ArrowUp")

        expect(system.focusMachine.context).toBe("detail_actions")
      })

      // Show more grows the list it belongs to. Activating it returns the
      // cursor to the card it came from — grounding the user on a familiar
      // card before the viewport moves and the new cards get navigated.
      test("select on a data-nav-return-focus control refocuses the departed card after the patch", () => {
        const button = {
          click: mock(() => {}),
          dataset: {},
          hasAttribute: attr => attr === "data-nav-item" || attr === "data-nav-return-focus",
        }
        const { system, reader, calls, globals } = openCastModal()
        system.start({})
        system.onViewChanged()
        globals._flushRAF()
        globals._dispatchKeyDown("ArrowDown")

        // Cursor on card 3 (last row); DOWN lands on Show more (index 6).
        reader.getFocusedIndex = context => (context === "detail_cast" ? 3 : 0)
        globals._dispatchKeyDown("ArrowDown")
        reader.getFocusedIndex = context => (context === "detail_cast" ? 6 : 0)
        reader.getCurrentFocusedItem = () => button

        globals._dispatchKeyDown("Enter")
        expect(button.click).toHaveBeenCalled()

        // The LiveView patch pops the next page of cards in.
        calls.length = 0
        system.onViewChanged()
        globals._flushRAF()

        expect(calls).toContainEqual({
          method: "focusByIndex",
          args: ["detail_cast", 3, { reveal: true }],
        })
      })

      test("activating a control without the attribute leaves the cursor alone", () => {
        const button = {
          click: mock(() => {}),
          dataset: {},
          hasAttribute: attr => attr === "data-nav-item",
        }
        const { system, reader, calls, globals } = openCastModal()
        system.start({})
        system.onViewChanged()
        globals._flushRAF()
        globals._dispatchKeyDown("ArrowDown")
        reader.getFocusedIndex = context => (context === "detail_cast" ? 3 : 0)
        globals._dispatchKeyDown("ArrowDown")
        reader.getFocusedIndex = context => (context === "detail_cast" ? 6 : 0)
        reader.getCurrentFocusedItem = () => button

        globals._dispatchKeyDown("Enter")
        calls.length = 0
        system.onViewChanged()
        globals._flushRAF()

        expect(calls.filter(c => c.method === "focusByIndex" && c.args[0] === "detail_cast")).toEqual([])
      })

      test("back climbs from the cast grid to the action row, then closes", () => {
        const hookEl = { pushEvent: mock(() => {}) }
        const { system, globals } = openCastModal()
        system.start(hookEl)
        system.onViewChanged()
        globals._flushRAF()
        globals._dispatchKeyDown("ArrowDown")
        expect(system.focusMachine.context).toBe("detail_cast")

        globals._dispatchKeyDown("Escape")
        expect(system.focusMachine.context).toBe("detail_actions")
        expect(hookEl.pushEvent).not.toHaveBeenCalled()

        globals._dispatchKeyDown("Escape")
        expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
      })
    })
  })

  // The mouse is used alongside the keyboard, not instead of it: a pointer
  // user clicks into a modal and hits Escape to back out without ceding the
  // pointer's ownership of focus and scroll. Only cursor-driving keys (arrows,
  // Enter, zone brackets) switch the method — command keys run their action in
  // mouse mode, and every focus write their execution performs must therefore
  // be reveal-suppressed so the viewport the pointer owns never moves.
  describe("command keys do not claim the cursor", () => {
    function mouseMode(globals) {
      globals._dispatchMouseMove(100, 100)
      globals._dispatchMouseMove(200, 200)
    }

    test("Escape stays in mouse mode while its BACK action still runs", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const { system, calls, globals } = setup({ getPresentation: () => "modal" })
      system.start(hookEl)
      system.onViewChanged()
      mouseMode(globals)
      calls.length = 0

      globals._dispatchKeyDown("Escape")

      expect(hookEl.pushEvent).toHaveBeenCalledWith("close_detail", {})
      expect(system.inputDetector.current).toBe("mouse")
      expect(calls.filter(c => c.method === "setInputMethod").length).toBe(0)
    })

    test("an arrow key switches a mouse user back to keyboard mode", () => {
      const { system, calls, globals } = setup()
      system.start({})
      mouseMode(globals)
      calls.length = 0

      globals._dispatchKeyDown("ArrowDown")

      const methodCalls = calls.filter(c => c.method === "setInputMethod")
      expect(methodCalls.length).toBe(1)
      expect(methodCalls[0].args).toEqual(["keyboard"])
    })

    test("nested-view Escape in mouse mode refocuses the modal without revealing", () => {
      const hookEl = { pushEvent: mock(() => {}) }
      const { system, calls, globals } = setup({
        getPresentation: () => "modal",
        isDetailNested: () => true,
      })
      system.start(hookEl)
      system.onViewChanged()
      mouseMode(globals)

      globals._dispatchKeyDown("Escape")
      expect(system._pendingModalRefocus).toBe(true)
      calls.length = 0

      // The LiveView patch back to the root view lands.
      system.onViewChanged()

      const focusCalls = calls.filter(c => c.method === "focusFirst")
      expect(focusCalls.length).toBe(1)
      expect(focusCalls[0].args).toEqual([Context.MODAL, { reveal: false }])
    })

    test("CLEAR follow-focus in mouse mode re-asserts without revealing", () => {
      const { system, calls, globals } = setup({
        getZone: () => "library",
        getPageBehavior: () => "library",
      }, {
        createBehavior: (name) =>
          name === "library" ? { onClear: () => "grid", onSyncState: () => ({}) } : null,
      })
      system.start({})
      mouseMode(globals)
      calls.length = 0

      globals._dispatchKeyDown("Backspace")

      const focusCalls = calls.filter(c =>
        c.method === "focusFirst" || c.method === "focusByIndex" || c.method === "focusByEntityId")
      expect(focusCalls.length).toBeGreaterThan(0)
      for (const call of focusCalls) {
        expect(call.args.at(-1)).toEqual({ reveal: false })
      }
    })

    test("Escape-exit from the sidebar in mouse mode re-enters content without revealing", () => {
      const { system, calls, globals } = setup()
      system.start({})
      system.focusMachine.forceContext("sidebar")
      mouseMode(globals)
      calls.length = 0

      globals._dispatchKeyDown("Escape")

      expect(system.focusMachine.context).toBe(Context.GRID)
      const focusCalls = calls.filter(c =>
        c.method === "focusFirst" || c.method === "focusByIndex" || c.method === "focusByEntityId")
      expect(focusCalls.length).toBeGreaterThan(0)
      for (const call of focusCalls) {
        expect(call.args.at(-1)).toEqual({ reveal: false })
      }
    })
  })

  describe("BACK out of a zone that declares a dismiss event", () => {
    // A page layout with a menu list (a TREE) under its toolbar: DOWN enters
    // it, BACK leaves along the `back` edge — and the zone's
    // `data-nav-dismiss-event` asks the LiveView to close the list, so the
    // cursor and the DOM leave together.
    const MENU_LAYOUTS = {
      ...TEST_LAYOUTS,
      menus: {
        toolbar: { down: ["menu", "grid"] },
        menu:    { up: ["toolbar"], back: ["toolbar"] },
        grid:    { up: ["toolbar"] },
        sidebar: { right: ["toolbar", "grid"] },
      },
    }

    function menuSetup(readerOverrides = {}) {
      return setup(
        {
          getZone: () => "menus",
          getItemCount: () => 2,
          getFocusedIndex: () => 0,
          getZoneDismissEvent: (ctx) => (ctx === "menu" ? "close_menu" : null),
          ...readerOverrides,
        },
        {
          contextSelectors: { ...TEST_CONFIG.contextSelectors, menu: "[data-nav-zone='menu'] [data-nav-item]" },
          instanceTypes: { ...TEST_CONFIG.instanceTypes, menu: Context.TREE },
          layouts: MENU_LAYOUTS,
          cursorStartPriority: { ...TEST_CONFIG.cursorStartPriority, menus: ["toolbar", "grid", "sidebar"] },
        },
      )
    }

    test("BACK from the menu returns to the toolbar and pushes the zone's dismiss event", () => {
      const { system } = menuSetup()
      const pushEvent = mock(() => {})
      system.start({ pushEvent })
      system.focusMachine.forceContext("menu")

      system._handleAction(Action.BACK)

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
      expect(pushEvent).toHaveBeenCalledWith("close_menu", {})
    })

    test("BACK lands on the item the cursor left from, not the toolbar's active tab", () => {
      const { system, calls } = menuSetup({
        getItemCount: () => 5,
        getActiveItemIndex: (ctx) => (ctx === Context.TOOLBAR ? 0 : -1),
      })
      system.start({ pushEvent: mock(() => {}) })
      // The cursor opened the menu from the toolbar's fourth item (Sort).
      system._contextMemory[Context.TOOLBAR] = 3
      system.focusMachine.forceContext("menu")
      calls.length = 0

      system._handleAction(Action.BACK)

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
      const landing = calls.find(c => c.method === "focusByIndex")
      expect(landing.args[0]).toBe(Context.TOOLBAR)
      expect(landing.args[1]).toBe(3)
    })

    test("BACK from a zone without a dismiss event pushes nothing", () => {
      const { system } = menuSetup({ getZoneDismissEvent: () => null })
      const pushEvent = mock(() => {})
      system.start({ pushEvent })
      system.focusMachine.forceContext("menu")

      system._handleAction(Action.BACK)

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
      expect(pushEvent).not.toHaveBeenCalled()
    })

    test("BACK from a zone with no back edge enters the sidebar, closing the zone's list on the way", () => {
      const { system } = menuSetup({
        getZoneDismissEvent: (ctx) => (ctx === Context.TOOLBAR ? "close_list" : null),
        getActiveItemIndex: (ctx) => (ctx === "sidebar" ? 0 : -1),
      })
      const pushEvent = mock(() => {})
      system.start({ pushEvent })
      system.focusMachine.forceContext(Context.TOOLBAR)

      system._handleAction(Action.BACK)

      expect(system.focusMachine.context).toBe("sidebar")
      expect(pushEvent).toHaveBeenCalledWith("close_list", {})
    })
  })

  // Campaign input-coverage (2026-11-04): gaps the page review found in the
  // framework itself.
  describe("input coverage", () => {
    const PAGE_CONFIG = {
      contextSelectors: {
        ...TEST_CONFIG.contextSelectors,
        feed: "[data-nav-zone='feed'] [data-nav-item]",
        card: "[data-nav-zone='card'] [data-nav-item]",
        sort_menu: "[data-nav-zone='sort_menu'] [data-nav-item]",
        picker: "[data-nav-zone='picker'] [data-nav-item]",
        tracks: "[data-nav-zone='tracks'] [data-nav-item]",
      },
      instanceTypes: {
        ...TEST_CONFIG.instanceTypes, feed: Context.TREE, card: Context.GRID,
        sort_menu: Context.TREE, picker: Context.SHELF, tracks: Context.MENU,
      },
      layouts: {
        ...TEST_LAYOUTS,
        social: {
          zone_tabs: { down: ["feed"] },
          feed:      { up: ["zone_tabs"], right: ["card"] },
          card:      { up: ["zone_tabs"], left: ["feed"] },
          sidebar:   { right: ["feed", "zone_tabs"] },
        },
        sorting: {
          toolbar:   { down: ["sort_menu", "grid"] },
          sort_menu: { up: ["toolbar"], back: ["toolbar"] },
          grid:      { up: ["toolbar"] },
          sidebar:   { right: ["grid", "toolbar"] },
        },
        door: {
          picker:  {},
          sidebar: { right: ["picker"] },
        },
      },
      cursorStartPriority: {
        ...TEST_CONFIG.cursorStartPriority,
        social: ["feed", "zone_tabs", "sidebar"],
        sorting: ["grid", "toolbar", "sidebar"],
        door: ["picker", "sidebar"],
      },
      overlays: { tracks: { entry: ["tracks"], layout: { tracks: {} } } },
    }

    test("closing a modal opened from a tree row returns the cursor to that row", () => {
      let presentation = null
      const { system, calls, globals } = setup({
        getZone: () => "social",
        getPresentation: () => presentation,
        getFocusedIndex: (ctx) => (ctx === "feed" ? 3 : -1),
        getItemCount: () => 6,
      }, PAGE_CONFIG)
      system.start({})
      system.focusMachine.forceContext("feed")

      presentation = "modal"
      system.onViewChanged()
      globals._flushRAF()
      presentation = null
      system.onViewChanged()
      calls.length = 0
      globals._flushRAF()

      expect(system.focusMachine.context).toBe("feed")
      expect(calls.find(c => c.method === "focusByIndex")?.args.slice(0, 2)).toEqual(["feed", 3])
    })

    test("a grid whose items carry no entity id is remembered by position", () => {
      let focused = { dataset: {}, hasAttribute: () => false }
      const { system, calls } = setup({
        getZone: () => "settings",
        getFocusedIndex: (ctx) => (ctx === Context.GRID ? 5 : 0),
        getCurrentFocusedItem: () => focused,
        getActiveItemIndex: (ctx) => (ctx === "sidebar" ? 0 : -1),
        getItemCount: () => 9,
      })
      system.start({})
      system.focusMachine.forceContext(Context.GRID)

      system._handleAction(Action.BACK)
      expect(system.focusMachine.context).toBe("sidebar")
      calls.length = 0
      system._handleAction(Action.BACK)

      expect(system.focusMachine.context).toBe(Context.GRID)
      expect(calls.find(c => c.method === "focusByIndex")?.args.slice(0, 2)).toEqual([Context.GRID, 5])
    })

    test("a wall in any context type follows the layout's edge", () => {
      const { system } = setup({
        getZone: () => "social",
        getFocusedIndex: () => 0,
        getItemCount: () => 4,
      }, PAGE_CONFIG)
      system.start({})
      system.focusMachine.forceContext("card")

      system._handleAction(Action.NAVIGATE_UP)

      expect(system.focusMachine.context).toBe(Context.ZONE_TABS)
    })

    test("BACK on a page whose main menu is absent does not enter it", () => {
      const { system } = setup({
        getZone: () => "door",
        getItemCount: (ctx) => (ctx === "picker" ? 3 : 0),
      }, { ...PAGE_CONFIG, alwaysPopulated: ["sections"] })
      system.start({})
      expect(system.focusMachine.context).toBe("picker")

      system._handleAction(Action.BACK)

      expect(system.focusMachine.context).toBe("picker")
    })

    test("BACK on a page whose main menu is absent leaves the app on a shell that can", () => {
      const leaveApp = mock(() => {})
      const { system } = setup({
        getZone: () => "door",
        getItemCount: (ctx) => (ctx === "picker" ? 3 : 0),
      }, { ...PAGE_CONFIG, alwaysPopulated: ["sections"], leaveApp })
      system.start({})

      system._handleAction(Action.BACK)

      expect(leaveApp).toHaveBeenCalled()
    })

    test("an overlay opens on its region's chosen item, not its first", () => {
      let presentation = null
      const { system, calls, globals } = setup({
        getZone: () => "social",
        getPresentation: () => presentation,
        getOverlayName: () => (presentation ? "tracks" : null),
        getActiveItemIndex: (ctx) => (ctx === "tracks" ? 2 : -1),
        getItemCount: () => 4,
      }, PAGE_CONFIG)
      system.start({})

      presentation = "modal"
      system.onViewChanged()
      calls.length = 0
      globals._flushRAF()

      expect(system.focusMachine.context).toBe("tracks")
      expect(calls.find(c => c.method === "focusByIndex" || c.method === "focusFirst")?.args.slice(0, 2))
        .toEqual(["tracks", 2])
    })

    describe("a nested menu", () => {
      function sortSetup() {
        const state = { menu: 0 }
        const hookEl = { pushEvent: mock(() => {}) }
        const result = setup({
          getZone: () => "sorting",
          getItemCount: (ctx) => (ctx === "sort_menu" ? state.menu : 4),
          getFocusedIndex: () => 0,
          getZoneDismissEvent: (ctx) => (ctx === "sort_menu" ? "close_sort" : null),
        }, PAGE_CONFIG)
        result.system.start(hookEl)
        result.system.focusMachine.forceContext(Context.TOOLBAR)
        return { ...result, state, hookEl }
      }

      test("takes the cursor when it opens under its trigger", () => {
        const { system, calls, state } = sortSetup()
        state.menu = 3
        calls.length = 0
        system.onViewChanged()

        expect(system.focusMachine.context).toBe("sort_menu")
        expect(calls.some(c => c.args[0] === "sort_menu")).toBe(true)
      })

      test("closes when the cursor leaves it by an arrow, not only by BACK", () => {
        const { system, state, hookEl } = sortSetup()
        state.menu = 3
        system.onViewChanged()

        system._handleAction(Action.NAVIGATE_UP)

        expect(system.focusMachine.context).toBe(Context.TOOLBAR)
        expect(hookEl.pushEvent).toHaveBeenCalledWith("close_sort", {})
      })

      test("opened from a row's control, it leaves the row's controls behind", () => {
        const { system, state } = sortSetup()
        system.focusMachine.beginSubFocus()
        system._subFocusIndex = 0
        state.menu = 3
        system.onViewChanged()

        expect(system.focusMachine.context).toBe("sort_menu")
        expect(system.focusMachine.subFocus).toBe(false)
        expect(system._subFocusIndex).toBe(null)
      })

      test("an arrow off its end returns to the trigger, as BACK does", () => {
        const { system, calls, state, reader } = sortSetup()
        // The trigger (Sort) is the toolbar's fourth item; its first (All) is
        // the active tab, which a plain entry would prefer.
        reader.getFocusedIndex = (ctx) => (ctx === Context.TOOLBAR ? 3 : 0)
        reader.getActiveItemIndex = (ctx) => (ctx === Context.TOOLBAR ? 0 : -1)
        state.menu = 3
        system.onViewChanged()
        calls.length = 0

        system._handleAction(Action.NAVIGATE_UP)

        expect(system.focusMachine.context).toBe(Context.TOOLBAR)
        expect(calls.find(c => c.method === "focusByIndex")?.args.slice(0, 2)).toEqual([Context.TOOLBAR, 3])
      })

      test("does not take the cursor when it opens while the cursor is elsewhere", () => {
        const { system, state } = sortSetup()
        system.focusMachine.forceContext(Context.GRID)
        state.menu = 3
        system.onViewChanged()

        expect(system.focusMachine.context).toBe(Context.GRID)
      })
    })

    test("a page opens on its declared cursor start, even when the grid has items", () => {
      const { system } = setup({ getZone: () => "settings", getItemCount: () => 6 })
      system.start({})
      expect(system.focusMachine.context).toBe("sections")
    })

    test("a clear whose target is not on the page yet leaves the cursor where it is", () => {
      const { system } = setup({
        getZone: () => "library",
        getItemCount: (ctx) => (ctx === Context.GRID ? 0 : 3),
        getPageBehavior: () => "library",
      }, { createBehavior: () => ({ onClear: () => Context.GRID }) })
      system.start({})
      system.focusMachine.forceContext(Context.TOOLBAR)

      system._onSourceAction(Action.CLEAR)

      expect(system.focusMachine.context).toBe(Context.TOOLBAR)
    })

    // An overlay covers the page: the page's own clear (a search box beneath
    // the title modal or the viewing layer) does not run while it is open.
    test("CLEAR in an open overlay does not reach the page's clear", () => {
      const onClear = mock(() => {})
      const { system, globals } = setup({
        getZone: () => "library",
        getPresentation: () => "modal",
        getPageBehavior: () => "library",
      }, { createBehavior: () => ({ onClear }) })
      system.start({})
      globals._flushRAF()

      system._onSourceAction(Action.CLEAR)

      expect(onClear).not.toHaveBeenCalled()
    })

    // The hint bar states what each button does now, derived from the same
    // state the press is answered from.
    describe("the hint bar", () => {
      function lastHints(calls) {
        return calls.filter(c => c.method === "setHints").at(-1)?.args[0]
      }

      test("content on a page with a clear and tabs: B opens the menu, Y clears, the bumpers switch tabs", () => {
        const card = { dataset: { entityId: "movie-1" }, hasAttribute: () => false }
        const { system, calls } = setup({
          getZone: () => "library",
          getPageBehavior: () => "library",
          getCurrentFocusedItem: () => card,
          getZoneTabCount: () => 3,
        })
        system.start({})
        expect(lastHints(calls)).toEqual({ back: "enter_menu", clear: true, play: true, tabs: true })
      })

      test("a page without a clear, tabs or a playable item says so", () => {
        const { system, calls } = setup({ getZone: () => "settings", getZoneTabCount: () => 0 })
        system.start({})
        expect(lastHints(calls)).toEqual({ back: "enter_menu", clear: false, play: false, tabs: false })
      })

      test("an open overlay: B closes it, and the page's clear and tabs are out of reach", () => {
        const { system, calls, globals } = setup({
          getZone: () => "library",
          getPageBehavior: () => "library",
          getPresentation: () => "modal",
          getZoneTabCount: () => 3,
        })
        system.start({})
        globals._flushRAF()
        expect(lastHints(calls)).toMatchObject({ back: "dismiss", clear: false, tabs: false })
      })

      test("the legend follows the cursor: after BACK into the menu, B exits it", () => {
        const { system, calls } = setup({ getZone: () => "library" })
        system.start({})
        system._onSourceAction(Action.BACK)
        expect(lastHints(calls).back).toBe("exit_menu")
      })
    })

    test("a page behaviour attaches once when the page starts", () => {
      const onAttach = mock(() => {})
      const { system } = setup({ getPageBehavior: () => "library" }, { createBehavior: () => ({ onAttach }) })
      system.start({})
      expect(onAttach).toHaveBeenCalledTimes(1)
    })

    // A TREE's LEFT and RIGHT are depth; where there is no depth left to
    // travel, they are a wall like any other, and the graph answers — a
    // person's rows beside their card, a feed beside the Undo toast.
    describe("a tree's sideways walls", () => {
      const TREE_CONFIG = {
        ...PAGE_CONFIG,
        layouts: { ...PAGE_CONFIG.layouts, social: { ...PAGE_CONFIG.layouts.social, feed: { up: ["zone_tabs"], right: ["card"] } } },
      }
      function treeSetup(item) {
        const result = setup({
          getZone: () => "social",
          getItemCount: () => 4,
          getFocusedIndex: () => 1,
          getCurrentFocusedItem: () => item,
          getItemAt: () => item,
        }, TREE_CONFIG)
        result.system.start({})
        result.system.focusMachine.forceContext("feed")
        return result
      }
      const leaf = () => ({ dataset: {}, getAttribute: () => null, querySelectorAll: () => [], closest: () => null, hasAttribute: () => false })

      test("RIGHT on a row with no controls follows the graph's right edge", () => {
        const { system } = treeSetup(leaf())
        system._handleAction(Action.NAVIGATE_RIGHT)
        expect(system.focusMachine.context).toBe("card")
      })

      test("RIGHT past a row's last control follows the graph's right edge", () => {
        const button = { focus: () => {}, dataset: {} }
        const row = { ...leaf(), querySelectorAll: () => [button] }
        const { system } = treeSetup(row)
        system._handleAction(Action.NAVIGATE_RIGHT)
        expect(system.focusMachine.subFocus).toBe(true)
        system._handleAction(Action.NAVIGATE_RIGHT)
        expect(system.focusMachine.context).toBe("card")
        expect(system.focusMachine.subFocus).toBe(false)
      })

      test("LEFT on a row with nothing to close follows the graph's left edge", () => {
        const layouts = { ...TREE_CONFIG.layouts, social: { ...TREE_CONFIG.layouts.social, feed: { left: ["zone_tabs"] } } }
        const { system } = setup({
          getZone: () => "social", getItemCount: () => 4, getFocusedIndex: () => 1,
          getCurrentFocusedItem: () => leaf(),
        }, { ...TREE_CONFIG, layouts })
        system.start({})
        system.focusMachine.forceContext("feed")
        system._handleAction(Action.NAVIGATE_LEFT)
        expect(system.focusMachine.context).toBe(Context.ZONE_TABS)
      })
    })

    test("a grid restores like every context: a declared default when nothing is remembered", () => {
      const { system, calls } = setup({
        getZone: () => "library",
        getMatchingIndex: (ctx, sel) => (ctx === Context.GRID && sel === "[data-selected]" ? 4 : -1),
      }, { entryDefaults: { grid: "[data-selected]" } })
      system.start({})
      calls.length = 0
      system._restoreContextFocus(Context.GRID)
      expect(calls.find(c => c.method === "focusByIndex")?.args.slice(0, 2)).toEqual([Context.GRID, 4])
    })
  })
})
