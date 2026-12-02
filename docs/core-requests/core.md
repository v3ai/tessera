# core requests (from the impl/core work)

Things the core work needs from other owners (files outside `modules/core`), and the module
requests this work resolved, so their owners can mark them done in their own request files.

## Settings keys documentation
- Status: open (owner: architect, `docs/SETTINGS-KEYS.md`)
- Need: document the keys LiveSettings now reads: `display.textSize` (0..11),
  `accessibility.largerText`, `accessibility.increaseContrast`, `accessibility.buttonShapes`,
  `accessibility.onOffLabels`, `accessibility.differentiateWithoutColor`, `appearance.accent`
  (blue, purple, pink, red, orange, yellow, green, gray), `homescreen.iconStyle`
  (default/dark/tinted/auto), `homescreen.iconTint` (hue 0..360), `keyboard.autoCapitalization`,
  `keyboard.autoCorrection`, `keyboard.predictive`, `keyboard.capsLock`, `keyboard.periodShortcut`,
  `keyboard.smartPunctuation`, `keyboard.characterPreview`, `keyboard.slideToType`,
  `sound.keyboardHaptics` (default false), `notifications.previewsMode`
  (always/whenUnlocked/never), `notifications.lockDisplay` (count/stack/list),
  `lockscreen.accessories` (list).
- Why: lockscreen CORE-2, keyboard K12 and foundations F-2/F-29 ask for it; the doc is outside core.

## Kit adopts the new shared token block
- Status: done. The Kit's `@shared-tokens` block copies current Theme.qml lines, including the
  `accent` that follows `appearance.accent`; core deleted `_kitPrevious`.
- Need: move `readonly property color accent: blue` out of KitTheme's `@shared-tokens` block (the
  Kit's accent is fixed; core's follows `appearance.accent`, so the lines can never be equal).
- Then: core deletes `_kitPrevious` (one commit, no API change).

## Launch helpers go through AppModel (shutdown safeguard)
- Status: done (integration: `SearchEngine::openExternal()` calls `startCommand`)
- Need: `SearchEngine::openExternal()` starts `xdg-open` with its own `QProcess::startDetached`. Use
  `AppModel::instance()->startCommand({opener, url})` instead (same environment, logged in the session
  log as `tessera: launch (command) pid N: ...`, refused for power commands).
- Why: device run task "log every process the shell launches; only the power slider may power off".
  Every other launch path (launch, launchAction, launchWithUrl, launchCommand / `tessera --exec`) is
  covered in core.

## Lock screen writes lockAuthenticated (biometrics CO-1 follow-up)
- Status: done (lockscreen binds `ShellState.lockAuthenticated`; NotificationStore follows it by name)
- Need: lockscreen adds `lockAuthenticated` to its README `Writes:` line and sets
  `ShellState.lockAuthenticated = true` on a face match while locked (core clears it on unlock and
  screen off, and ignores it while unlocked); notifications NT-1 reads `ShellState.lockAuthenticated`
  instead of `FaceAuth.matched`.

## App icon variants: install rules (icons.md)
- Status: open (owner: apps/cmake, `tessera_add_app()`)
- Need: install `assets/icon-dark.svg` / `assets/icon-tinted.svg` as
  `share/icons/hicolor/scalable/apps/<DESKTOP_ID>-dark.svg` / `-tinted.svg`. The shell already finds
  them both next to an absolute `Icon=` file (build tree) and as theme icons `<id>-dark` / `<id>-tinted`.
- Optional: `X-Tessera-DynamicIcon=date` in a desktop file makes any calendar app's icon show the date
  (org.tessera.Calendar does without it).

## Icon style values in Settings
- Status: open (owner: apps/settings)
- Need: nothing new; for reference: `homescreen.iconStyle` accepts `default` (or `light`), `dark`,
  `tinted`, `auto`, and `homescreen.iconTint` a hue 0..359. AppIcon follows both live.

## Virtual keyboard packaging (keyboard K1)
- Status: open (owner: packaging / architect: `docs/HOST-DEPS.md`, `docs/TESTING.md`, the
  postmarketOS package)
- Need: dev host / CI `qt6-virtualkeyboard-plugin`; postmarketOS depends `qt6-qtvirtualkeyboard`,
  `hunspell`, `hunspell-en-us` (est. name), `font-noto-emoji`.
