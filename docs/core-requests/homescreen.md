# homescreen core requests

## Notification badge counts without a sibling DEPENDS edge
- Status: open (badges are read through the Registry and work with the real store)
- Need: homescreen draws `NotificationStore.badges` ({appId: n}) on icons. A direct `DEPENDS Tessera.Notifications`
  is a sibling edge in the middle row of the module DAG (AGENTS.md), so it needs approval.
- Why: typed access and no reliance on the registry name; today the badge source is looked up lazily.
- Proposed API: either allow `homescreen -> notifications` in the DAG, or move the read-only `badges`/`badgeCount(appId)`
  surface to `Tessera.Services` (e.g. a `Badges` facade that the notification store fills).
- Workaround meanwhile: `HomeScreen.notificationStore` is `Registry.object("NotificationStore")` (the store registers
  itself there), re-resolved on `Registry.objectRegistered`. Any object with a `badges` map works, so tests inject a
  fake; with no store there are simply no badges.

## Widget catalog from the widgets module
- Status: done (Tessera.Widgets WidgetCatalog / WidgetGallery are used; legacy "ClockWidget" names in saved layouts are mapped to ids).

## Home gesture returns to the first page
- Status: open
- Need: `ShellState.goHome()` while the home screen is already showing should send the pager to page 0 (and close a
  folder / leave edit mode, which it already does through `editMode`/`folderOpen`).
- Why: pressing home on a later page jumps to the first page.
- Proposed API: homescreen would react to a `ShellState.homeRequested()` signal (emitted by `goHome()` when no app
  is visible); alternatively `goHome()` writes `homePage = 0` itself (homescreen then follows `homePage`, which it already does).
- Workaround meanwhile: none (the user swipes back).

## App actions in the long-press menu
- Status: open
- Need: `AppModel` role `actions` ([{id, name, icon, exec}]) from the `[Desktop Action ...]` groups of the .desktop file,
  and `AppModel.launchAction(appId, actionId)`.
- Why: iOS-style quick actions in the long-press menu next to "Edit Home Screen" / "Remove App".
- Workaround meanwhile: the menu offers only the two shell actions.

## Folder / edit state for the wallpaper and status bar (informational)
- Status: open
- Need: nothing now. The wallpaper already dims for `folderOpen`/`appLibraryOpen`. If a blur of the *home screen itself*
  (not only the wallpaper) behind a folder should be shared with other modules, `Backdrops` would need a `homeContent`
  item that homescreen can name; today homescreen blurs its own page layer with a `MultiEffect` when GL is available.

## App Library: "Add to Home Screen"
- Status: open
- Need: an App Library long-press action "Add to Home Screen" (and later drag-to-home) that calls
  `Registry.object("homescreen").addApp(appId)`. Apps removed from the Home Screen are only reachable from the library, and
  without this they can never be put back.
- Why: removing an app from the Home Screen must be reversible.
- Proposed API: `HomeScreen.addApp(appId, page)` exists (returns false if the app is not installed or the homescreen is not
  registered); the applibrary module only needs to look the object up and call it from its context menu.
- Workaround meanwhile: none in the UI; `layoutModel.unhide(appId)` works from scripts.

## Layout tokens: Theme.grid row/top/dock and folder metrics
- Status: open
- Need: `Theme.grid.rowHeight`, `Theme.grid.top` (first row offset below the status bar), `Theme.grid.dockHeight`,
  `Theme.grid.dockInset`, `Theme.grid.edgeZone`, and folder panel metrics (`Theme.folder.cellWidth/cellHeight/padding`).
  `WidgetFrame` should also read its cell/gap from `Theme.grid` (today `cell` is duplicated in widgets and homescreen).
- Why: AGENTS.md forbids hard-coded sizes; homescreen currently derives these from `Theme.iconSize`/`Theme.spacing` locally
  (`HomeScreen.qml`: rowH, gridY0, dockH, dockInset, widgetGap, edgeZone; `FolderView.qml`: cellW, cellH, pads).
- Workaround meanwhile: the local readonly tokens above, all in one place per file.

