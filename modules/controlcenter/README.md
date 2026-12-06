# Tessera.ControlCenter (controlcenter)

Pull down from the top-right: blurred overlay with connectivity, media, toggles, brightness and volume sliders.

Status: **implemented** - see "Behavior" below.

## Owner scope

The agent owning this module may edit only:

- `modules/controlcenter/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/controlcenter.md` (requests for changes in core, the shell or other modules)

Shell slot: `controlcenter` (z 70).

## Public QML API (`import Tessera.ControlCenter`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **ControlCenter**
  - `shown: real` (readonly 0..1)
  - `overshoot: real` (readonly, > 0 while rubber-banding past fully open), `expanded: bool` (connectivity module or a slider zoomed), `expandedSlider: string` ("", "brightness", "volume"), `animating: bool`
  - child objectNames: `ccSliderExpanded` (platter), inside it `expandedSlider`, `expandedSliderTitle`, `brightnessToggles` (`appearanceToggle`, `nightLightToggle`, `autoBrightnessToggle`, which drives `Display.autoBrightness` and is hidden without an ambient light sensor), `outputList`/`outputRow`; per slider `sliderTrack` (with `scaleY`), `sliderFill`, `sliderIcon`, `sliderSun`
  - child objectName: `ccGesture`

## ShellState

Reads: ccOpen, ccProgress, locked, rotationLocked, doNotDisturb, darkMode; Services: Network, Bluetooth, Audio, Display, Media, Flashlight, Rotation

Writes: ccOpen, ccProgress; rotationLocked, doNotDisturb, darkMode, lowPowerMode (toggle tiles); launchOrigin, launchingAppId right before AppModel.launch from an app tile (timer, calculator, camera); app tiles are hidden on the lock screen; Service properties (exactly these): Network.airplaneMode, wifiEnabled, cellularEnabled, hotspotEnabled; Bluetooth.enabled; Display.brightness, nightShift, autoBrightness; Audio.volume, muted, silentMode; Flashlight.on; calls Media.playPause/next/previous, Network.connectToNetwork/scan, Bluetooth.connectDevice/disconnectDevice (expanded lists); never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Pull from right 45% of top edge opens; left edge does not (tests exist)
- Interactive spring follows finger; release projects velocity
- Tiles toggle the right Service/ShellState property; sliders change Display.brightness / Audio.volume
- Works on lock screen
- Screens: `cc-no-rotation.png` (`TESSERA_FAKE_CAPS=accelerometer=0`: the ringer centres over the DND columns), `cc-brightness-auto.png` (Auto on), `cc.png`, `cc-dark.png`, `cc-locked.png`, `cc-pull-40.png`, `cc-pull-mid.png`, `cc-media-notplaying.png`, `cc-slider-low.png` / `cc-slider-low-dark.png` (fills near 0 and 1 stay inside the pill)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L controlcenter` passes with no QML warnings
- Existing tests in `modules/controlcenter/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/controlcenter/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Connectivity platter (airplane, cellular, wifi, bluetooth) with long-press expansion
- [x] Now-playing platter
- [x] Rotation lock, focus/DND tiles
- [x] Vertical brightness/volume sliders, press-to-expand
- [x] Flashlight, timer, calculator, camera small tiles
- [x] Rubber-band past full open

## Behavior

