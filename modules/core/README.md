# Tessera.Core (core)

Foundation shared by every module. **Owned by the architect** - modules file
requests in `docs/core-requests/<module>.md` instead of editing here.

See ARCHITECTURE.md ("Core") for the full type list. Quick reference:

## Tokens

- `Theme.screenWidth/screenHeight`, `Theme.safeArea {top,bottom,left,right}`,
  `Theme.cutout {x,y,width,height}`, `Theme.appArea` (rect apps get),
  `Theme.statusBarHeight`, `Theme.homeIndicatorHeight`, `Theme.displayCornerRadius`
- Type: `Theme.fontFamily` (Inter), styles `largeTitle title1 title2 title3
  headline body callout subheadline footnote caption1 caption2 iconLabel
  statusBar lockClock lockDate`
- Colors: `label secondaryLabel tertiaryLabel background secondaryBackground
  separator fill accent blue green red orange ... onWallpaper tileOn tileOff dimmer`
  (all follow `ShellState.darkMode`)
- Materials: `Theme.materials.{ultraThin,thin,regular,thick,chrome,overlay,dock}`
  -> use `Material { kind: "regular" }`
- `Theme.radius.*` (+ `radius.icon(size)`), `Theme.spacing.{xxs,xs,s,m,l,xl,xxl,xxxl}`,
  `Theme.margin`, `Theme.iconSize.{app,dock,appLibrary,small,medium,large,tileGlyph,...}`,
  `Theme.grid`, `Theme.edge.{bottom,top,side,dragThreshold,lateZone,lateMinDistance,lateWindowMs,lateSideRatio}`
- `Motion.{smooth,standard,snappy,bouncy,gentle,interactive,appLaunch,appClose}`
  spring presets, plus `push page bounceBack momentum fade keyboard ccExpand ccPress
  sliderRelease press thumb lens popIn popOut`; durations `Motion.{instant,fast,normal,slow,verySlow}`;
  helpers `project rubberBand clamp mix map qtSpring reducedPreset effective`,
  `decelerationNormal/Fast`

### Foundations tokens (design foundations spec)

- Text size: `LiveSettings.textStep` (0..11, 3 = default, 7+ only with Larger Accessibility Sizes),
  `LiveSettings.textSizeFor(style, step)`, `leadingFor`. `Theme.textStyle(name, {emphasized, tight,
  loose, scaled, capped})` returns `{font, leading, size}`; `Theme.scaled(value, style)` scales a
  metric with a style; `Theme.leading.<style>`; `ShellText { textStyle: "body"; emphasized: true }`
  sets font and fixed line height. `Theme.<style>` fonts read the table; titles are their emphasized
  form, `title1Regular` etc. the regular one.
- Bold Text: `Theme.weight(w)` steps every weight up one. Tracking: `Theme.tracking(size, displayCut)`
  (Inter curve, Display cut from 20 pt).
- Fixed styles that never scale (but follow Bold Text): `Theme.fixed.{statusBar, statusBarSmall,
  iconLabel, badge, tabBarLabel, lockClock, lockDate, keyboardKey, keyboardFunctionKey}`;
  `Theme.tabularFeatures` for digits that must not jump.
- Colours (light, dark, increased contrast): labels, `placeholderText`, `link`, six backgrounds plus
  `Theme.elevated.*` and `Theme.bg(name, elevated)`, four fills, `separator`, `opaqueSeparator`, 12 hues
  and `gray..gray6`, `accent` (Settings: appearance.accent), `destructive/success/warning/onAccent`,
  `dim.*` (incl. `dim.iconPressed`), `shadow.*`. `Theme.increaseContrast`, `Theme.reduceTransparency`.
- `Elevation.elevated` (attached, inherited down the item tree): sheets and popovers set it, content
  picks `Theme.bg(name, parent.Elevation.elevated)`.
- Materials: each kind has an opaque `solid` (Reduce Transparency), `darkStyle`, an IC tint boost and
  border; `Material.vibrant` (`Theme.vibrantFor(darkStyle)`) is the label/fill set for content on it.
  `Material.continuous` (radius >= 12) uses continuous corners.
