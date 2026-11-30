# Tessera.Osd (osd)

Volume/brightness HUD shown on hardware keys.

Status: implemented (volume/brightness pill, ringer and top toasts).

## Owner scope

The agent owning this module may edit only:

- `modules/osd/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/osd.md` (requests for changes in core, the shell or other modules)

Shell slot: `osd` (z 80).

## Public QML API (`import Tessera.Osd`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Osd**
  - `kind: string` "volume" | "brightness" | ""
  - `show(kind)`; `hide()`
  - `toast(text, iconName)`, `toastText`, `toastShown` (small capsule under the status bar; also fired by silent-mode and orientation-lock changes)
  - `hideDelay` (1500 ms), `toastDelay` (2000 ms), `keySide` ("right" unless the device profile sets `volumeKeysSide`)
  - child objectNames `osdHud` (pill), `osdFill`, `osdIcon`, `osdPillTouch`, `osdToast`, `osdToastText`

## ShellState

Reads: Services: Audio (volume, muted, silentMode), Display (brightness)

Writes: - (ShellState: none; drags the pill write Audio.volume, Audio.muted (cleared when dragged above 0) and Display.brightness)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Volume keys show the HUD and it hides after ~1.5 s (test exists)
- Slim vertical pill, vertically centred, at the screen edge next to the volume buttons (`Session.device.volumeKeysSide`, FP4: right); shows a silent badge while the ringer is off; brightness changes show the brightness HUD; dragging past the ends rubber-bands; grow is horizontal only so finger mapping is exact; toasts dismiss on tap or swipe up
- Screens: `osd-volume.png`, `osd-volume-dark.png`, `osd-toast.png`, `osd-toast-dark.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L osd` passes with no QML warnings
- Existing tests in `modules/osd/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/osd/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Pill grows when pressed repeatedly
- [x] Drag the pill to change volume
- [x] Silent-mode indicator

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L osd --output-on-failure
build/bin/tessera-shot --script '[{"key":"volumeUp"},{"wait":600}]' --out modules/osd/screens/osd-volume.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
