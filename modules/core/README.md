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
  `Theme.grid`, `Theme.edge.{bottom,top,side,dragThreshold}`
- `Motion.{smooth,standard,snappy,bouncy,gentle,interactive,appLaunch,appClose}`
  spring presets; durations `Motion.{instant,fast,normal,slow,verySlow}` (reduceMotion aware);
  helpers `project rubberBand clamp mix map qtSpring`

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
```

## C++ singletons

`ShellState`, `Session`, `Registry`, `AppModel`, `AppWindowModel`, `Haptics`,
`HardwareKeys`, `SettingsStore`, `Passcode`, `Badges`, `SettingsLinks` (see
docs/CORE-CHANGELOG.md). Each has a static `instance()` for C++ modules.

## Tests

`ctest --test-dir build -L core`: tst_core (Theme, Motion, Material fallback,
ShellSlot, icons, Clock, Haptics), tst_edgeswipearea (geometry, swipes,
ranges, arbitration, touch), tst_springvalue (physics), tst_appmodel (.desktop
parsing, localization, filtering, precedence, Exec quoting, search, launch,
child env, icon rendering), tst_shellcore (ShellState, AppWindowModel MRU,
Haptics, HardwareKeys, Registry, Session).

## SettingsStore notes

- Keys are dotted paths, so ids with dots (app ids, desktop ids) must not be used as a segment of a dotted key. Store such maps whole under one key, or use `valueAt(path[])` / `setValueAt(path[], v)`.
- Every save is a read-modify-write of the changed key path onto the current file, so sections written by other writers (setup) survive; the file is watched and external edits emit `changed(topLevelKey)`. An unparsable file is left untouched (memory-only until it parses again).
- Bind to `SettingsStore.revision` to refresh QML bindings: `text: (SettingsStore.revision, SettingsStore.value("a.b"))`.
- `setValue(key, v, true)` defers the disk write by 2 s (flushed on exit) for frequent, non-critical data.
- `Passcode.verify()` blocks for the key derivation; UI code uses `verifyAsync()` and `verified(ok)`.
- Launchers call `ShellState.beginLaunch(appId, rect)`; `launchSerial` bumps once per launch.
