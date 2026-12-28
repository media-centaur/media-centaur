---
name: user-interface
description: "Use this skill before any UI work — LiveView templates, components, CSS, styling, layout, modals, cards, badges, buttons, themes, or visual design. Contains all component recipes, styling conventions, and design principles."
---

## The TV performance floor ([UIDR-056])

Every UI change must hold on the TV app (Android WebView, MediaTek MT5895, 3 GB) — the slowest device the app supports. Read [`docs/tv-performance.md`](../../../docs/tv-performance.md) before touching CSS, layout, images, animation or scrolling. Standing rules: no backdrop blur on a remote player (off under `html[data-player="remote"]`); no `background-attachment: fixed` (test-enforced); animate only `transform`/`opacity`; nothing added to a scroll frame's main-thread work; images decoded no larger than the display; design at 1920 CSS px. Verify with `mc-tv-smooth` interleaved against the base and record the numbers.

[UIDR-056]: ../../../decisions/2026-10-25-uidr-056-the-tv-app-is-the-performance-floor.md

## Design Values

- **Readability first.** Every visual choice serves readability above aesthetics.
- **Color is signal.** Calm when healthy, color draws attention to problems.
- **Dark-only.** Cool slate grays (hue 264). One daisyUI theme (`dark`, `default: true`); there is no light theme and no theme toggle.
- **System fonts.** Monospace only for functional alignment (paths, IDs, tables).
- **Cards for grouping.** Scannable, self-contained sections.
- **Live data feels alive.** Smooth real-time updates, quiet when idle.
- **Inspiration:** Linear.app — clean, fast, focused, excellent dark mode.

## Rendering Defaults ([UIDR-012])

Media Centaur is a specialized desktop app, not a public-internet web app. We trade memory and bandwidth (essentially free in this context) for instant perception. These rules apply to every UI surface unless explicitly justified otherwise:

**Images in the page flow:**

```html
<img src={...} loading="eager" decoding="sync" />
```

Enforced by `MediaCentaur.Credo.Checks.ImgAttributeDefaults` (MC0016). `loading="lazy"` is reserved for bounded reveal-on-demand surfaces (cast headshots, track-search results). Adding a third lazy site requires extending the exempt list with a justification.

**Hero / page-dominant images:** add `fetchpriority="high"`. Two per surface max — the priority signal must remain meaningful.

```html
<img src={@hero.backdrop_url} loading="eager" decoding="sync" fetchpriority="high" />
```

**Exception — the hero backdrop of an assembled page**, Home and Search, the app's two page-artwork surfaces ([UIDR-033], amended 2026-11-01): render `<HeroBackdrop.hero_backdrop backdrop_url={...} />`, a canvas painted by the `HeroBackdrop` hook from a decoded-bitmap cache of two slots that survives live navigation ([UIDR-032]). A 4K `<img>` here re-decoded on every return and Chromium painted the page without it first.

**Every other page carries the scrim only** — `.page-side-dim`, or `.page-side-dim-calm` on pages sparse enough that the standard ramp reads as a band (Settings, Status, Downloads). A page shows artwork when the artwork *is* the page's subject; decorative bands of an unrelated title are removed and don't come back ([UIDR-033]).

**Stable iterator ids.** Every `:for`'d root element gets `id={"<component>-#{item.entity_id}"}` so morphdom preserves it across renders. Without ids, items are torn down and rebuilt on every patch, replaying the decode/paint cycle.

```html
<button :for={item <- @items} id={"poster-row-#{item.entity_id}"} ...>
```

**No entrance animations on routine renders.** A page paint is not a moment to celebrate. Don't use `phx-mounted={JS.transition(...)}` for fade-in / slide-in on lists. Modal panels keep a 150ms scale-in (signals layering) — that's the ceiling.

**Don't mask transport failures.** WebSocket is the only LiveView transport. No longpoll fallback. A real reconnect attempt is better UX than a hidden slow path.

**Image cache headers** (already wired in `MediaCentaurWeb.Plugs.ImageServer`):
- Versioned URLs (`?v=<n>`): `public, max-age=31536000, immutable`
- Plain URLs: `public, max-age=3600` + ETag

**Hashed static assets are `immutable`** (`Plug.Static` opts in `endpoint.ex`). Phoenix's content-hashed filenames guarantee correctness.

**Static defaults in HTML to avoid pre-JS flash.** Anything driven by an attribute on `<html>` (input-method, sidebar collapse) gets a sane static default in `root.html.heex`. JS upgrades it later — but the first paint already matches.

## Theme System

One dark theme via the daisyUI plugin (`name: "dark"`, `default: true`, `themes: false`). There is no light theme and no theme toggle — the app is dark-only. Colors use oklch color space with hue 264 (cool slate).

**Always use theme variables** — never hardcode oklch for themeable colors:
- Tailwind: `text-base-content/60`, `bg-primary/10`
- CSS: `oklch(from var(--color-base-content) l c h / 0.6)`
- Exception: achromatic overlays (`oklch(0% 0 0 / 0.7)`) and theme-independent elements (gamepad HUD)

**Semantic colors:**
| Role | Usage |
|------|-------|
| Primary (blue) | Interactive elements, focus rings, accents |
| Success (muted green) | Healthy, completed, playing |
| Warning (amber) | Attention, risky, paused |
| Error (clear red) | Failed, destructive, critical |
| Info (cool blue) | Informational, TV type badge |
| Base content | Text hierarchy via opacity: `/80` primary, `/60` secondary, `/55` the floor for anything read as text (MC0034). `/40` and below only for icons, separator glyphs, placeholders and disabled controls. |

## Glassmorphism (Three Tiers)

| Class | Purpose | Key Properties |
|-------|---------|---------------|
| `.glass-surface` | Cards, panels, primary surfaces | Semi-transparent bg, `backdrop-filter: blur(12px)`, border, shadow |
| `.glass-inset` | Nested panels, image placeholders, toggle items | Subtler bg, no blur, no shadow |
| `.glass-sidebar` | Left navigation | `backdrop-filter: blur(30px)`, border-right |