## Core status (core/requests wave)

- Notification badge counts without a sibling edge: **done.** New core singleton `Badges` (`counts` map, `count(appId)`, `total`, `set`, `setAll`, `clear`). The notification store fills it, homescreen/applibrary read it, no DAG edge needed. Adoption by notifications and homescreen is in their own code; the Registry workaround keeps working meanwhile.
- Widget catalog: **declined for core.** It is a widgets-module API (`WidgetCatalog` in Tessera.Widgets); homescreen already depends on widgets in the DAG.
- Home gesture returns to the first page: **done.** `ShellState.goHome()` with no app in front sets `homePage = 0` and emits `homeRequested()`. With an app in front it only minimizes. The hardware home key goes through the same path.
- App actions in the long-press menu: **deferred.** Needs `[Desktop Action]` parsing in `DesktopEntry` plus `AppModel.launchAction`; not started.
- Folder / edit state backdrop: **informational, no change.**
- App Library "Add to Home Screen": **no core change.** Applibrary can call `Registry.object("homescreen").addApp(appId)` itself.
- Layout tokens: **done.** `Theme.grid.{cellGap, top, rowHeight, dockHeight, dockInset, cellWidth, edgeZone}` and `Theme.folder.{columns, cellWidth, cellHeight, padding, paddingX, paddingTop, paddingBottom}`. Values equal what homescreen derived locally, so switching is a pure rename. WidgetFrame can read `Theme.grid.cellGap`.

## Reference grid tokens (CORE-1) - home screen side
- Status: open
- Need: `Theme.iconSize.app/dock` = 60, `Theme.grid.columnPitch` 90, `rowPitch` 98, `top` 72, `firstColumnX` 31.5,
  `widgetOverhang` 4, `widgetRect(col,row,w,h)`, `widgetSize(size)`; dock platter (inset 12, height 92, radius
  max(26, displayCornerRadius - 12)); folder panel (312, cell pitches 92 x 98, radius 38); page control y (dock top - 47).
- Why: spec 2.2 / HS-4. HomeScreen.qml holds these as local readonly properties (`iconSize`, `cellW`, `rowH`, `gridX0`,
  `gridY0`, `dockInset`, `dockH`, `pillY`), FolderView.qml as `panelSize/cellW/cellH/panelRadius`. Switch when the tokens land.

## Gesture claim while an item is held (CORE-3)
- Status: open
- Need: homescreen may write `ShellState.activeGesture = "homedrag"` while an icon or widget is picked up (and clear it on
  drop/abort), and the home / control-center EdgeSwipeAreas stay idle while it is set. Add `activeGesture` to the README
  Writes line in the same change.
- Workaround meanwhile: none (an edge swipe during a drag still starts the system gesture; the drag is aborted when an app
  comes to front or the device locks).