- Done in core: `Session.inputMethodProblem()` and a one-time startup warning when
  `QT_IM_MODULE=qtvirtualkeyboard` but the plugin is missing (info line in mock mode, silent on
  offscreen/minimal platforms). The warning text points at `docs/HOST-DEPS.md`.

## README Writes lines for new ShellState writers
- Status: open (owners: homescreen, notifications, controlcenter)
- Need: add `homePosition` and `activeGesture` ("homedrag" during icon drags) to the homescreen
  README `Writes:` line, `ncShown` to notifications, `powerMenuOpen` (open from the power control)
  to controlcenter, in the change that starts writing them (`legal.shellstate_writes`).

## Appearance cross-fade (foundations F-18)
- Status: open (owner: shell)
- Need: on `ShellState.darkMode` change, grab the window, overlay the grab and fade it out over
  300 ms (`Motion.slow`-ish; 150 ms with reduce motion is no longer required: durations are not
  shortened).
- Why: the appearance switch is a cut today.

## Glass material (foundations F-16)
- Status: partly done. `Glass` has the layers (shadow, light blur, style tint, tinted variant,
  hairline rim, touch glow), press scale 1.06 / 1.02 with the bouncy release, Reduce Transparency
  and software fallbacks, tests in tst_core and `screens/glass-*.png`.
- Still open (core): the refracting lens edge (a fragment shader via `qt_add_shaders` in
  modules/core/CMakeLists.txt, as the wallpaper module does), the backdrop-adaptive light/dark
  flip for small elements (8 x 8 luminance sampling with hysteresis), the gradient specular rim,
  the clear variant's conditional 35 % dim, morph/appear animations, and the `shot.glass_gl`
  ctest (rim pixels differ from the interior), which needs the lens.

## Shell text interaction (keyboard K17)
- Status: open (core, not done in this wave): `TextField` / `TextInteraction` with caret,
  handles, loupe, edit menu and trackpad ghost caret for shell fields.

## Resolved module requests (owners: mark "Core status: done")
- icons.md "Dark and tinted app icon variants" (core part: provider + `AppIcon.appearance/tint`,
  `LiveSettings.iconStyle`; install rules are with apps/cmake, above) and "Live date on the Calendar
  icon" (`dynamicIcon` "date", `AppIcon` follows `Clock`): `modules/core/screens/app-icons-*.png`.
- biometrics CO-1: `ShellState.lockAuthenticated`.
- Device run W4 (single instance) and the launch audit / shutdown safeguard (AppModel, LaunchGuard).
- overlays C-1 / B1: Icon renders Qt resource paths (`:/`, `qrc:/`); CC tiles show their glyphs
  again (`modules/core/screens/cc-icons.png`).
- overlays C-2: `Motion.ccExpand/ccPress/sliderRelease`, `Theme.cc.*`, `volumeKeysCenterY`,
  `homePressedWhileHome`, controlcenter may open `powerMenuOpen`.
- homescreen CORE-1 (grid tokens), CORE-2 (desktop actions: `actions` role, `launchAction`),
  CORE-3 (`activeGesture` "homedrag" keeps edge areas passive), CORE-4 (`homePosition`),
  CORE-5 (Reduce Transparency: `LiveSettings.reduceTransparency`, Material solid).
- homescreen "Home gesture returns to the first page": `homeRequested()` /
  `homePressedWhileHome()` and `homePage = 0` on a second home press.
- lockscreen CORE-1 (EdgeSwipeArea axis lock), CORE-2 (`ncShown`, notification/lock settings).
- apps-comm S-1b (`TESSERA_SHELL_CALL_UI=1` in the app environment).
- motion C1-C5 (reduce-motion semantics + `Session.instantAnimations`, haptic patterns and rate
  limit, ScrollPhysics + VelocityTracker, scroll-to-top request, presets).
- keyboard K12 (keyboard settings keys, `Motion.keyboard`, `Theme.keyboard`).
- foundations F-1, F-2, F-5, F-6, F-7, F-9, F-12, F-13, F-15, F-19, F-20, F-29 (core part).
- widgets: the local `ContinuousRect.qml` can be deleted; the core type accepts the same
  `fillColor/strokeColor/strokeWidth` properties.

