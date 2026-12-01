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
  - `show(kind)`; `hide()` (`show` is ignored while `suppressed`: CC or the power sheet is open)
  - `brightnessKey(up)`: one brightness key press (steps `Display.brightness` by `brightnessStep`, 1/16, and shows the HUD)
  - `toast(text, iconName)`, `toastText`, `toastShown` (small capsule under the status bar; also fired by silent-mode and orientation-lock changes)
  - `hideDelay` (1500 ms after the last key), `touchHideDelay` (2000 ms after the finger lifts), `toastDelay` (2000 ms),
    `keySide` ("right" unless the device profile sets `volumeKeysSide`), `keysCenterY` (`Session.device.volumeKeysCenterY`, else 0.35 H),
    `suppressed` (readonly), `appearValue` / `appearing` (readonly, the slide-in spring)
  - child objectNames `osdHud` (pill), `osdCapsule`, `osdTrack`, `osdFill`, `osdIcon`, `osdSilentBadge`, `osdPillTouch`, `osdToast`, `osdToastText`

## Performance

The pill and the toast are `BackdropPatch` items (private) sampling one `SharedBackdrop` (private) of the
underlay, active while either is on screen, instead of core Materials: sliding in, stretching and
bouncing then cost no re-capture and re-blur (capture + five blur passes) per frame. Volume key on the
home screen (xvfb/llvmpipe at 2.75x): 4.8 -> 1.25 offscreen passes per frame; resting pills match the
old pixels exactly. Software rendering / Reduce Transparency: plain Materials. Guard:
`test_glassSharesOneBlur`. The two files are copies of the notifications module's (core request in
docs/core-requests/core.md "Shared material backdrops").

## ShellState

Reads: Services: Audio (volume, muted, silentMode), Display (brightness)

Writes: - (ShellState: none; drags the pill write Audio.volume, Audio.muted (cleared when dragged above 0) and Display.brightness; brightness keys step Display.brightness)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Volume keys show the HUD and it hides after ~1.5 s (test exists)
- Only hardware keys show the HUD (volume keys; brightness keys). Changes from Control Center, Settings or the HUD's own
  drag never do, and nothing appears while `ccOpen` or `powerMenuOpen` (the level still changes). No key haptics.
- Compact capsule (10 x 148 pt, 6 pt from the edge) on key presses, expanded (48 x 180 pt, 12 pt from the edge, growing
  toward the screen centre only) while a finger is on it; vertically centred on the volume keys
- Drag is relative to the touch-down level, 1:1 over the capsule height; past the ends it stretches (rubber band) and
  springs back; a key press at 0 / 100 % stretches it 6 % and plays one `impact(Rigid)` per limit arrival
- Hides 1.5 s after the last key or 2 s after the finger lifts; a horizontal flick toward the edge hides it at once;
  red silent badge while the ringer is off (expanded); Reduce Motion: fades only
- Toasts dismiss on tap or swipe up
- Toast style (overlays spec 7.4, OSD-3): 40 pt capsule, top edge at status bar + 6 pt, 16 pt padding, 18 pt
  glyph, 8 pt gap, DemiBold text, light / dark glass; silent mode shows a red slashed bell (drawn here,
  original work), the ringer a plain bell; appears from 20 pt above at scale 0.9 with the bouncy spring,
  a replacing toast pulses 6 %; Reduce Motion fades only
- Screens: `osd-volume.png`, `osd-volume-held.png`, `osd-volume-dark.png`, `osd-volume-held-dark.png`, `osd-toast.png`, `osd-toast-dark.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L osd` passes with no QML warnings
- Existing tests in `modules/osd/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/osd/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Compact while keys are pressed, expands under a finger
- [x] Drag the pill to change volume
- [x] Silent-mode indicator

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L osd --output-on-failure
build/bin/tessera-shot --script '[{"key":"volumeUp"},{"wait":700}]' --out modules/osd/screens/osd-volume.png
build/bin/tessera-shot --dark --script '[{"key":"volumeUp"},{"wait":700}]' --out modules/osd/screens/osd-volume-dark.png
build/bin/tessera-shot --script '[{"key":"volumeUp"},{"wait":700},{"drag":{"from":[360,320],"to":[360,280],"ms":300,"release":false}},{"wait":400}]' --out modules/osd/screens/osd-volume-held.png
build/bin/tessera-shot --script '[{"wait":600},{"js":"Audio.silentMode = true"},{"wait":700}]' --out modules/osd/screens/osd-toast.png
build/bin/tessera-shot --dark --script '[{"wait":600},{"js":"Audio.silentMode = true"},{"wait":700}]' --out modules/osd/screens/osd-toast-dark.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