## Home pager position in ShellState (CORE-4)
- Status: open (`homePosition` exists; `appLibraryShown` added with homescreen/pager-catch and written by the home screen,
  the wallpaper's App Library dim and blur follow it. The Today side still uses the local `todayVeil`.)
- Need: `ShellState.homePosition` (real, -1 Today .. n App Library), written by homescreen, so the wallpaper can blur/dim for
  the Today page without a module edge.
- Workaround meanwhile: HomeScreen draws a local `todayVeil` (Material over the wallpaper, opacity = Today fraction).

## Reduced-motion crossfade duration token
- Status: open
- Need: `Motion.reducedFade` (200 ms), the crossfade that replaces zooms when `ShellState.reduceMotion` is on (launch,
  close, unlock).
- Workaround meanwhile: `HomeScreen.reducedFade` (200).

## Destructive colour token
- Status: open
- Need: `Theme.destructive` for destructive menu rows and confirmations (spec 5.2).
- Workaround meanwhile: `Theme.red`.

## SpringValue `running` flips inside the animation tick
- Status: open (note for core)
- What: a QML `Timer` (re)started from a handler of `SpringValue.running` / `settled` makes Qt print
  `QUnifiedTimer::stopAnimationDriver: driver is not running` in tests. The page control's 1.5 s dots hold is a
  `NumberAnimation` for that reason. Proposed: emit those signals after the tick (queued).

## Shared wallpaper blur in Material (paging performance)
- Status: done on `fix/homescreen-paging-perf` (core files touched: `Material.qml`, `Backdrops.qml`); core owner please review
- What: every `Material { source: Backdrops.wallpaper }` used to capture its own padded rect of the wallpaper and run a
  full MultiEffect blur (capture + blur levels + composite, ~5-7 offscreen passes) whenever its rect moved. On a page
  swipe that happened on every frame for every widget and folder tile, ~20 passes per frame on average and 50-60 while
  two pages with widgets were on screen (measured with `QSG_RENDER_TIMING=1`, scripted swipes under Xvfb), which the
  Adreno 619 at 1080x2340 cannot keep at 60 fps.
- Now: Materials over the wallpaper (`Material.shared`) share one blurred copy of the whole wallpaper per
  (blur, saturation, blurMax), made by `Backdrops.acquireBlur()` / `releaseBlur()` (`Backdrops.sharedBlurCount` for tests).
  It re-renders only when the wallpaper changes; a moving Material re-renders one small textured pass. Paging now averages
  ~4 passes per frame (main pass + the moving tiles). Look unchanged (screenshots compared with a 3 % fuzz).
- Follow-ups for core: document `Material.shared` and `Backdrops.acquireBlur` in the core README (done in
  integrate/round3); a GL-path test in tst_core (the QML tests run on the software renderer, where Materials draw their fallback and never share).

## Paging flick token; SpringValue release-velocity floor in non-pt units
- Status: open
- Need 1: `Motion.pageFlickVelocity` (250 pt/s, motion spec 3.5 "velocity override") so every pager (home, folders, weather,
  photos) uses the same light-flick rule. Workaround meanwhile: `HomeScreen.flickVelocity` (250) / `flickTravel` (10).
- Need 2 (note for core): `SpringValue.animateTo(target)` without a velocity takes the tracked snapTo velocity through
  `VelocityTracker.releaseVelocity()`, whose `minVelocity` floor (20 units/s) assumes points. A spring in pages or 0..1
  fractions moves at 0.5-5 units/s, so its hand-off velocity always came out as 0 (the home pager lost its fling this way).
  Proposed: scale the floor to the spring's units or skip it in SpringValue. Workaround meanwhile: the home pager tracks the
  finger in points itself and passes the velocity to `animateTo(target, velocity)` explicitly.

## Adaptive `Theme.onWallpaper` / `Theme.onWallpaperSecondary` (light wallpapers)

What: on a light wallpaper (white or pastel plain colours, `Wallpaper.lightArt`) text drawn
directly on the wallpaper must be dark, with a light drop instead of the dark one.
Proposed API: `Theme.onWallpaper`, `Theme.onWallpaperSecondary` and `Theme.wallpaperTextShadow.color`
follow `Backdrops.wallpaper.lightArt` (the wallpaper's known luminance, no sampling); dark ink
`rgba(28, 28, 30, 0.92)` / `0.62`, shadow `rgba(255, 255, 255, 0.45)`.
Meanwhile: `HomeInk` (module-local singleton) does this for icon labels, page dots, the search pill
and folder labels; the lock screen has the same in `LockScreen.ink`. Both can go once core has the token.

## Stiffer `Motion.page` preset for pagers
- Status: open (homescreen uses a local `pagerSpring` meanwhile)
- Need: `Motion.page` at `{ response: 0.30, dampingFraction: 1.0 }` (now 0.35).
- Why: page swipes felt slow next to the reference phone. Measured in `tst_pagingspeed` (host, 393 pt wide), a
  short quick flick is visibly at rest 315-325 ms after the release with 0.30, ~380 ms with 0.36; critically damped,
  so still no overshoot. Other pagers (photo viewer) would feel the same as the Home Screen.
- Workaround meanwhile: `HomeScreen.pagerSpring` is the local token with the new values.
