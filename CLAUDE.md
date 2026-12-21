# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository shape

- `README.md` — short user-facing overview: install, usage, build. Keep it to the
  essentials; internals belong here, not there.
- `prototypes/GlassLab/` — a standalone glass/blur playground (its own `build.sh`, not part
  of the package or the app; see its README). Private-API experiments live there first.

`Wicher.app` (built by `scripts/build.sh` at the root) and `.build/` are gitignored —
never commit build products.

## Build & run

```sh
scripts/build.sh      # swift build -c release + assemble + sign Wicher.app
open Wicher.app       # first launch prompts for Accessibility
swift test            # unit tests (WicherCoreTests)
```

App icon: `Resources/Wicher.icon` (Icon Composer; light/dark/tinted/clear). Run
`scripts/make-icon.sh` after editing it — it needs full Xcode and regenerates the
committed `Resources/Assets.car` (read via `CFBundleIconName`) and `Resources/preview/`; `build.sh` only copies them, so CLT-only builds still work.

`build.sh` also rewrites the binary's `LC_BUILD_VERSION` SDK field with `vtool`:
SwiftPM stamps it with the deployment target (26.0), and AppKit then treats wicher as
built against that SDK — no macOS 27 behaviors (e.g. it adds automatic menu icons).
`swift test` binaries keep the deployment-target stamp.

`swift build` alone compiles but produces a bare binary, not the `LSUIElement` bundle —
hot keys and the HUD need the assembled `.app`.

Test fixtures are hand-built (`axWindow: nil`;
`AXUIElementCreateApplication` is fine where an element is required — it does no IPC).
The AX/CGWindowList *collection*, hot keys, activation and the live HUD have no tests;
verify those by building the app, granting Accessibility, and exercising ⌥Tab. Set
`WICHER_SNAPSHOT_DIR` when running `swift test` to get a PNG of the list layout.

Signing: `build.sh` signs with the "Wicher Development" identity (override with
`WICHER_SIGN_IDENTITY`) when it exists, else ad-hoc. Create it once with
`scripts/make-signing-identity.sh` (self-signed, login keychain). With it, the
designated requirement is `certificate leaf = H"…"`, stable across rebuilds, so the
Accessibility grant survives. Ad-hoc signing changes the cdhash every build and macOS
re-prompts; toggling Wicher off/on in System Settings → Privacy & Security →
Accessibility is the fix when the HUD suddenly lists nothing (it also shows a notice).

Release: `just release x.y.z`; the pipeline (notes, CI, signing, Homebrew cask) is in the
`release` skill (`.claude/skills/release`).

## Architecture

AppKit + Carbon + Accessibility + CoreGraphics, no third-party dependencies, no
database. Flow of one switch:

1. **`AppController`** (app delegate) — menu-bar item (hideable: `Settings.showMenuBarIcon`;
   reopening the app — `applicationShouldHandleReopen` — and ⌘, in the panel open
   Settings instead), Accessibility prompt, and one
   Carbon hot key *pair* per profile (the combo, plus combo+Shift for reverse — none if
   the combo already has Shift). It also
   subscribes to `NSWorkspace.didActivateApplicationNotification` to feed MRU.