## Spec deviations (chosen where the spec was ambiguous)
- `secondaryLabel` must reach 3:1 on every background (4.5:1 with Increase Contrast); `label` 4.5:1
  (7:1 with IC). The test is `core.tst_contrast` (spec name `core.contrast`).
- The Inter Display cut is used from a final size of 20 pt.
- `Theme.fixed.iconLabel` is Regular weight (foundations F-20) rather than medium (homescreen).
- F-12 acceptance pixel (24, 2) on a 100 x 100 r 24 shape is covered by both a circular and a
  continuous corner (the continuous curve has only risen 0.2 pt there); the test checks (30, 0)
  and the corner coverage instead.
- ContinuousRect paints with QPainter (identical on both renderers) instead of an SDF shader.
- Haptic rate limiting is off in mock mode so module tests keep counting every request.
- `AppWindowModel.requestScrollToTop()` emits its QML signal with "" when no app is in front (for
  shell lists); only the bus signal is suppressed then.

## Shared material backdrops (performance, from perf/shell-overlays)
- Status: done (integrate/round3): core `MaterialBackdrop` and `Material.backdrop` (+ read-only
  `usesBackdrop`), shader `modules/core/shaders/materialpatch.frag`; the three module copies are gone
  and those modules use the core Material. Homescreen, widgets and the Control Center can adopt it.
- Need: a core way for many Materials to share one blur. A Material captures and blurs the part of
  its source behind it on its own (capture + five blur passes at blurMax 64), and redoes that on
  every frame it moves, because the capture rect follows it. Screens full of glass that move
  together (Notification Center, App Library cards, banners, OSD) paid 20-80 offscreen passes per
  frame.
- Workaround in place: `SharedBackdrop` + `BackdropPatch` (private copies in
  modules/notifications, modules/applibrary, modules/osd, with `shaders/backdroppatch.frag`). One
  SharedBackdrop captures its source once at 1 px/pt and blurs it once per blur amount (two amounts
  per backdrop); each BackdropPatch samples it at its own position with the kind's saturation, the
  same hard-threshold shape mask and the tint, i.e. the arithmetic of Material's final pass.
  Results on xvfb/llvmpipe at 2.75x: NC open 24 -> 1.9 passes/frame, App Library 23 -> 4.9,
  banner 4.0 -> 1.85, OSD 4.8 -> 1.25; screenshots match within 5 % on every pixel.
- Proposed API: move both into core as `MaterialBackdrop { source; active; blur; secondBlur }` and a
  `Material.backdrop: MaterialBackdrop` property (null = today's behaviour), so the three copies can
  go and homescreen (dock, widgets, folders) and the Control Center modules can share too.

## Do not draw what an opaque overlay covers (performance)
- Status: open (owners: core `Backdrops`, shell)
- Need: with the Control Center, Notification Center, search, the switcher veil or the power sheet
  fully open, the underlay (wallpaper, home screen, app) is still drawn under a veil that covers it
  completely: ~6.5 Mfrag per frame at 2.75x, about half of each frame's fill. The veil's capture of
  it is static, so the main pass draw is pure waste.
- Proposed: the veil's capture uses `hideSource: true` while the overlay is fully open and its
  material opaque (core Material option `hideSourceWhenOpaque`, or a `Backdrops.covered` counter
  that the shell binds the underlay's visibility to, with the captures rendering it regardless).

## Wallpaper zoom re-blurs every material above it (performance)
- Status: open (owners: wallpaper, core)
- Need: the wallpaper zooms and dims for search, folders and the App Library; every Material that
  samples `Backdrops.wallpaper` (dock, widgets, home folders) re-captures and re-blurs on every frame
  of that animation (search open: 19 passes on every other frame).
- Proposed: the wallpaper keeps one blurred copy of its image and applies zoom/dim when sampling, and
  wallpaper materials sample that copy (with the shared-backdrop mode above).

## ContinuousRect repaints during size animations (performance)
- Status: open (owner: core)
- Need: ContinuousRect is a QQuickPaintedItem, so every size change rasterises on the CPU and uploads
  a texture (Material's tint and mask use it for radius >= 12). Expanding OSD pills, growing banners
  and the CC module zoom resize it every frame.
- Proposed: draw the continuous corner with a shader (signed distance to a superellipse corner) or
  as a Shape with a cached path, so a resize is a uniform change.