Body has a fixed two-tone radial gradient background, drawn on a fixed `body::before` layer — never `background-attachment: fixed`, which Chromium repaints on every scroll frame (it held the TV app's scrolling to 30 fps). Glass surfaces float above it.

**A remote player draws glass without blur.** The root layout sets `data-player="remote"` on `<html>` for a paired player (the TV app), and `app.css` turns every `backdrop-filter` off under it: the TV's GPU took 93 ms a frame over the library's blurred poster cards. Keep a glass surface legible without its blur — it must not depend on the blur for contrast. Measure the TV's smoothness with `~/scripts/agents/mc-tv-smooth` (frames as presented on screen) and explain a slow frame with `mc-tv-trace`.

## Storybook (live catalog)

Every recipe below has a runnable counterpart in **Phoenix Storybook** at <http://localhost:2160/storybook> (dev-only). When adding a recipe, add a story; when changing a component that already has a story, **edit the story variation first** and treat it as the acceptance criterion before editing the component itself. See `storybook` skill → *Storybook-first for visual changes*.

The full philosophy and triage table live at [`docs/storybook.md`](../../../docs/storybook.md). The dedicated [`storybook`](../storybook/SKILL.md) skill covers conventions and anti-patterns.

**Story rule.** Story modules must live under `MediaCentaurWeb.Storybook.*` — that places them inside the `MediaCentaurWeb` boundary. The default `Storybook.*` namespace from the generator is wrong for this repo.

## Component Recipes

### Buttons

**Always** use the `<.button>` component with a `variant` and `size`. Raw `class="btn ..."` strings in templates are flagged by `MediaCentaur.Credo.Checks.RawButtonClass` (precommit). Pass extra Tailwind utilities through the component's `class` attribute.

| Variant | Use | Daisy classes (under the hood) |
|---------|-----|--------------------------------|
| `"primary"` | Solid CTA — one per view (hero Play, modal confirm) | `btn-primary` |
| `"secondary"` (default) | Soft blue — default action, navigation, hero "More info" | `btn-soft btn-primary` |
| `"action"` | Approve, install, scan | `btn-soft btn-success` |
| `"info"` | TMDB / track-related | `btn-soft btn-info` |
| `"risky"` | Rematch, stop tracking, restart | `btn-soft btn-warning` |
| `"danger"` | Delete, clear DB | `btn-soft btn-error` |
| `"dismiss"` | Cancel, close, back, page nav | `btn-ghost` |
| `"destructive_inline"` | Inline trash icons | `btn-ghost text-error` |
| `"neutral"` | Quiet pill (test connection, repair) | `btn-soft` |
| `"outline"` | Low-emphasis switch (status report) | `btn-outline` |

Sizes: `"xs"`, `"sm"`, `"md"` (default), `"lg"`. Shapes: `"circle"`, `"square"` for icon-only buttons.

```html
<.button variant="primary" size="lg" phx-click="play">Play</.button>
<.button variant="secondary" size="lg" phx-click="open">More info</.button>
<.button variant="dismiss" size="sm" phx-click="cancel">Cancel</.button>
<.button variant="danger" size="sm" phx-click="delete">Delete</.button>
```

**Never** use solid-fill semantic buttons (`btn-success`, `btn-error` alone) — text washes out on glass.

**Standard labels.** Use `"More info"` (not `"Details"`, `"More"`, or `"Info"`) for the secondary action that *opens* an entity's detail view from a card or hero — the hero CTA pair is always **Play** + **More info**. *Inside* the detail modal, the secondary toggle is **Manage** (cog icon); it keeps that label while the sub-view is open (`aria-pressed`), and the way out is the view control named for its destination ("Overview", "Episodes").

### Glass menu

The house dropdown idiom (`.glass-menu*` in `app.css`): a trigger with a chevron and an anchored glass list beneath it, open state owned by the LiveView. **Always** compose it from `MediaCentaurWeb.Components.GlassMenu` — never hand-roll `.glass-menu` markup or a private keyboard model.

| Component | Use |
|---|---|
| `menu_list/1` | The anchored list on its own: `id`, `zone` (its `data-nav-zone`, a TREE in `config.js`), `on_close` (the event BACK pushes on the way out, rendered as `data-nav-dismiss-event`), `:item` slot (`event`, `values`, `active` — an active item is a `menuitemradio`) |
| `split_button/1` | A main segment that performs an action (`phx-click` in `rest`) joined to a chevron that opens the list — the title detail modal's Download, and the picker's on Downloads. Any button variant but `outline`. `placement="above"` and `align="end"` for a trigger at the bottom right of a scrolling body |
| `menu_select/1` | A trigger showing the current value (`value_label`) with the options in the list, the current one `active` — the scope select beside a series' Download, the library sort. `label` is the hidden accessible name read before the value |
| `menu_trigger/1` | The quiet trigger alone (value + chevron), for a surface that anchors something other than a list beneath it: the Watchlist row's state line in front of its caught-up panel (`.glass-menu-panel`, `haspopup="dialog"`). `menu_select` draws its own trigger with it |

`open`, `on_toggle`, `on_close` and `menu_zone` are the LiveView's: one open-menu assign, a toggle event, and a close event the click-away and BACK share. The list's zone needs a `back` edge to the trigger's zone in `config.js` so BACK closes it (see the `input-system` skill). Settings uses its own kit (choice pill, native select rows); the glass menu is for content surfaces.

### Empty states ([UIDR-034])

**Always** use `<.empty_state>`. A surface with nothing on it states the
diagnosed reason it is empty and the one action that changes it — never
"nothing here yet", which the empty screen already shows.

A page that can be empty for more than one reason **diagnoses first**, in a
pure function (`HomeLive.Logic.empty_reason/1`,
`LibraryHelpers.empty_grid_reason/2`, `WatchHistoryLive.empty_reason/1`), then
renders the matching copy. Never assert a cause the page cannot compute — that
was the Home bug: "no media directory has been scanned" printed whether or not
one was.

```html
<.empty_state icon="hero-film" headline="Point it at your media">
  Home fills itself once files are found.
  <:action>
    <.button variant="primary" size="sm" navigate={~p"/settings?section=library"}>
      Add a media directory
    </.button>
  </:action>
</.empty_state>
```

Headline names what fills the place; the body carries the consequence; the
`action` slot the way out (two buttons is the ceiling). Drop the icon on a tab
body inside an already-titled page. Bookkeeping over zero rows — stat tiles, a
blank heatmap, a filter for nothing — does not render above an empty state.

A capability gap is a diagnosis too: a surface whose content all comes from an
integration says so rather than reporting an empty result the query never had a
chance to fill.

### Badges

**Always** use the `<.badge>` component with a `variant` and `size` for any `badge`-styled element. Raw `class="badge ..."` strings (and `class={["badge ...", ...]}` list expressions) in templates are flagged by `MediaCentaur.Credo.Checks.RawBadgeClass` (precommit). Pass extra Tailwind utilities through the component's `class` attribute.

| Variant | Use | Daisy classes |
|---------|-----|---------------|
| `"metric"` (default) | Solid neutral count/score chip | `badge` |
| `"type"` | Outline classification (Movie, TV, Extra) | `badge-outline` |
| `"info"` | Solid info — neutral state (downloading, queued type) | `badge-info` |
| `"success"` | Solid success — completed, healthy | `badge-success` |
| `"warning"` | Solid warning — paused, stalled | `badge-warning` |
| `"error"` | Solid error — failed, broken | `badge-error` |
| `"ghost"` | Muted/quiet count, low-emphasis | `badge-ghost` |
| `"primary"` | Solid primary — active filter pill, attention-grabbing label | `badge-primary` |
| `"soft_primary"` | Soft primary — tonal annotation (rewatch count, manual origin) | `badge-soft badge-primary` |

Sizes: `"xs"`, `"sm"` (default), `"md"`.

```html
<.badge>{@count}</.badge>
<.badge variant="type">Movie</.badge>
<.badge variant="success">Completed</.badge>
<.badge variant="ghost" class="ml-1">×{bucket.count}</.badge>
```

**Status / reason labels** (review reasons, entity states) remain **plain colored text**, not a badge: `<span class="text-error">…</span>`. The `<.badge>` component covers metric/type/state-chip cases only; status labels deliberately have no badge element.

### Cards

```html
<%!-- Standard card --%>
<div class="glass-surface rounded-xl p-4 space-y-3">
  <h3 class="text-sm font-medium uppercase tracking-wider text-base-content/55">Title</h3>
  <%!-- content --%>
</div>

<%!-- Nested/inset card --%>
<div class="glass-inset rounded-lg p-3">
  <%!-- content --%>
</div>
```

### Modals (Always-in-DOM Pattern)

Modals are **never** conditionally rendered with `:if={}`. They stay in the DOM and toggle via `data-state`.

```html
<div class="modal-backdrop" data-state={if @open, do: "open", else: "closed"}>
  <div class="modal-panel">
    <%!-- content --%>
  </div>
</div>
```

- `.modal-backdrop`: full inset, z-50, dark overlay with blur, opacity transition
- `.modal-panel`: centered, max 700px, scale+fade transition, inherits `color: var(--color-base-content)`
- `.modal-panel-sm`: smaller variant, 480px max
- Dismissal: `phx-click` on the `.modal-backdrop` plus `phx-window-keydown` for Escape, both conditionally bound with `@open && @on_close`. Never `phx-click-away` on the panel — it installs a document-scoped listener that fires from overlays above the modal (Credo **MC0006**). The ephemeral/persistent dismissal mode goes through one seam ([UIDR-013]).

**Why always-in-DOM:** `backdrop-filter: blur()` has a first-frame compositing cost. Conditional rendering causes visible flash on every open.

### Social glyphs and the social capsule ([UIDR-049])

What people did with a title is drawn as **social glyphs** on every
surface: `<SocialGlyph.social_glyph flag={…} grade={…} />` for one,
`<SocialGlyph.social_glyphs flags={…} grades={…} titles={…} />` for a
title's group (`Components.Title.SocialGlyph`). A flag is heart
(love), thumbs up (like), thumbs down (dislike), speech bubble (a
review with no sentiment), eye (watched) or bookmark (listing), in that
order (`Title.Flag`). Its grade is how many people the reader knows did
it (`Title.Grade`): plain, a white line drawing, for one; silver for
two; gold for three or more — the solid glyph in metal. The
grade owns the colour: no sentiment has a hue of its own. Size comes
from `--glyph` on an ancestor or a size utility.

Every title surface reads one feed, `Activities.activity_for/1` (the
reader's acts included, so the grade matches the person cards'), and
draws a flag only when a friend did it (`SocialWords.drawn_flags/1`);
each glyph's hover sentence is `SocialWords.sentences/1`'s. Title rows
put the group at their right. The title detail puts it in the **social
capsule** (`Components.Title.Social`): a dark pill in the hero's upper
right, glyphs at 24px and a chevron, no names; pressing it opens the
**social panel** over the backdrop — the reviews (tile, name, glyph,
ago, words), then a sentence per wordless act. It is the modal's one
place for names, dismissed like a glass menu (click-away, BACK, the
capsule again), and its zone `detail_social` sits above the action row.
A person card's acts strip draws the same glyphs centred above each
poster (UIDR-046). The Library grid and Home's rails carry none.
Stories: `/storybook/title/social_glyph`, `social_glyphs`,
`social_capsule`, `social_panel`.

### File Paths

```html
<span class="truncate-left" data-tip={full_path}>
  <bdo dir="ltr">{full_path}</bdo>
</span>
```

Start-truncation: filename (most identifying part) always visible, directory prefix elided. Full path in the app tooltip (`data-tip`). The `<bdo>` prevents RTL reordering of path separators.

### Tooltips

One tooltip: the `.app-tooltip` element in the layout, moved beside whichever `data-tip` anchor is hovered or focused by the `Tooltip` hook (`assets/js/hooks/tooltip.js`). Any element takes `data-tip`; it tips beneath itself, flips above when there is no room, and stays inside the viewport. The sidebar rail tips to the right (`data-tip-placement="right"`) and only while collapsed. The native `title` attribute and SVG `<title>` are banned (Credo **MC0042**): the browser draws them in its own chrome, unthemed and unscaled, and focus never reveals them. `data-tip` is a hover label only, so an icon-only control keeps `aria-label` for its accessible name.

### Durations

Display: `3h 48m` or `45m` (omit hours when zero). Space-separated, no leading zeros, no seconds. Storage stays in seconds. Use `MediaCentaur.Format.format_human_duration/1`; `Format.format_seconds/1` is the clock-style `H:MM:SS` for player overlays only.

### Progress Bars

```html
<div class="h-[3px] bg-base-content/10 rounded-full overflow-hidden">
  <div class="progress-fill h-full bg-primary rounded-full" style={"width: #{pct}%"}></div>
</div>
```

`.progress-fill` animates width changes (`300ms ease-out`). For playback state, use `bg-success` (playing) or `bg-warning` (paused).

### Section Headers

```html
<h3 class="text-sm font-medium uppercase tracking-wider text-base-content/55">Section Name</h3>
```

Muted, small, uppercase tracking — consistent across all card/section headers.

### Icon Usage

```html
<.icon name="hero-chevron-right-mini" class="size-4" />
```

Sizes: `size-3` (12px), `size-4` (16px default), `size-5` (20px), `size-6` (24px). Icons reinforce meaning, not decoration. Interactive icons wrap in `btn btn-ghost`.

## Layout Components

### Sidebar Navigation

Fixed left, a 52px icon rail. It never expands and has no toggle.

- A feature's entry exists while its flag is on: `:if={:social in @features}` on the `sidebar_link`, the set from `Live.FeaturesAware` ([ADR-081](../../../decisions/2026-10-31-adr-081-features-are-flagged.md)). Never a `show_x` preference.

- Entries: `SidebarLink.sidebar_link/1` — icon-only, named by `label` (its `aria-label` and `data-tip`); muted at rest, `active` draws the wash, the icon and `aria-current="page"` in the entry's accent (`--rail-accent`: primary, or the person's `hue` on the profile switcher), and the keyboard/gamepad ring takes the same accent. An active entry never dims on hover.
- What waits: `count` draws the follow-up pill (primary, a 14px chip at the box's corner) and `condition` the red dot at the icon (UIDR-030)
- Labels: the tip, shown beside the rail by the Tooltip hook on hover and on keyboard/gamepad focus
- Groups: two named `<nav>`s. Watch at the top; System (`.sidebar-group-system`) pinned to the bottom, the space between them the group marker
- The compact shell (below): the entries with a `compact` name are the bottom bar of a phone-width window; the rest are not drawn there. Which entries carry one is the product's call (watch + choose: Home, Library, Search, Social, the profile switcher).

### The compact shell and touch sizing (`campaigns/adaptive-layout.md`)

A page is **composed for a window class and sized for an input class**, and the browser's media features are the one representation of both — the server knows nothing about the device for layout.

- **Window class.** `--breakpoint-compact` (37.5rem, `@theme` in `app.css`) is the one width: a window narrower than it is *compact* — a phone held upright. CSS says `@media (width < theme(--breakpoint-compact))`, templates say `max-compact:`. In real CSS px: the root `zoom` does not move a media query; the TV (960) is never compact. In compact the rail is a 64 px bottom bar over the safe-area inset, `main` has no left margin and reserves the bar's height, `--side-rail` is 0, the hint bar is off, and the cinematic panel is the screen (`.modal-panel--cinematic` at full viewport, no radius).
- **Input class.** On `(pointer: coarse)` the kit takes the 48 px touch floor in one block at the end of `app.css` ("Touch sizing"): `.btn` below lg, `.input`, `.select` through daisyUI's `--size`; the segmented tabs, glass menu trigger and filter pill at 3rem together; the zone tabs; the `switch` and the settings rows carry `pointer-coarse:min-h-12`. A surface's own small control grows at its markup with `pointer-coarse:` utilities (padding in, the same margin out — never a negative margin at 48 px beside other rows). The hover tooltip is off on a coarse pointer. The playback overlay's touch deck (`ViewingLayer.viewing_touch_deck/1`) is drawn there only.
- **Scale.** The head script's auto factor by input class: coarse → 1 (the composition reflows), remote player → `screen.width / 1920` unfloored, desktop → the same floored at 0.7.
- **Check.** `page-shot --device phone|tv|desktop` sees the page as the device; `mc-ui-audit <url>` is the layout audit — touch targets under 48×48 or overlapping, a card wider than the screen, the document wider than the viewport, an image drawn far under its box, text breaking one word a line or cut to a few letters, text under the camera cutout — and a page is done on the phone when it prints nothing (never judge a capture by eye alone: a 400 px card on a 360 px screen passed the eye); `mc-device-matrix <path>` puts the three side by side. Images painted at more than one density list `srcset` candidates through `sized_image_srcset/2` with `sizes` in **vw** (a px `sizes` is read before the zoom).
- **Not for the phone.** Keyboard and pad navigation: the markup is shared, but nothing is built or verified for them there.

### Zone Tabs

```html
<div data-nav-zone="zone-tabs" class="flex gap-1">
  <a class={["zone-tab", @zone == :watching && "zone-tab-active"]}
     data-nav-item data-nav-zone-value="watching" tabindex="0"
     phx-click="switch_zone" phx-value-zone="watching">
    Continue Watching
  </a>
</div>
```

Plain text links with animated underline. `.zone-tab-active` expands underline from center.

### Library Toolbar

- **Type tabs:** `segmented_control/1` — the house pick-one pill (glass container, the chosen option lifted, `aria-pressed`); the same component renders the Feed's scope and the strip chart's window. A title's tracking controls are not a pill: they are two Settings-kit toggle rows (`Title.TrackingControls`, UIDR-042).
- **Sort:** `GlassMenu.menu_select` (see Glass menu under Component Recipes); its open list is the `library_sort_menu` nav zone
- **Filter input:** `.library-filter` — pill with glass border, blue focus ring

### Console Overlay (Guake-style)

- `.console-overlay` (z-60, full-screen backdrop)
- `.console-panel` (55vh, slides down from top, 280ms cubic-bezier open)
- Monospace font, `.console-entry` with timestamp + component badge + message
- Toggle with `` ` `` backtick key

## Keyboard/Gamepad Navigation

All interactive elements need `data-nav-item` and `tabindex="0"` for gamepad/keyboard navigation. See the `input-system` skill for full details.

**Except iteration-phase surfaces**, which ship mouse-only until their hardening pass. A surface whose template comment or spec says the design is still moving ("iteration-phase", "the hardening pass gives it one") gets no nav zones, attributes, config entries or key-trace verification until that pass, or until the owner asks — nav wiring is per-geometry and is rewritten with every layout change.

**Key rules:**
- Zone containers: `data-nav-zone="zone-name"` — may nest; an item counts once, for its nearest zone (a menu list inside a toolbar)
- Grid containers: add `data-nav-grid` for column detection
- Page behavior: `data-page-behavior="page-name"` on root
- Focus rings: visible only in keyboard/gamepad mode (`[data-input=keyboard]`, `[data-input=gamepad]`)
- Cursor treatment: the primary ring everywhere — including bare text — unless it would visually collide with an element of the surface itself (e.g. the zone tabs' active underline); then the tier-2 soft neutral fill, per UIDR-020. Name the concrete collision before reaching for tier 2.
- Nav items must be **direct children** of their zone (CSS selector uses `>` for some zones like `upcoming`)

## CSS Conventions

### When to Use Custom CSS vs Tailwind

**Custom CSS** for coordinated multi-element systems:
- Glassmorphism (custom properties, theme overrides)
- Modal system (backdrop + panel state transitions)
- Sidebar (collapsed/expanded coordinated transitions)
- Input system focus rings (data-attribute selectors)
- Keyframe animations, scrollbar styling

**Tailwind utilities** for everything else — layout, spacing, sizing, colors, typography.

### Animation Rules

- **Only animate `opacity` and `transform`** — compositor-only, GPU-cheap
- **Never animate** `background`, `backdrop-filter`, `box-shadow`, or layout properties on blur elements
- **Never use CSS keyframe animations on LiveView stream items** — morphdom replays them on re-render. Use `phx-mounted` + `JS.transition()` instead.
- **Minimize `reset_stream` calls** — only reset when grid-affecting params change

### Custom Utilities

| Utility | Purpose |
|---------|---------|
| `.glass-surface` | Primary surface (blur, border, shadow) |
| `.glass-inset` | Nested surface (subtle bg) |
| `.glass-sidebar` | Nav surface (strong blur) |
| `.text-on-image` | Body text over imagery — `text-shadow` recipe ([UIDR-011]) |
| `.text-on-image-lg` | Titles + logo PNGs over imagery — `filter: drop-shadow()` recipe ([UIDR-011]) |
| `.truncate-left` | Start-truncation for file paths |
| `.thin-scrollbar` | Subtle scrollbar (`scrollbar-width: thin`) |
| `.progress-fill` | Animated width transition |
| `.spoiler-blur` | Blur + opacity for unwatched episode info |

## Decision Records

UI decisions live in `decisions/`. The records below are named `*-uidr-NNN-*`; a decision recorded after 2026-12-28 has no number and is cited by its identifier (CLAUDE.md § Decisions and Rules).

| UIDR | Decision |
|------|----------|
| 010 | Page redistribution: Watch / System sidebar groups + dedicated Home, Library, History (Upcoming later merged into Downloads, 015) |
| 011 | Text on imagery: `.text-on-image` (body, text-shadow) + `.text-on-image-lg` (title/logo, filter:drop-shadow) |
| 012 | Desktop-app rendering defaults — eager, sync, stable ids, no entrance animations (Credo MC0016) |
| 013 | Modals declare an ephemeral or persistent dismissal mode through one seam |
| 014 | Media-search front door — omnibox, coverage language, imagery discipline |
| 015 | Upcoming + Downloads merged into one Downloads page |
| 016 | Needs attention — one problem-only section for acquisition capability faults |
| 018 | Focus cursor and scroll behaviour |
| 019 | The detail modal navigates as two regions; BACK peels containment |
| 020 | Cursor treatment tiers — ring by default, soft fill where the ring collides |
| 021 | Cinematic modal frame for TMDB-grounded modals; artwork promotion ladder |
| 022 | Gap banner states the diagnosed world with its evidence |
| 023 | Movie-first collection modal with a poster-rail picker |
| 024 | Subject progress lives in the hero hairline, from one shared component |
| 025 | Collections are filing, not content — activity surfaces speak in movies |
| 026 | Re-selecting the current page in the main nav scrolls to the top |
| 027 | Play affordances play in place — the modal is never a waystation |
| 028 | Back enters the main menu; left stays in the page |
| 029 | The plan board narrates a diagnosis, not a procedure |
| 030 | Follow-up pill and condition dot — the sidebar's two badge idioms |
| 032 | Page hero backdrops paint from a decoded-bitmap cache (canvas + `HeroBackdrop` hook; amends 012) |
| 033 | Home is the only page that carries artwork; every other page gets the scrim alone |
| 034 | An empty surface states the diagnosed reason it is empty, via one `empty_state/1` |
| 035 | Two title surfaces, split by whether the title has files (rules 1–2 superseded by 043) |
| 036 | One control per title, because there is one ladder |
| 037 | Friend provenance is the pennant — superseded by 049 |
| 038 | The Feed is friends' actions, one entry each |
| 039 | Add to watchlist first, then the tracking controls |
| 040 | A review is an opinion of any valence: the sentiment shows when given, nothing when none |
| 041 | Settings cards are readouts with actions, from one kit; save on the act; gated cards state their prerequisite |
| 042 | Tracking is the bookmark and two switches (Track release dates, Auto-grab) over one record |
| 043 | One title detail, composed by facts — one modal for one TMDB identity on every page; files are one more fact (supersedes 035 rules 1–2) |
| 045 | Own actions join the Feed under an author scope; the segmented control is one component |
| 046 | The Feed is the app's list beside a rail of people — the poster row, the identity tile, the person card's acts strip with centred glyphs and the grade, Library's frame; no still, no per-surface type floors |
| 049 | What people did with a title is the social capsule — social glyphs at their grade on every title surface, one feed, drawn when a friend did it; no pennant, no rose |
| 050 | The watchlist is Downloads' first tab; the schedule is on its rows |
| 058 | Review → Identity is a bulk list matched by selection — no automatic groups, an action bar for the ticked rows, remembered matches |

The files in [`decisions/`](../../../decisions/) are the authority; this table is a reading aid.

## Component Inventory

Components marked ✅ have a storybook story; ⏳ are pending; ⚠️ are intentionally skipped (state too coupled). See [`docs/storybook.md`](../../../docs/storybook.md) for the full triage.

| Component | File | Purpose | Story |
|-----------|------|---------|-------|
| `flash/1` | `core_components.ex` | Toast notifications | ✅ stub |
| `button/1` | `core_components.ex` | Links and buttons (default: soft primary) | ✅ seed |
| `badge/1` | `core_components.ex` | Metric / type / state chip | ✅ |
| `input/1` | `core_components.ex` | Form fields with label + errors | ✅ stub |
| `page_header/1` | `core_components.ex` | The one page-title treatment (`<h1>` + subtitle line, audit DS12) | ✅ |
| `empty_state/1` | `core_components.ex` | The one empty-surface treatment (UIDR-034) | ✅ |
| `table/1` | `core_components.ex` | Zebra-striped data tables | ✅ stub |
| `list/1` | `core_components.ex` | Key-value display list | ✅ stub |
| `icon/1` | `core_components.ex` | Heroicon rendering | ✅ stub |
| `app/1` | `layouts.ex` | Root layout (sidebar + content) |
| `poster_card/1` | `library_cards.ex` | 2:3 poster grid card |
| `toolbar/1` | `library_cards.ex` | Type tabs + sort + filter |
| `menu_list/1`, `split_button/1`, `menu_select/1` | `glass_menu.ex` | Glass menu family — the house dropdown (list, split button, value select) | ✅ |
| `settings_card/1`, `settings_row/1`, `settings_stepper/1`, `settings_choice/1`, `settings_select_row/1`, `settings_text_row/1`, `settings_list/1`, `settings_field/1`, `settings_input/1`, `settings_select/1`, `path_status/1` | `settings.ex` | The Settings kit (UIDR-041) | ✅ |
| `binding_row/1` | `settings/binding_row.ex` | One binding's keycaps and Unbinds (Settings → Controls); the row is the nav item, its controls sub-items | ✅ |
| `dismissed_files/1` | `dismissed_files.ex` | A review queue's dismissed files behind a disclosure, each with Restore — Episode mapping | ✅ |
| `checkbox/1`, `checkbox_mark/1` | `checkbox.ex` | The house checkbox: its own control (plan modal), or the square alone for a row that is the control (Review's bulk list) | ✅ |
| `filter_field/1` | `filter_field.ex` | The house filter pill — Library's toolbar, the cast panel, Review's bulk list | ✅ |
| `queue_header/1`, `queue_divider/1`, `queue_item/1`, `match_bar/1`, `match_result/1` | `review_queue.ex` | Review → Identity's bulk list and its action bar (UIDR-058) | ✅ |
| `disclosure/1` | `disclosure.ex` | The one disclosure: a head over a body, owned by the LiveView — `open` from `Live.DisclosureState` (no handler) or the host's own state and `event`; `:quiet` / `:panel` / `:bare`. Never a native `<details>`: a patch closes it | ✅ |
| `connection_row/1` | `settings/connection_row.ex` | The readout for one external endpoint (UIDR-041) | ✅ |
| `wiring_proposal/1` | `settings/wiring_proposal.ex` | The card for connection settings `prowlarr-stack` wrote on this computer: the connections that differ as not-saved connection rows, Accept and test, Decline; or the reason the file cannot be used — Settings → Acquisition and the setup flow's Prowlarr step | ✅ |
| `continue_watching_row/1` | `continue_watching_row.ex` | Home's Continue Watching backdrop cards (a `scroll_row/1` tenant) |
| `hero_card/1` | `hero_card.ex` | The assembled page's hero: lockup or name, meta line, overview, and the page's actions in its `actions` slot — Home's Play and More info, Search's Add to watchlist, Download and More info; the pick rotates through `HeroRotation` | ✅ |
| `poster_row/1` | `poster_row.ex` | Horizontal poster shelf (a `scroll_row/1` tenant): Home's Recently Added over library entities, Search's shelves over TMDB identities (`Item.ref`), with the quiet marker chip, a date chip, the social glyphs' pill and the hover toolbar (`Item.slots`: bookmark, Download, Ignore — the title detail host's `title_list` / `title_download` / `title_ignore`) | ✅ |
| `grouped_poster_row/1` | `poster_row.ex` | One scroll row of labelled groups of poster tiles with a hairline between them, one nav zone — Search's Watchlist shelf (In Theaters · Coming Up) | ✅ |
| `shelf_head/1` | `shelf_head.ex` | The line above a shelf on an assembled page: the title and *See all* when the shelf has a page of its own (Home, Search) | ✅ |
| `scroll_row/1` | `scroll_row.ex` | A scrolling track with its edge arrows — the mouse user's way along Home's rows and the collection rail; a pointer affordance like the play overlay, drawn with `.picture-button` | ✅ |
| `detail_panel/1` | `detail_panel.ex` | The title detail modal (CinematicShell tenant) for an owned or an unowned title, over `Title.Detail` + `Title.ModalState`; `detail/` holds its sub-views (Manage panel, seasons) | ✅ |
| `cinematic_shell/1` | `cinematic_shell.ex` | Cinematic modal frame (pinned-block scroll system, UIDR-021) |
| `modal/1` | `modal.ex` | House modal frame with the UIDR-013 dismissal seam |
| `play_overlay/1` | `play_overlay.ex` | Play-in-place overlay (UIDR-027); its button is a `.picture-button`, the disc the scroll row arrows share |
| `progress_hairline/1` | `progress_hairline.ex` | Subject progress hairline (UIDR-024) |
| `download_strip/1` | `acquisition/download_strip.ex` | The one drawing of a download-client job: phase ladder, phase word, figure bar, facts, cancel (the pursuit row, Other downloads, the pursuit modal) | ✅ |
| `strip_chart/1` | `strip_chart.ex` | N time-series strips over one window with a synced cursor; strips drawn by the `StripChart` hook from frames (`StripChart.Feed`). First tenant: the Connections drill-in | ✅ shell |
| `tab_strip/1` | `tab_strip.ex` | Horizontal tab strip |
| `feature_off/1` | `feature_off.ex` | The one drawing of a feature that is off (ADR-081): "<Name> is off", the registry line, **Turn on <Name>** — a gated page, a hidden Settings section's URL, a Status drill-in, the pairing page (no action there) | ✅ |
| `sidebar_link/1` | `sidebar_link.ex` | One entry of the main navigation rail: where you are (`active`), what waits (`count`, `condition`), in one accent (UIDR-030, UIDR-053) | ✅ |
| `follow_up_pill/1` | `follow_up_pill.ex` | The rail's count of items waiting on a decision, primary (UIDR-030) | ✅ |
| `segmented_control/1` | `core_components.ex` | The house pick-one pill for content surfaces (Feed scope, Library type tabs, strip chart window); `settings_choice/1` composes it | ✅ |
| `marquee/1` | `marquee.ex` | The marquee: a lead tile, then columns of up to three tiles on a scroll row sized from its width, ending in See all — Home's Coming Up (up to 7 shows, `HomeLive.Logic.coming_up_items/2`) | ✅ |
| `see_all_tile/1` | `see_all_tile.ex` | The last slot of a shelf with a page of its own — the keyboard and gamepad way to that page (Continue Watching, Recently Added, the marquee) | ✅ |
| `identity_tile/1`, `crop_previews/1` | `social/identity_tile.ex` | The app's one drawing of a person from three facts — name, picture, hue — filled (`own?`) or tinted, at 32, 40, 48 or 96 (UIDR-047, UIDR-053); `person_attrs/1` turns a `Social.Person` into them; the crop stage's two preview frames | ✅ |
| `profile_tile/1`, `add_tile/1` | `profile_tile.ex` | A place in the picker's row: a profile as the 96 tile over the truncated name, `current?` on a switch; the add tile, a dashed plus that opens the name field in its place (UIDR-053) | ✅ |
| `feed_row/1` | `social/feed_row.ex` | One Feed row: tile, poster, words, the time at the edge, the hover seat (UIDR-046) | ✅ |
| `person_card/1` | `social/person_card.ex` | A person as their acts, at the rail's and the Friends page's widths (UIDR-046); the opened foot says how the reader follows them (added on a date, or on a relay's host), offers Hide, and Remove friend for a friend | ✅ |
| `hidden_person_row/1` | `social/hidden_person_row.ex` | One hidden person in the Friends tab's hidden group: tile at 40, the name, Show — no acts, since hidden means unseen | ✅ |
| `social_glyph/1`, `social_glyphs/1` | `title/social_glyph.ex` | One flag at its grade; a title's group (UIDR-049) | ✅ |
| `social_capsule/1`, `social_panel/1` | `title/social.ex` | The title detail's social capsule and the panel it opens (UIDR-049) | ✅ |
| `chip_row/1` | `console_components.ex` | Console filter chips |
| `log_view/1` | `console_components.ex` | A log view: oldest at the top, follows the live edge or holds the reader's place (`LogFollow` hook) — the console and the System journal | ✅ |
| `action_footer/1` | `console_components.ex` | Console controls |

Sub-directories hold the page-specific families: `acquisition/`, `detail/`, `downloads/`, `release_tracking/`, `social/`, `status_widgets/`, `tmdb/`. `ls lib/media_centaur_web/components` is the authority; every function component has a story (MC0009).

## Page Structure

**Stack:** Tailwind CSS v4 + daisyUI. System fonts. Dark-only theme. Inspiration: Linear.app.

| Page | Path | Role |
|------|------|------|
| **Home** | `/` | Hero + Continue Watching + shelves (UIDR-010) |
| **Profiles** | `/profiles` | Who's watching? (UIDR-053) |
| **Library** | `/library` | Browse grid with type tabs, sort and filter; detail modal |
| **Downloads** | `/downloads` | The *get* stage (UIDR-057; UIDR-015 amended): three tabs — Activity, History and Release search (`DownloadsLive.Search`: the field, the note pointing to media search, the results; UIDR-060) — and the plan and pursuit modals; a diagnosed empty page without Prowlarr |
| **History** | `/history` | Watch history |
| **Social** | `/social`, `/social/friends` | Feed, friends — the Social feature (ADR-081); its off state while off |
| **Apps** | `/apps` | App launcher — the Apps feature; its off state while off |
| **Search** | `/search` | The page for titles you do not own yet, built like Home: media search (`Live.MediaSearch`, UIDR-014 amended) over a hero from the New Releases shelf's top five with the page backdrop (UIDR-033, amended), then Out Now, New Releases, Reviewed by Friends, the Watchlist grouped row (`campaigns/search.md`); the *choose* stage (UIDR-057); an optional feature (ADR-081), on by default, its off state while off |
| **Watchlist** | `/watchlist` | The inventory of every title intent by rung — Auto-grab, Tracking, On your list, Ignored — each row with its state block and the rung changed in place (`Components.Watchlist.Row`, UIDR-050 amended); a side view (UIDR-057 amended), not a feature, so ungated |
| **Review** | `/review` | Identity: the bulk list of files waiting for a title, matched by selection (UIDR-058) |
| **Episode mapping** | `/episode-mapping` | Episode-mapping review (Review tab) |
| **Status** | `/status`, `?subsystem=…` | Operational hub with per-subsystem drill-ins |
| **Settings** | `/settings`, `?section=…` | Sections: acquisition, import, social, system, maintenance, danger zone |
| **Setup** | `/setup` | First-run tour |
| **Guide** | `/guide`, `/guide/:slug` | In-app guide book |
| **Console** | `/console` | Full-page log viewer (also `` ` `` drawer on every page) |

