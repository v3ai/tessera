# Tessera.ControlCenter (controlcenter)

Pull down from the top-right: blurred overlay with connectivity, media, toggles, brightness and volume sliders.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/controlcenter/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/controlcenter.md` (requests for changes in core, the shell or other modules)

Shell slot: `controlcenter` (z 70).

## Public QML API (`import Tessera.ControlCenter`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **ControlCenter**
  - `shown: real` (readonly 0..1)
  - child objectName: `ccGesture`

## ShellState

Reads: ccOpen, ccProgress, locked, rotationLocked, doNotDisturb, darkMode; Services: Network, Bluetooth, Audio, Display, Media, Flashlight, Rotation

Writes: ccOpen, ccProgress; rotationLocked, doNotDisturb, darkMode, lowPowerMode (toggle tiles); launchOrigin, launchingAppId right before AppModel.launch from an app tile (timer, calculator, camera); app tiles are hidden on the lock screen; Service properties (exactly these): Network.airplaneMode, wifiEnabled, cellularEnabled, hotspotEnabled; Bluetooth.enabled; Display.brightness, nightShift; Audio.volume, muted, silentMode; Flashlight.on; calls Media.playPause/next/previous; never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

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

- [ ] Connectivity platter (airplane, cellular, wifi, bluetooth) with long-press expansion
- [ ] Now-playing platter
- [ ] Rotation lock, focus/DND tiles
- [ ] Vertical brightness/volume sliders, press-to-expand
- [ ] Flashlight, timer, calculator, camera small tiles
- [ ] Rubber-band past full open

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L controlcenter --output-on-failure
build/bin/tessera-shot --state '{"ccOpen":true}' --out modules/controlcenter/screens/cc.png
build/bin/tessera-shot --state '{"ccOpen":true}' --dark --out modules/controlcenter/screens/cc-dark.png
build/bin/tessera-shot --script '[{"drag":{"from":[350,4],"to":[350,300],"ms":250,"release":false}}]' --out modules/controlcenter/screens/cc-pull-mid.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
