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
  - `overshoot: real` (readonly, > 0 while rubber-banding past fully open), `expanded: bool` (connectivity module zoomed), `animating: bool`
  - child objectName: `ccGesture`

## ShellState

Reads: ccOpen, ccProgress, locked, rotationLocked, doNotDisturb, darkMode; Services: Network, Bluetooth, Audio, Display, Media, Flashlight, Rotation

Writes: ccOpen, ccProgress; rotationLocked, doNotDisturb, darkMode, lowPowerMode (toggle tiles); launchOrigin, launchingAppId right before AppModel.launch from an app tile (timer, calculator, camera); app tiles are hidden on the lock screen; Service properties (exactly these): Network.airplaneMode, wifiEnabled, cellularEnabled, hotspotEnabled; Bluetooth.enabled; Display.brightness, nightShift; Audio.volume, muted, silentMode; Flashlight.on; calls Media.playPause/next/previous, Network.connectToNetwork/scan, Bluetooth.connectDevice/disconnectDevice (expanded lists); never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Pull from right 45% of top edge opens; left edge does not (tests exist)
- Interactive spring follows finger; release projects velocity
- Tiles toggle the right Service/ShellState property; sliders change Display.brightness / Audio.volume
- Works on lock screen
- Screens: `cc.png`, `cc-dark.png`, `cc-pull-mid.png`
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
- Tiles scale on press with a spring and tick `Haptics.selection()`. Sliders: press-to-expand (grow + percent readout), light haptic detents every quarter, relative drag anywhere, fill from the bottom, `Haptics.impact(Rigid)` on reaching min/max, volume icon follows the level, brightness glyph grows.
- Long-press anything in the connectivity module: it zooms into a full-width module with Airplane/Mobile Data/Wi-Fi/Bluetooth/Hotspot/VPN (read-only) switches; tapping the Wi-Fi/Bluetooth label drills into the network / device list from the services. Tap outside collapses, then closes.
- Timer/calculator/camera resolve to the mock app ids or to `AppModel.search`; they are hidden while `ShellState.locked` (and when no such app exists).
- Own glyphs (original work) in `assets/`: flashlight, timer, appearance, moon, sun.

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L controlcenter --output-on-failure
build/bin/tessera-shot --state '{"ccOpen":true}' --out modules/controlcenter/screens/cc.png
build/bin/tessera-shot --state '{"ccOpen":true}' --dark --out modules/controlcenter/screens/cc-dark.png
build/bin/tessera-shot --script '[{"drag":{"from":[350,4],"to":[350,300],"ms":250,"release":false}}]' --out modules/controlcenter/screens/cc-pull-mid.png
build/bin/tessera-shot --state '{"ccOpen":true}' --script '[{"wait":600},{"drag":{"from":[242,380],"to":[242,280],"ms":400,"release":false}},{"wait":200}]' --out modules/controlcenter/screens/cc-brightness-drag.png   # no OSD HUD while CC is open
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