`lib/media_centaur_web/router.ex` is the authority. Every top-level page has a smoke test in `page_smoke_test.exs`. DetailPanel is the title detail modal, the tenant of CinematicShell rendering one `Title.Detail` for an owned or an unowned title; `Live.TitleDetailHost` is the host behaviour Home, Library, Search, Social and Downloads `use` for it (UIDR-043).

## Anti-Patterns

- A hand-written `.row-scroll` track for a row of cards — render it through `scroll_row/1`, which owns the track and the mouse user's edge arrows. The hero's single full-bleed item is the one plain track.
- A hand-drawn See all link at the end of a shelf — compose `SeeAllTile.see_all_tile/1`, which every shelf with a page of its own ends in.
- A second disc over a picture — `.picture-button` is the one; the play overlay and the scroll row arrows both carry it.
- Hand-rolled markup for something a component draws — a label over a control, a form's button row, a field — instead of composing from the kit (`settings_field`, `settings_input`, the form footer idiom in the acquisition section) or adding a component with a story. Two surfaces drawing one idea drift (CLAUDE.md § Compose from the kit).
- Solid-fill semantic buttons (`btn-error` without `btn-soft`)
- Hardcoded oklch color values for themeable colors
- `:if={}` on elements with `backdrop-filter`
- CSS keyframe animations on LiveView stream items
- Monospace font for aesthetic reasons (only for paths/IDs/tables)
- Expecting an outer `data-nav-zone` to own the items of a zone nested inside it — an item counts once, for its nearest zone
- Badge borders/fills on status labels (use plain colored text)
- Custom CSS for one-off styling (use Tailwind utilities)
- `phx-value-value` on a `<button>`/`<input>` — the key `value` collides with the element's native `value` DOM property, which LiveView merges into the click payload and clobbers to `""`. The render looks right and a `render_click` test passes; it only breaks on a real click. Use a descriptive key (`phx-value-choice`, `phx-value-id`). Enforced by Credo **MC0021**. (`phx-value-name` does **not** collide — only `value`.)
- Relying on `<button>` for a pointer cursor — Tailwind v4 Preflight does **not** set `cursor: pointer` on buttons; add `cursor-pointer` explicitly, or a styled button feels inert on hover.