- Blur Quality (`LiveSettings.blurQuality`, settings key `display.blurQuality`, `"efficient"` default or
  `"full"`; Settings > Display & Brightness > Blur Quality). Tokens: `Theme.blurEfficient`,
  `Theme.blurTexScale` (0.5 / 1 px per point), `Theme.blurProxyScale`, `Theme.blurSnapshot`, `Theme.blurTexSize(w, h)`. Efficient
  captures at half a pixel per point and runs the blur passes at that resolution too: the MultiEffect sits on a
  proxy item `blurProxyScale` (1 / dpr: 0.36 on the phone; 0.5 texel per point left a readable ghost of text) times the
  size with `blurMax` through `Theme.blurProxyMax()` (scaled by the same factor times a 4/3 gain fitted against full), so the radius stays `Theme.blurMax` = 64 pt (a lower blurMax visibly weakens the blur). It treats the underlay as a
  snapshot: `Material.snapshot` / `MaterialBackdrop.snapshot` capture it again (`grabSerial`) whenever the veil
  shows, its source or rect changes and on `Backdrops.invalidateUnderlay()` (windows, home page, dark/light switch and
  wallpaper change call it themselves; call it when something else changes behind a veil). No timer: an open veil over
  a static screen renders no frames; live content behind it (video) is as old as the last invalidation. Full is the old live 1 px/pt
  behaviour. Reduce Transparency still wins (opaque, no blur). Shell blurs outside Material (home stage,
  widget page, wallpaper copies) read the same tokens.