- One interruptible spring (`SpringValue`) drives the panel. Opening: `EdgeSwipeArea` (top edge, right 45%) feeds it 1:1, release projects velocity. Closing: swipe up on empty space (sliders and tiles keep their own drags) or tap empty space. Past fully open the pull rubber-bands (`overshoot`).
- Content is composited as one layer while fading/scaling (group opacity). Airplane mode turns wifi and bluetooth off and restores them when it ends. Veil (`Material` overlay) blur and strength and the content's fade/scale-from-top-right grow with progress.
- Layout (393 pt): connectivity 2x2 + now-playing, 2x2 toggles (rotation lock, do-not-disturb, appearance, night shift) + brightness/volume sliders, small row (flashlight, timer, calculator, camera, low power).
- Tiles scale on press with a spring and tick `Haptics.selection()`. Sliders (spec 4.6): press hint (scale 1.04), long press 0.4 s expands into a 320 x 440 platter (tall 112 x 300 slider; brightness: Appearance / Night light / Auto toggles; volume: output list stub), relative drag anywhere, fill from the bottom (the track's pill shape cut off flat at the value, so it follows the round ends at every value), no readout and no detents, one `Haptics.impact(Rigid)` on reaching min/max, over-drag stretches the slider along its axis (rubber band, up to 12 %, narrowing by a quarter of that) and springs back on release, volume glyph by level (0.33 / 0.66), brightness sun whose rays lengthen with the value, glyph turns dark grey once covered by the fill.
- Long-press anything in the connectivity module: it zooms into a full-width module with Airplane/Mobile Data/Wi-Fi/Bluetooth/Hotspot/VPN (read-only) switches; tapping the Wi-Fi/Bluetooth label drills into the network / device list from the services. Tap outside collapses, then closes.
- Timer/calculator/camera resolve to the mock app ids or to `AppModel.search`; they are hidden while `ShellState.locked` (and when no such app exists).
- Own glyphs (original work) in `assets/`: flashlight, timer, appearance, moon, sun.

## Grid and page-1 arrangement (overlays spec 4.3 - 4.5, CC-2)

- 4 columns, unit 68, gap 16, centred (side margin 36.5 on the FP4; narrower screens shrink the unit so the
  margin stays >= 20); grid from y 100 (`cellX(c)`, `rowY(r)`).
- Rows 0-1: connectivity 2x2, media 2x2 (radius 30). Row 2: rotation lock, ringer (`ringerTile`, writes
  `Audio.silentMode`, slashed bell when silent), brightness and volume 1x2 capsules over rows 2-3. Row 3:
  Do Not Disturb 2x1 (`CCWideToggle`: 44 pt glyph circle, title and "On"/"Off"). Row 4: flashlight,
  timer, calculator, camera. Row 5: appearance, night light, battery saver (column 3 is left for screen
  recording, P2).
- 1x1 controls are circles, 2x1 / 1x2 capsules. On state: white fill with the glyph in the control's tint
  (rotation lock and ringer red, DND indigo, night light orange, appearance and flashlight black, battery
  saver yellow). Timer, calculator and camera are momentary (press darkens). Glass gets a 0.5 pt hairline.
- App controls hidden on the lock screen keep their cell (no reflow).

## Status row and chrome row (overlays spec 4.3, CC-3)

- `CCStatusRow` (`ccStatusRow`, 44 pt) replaces the main bar while CC is open. Left: carrier name
  (`ccCarrier`: operator, "Mobile" without one, "No SIM"), bars (`ccSignalBars`) or the airplane glyph
  (`ccAirplane`), Wi-Fi (`ccWifi`). Right: the indicators the main bar leaves out
  (`rotationLockIndicator`, `alarmIndicator`, `bluetoothIndicator`, `hotspotIndicator`, `vpnIndicator`,
  `ccDndIndicator`), battery percentage (`ccBatteryPercent`) and glyph (`ccBattery`).
- `ControlCenter.alarmSet` (no alarm service yet) drives the alarm glyph.
- Power button (`ccPowerButton`) in the chrome row is hidden: controlcenter may not write
  `ShellState.powerMenuOpen` (core-request). The shell can set `powerButtonEnabled` and handle
  `powerRequested()` meanwhile. The edit button waits for edit mode (CC-8).

## Opening choreography (overlays spec 4.2 / 4.8, CC-4)

- Every visual is a function of `p` (the spring value): row `r` uses
  `pr = clamp((p - 0.05 r) / (1 - 0.05 r))`, scale `0.86 + 0.14 pr` from its top centre, rises from 36 pt
  above, opacity `map(pr, 0, 0.6)` (`rowP`, `rowScale`, `rowShift`, `rowOpacity`). The status row fades in
  over p 0.3 .. 0.8. Overshoot moves the sheet down with the rubber band and scales it `1 + 0.08 (p - 1)`
  from the top. The sheet is drawn straight onto the screen, without a layer: every module fades with its
  own opacity either way, so a full-screen offscreen pass per gesture frame bought nothing (screenshots
  match but for glyph edges, which now look as they do at rest). Before, the layer also stayed on while the
  open sheet rested a hair below p = 1: 14.0 -> 12.7 Mfrag per redrawn frame of the open center, 1.4 ->
  1.15 offscreen passes per frame while pulling it (xvfb/llvmpipe at 2.75x). Guard:
  `test_sheetHasNoOffscreenLayer`.
- Reduce Motion: no scale or movement, the rows cross-fade.
- Connectivity press hint grows toward 1.06 with the press spring; moving 10 pt cancels it; long press
  0.4 s expands.

## Media module (overlays spec 4.7, CC-6)

- Collapsed: 16 pt padding, 48 pt artwork (radius 10, `ccMediaArtBox`) top-left, title (DemiBold) and artist
  under it, one line each; overflowing text scrolls after 1.5 s with an 8 pt fade at both edges (GL; the
  software renderer clips). Previous / play-pause / next (22 / 28 / 22 pt glyphs) spread evenly, 18 pt above
  the bottom (`mediaTransport`).
- Nothing playing (`Media.hasPlayer` false): "Not Playing", transport at 30 % and inert.
- Not done yet: the expanded player (scrubber, volume, output row) and the "Play on" output button (P2).

## Commands

```sh
TESSERA_FAKE_CAPS=accelerometer=0 build/bin/tessera-shot --component Tessera.ControlCenter/ControlCenter --state '{"ccOpen":true}' --out modules/controlcenter/screens/cc-no-rotation.png
build/bin/tessera-shot --state '{"ccOpen":true}' --script '[{"wait":600},{"press":[242,330]},{"wait":900},{"release":[242,330]},{"wait":700},{"tap":[280,598]},{"wait":500}]' --out modules/controlcenter/screens/cc-brightness-auto.png
scripts/build.sh && ctest --test-dir build -L controlcenter --output-on-failure
build/bin/tessera-shot --state '{"ccOpen":true}' --out modules/controlcenter/screens/cc.png
build/bin/tessera-shot --state '{"ccOpen":true,"rotationLocked":true,"doNotDisturb":true}' --set '{"Audio":{"silentMode":true}}' --dark --out modules/controlcenter/screens/cc-dark.png
build/bin/tessera-shot --state '{"ccOpen":true,"locked":true}' --out modules/controlcenter/screens/cc-locked.png
build/bin/tessera-shot --state '{"ccOpen":true}' --script '[{"wait":600},{"press":[112,108]},{"wait":900},{"release":[112,108]},{"wait":800}]' --out modules/controlcenter/screens/cc-expanded.png
build/bin/tessera-shot --state '{"ccOpen":true}' --set '{"Media":{"hasPlayer":false}}' --out modules/controlcenter/screens/cc-media-notplaying.png
build/bin/tessera-shot --script '[{"drag":{"from":[350,4],"to":[350,124],"ms":250,"release":false}},{"wait":100}]' --out modules/controlcenter/screens/cc-pull-40.png
build/bin/tessera-shot --script '[{"drag":{"from":[350,4],"to":[350,184],"ms":250,"release":false}},{"wait":100}]' --out modules/controlcenter/screens/cc-pull-mid.png
build/bin/tessera-shot --state '{"ccOpen":true}' --script '[{"wait":600},{"drag":{"from":[242,380],"to":[242,280],"ms":400,"release":false}},{"wait":200}]' --out modules/controlcenter/screens/cc-brightness-drag.png   # no OSD HUD while CC is open
build/bin/tessera-shot --state '{"ccOpen":true}' --script '[{"wait":600},{"press":[242,330]},{"wait":900},{"release":[242,330]},{"wait":700}]' --out modules/controlcenter/screens/cc-brightness-expanded.png
build/bin/tessera-shot --dark --state '{"ccOpen":true}' --script '[{"wait":600},{"press":[333,330]},{"wait":900},{"release":[333,330]},{"wait":700}]' --out modules/controlcenter/screens/cc-volume-expanded.png
build/bin/tessera-shot --state '{"ccOpen":true}' --script '[{"wait":800},{"js":"Audio.volume = 0.5"},{"drag":{"from":[333,380],"to":[333,280],"ms":400,"release":false}},{"move":[333,150],"ms":300,"steps":15}]' --out modules/controlcenter/screens/cc-slider-stretch.png
build/bin/tessera-shot --state '{"ccOpen":true}' --set '{"Display":{"brightness":0.04},"Audio":{"volume":0.08,"muted":false}}' --out modules/controlcenter/screens/cc-slider-low.png
build/bin/tessera-shot --dark --state '{"ccOpen":true}' --set '{"Display":{"brightness":0.96},"Audio":{"volume":0.03,"muted":false}}' --out modules/controlcenter/screens/cc-slider-low-dark.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