### Settings kit ([UIDR-041])

Every Settings section is cards of rows, composed from `MediaCentaurWeb.Components.Settings` (stories under `/storybook/settings/*`). The shell renders the section's title and one line; a section's label is Title Case ("Media Import", "Feature flags", "Danger Zone"), test-enforced; a section module renders `settings_card`s only, and no card carries a Save. A feature's section carries `feature:` in `@sections` and is listed, and drawn, while the feature is on; its flag's row lives under **Feature Flags** (`SettingsLive.FeatureFlags`, from the registry), never in the section itself (ADR-081).

| Row kind | Component | Use |
|---|---|---|
| Toggle | `settings_row/1` | A boolean; saves on click |
| Stepper | `settings_stepper/1` | A bounded number over a fixed ladder (`MediaCentaur.Settings.Ladder`); −/value/+/Reset carry absolute targets in `phx-value-choice`, `aria-disabled` at the bounds so the nav graph never shifts |
| Choice | `settings_choice/1` | An enum of four or fewer on the house segmented pill; `aria-pressed` marks the chosen one |
| Select | `settings_select_row/1` | An enum wider than the pill: a native select, saving on change |
| Bare select | `settings_select/1` | The native select on its own, as a field of a form that saves on submit (the add-relay form's follow rule) |
| Text | `settings_text_row/1` | Free text (a path) committing on Enter or blur with one payload (`name`, `value`) |
| List | `settings_list/1` | A string list: rows with Remove, an inline input with Add, optional live validation |
| Binding | `Settings.BindingRow.binding_row/1` | One action's key and gamepad button as keycaps — press a keycap to rebind its slot, Unbind beside each; the row is a nav item and its controls are sub-items, the table a `bindings` tree zone |
| Connection | `Settings.ConnectionRow.connection_row/1` | The readout for an external endpoint: state dot, name, address link, credential presence, state word with the test's age, actions; the form in its `edit` slot, one open at a time |

`settings_field/1` and `settings_input/1` are the label/control unit and the house input inside a connection row's form; rare content hides behind `Components.Disclosure.disclosure/1`. Rows are wrapping flex lines: the text block asks for a 16rem measure and a control that no longer fits beside it drops beneath, left-aligned; a card action or a connection row's state and actions drop right-aligned. Each row story carries a `:narrow` variation at the width a half-width window leaves at 2× UI scale. Readiness has one owner, `MediaCentaur.IntegrationHealth`: a form's Save calls `save/2` (store, then test), the row's Test calls `verify/1`, and the row follows its broadcasts; `SettingsLive.ConnectionState` is the pure projection the row draws.