- Material blur sharing (GL only; the software renderer draws the fallback tint):
  - `Material.shared` (read-only): over `Backdrops.wallpaper`, and over any source that offers
    `backdropSource` and `backdropDim` (the lock screen's wallpaper), all Materials with the same blur
    and saturation sample one blurred copy of the wallpaper in their own draw call
    (`Backdrops.acquireBlur(source, blur, saturation, blurMax)` / `releaseBlur(output)`,
    `Backdrops.sharedBlurCount`): no offscreen pass per Material, none when it moves. The copy renders
    again only when the art changes; the wallpaper's dim is a shader uniform (`source.backdropDim`),
    so a dim ramp re-blurs nothing.
  - `Material.live: false` captures the backdrop once each time the Material becomes visible (and on
    `refresh()`): for a veil that fades in over a scene which only changes because of that fade
    (the search veil).
  - `Material.occlude: true` (full-screen veils over an opaque backdrop, no fading ancestor): at full
    strength an opaque quad under the blur lets the depth test reject everything the veil covers
    (`occluding`). `Material.cached` (read-only): a square Material that covers its whole source draws
    its blur from a cached texture instead of running MultiEffect's last pass every frame.
    `MaterialBackdrop.live: false` / `refresh()`: capture once per activation.
  - `Backdrops.underlayUsers`: visible Materials / MaterialBackdrops that capture the underlay right
    now. While it is 0 the shell does not draw the home wallpaper under the resting lock screen.
  - `MaterialBackdrop { source; active; blur; secondBlur }` blurs `source` once per amount; a Material
    with `backdrop: thatBackdrop` and a kind whose blur is one of the two samples it in its own draw
    call (`Material.usesBackdrop`), no offscreen pass while it moves. For panels full of glass that move
    together (Notification Center, banners, App Library, OSD). Without a ready backdrop (Reduce
    Transparency, software renderer, other blur) the Material blurs on its own.
  - Tracking is in C++ (`GeometryTracker`, below): a Material computes its capture rect / sampling
    area only when it or an ancestor moves, never per frame; there is no `afterAnimating` JS.
- `ContinuousRect` draws on the GPU: the outline is flattened into a triangle mesh (solid core + a one
  device pixel antialiasing fringe, premultiplied vertex colours, Qt's vertex colour material), with
  border ring and `superellipse` support; no texture, no CPU rasterisation, resizing rebuilds a few
  hundred vertices. The software renderer (tests) draws the same outline with a QPainter render node.
- `GeometryTracker { item; source; active; pad; snap }` -> `rect` (capture rect of `source` behind
  `item`, padded and clamped), `offset`, `area` (item bounds / source size). It listens to geometry,
  scale, rotation, transform origin, transform objects and parent of `item` and the ancestors between
  `item` and `source`, and recomputes once per frame (`afterAnimating`) only after a change; `update()`
  recomputes now. Idle cost is zero; inactive trackers listen to nothing.
- Shape: `Theme.radius.{concentric(outer, inset, min), capsule(h), groupedCard, alert, menu, sheet,
  banner, dock}`, `Theme.hairline` (one physical pixel), `Theme.pixelAlign(v)`, `safeArea.bottom` 34,
  layout `insetMargin cellPadding readableWidth minTouchTarget`.
- Home grid: `Theme.grid.{columnPitch, rowPitch, firstColumnX, columnX(c), rowY(r), widgetRect,
  widgetSize, dockY, dockWidth, dockRadius, pageControlY, ...}`, `Theme.folder.*`, `Theme.cc.*`,
  `Theme.keyboard.*`, `Theme.iconSize.{search, switcherHeader}`.

## Building blocks

```qml
EdgeSwipeArea {                    // edge gesture with progress + velocity
    name: "controlcenter"; edge: EdgeSwipeArea.TopEdge
    rangeStart: 0.55; travel: 300
    onMoved: ShellState.ccProgress = progress
    onReleased: (v) => ShellState.ccOpen = Motion.project(distance, v) > travel / 2
}
SpringValue { id: y; preset: Motion.bouncy }   // y.snapTo(v) while dragging, y.animateTo(t, velocity) on release
Material { anchors.fill: parent; kind: "thick"; radius: 24 }   // frosted glass of Backdrops.underlay
AppIcon { appId: "org.tessera.mock.notes" }   // rounded tile, any size
Icon { name: "network-wireless-symbolic"; color: Theme.label }
ShellText { text: Clock.time; font: Theme.title1 }
ContinuousRect { radius: Theme.radius.groupedCard; color: Theme.secondaryGroupedBackground }  // smoothed corners
Glass { id: g; width: 52; height: 52; pressed: tap.pressed  // floating controls; variant "clear" over media,
        Icon { anchors.centerIn: parent; name: "list-add-symbolic"; color: g.contentColor } }  // tint: primary actions
VelocityTracker { id: vt }          // vt.addSample(x, y) per move; vt.releaseVelocity() at release
ScrollPhysics { id: sp; viewportSize: list.height; maximum: list.contentHeight - list.height }
                                    // list.contentY: sp.position; feed touchDown/Move/Up
```

- `EdgeSwipeArea.axisLock` (default on for areas deeper than the system edge strips) and
  `axisCone` (1.2): a drag whose first 6 pt leave the cone is left to the items underneath, which
  never see a cancel. Velocities come from `VelocityTracker` (100 ms window, 80 ms rest rule,
  8000 pt/s cap, 20 pt/s floor).
- `EdgeSwipeArea.lateZone` (bottom edge, default 0 = off): extra depth above the strip where a press
  may still become the swipe, but only if it moves >= `Theme.edge.lateMinDistance` (30 pt) up within
  `lateWindowMs` (60 ms of event time) with sideways <= `lateSideRatio` (1.0, 45 degrees off vertical) of that. Taps, slow and
  sideways drags are rejected for the rest of the press and stay with the items underneath (they saw
  the press all along, nothing is held back). `distance` still counts from touch-down.
  A light graze also qualifies: `lateFastDistance` (12 pt) up at `lateFastSpeed` (400 pt/s) from the press
  (a scroll flick starts near 300 pt/s). The velocity series starts at the press, so a stroke claimed after
  one or two reports still has a slope; with none at all (<= `grazeMaxMs` of contact) the release velocity
  is distance / time since the press (at least `reportMs`, one touch report).
- `TouchResampler` (src/touchresampler.*): finger-following positions read from the touch reports
  at (frame time - 5 ms): interpolated between the two reports around that time, extrapolated at most
  8 ms and half the gap of the last two reports; reports closer than 2 ms are taken as they are.
  Frame time is the pointer event clock (`VelocityTracker.EventClock.now()`: Qt Quick delivers touch
  to items at frame start). Velocity stays the shared VelocityTracker least squares on the RAW
  reports (so the 0.6.1 graze/angle thresholds are unchanged), plus: a still finger that keeps
  repeating its position for `restMs` is at rest. `EdgeSwipeArea` follows the resampled position
  (`resample`, default `Theme.edge.resample`, off in mock mode so tests keep exact positions; `TESSERA_TOUCH_RESAMPLE=1/0` or the `TouchTune.force` singleton (tests: 1, then -1) override it, and the appswitcher, notifications, controlcenter and lockscreen suites run their main gestures that way (`test_resampled*`); offset and extrapolation bound in `Theme.edge.*`); the
  release point is always the last raw report. Users: EdgeSwipeArea (home / app switcher,
  notification and control centre pulls, lock screen unlock). Pagers with their own DragHandler
  (home pages, folder) still follow `translation` unresampled.
  Measured (tst_touchresampler, 1200 pt/s finger, 60 Hz frames, step-to-step stddev of the shown
  position, newest report -> resampled): 60 Hz +-1.5 ms jitter 1.46 -> 0.00 pt; 90 Hz 6.89 -> 0.11;
  120 Hz 0.99 -> 0.00; 133 Hz 3.69 -> 0.00; with 8-10 % dropped reports 60 Hz 6.51 -> 2.86,
  120 Hz 3.19 -> 0.94, 133 Hz 5.31 -> 1.58. Cost: the finger is shown ~5 ms (speed x 5 ms) behind.
- Gesture arbitration: besides the edge areas, homescreen may hold `ShellState.activeGesture =
  "homedrag"` while an icon is lifted; all exclusive edge areas stay passive meanwhile.
- `SpringValue`: `animateTo(t)` without a velocity uses the tracked finger velocity (0 after a rest),
  `effectiveDampingFraction` (>= 1 under reduce motion). `SpringBehavior` follows the same rules.
- Reduce motion no longer shortens durations (fades are the reduced form); springs lose their bounce.
  Tests that want animations to finish at once set `Session.instantAnimations = true` (or
  `TESSERA_INSTANT_ANIMATIONS=1`), not `ShellState.reduceMotion`.
- `AppIcon.pressed` darkens the tile with a masked black veil (no fade to the wallpaper).
- `Icon { name }` also takes Qt resource paths (`":/qt/qml/Tessera/X/assets/a.svg"`, `qrc:/...`);
  unknown names draw a faint rounded-square placeholder and log once (`tessera.icons`).
- `Haptics`: `pattern(event)`, `rateLimited` (on outside mock mode: selections within 35 ms of the
  previous haptic and same-style impacts within 50 ms are dropped, `droppedCount`), `resetRateLimit()`.
- `AppModel`: `actions` role / `actions(appId)` (`[{id, name, icon}]` from `[Desktop Action x]`),
  `launchAction(appId, actionId)`, `actionLaunched`. Child processes get `TESSERA_SHELL_CALL_UI=1`.
- `AppModel` lists every installed application (`$XDG_DATA_HOME` + `$XDG_DATA_DIRS` `applications/`,
  NoDisplay/Hidden/TryExec, OnlyShowIn/NotShowIn against `$XDG_CURRENT_DESKTOP` + "Tessera") and
  watches the directories (also not-yet-existing ones and subdirectories): installs appear live, an
  unchanged rescan keeps the model. Entries written by `tessera-appimage` carry the key `X-Tessera-AppImage=<id>`
  (read by `DesktopEntry`); they get `isAppImage` / `appImageId` roles, and `AppWindowModel` has
  `isAppImage` too (`protectContainerClient`: processes in a container get their windows closed,
  never signalled). `Q_INVOKABLE isAppImage(appId)` tells whether an app is one, and
  `uninstall(appId)` (the Home Screen's "Delete App") closes its window, runs
  `$TESSERA_APPIMAGE_TOOL` (default `tessera-appimage`) `remove <id>`, removes the app's launch
  snapshots, reloads the model and emits `uninstalled(appId, ok, message)`.
- Launch audit + shutdown safeguard: every process the shell starts is logged at info level
  (`tessera.launch`: `tessera: launch <desktop id> pid <pid>: <argv>`). `LaunchGuard` refuses
  poweroff/reboot/halt/suspend commands (also behind env, `sh -c`, sudo-style and terminal wrappers,
  logind/systemd D-Bus calls, `/sys/power/state` writes): warning in the log, `launchRefused` +
  `launchFailed("refused: ...")`, nothing started. Only the power module's slider powers off (logind).
  C++ modules start helpers with `AppModel::startCommand(argv)` (guarded and logged) rather than QProcess.
- Single instance: `launch()` activates the app's window when one exists (`windowFor(appId)`: desktop
  id, app_id == id or `StartupWMClass`), and does not start a second process while
  the first is still starting (alive, no window, younger than `pendingLaunchMs`, 20 s).
- App icon appearances: `AppIcon.appearance` ("default" / "dark" / "tinted", bound to
  `LiveSettings.iconStyle`: "auto" follows `ShellState.darkMode`, "light" = default) and `tint`
  (`LiveSettings.iconTintHue`); `effectiveSource` is `source` + `appearance=..&tint=RRGGBB`. The provider
  uses `<stem>-dark.<ext>` / `<stem>-tinted.<ext>` next to the icon file or the theme icons
  `<name>-dark` / `<name>-tinted`, falls back to the base icon; generated tiles have dark/tinted forms.
- Icon packs (docs/ICON-PACKS.md): `AppIcon.pack` (`LiveSettings.iconPack`, key `homescreen.iconPack`) adds `pack=<id>`;
  the provider draws `<packs>/<id>/<appId>.svg|png` first and the app's own icon when the pack has none.
- Live calendar icon: `dynamicIcon` role "date" (org.tessera.Calendar, the mock calendar, or
  `X-Tessera-DynamicIcon=date`); `AppIcon` adds `date=` from `Clock`, so the tile changes at midnight.
- Mock mode draws the first-party apps' own artwork (`apps/<app>/assets/icon.svg` from
  `$TESSERA_SOURCE_DIR` or the source tree) for the mock apps that have one.
- `ShellState.lockAuthenticated` (biometrics CO-1, W: lockscreen): the owner matched while locked;
  cleared on unlock and screen off, refused while unlocked/blanked.
- Edge to edge (ARCHITECTURE.md "App windows", foundations 2.3): `DesktopEntry.tesseraApp`
  (`X-Tessera-App`), `AppModel.isEdgeToEdge(appId)` and `TESSERA_SAFE_AREA` in its launch
  environment; `AppWindowModel.safeArea` (points, W: appswitcher), `safeAreaInsets()` /
  `safeAreaInsetsFor(appId)` (client units), roles `edgeToEdge`, `topColor`, `barStyle`,
  `activeBarStyle`, `setTopColor()`, `setStatusBarStyle(pid, style)` / `setWindowStatusBarStyle()`;
  `EdgeColorSampler` (top-edge colour of a client); `AppSurfaceView.frame` (screen frame: client at
  `contentTop`, strip above it in `stripColor`) and `sampleTopEdge`. Tests: `tst_edgetoedge` (configure
  sizes of real Kit / other clients, launch environment, insets strings, sampled colour, bar styles).
- `EdgeFill` (internal to `AppSurfaceView`): the strip below a client buffer that ends early (keyboard
  inset) in one flat colour, the most common of 32 texels across the buffer's bottom row
  (`shaders/edgefill.frag`; one texel on the software renderer). Test: `core.edgefill_gl` (Xvfb/GL).
- `AppWindowModel.requestScrollToTop()` + `scrollToTopRequested(appId)`; the session-bus signal is
  `org.tessera.Shell1.ScrollToTop(s appId)` on `/org/tessera/Shell1`.
- `ShellState.ncShown` (0..1, notifications), `homePosition` (real, homescreen),
  `appLibraryShown` (0..1 of the App Library on screen, -1 when no home screen reports it; homescreen),
  `homePressedWhileHome()`; controlcenter may open `powerMenuOpen`.
- `Session.inputMethodProblem()`: why the virtual keyboard cannot show (logged once at startup).
- Device profile: `volumeKeysCenterY`.

## C++ singletons

`ShellState`, `Session`, `Registry`, `AppModel`, `AppWindowModel`, `Haptics`,
`HardwareKeys`, `SettingsStore`, `Passcode`, `Badges`, `SettingsLinks`, `DeviceCapabilities` (see
docs/CORE-CHANGELOG.md). Each has a static `instance()` for C++ modules.

`DeviceCapabilities` (docs/DEVICE.md): `tier` ("full" | "lite" | "minimal"), `tierReason`,
`gpuRenderer`, `gpuDriver`, `gpuClass`, `softwareRendering`, `memoryMb`, `cpuCount`, `bigCores`,
`hasCamera`, `hasModem`, `hasHaptics`, `hasAmbientLight`, `hasProximity`, `hasAccelerometer`,
`hasCutout`, `probed`. Read-only for modules: hide or explain a feature whose hardware is missing,
never test a device name. The tier only changes setting defaults (`SettingsStore::setDefaults`).

## Tests

`ctest --test-dir build -L core`: tst_core (Theme, Motion presets, Material fallback,
ShellSlot, icons, ContinuousRect, pressed icons, ScrollPhysics driver, Clock, Haptics),
tst_geometrytracker (follows ancestors, transforms, reparenting, clamping, snap; idle emits nothing),
tst_foundations (text table, styles, weights, tracking, colours, IC, elevation, RT, shapes, grid),
tst_contrast (WCAG ratios of labels on every background), tst_edgeswipearea (geometry, swipes,
ranges, arbitration, axis lock, rest rule, touch), tst_touchresampler (synthetic 60-133 Hz streams: even steps, velocity, rest, bounds), tst_springvalue (physics, rest rule, reduce
motion, instant switch, VelocityTracker), tst_scrollphysics (coast, curve, rubber band, edge
bounce, catch), tst_shapes (continuous corner geometry), tst_launch (launch guard table, refused launches, audit
log, still-starting rule, AppImage entries (roles, window mapping, `uninstall` with a fake tool), XDG_CURRENT_DESKTOP, live directory
watching), tst_singleinstance (real tessera-testclient processes on an in-process compositor:
second launch activates, double tap, StartupWMClass), tst_appicons (dark/tinted variants and
fallbacks, generated tiles, calendar date tile, mock artwork), tst_appmodel (.desktop parsing incl.
actions, localization, filtering, precedence, Exec quoting, search, launch, child env, icon
rendering), tst_shellcore (ShellState, AppWindowModel MRU, scroll-to-top, Haptics patterns and
rate limit, HardwareKeys, Registry, Session, IM probe), tst_safeimage (image loading, resource
icons, placeholder), tst_livesettings, tst_corerequests.

## Screens

`screens/` (tessera-shot, scale 2; scenes in `tests/shots/`): `palette-{light,dark,ic-light,ic-dark}.png`,
`material.png`, `material-rt.png`, `continuous-corners.png`, `cc-icons.png`,
`glass-{light,dark,clear}.png` (the second button is pressed), `app-icons-{default,dark,tinted}.png`
(every mock app's icon per appearance, scene `tests/shots/AppIcons.qml`).

## SettingsStore notes

- Keys are dotted paths, so ids with dots (app ids, desktop ids) must not be used as a segment of a dotted key. Store such maps whole under one key, or use `valueAt(path[])` / `setValueAt(path[], v)`.
- Every save is a read-modify-write of the changed key path onto the current file, so sections written by other writers (setup) survive; the file is watched and external edits emit `changed(topLevelKey)`. An unparsable file is left untouched (memory-only until it parses again).
- Bind to `SettingsStore.revision` to refresh QML bindings: `text: (SettingsStore.revision, SettingsStore.value("a.b"))`.
- `setValue(key, v, true)` defers the disk write by 2 s (flushed on exit) for frequent, non-critical data.
- `Passcode.verify()` blocks for the key derivation; UI code uses `verifyAsync()` and `verified(ok)`.
- Launchers call `ShellState.beginLaunch(appId, rect)`; `launchSerial` bumps once per launch.