2. **`HotKeyCenter`** — `RegisterEventHotKey` wrapper that reports **press and release**.
   Release is what drives commit-on-modifier-release. There is deliberately **no event
   tap**. `suspend()`/`resume()` take every hot key off while a shortcut is recorded.
   - **System chords (⌘Tab, ⌘`, Spotlight…)**: `SystemHotKeys` finds enabled system
     ("symbolic") hot keys with the same chord via private `CGSGetSymbolicHotKeyValue` /
     `CGSIsSymbolicHotKeyEnabled` / `CGSSetSymbolicHotKeyEnabled` (dlsym; absent → no
     override, the shortcut just doesn't fire). `SystemHotKeyOverride` switches exactly
     those off while wicher runs, **persists their ids first**, re-enables them on quit,
     SIGTERM/SIGINT/SIGHUP, or when no shortcut claims them, and on launch re-enables
     whatever a crashed run left off. Never disable a system hot key without going
     through it.
   - **`ShortcutRecorder`** (Settings → Switchers) captures any chord: it suspends wicher's hot
     keys and, for the duration of a recording, pauses global hot keys twice over:
     public `PushSymbolicHotKeyMode(kHIHotKeyModeAllDisabled)` (no-op without
     Accessibility trust) and private `CGSSetGlobalHotKeyOperatingMode` (connection-scoped,
     so it dies with the process). Without trust the ⌘Tab override likely won't work
     either; the Switchers pane says so. Validation is `HotKeyCombo.problem(amongOthers:)`: only bare
     typing keys and chords another switcher uses (incl. its reverse) are refused.
3. **`SwitcherController`** — session lifecycle and wiring: show-delay, hold-to-repeat,
   event monitors, panel placement, commit. Its window source (`WindowSource`, which
   `WindowEnumerator` conforms to), `Settings`, activator and held-modifier reader come in
   through `init`, defaulting to the real ones — the tests' seam; keep protocol DI to this
   one. Keys in the panel map to a `SwitcherCommand` (pure, `SwitcherCommand.from`), which
   `perform(_:)` carries out. It drives two pieces:
   - **`SwitcherSession`** — value-type model of one session: rows for the current query
     (grouped, or fuzzy-scored when searching) and the selection. No views or timers.
   - A **`SwitcherContentView`**, picked per session from `SwitcherProfile.layout`:
     **`SwitcherListView`** (List: backdrop, search bar, rows, selection highlight) or
     **`SwitcherIconGridView`** (Icons: a row of icons like ⌘Tab — plus a second row for the
     bottom group, below a separator — and the hovered — else selected — window's title
     under it, middle-truncated; centered in the panel with two rows). Each reads its own sizes
     from `Settings` in `beginSession` and reports the panel window's whole size
     (`preferredWindowSize`; the Icons width follows the icon count), so the controller
     re-sizes and re-centers on every render. Row/cell/header views are **pooled and
     placed by frame** (from `HUDMetrics` / `IconGridLayout`); don't reintroduce
     per-render view creation or Auto Layout in them. Both share `HUDSearchBar`: a bar
     of its own above the List; in Icons it overlays the top padding at the title's size, centered,
     mirroring the title, so searching doesn't grow the panel. Its glyphs are SF Symbols.
   While the panel is shown it observes `WindowEnumerator.didRefresh` and calls
   `SwitcherSession.update(enumeration:)`, which keeps the selection by `WindowInfo.key`.
   Never before the panel is shown — a quick tap must commit the preselected window —
   but when the panel appears it takes `latestSnapshot()` once, so a refresh that landed
   during the show-delay (often the summon's own scan, with the Dock's badges) isn't lost.
4. **`WindowEnumerator`** (singleton) — *collects* AX + CGWindowList input, keeps a
   background snapshot fresh via AX observers, owns the caches and MRU, and produces the
   **Copy Diagnostics** dump (`diagnosticsReport()`, Settings → General; in
   `WindowEnumerator+Diagnostics.swift`, the AX observers in `+Observers.swift`). The decision
   of which rows exist is **`WindowAssembly.assemble`** (a scan) and
   **`WindowAssembly.reconcile`** (the summon-time patch) — pure, tested; put
   classification changes there, with a test. `WindowInfo` is a struct.
5. **`WindowGrouping`** — pure function: `(profile, Enumeration, activePID, DisplayLayout?) → WindowGroups` (main + the merged bottom group).
   Put filtering/ordering policy here, not in the controller; it is the one piece that is
   trivially reasonable about in isolation. Each window falls in one category — minimized,
   else hidden app, else other Space (`!onCurrentSpace`), else other display — and each
   category has a per-profile `Placement` (show / at bottom / hide). A shown category keeps
   its recency position in the main group (a fullscreen app is always another Space). Every "at bottom"
   category is merged into one bottom group (`WindowGroups.bottom`), each entry with a note
   saying why (shown faint at the right of a List row). Rows get a `.separator` between the
   groups only when both have entries; there are no section headers. "Other display" means
   most of its CGWindowList bounds (`Enumeration.windowFrames`, refreshed by `reconcile`)
   lie on a display other than the one the session opened on (`DisplayLayout`, in CG
   global coordinates — `CGDisplayBounds`, no `NSScreen` flip). A display's current Space
   is on screen, so "other Spaces" never includes another display's visible windows.
   **Exceptions** (`ExceptionRules`, Settings → Exceptions) apply here too, after the
   profile: global rules of one target (app by bundle ID, else name; title contains / is,
   case-insensitive, trimmed) and one action (hide / hide if no windows / at bottom). They
   only hide or demote — a window the profile hides stays hidden — hide beats at bottom,
   demoted windows go after the placement categories noted "Exception" (app-only entries
   keep "No Windows"), and hidden ones leave search too. Stored as
   `{"version": 1, "rules": [...]}` JSON (the future export format); a rule that doesn't
   decode is dropped and counted, not fatal.
6. **`WindowActivator`** — activate, then raise; a minimized window is un-minimized by
   `DeminiaturizeWaiter`, which raises on `kAXWindowDeminiaturizedNotification` (0.6 s
   timeout). App-only entries get a Dock-click-equivalent reopen.

Settings window: `SettingsWindow` (AppKit window + `NSSplitViewController`, sidebar
of General / Appearance / Switchers / Exceptions / About) hosting SwiftUI panes (`SettingsViews` has the sidebar and detail, one file per pane, `SettingsRows` the shared rows).
Panes are laid out with `SettingsForm` / `SettingsSection` (in `SettingsRows`), not
`Form { }.formStyle(.grouped)`: they copy its look — headers, rounded boxes, a separator
between rows, label left and control right (`SettingsRowStyle`, `SettingsToggleStyle`,
aligned on the label's first line) — but span the whole pane at any window width. A
grouped Form caps its column's width, and widening its rows to beat that left its
separators at the capped width.
`Settings` is `@Observable`: panes bind straight to it (`@Bindable … = Settings.shared`;
profile rows by id via `settings[profileID:]`, which survives Remove Switcher) — no copies
to drift. `SettingsModel` (`@Observable`) holds only what isn't a setting: the pane, the
cached login-item status and the shortcut notes. The Exceptions pane's app picker lists
running Dock apps, `Settings.seenApps` (apps that had a row, recorded at session start —
how loginwindow & co. get in) and a shallow scan of the Applications folders; its list is `AppCatalog.sections`, re-filtered
when the query or sources change (not in `body`), and icons load off the main thread (`AppIcons`,
placeholder until then — a name-only app's lookup walks every running app). The shortcut button is a SwiftUI `Button`
over the `ShortcutRecorder` model.
Segmented controls in Settings (Theme, a switcher's layout and scope, window placements)
are `GlassSegmentedControl` (`SettingsRows`): an AppKit `NSSegmentedControl` in macOS 27's
`.tabs` role, large, whose selection is a Liquid Glass capsule — every other role, and
SwiftUI's segmented Picker, fill it with the accent color, and SwiftUI's drops segment
images. Its control size is set from SwiftUI (`.controlSize(.large)`): SwiftUI overrides
the AppKit control's own. On macOS 26 it falls back to a capsule with a clear selected
bezel. The layout segments carry `SwitcherLayout.glyph`, small template drawings of each
panel (18 × 14 pt, drawn at that size: scaled down, the lines thickened). Each layout section opens with **previews**
(`AppearancePreview.swift`): two side by side (Light, Dark) when the theme is System, else
one, each a scaled-down slice of the display — scale = preview width ÷ width of the
screen the Settings window is on — with a fake panel drawn from the real
`HUDMetrics` / `IconGridLayout` numbers times that scale (`PreviewGeometry`, pure, tested;
`PreviewSpec` is its inputs but the width). Content is fixed: five system apps' icons
(`PreviewResources`, which also holds the desktop picture, downscaled off the main thread)
and grey bars for text, colored by `TextContrast`. The panel and highlight are real
`SurfaceView`s with `forcedDarkMode`, since glass doesn't render offscreen; each preview's
bottom-right corner holds that mode's Panel / Highlight material + tint
(`SurfaceControls`). Height-for-width goes through a `Layout` (`PreviewStrip`) and each
`AppearancePreviewView` computes its geometry from its own bounds in `layout()`, redrawing
only when its inputs or width change — measuring the width into `@State` and sizing from
it, or touching views on every `updateNSView`, sent the Form into an endless layout loop.
The window sets `autorecalculatesKeyViewLoop`: the sidebar and the pane are separate hosting
views, and without it AppKit's key-view loop is computed for the first pane only — on the
others Tab/Shift-Tab skipped controls or never got back to the sidebar.

Config: `Settings` (UserDefaults, loaded once in `init`; globals) + `SwitcherProfile`
(Codable, JSON-encoded into UserDefaults; per-switcher layout/scope/placements +
shortcut). `Settings` is `@Observable`; every `didSet` clamps and persists, only when
the value really changed. There is no change notification: AppKit code watches what it
needs with `Settings.observe` (an `Observations` loop, delivered on a later main-loop
turn) — `AppController` re-registers hot keys (and re-applies the system override) when
the shortcuts change, and applies the appearance and menu-bar icon; `SettingsModel`
refreshes the shortcut notes (and, while the window is open, polls Accessibility trust itself). `HotKeyCombo.reverse` is nil for a combo with
Shift. In the panel, `SwitcherCommand.from` subtracts the trigger's modifiers, so ⌘-held typing
searches when the shortcut is ⌘Tab.
`HUDMetrics.make(iconSize:textSize:rowPadding:widthPercent:screenWidth:)` derives every
pixel dimension — don't hardcode row heights or panel widths elsewhere. The List panel's
width is `Settings.panelWidthPercent` of the session screen's width (floored so a title
keeps `minTitleWidth`); the old `panelWidthScale` (a share of an icon-derived width) is
converted once, on the main screen, by `HUDMetrics.widthPercent(fromLegacyScale:)`. That includes the corners, which are
concentric: `rowCornerRadius = panelCornerRadius − listInset` (capped at a capsule), with
`listInset` equal on all four sides. The Icons layout's equivalent is
`IconGridLayout.make` (own settings: `gridIconSize`/`gridIconPadding`/`gridTextSize`/
`gridIconSpacing`): padding equal on all sides with the title inside the bottom one (as
in ⌘Tab), icons/padding/spacing shrunk by one factor to fit `maxScreenFraction` (95%) of
the screen, and the title clamped inside the panel's edges. The highlight hugs the icon's
visible shape (824/1024 of the image — app icons carry a transparent margin), so its
radius = the shape's corner radius + padding, and padding 0 means no highlight; panel
radius = that + inset. Default surfaces: see `LayoutSurfaces.defaultList` / `.defaultIcons`.
Corners are continuous (squircle) everywhere: `NSGlassEffectView` only draws circular
arcs, so highlights (no content) draw glass with SwiftUI `glassEffect` in a `.continuous`
`RoundedRectangle` (`ShapedGlassView`, hit-testing off); Blurred's mask is rendered by a
continuous-corner `CALayer`. A Solid panel's shadow fades with its opacity.
Don't try to add blur under glass with an `NSVisualEffectView`: tried, it didn't blur
and bled past the corners. The glass's frost comes from its style: Glass (`.regular`) vs Clear glass (`.clear`).
A lighter blur under glass is Frosted glass: Clear glass over a private `CABackdropLayer` with
`CAFilter` blur/saturation/brightness (`BackdropBlur`, values tuned against ⌘Tab in
`prototypes/GlassLab`), in a sibling view under the glass clipped to the same continuous corners;
without the classes it is plain Clear glass. The previews scale its radius (`SurfaceView.blurScale`).

Swift 6 language mode. The UI types, `Settings`, `HotKeyCenter` and
`SystemHotKeyOverride` are `@MainActor`. Callbacks the compiler can't see are on the main
thread (`Timer`s on `RunLoop.main`, `queue: .main` observers, AX/Carbon callbacks whose source
is on the main run loop) hop with `MainActor.assumeIsolated`, which traps if that's ever
wrong. `WindowEnumerator` is `@unchecked Sendable` by design (the summon path must stay
synchronous): its `@MainActor` half is MRU + refresh machinery, the rest is `lock`-guarded
snapshot/caches written from `scanQueue` — see its doc comment before adding state.

The deployment target is macOS 26, so Liquid Glass is always available — no fallbacks.
The panel background and the selection highlight are each a **`SurfaceView`**, drawn
from a `SurfaceAppearance`: a `Surface` (style + tint) for Light and one for Dark mode.
Styles: Glass (`NSGlassEffectView` `.regular`: frosted), Clear glass (`.clear`:
see-through), Frosted glass (Clear glass over a light blur, like ⌘Tab's), Blurred (`NSVisualEffectView`, `state = .active` — wicher is never the
active app) or Solid (fills with the tint); a tint is a color + opacity. Each layout has
its own pair, `LayoutSurfaces` (`Settings.listSurfaces` / `iconsSurfaces`,
`surfaces(for:)`), so there are eight surfaces in all; a layout's section reset resets its
surfaces too. The old global `backgroundSurface` / `highlightSurface` keys (one style, a
tint per mode: `LegacySurfaceAppearance`) are migrated once into both layouts and both
modes, then removed. `SurfaceView` rebuilds its effect view when the current mode's style
differs from the one it built; the switcher calls `refresh()` on its backdrop and
highlights as they're shown, since a hidden panel isn't guaranteed an appearance
callback across a Light/Dark switch. The defaults (`LayoutSurfaces.defaultList` / `.defaultIcons`): the List's panel and
highlight are untinted Glass in both modes; the Icons' panel is Frosted glass, #959595 at 90%
in Light and #4F4F4F at 50% in Dark, and its highlight is Clear glass, #C7C7C7 at 80% in
Light and #E1E7E7 at 50% in Dark. The panel's content must be the glass's `contentView`, so a
style change re-parents `SurfaceView.content` into a new effect view. Glass doesn't
render in an offscreen snapshot. Text stays readable via `TextContrast`: labels get
an `appearance` override (aqua/darkAqua) when the tints they sit on come out the
opposite of the mode — so read the mode from `NSApplication.shared.isDarkMode`, never
from a view's `effectiveAppearance`. Glass is composited by the
window server and spills a soft edge past its bounds, so the panel window is `HUDMetrics.windowMargin`
larger than the glass on every side and has no window shadow — a window cut flush to
the glass showed a square outline (shadow) and clipped glow patches at the corners.
The margin is 48 pt because regular glass (Glass) also casts a soft shadow offset
downward, fading out ~40 pt below the panel; at 24 pt it was cut off into a hard band.
Non-glass panels get a soft layer shadow from their `SurfaceView` instead. Rows and
icon cells make their highlight `SurfaceView` lazily, on first selection.
Rows are re-placed on the scroll view's clip-view frame changes, not in `layout()`:
inside the glass the scroll view settles after the list view's own layout pass.

## Before adding a change

Check every change against this list; the sections above and below say why.

- Decisions about which rows exist, how they're grouped or ordered go in the pure pieces
  (`WindowAssembly`, `WindowGrouping`, `SwitcherSession`, `ExceptionRules`), with a test.
  `WindowEnumerator` collects input, `SwitcherController` wires things up — neither decides.
- No new `.shared` reads in a class you want tested: take the dependency in `init`,
  defaulting to `.shared`.
- Nothing that talks to another process on the summon path: no `NSRunningApplication`
  property reads or AX messages added to `enumerate()` / `reconcile`; no scanning there.
- Keep `enumerate()` synchronous — no actor or async `WindowEnumerator`.
- Row and cell views stay pooled and placed by frame; pixel sizes come from `HUDMetrics` /
  `IconGridLayout`, never hardcoded.
- `MainActor.assumeIsolated` only in callbacks known to run on the main run loop.
- Window titles from AX only — never `kCGWindowName` (it would need Screen Recording).
- System hot keys are switched off only through `SystemHotKeyOverride`.
- No third-party dependencies.
- Changed enumeration? Build the app and confirm it's still alive several seconds after
  launch. Changed behavior or internals? Update this file; user-facing? `README.md` too.
- Open work is in `TODO.md`.

## Invariants worth knowing before changing enumeration

Enumeration is where most of the subtlety lives; past regressions (apps vanishing,
phantom fullscreen rows, wrong titles) all came from breaking one of the rules below.
Classification lives in `WindowAssembly` (`assemble`, `reconcile`; tested); collection,
caching and observers in `WindowEnumerator` (not tested).

**Summon path.** `enumerate()` serves the cached snapshot if it is < `maxSnapshotAge`
(`refreshInterval` + 2.5 s) old, after `reconcile()` patches it cheaply (`WindowAssembly.reconcile` decides): CGWindowList
(which windows still exist / are on this Space), hidden flags from `metaCache`, and
one AX round trip to the frontmost app only — capped by `reconcileTimeout` (0.05 s;
`scanApp` gives up at the first timed-out message), so a busy app can't hold the panel.
Only a missing/stale snapshot triggers a synchronous `performScan`. Background refreshes
are **scoped** (`RefreshScope`): an AX notification or `NSWorkspace` app notification
names its app, and `rescan` asks that app alone, then re-runs `assemble` over fresh
CGWindowList facts plus every other app's last answer (`lastScans`). Only the 5 s safety
timer (`refreshInterval`, suspended while displays sleep), a Space/display change and a
summon run the full `performScan` — a full pass is ~200 AX round trips that wake napping
apps. Coalesced requests merge their scopes; one requested during a scan re-runs
afterwards rather than being dropped. **Every `NSRunningApplication` property read,
`processIdentifier` included, is a LaunchServices round trip (~0.1 ms)**, and
`runningApplications` has ~200 entries: only the full pass walks it. Rescans and
`reconcile` take app metadata from `metaCache` (pruned with `kill(pid, 0)`, cleared on
`didTerminate`) and read live only the apps being rescanned, or a frontmost app launched
since the last pass. The AX observer callback does no IPC on the main thread:
registering a new window's destruction notification goes to `scanQueue`.
At launch `SwitcherController.warmUp()` renders a dummy session into the hidden panel
(both layouts, with a highlight) so the first ⌥Tab doesn't pay SwiftUI/glass setup.

- **Titles come from AX (`kAXTitleAttribute`), never `kCGWindowName`.** That is the whole
  reason the app needs only Accessibility and not Screen Recording. Reaching for
  `kCGWindowName` to fix a missing title would silently add a second permission
  requirement — don't, without flagging it. Missing titles are covered by
  `WindowCaches` (titles, AX elements, minimized flags), keyed by `CGWindowID` and pruned
  to live windows on every scan.
- `CGWindowList` is taken with **`.optionAll`** and used for window *ids, pids, layer,
  bounds and on-screen state only*. `.optionAll` is noisy (menu-bar strips, icon caches,
  off-screen Chromium scratch windows), hence `CGWindowFact.isPlausibleWindow`.
- **Fullscreen shims**: an AX "standard" window whose `CGWindowID` is on-screen but *not*
  at layer 0 is a macOS fullscreen helper window and is skipped. A window on another
  Space is not on-screen at all, so it survives this test.
- **The CGWindowList fallback** runs only for apps with no AX windows (gated on
  `appsWithAXWindows`, or fullscreen apps sprout phantom rows). It emits a row per
  *confident* window (on-screen, or previously titled via AX); otherwise, for `.regular`
  apps only, one `representativeWindow` (prefers display-sized = fullscreen Space).
  Such a row is minimized if the cache says so, or if the window is off screen yet in a
  display's current Space and its app isn't hidden (`CGWindowFact.isInCurrentSpace`, via
  `SpacesPrivate`; full scans only) — AX can answer with no windows for a minimized one,
  and without this it read as "other Space" (issue #6).
- `AppScan.answered` separates "AX replied with zero windows" from "AX timed out" — keep
  them distinct; conflating them is what caused the original disappearing-app bugs.
- **"Apps without windows"** lists only `.regular` apps that produced no row from either
  path — background agents and off-Space apps must never land there.
- **wicher's own windows** come from `NSApp.windows` (`cacheSelfWindows`), never AX —
  AX only reports the active Space. Closed Settings stays in `NSApp.windows`
  (`isReleasedWhenClosed = false`), so filter on `isVisible || isMiniaturized`.
- **`NSWindow.windowNumber` → `CGWindowID` must use `NSWindow.cgWindowID`**
  (`CGWindowID(exactly:)`). The status-bar window reports 2^32 and a plain conversion
  traps at launch.
- Space membership: `_AXUIElementGetWindow` (private, via `AXPrivate`/dlsym) maps AX
  windows to `CGWindowID`. If the symbol disappears, `wid` is nil and the window is
  treated as on the current Space; preserve that graceful degradation. Minimized windows
  and hidden apps' windows also count as current (`spaceMembership`).
- AX timeouts: `foregroundTimeout` 0.2 s (sync summon scan, also `reconcile`) and
  `backgroundTimeout` 1.0 s. Apps are scanned concurrently (16 at a time) with one
  `AXUIElementCopyMultipleAttributeValues` per window. Don't move scanning back onto the
  summon path — App Nap makes cold serial AX cost ~1 s.
- Ordering is applied at read time in `order(_:)`: per-window recency stamp → app MRU →
  stable enumeration order, so a cached snapshot still reflects fresh MRU.
  A stamp goes on the app's frontmost on-screen window *that is a row*
  (`WindowAssembly.frontmostRow`): a fullscreen app's toolbar strips sit above its window
  at layer 0, and stamping one left the real row unstamped, near the end of the list.
  An app activated before its Space switch shows its windows is retried briefly (`retryStamp`).
- **Bare-executable icons** (`ExecutableIcon`): an app with no bundle id (Homebrew's
  `mpv`) gets the generic "exec" icon from `NSRunningApplication.icon`; the icon ⌘Tab shows
  is set at runtime and readable only by the Dock. So `icon(for:)` (cache miss only — plain
  file stats, no IPC) looks for the freedesktop icon by the binary's name under its
  symlink-resolved prefix (`share/icons/hicolor/{scalable,NxN}/apps`, `share/pixmaps`),
  inset to the 824/1024 icon grid, else falls back to `app.icon`.
- **Dock badges** (`DockBadges`): read from the Dock's AX tree (`AXStatusLabel` and
  `AXURL` on each `AXApplicationDockItem`, one batched read per item, ~35 ms for the Dock)
  at the end of each **full pass** only, and only while a layout's "Show badges" is on
  (`WindowEnumerator.readsBadges`, set by `AppController`). The Dock posts no notification
  when a badge changes, so this is polling; never add it to `enumerate()` / `reconcile`.
  The map (bundle id → label; "" is a dot) is applied to rows in `order(_:)`, every window
  of an app getting its badge, and is part of `SwitcherSession`'s change signature so an
  open panel redraws. Drawn by `BadgeView` at `BadgeGeometry`'s frame (top-right of the
  icon's visible shape, height from the icon size); the previews show one on Mail.
- AX observers: app-level notifications per app; `kAXUIElementDestroyedNotification` is
  registered **per window** (on an app element it means the app died) — existing windows
  at install, new ones from the `kAXWindowCreated` callback.
- Smoke test after any change here: launch the built bundle and confirm the process is
  still alive several seconds later (past the first background refresh).

## HUD behavior details

- `SwitcherPanel` is a `.nonactivatingPanel` so wicher never becomes the active app; it
  swallows `keyDown`/`performKeyEquivalent` to avoid the system beep, and
  `SwitcherController.handleLocal` returns `nil` for key events for the same reason.
- A **global** `NSEvent` monitor catches the trigger modifier being released while the
  panel is not yet key (during the show-delay) and dismisses on outside clicks; the
  **local** monitor handles everything once the panel is key. Both are needed.
- A tap+release inside `showDelayMs` switches to the previous window without ever drawing
  the panel — `SwitcherSession` preselects index 1 (forward) for that reason, or index 0
  when the first row isn't the active app's (an active app with no row, e.g. Finder).
- Discrete presses wrap around the list; auto-repeat while held clamps at the ends.
- Tab/Left/Right walk both groups in order. In Icons with two rows, Up/Down jump to the
  nearest icon in the other row (`IconGridLayout.item(_:movedRows:)`) and do nothing at the
  edge; otherwise they move like Left/Right.
- Hover selects only after the pointer really moves (`HoverGate`): `mouseEntered` also
  fires when the panel opens under a still pointer or a live refresh moves rows beneath it.
- Esc clears a non-empty search; with none, it closes the panel.
- Typing switches to a flat, `FuzzyMatcher`-scored list with no separator (bottom-group
  windows keep their notes); matched
ranges are colored (`NSColor.searchMatch`, pastel amber). `FuzzyMatcher` ranks in tiers —
prefix > word-start substring > any substring > scattered subsequence — an earlier
occurrence winning within a tier and length only breaking ties, so `sl` puts "Slack"
before a title with an s and an l somewhere. A window scores the better of its title and
its app name (5 lower); only title matches are highlighted; ties keep list order.
