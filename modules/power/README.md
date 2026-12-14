# Tessera.Power (power)

Power key handling: short press locks/blanks, long press opens the power sheet (power off, restart, emergency).

Status: **implemented**: display power (KMS DPMS / backlight / fbdev, honest `dpmsBackend`), power sheet with slide-to-power-off, low-battery alerts, incoming-call UI. Open items are in `docs/core-requests/power.md`.

## Owner scope

The agent owning this module may edit only:

- `modules/power/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/power.md` (requests for changes in core, the shell or other modules)

Shell slot: `power` (z 90).

## Public QML API (`import Tessera.Power`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **PowerLayer**
  - child objectNames `powerSheet` (`powerSlider`, `emergencySlider`, `rebootButton`, `powerCancel`, `powerScrim`), `blankCover`, `wakeFade`, `dimScrim`, `lowBatteryAlert` (`lowPowerButton`, `lowBatteryDismiss`), `callBanner` (`declineCall`, `acceptCall`, `bannerCaller`), `callOverlay`/`incomingCall` (services full-screen UI)
  - The blank cover is parented to the window content item (above every slot, including setup and keyboard).
  - Ringing: locked -> services `CallOverlay` (slide to answer); unlocked -> compact `CallBanner` (swipe up dismisses, call keeps ringing; tap expands to the full-screen view).
- **PowerController (singleton, C++)**: sole writer of `ShellState.screenOn`.
  `unlockedTimeoutMs` (30000), `lockedTimeoutMs` (10000), `currentTimeoutMs`,
  `dimLeadMs` (5000) + `dimmed`, `idleInhibitors` + `inhibitIdle()/uninhibitIdle()`,
  `userActivity()`, `sleepNow()`, `wake()`, `wakeForEvent()` (notifications call this),
  `tapToWake` (default true), `proximityNear`, `proximityBlanked`,
  `suspendEnabled` (opt-in, also `TESSERA_SUSPEND=1`), `incomingCall`,
  `ringSilenced` + `silenceRinger()`, `powerOff()` / `reboot()` (logind; signals
  `powerOffRequested`/`rebootRequested` always fire, nothing else happens without a bus),
  `requestEmergency()` (signal `emergencyRequested`, stub),
  `dpmsBackend` ("kms" | "backlight" | "fbdev" | "none"),
  `faceAuth` (QObject: services' `FaceAuth` singleton, else Registry `"FaceAuth"`, i.e. the lock
  screen's stand-in; writable for tests). A power-key **press** while blanked calls
  `faceAuth.scan("wake")` before the display ramps up (not on release); opening the power menu
  calls `faceAuth.requirePasscode("lockdown")` (docs/specs/biometrics.md 2.3, 5.1).

## Behavior notes

- Any call state except idle (ringing, dialing, active, held) holds the screen on. Proximity blanking only for dialing/active/held; the sensor is claimed only while a call exists (seeded from HasProximity/ProximityNear, re-claimed when iio-sensor-proxy restarts).
- Power key while ringing: first press silences the ring pattern, second declines.
- Blanking: the cover fades to black, the panel goes off 400 ms later (QPlatformScreen::setPowerState on eglfs_kms, backlight to 0 through logind Session.SetBrightness, restored on wake). KMS support needs the Qt private QPA headers at build time (CMake prints whether they were found).
- Suspend (opt-in): holds a logind "sleep" delay inhibitor, locks and blanks on PrepareForSleep, re-arms the suspend timer after a resume that did not wake the UI; a power-key wake right before resume wakes the screen.
- Tap to wake: press+release within 300 ms and 10 pt. Pocket check uses the proximity value only while the sensor is claimed (calls); a dedicated pocket detector is not implemented.

## Performance

The sheet's dark veil is folded into the overlay material's tint (exact at every opacity, see
`_foldTint` in PowerSheet and `test_foldedVeilMatchesTwoLayers`): one full-screen blend less per frame
while the sheet is up, 14.0 -> 11.7 Mfrag per frame (xvfb/llvmpipe at 2.75x), same pixels. Software
rendering and Reduce Transparency keep the separate `powerVeil` rectangle.

## ShellState

Reads: locked, screenOn, lowPowerMode

Writes: locked, screenOn, powerMenuOpen; lowPowerMode (battery-low prompt; controlcenter writes it too)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Short press blanks + locks (wakes when blanked, on press); idle: blank after the Settings auto-lock interval (`display.autoLock`, live; default 2 min, 0 = never) (locks) / 10 s on the lock screen; touch wakes; inhibitors, calls and the power sheet hold the screen on; proximity blanks during calls; incoming call card above the lock screen; suspend opt-in
- Short press locks; long press opens the sheet with a haptic (tests exist)
- Slide-to-power-off control; calls logind PowerOff/Reboot (mock: logs only)
- Power sheet per overlays spec 8: no title; power track at statusBarHeight + 32 (x 48, 72 pt, white knob with a red
  glyph, shimmering label; the track shortens behind the knob, the other controls fade and the screen darkens as it moves), Restart capsule 16 pt below, emergency track at 0.62 H, round 64 pt Cancel with its label at
  H - 56; status bar hidden. Taps outside the controls do nothing. Power off / Restart: heavy impact, the rest fades
  (0.25 s), the screen fades to black with a spinner (0.5 s), then `powerOff()` / `reboot()`. Dismissed by Cancel, a
  short power-key press (does not lock), an incoming call or 60 s without touches (`PowerSheet.idleTimeoutMs`).
  objectNames: `powerSheet`, `powerSlider`, `rebootButton`, `emergencySlider`, `powerCancel`, `powerCancelLabel`,
  `powerBlackout`, `powerSpinner`, `powerVeil`, `powerScrim`; `PowerSheet.committing` ("", "power", "reboot")
- Screen off via KMS DPMS + backlight (the Display service is still a stub; power talks to logind itself)
- Screens: `power-sheet.png` (+ `-light`/`-dark`, `power-sheet-drag-*`), `incoming-call-*.png`, `incoming-call-banner-*.png`, `low-battery-*.png`, `blanked.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L power` passes with no QML warnings
- Existing tests in `modules/power/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/power/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Slide to power off track
- [x] Emergency slider (stub: signal only)
- [x] Cancel button
- [x] Blur everything below
- [x] Low-battery alerts at 20 % / 10 % with Low Power Mode
- [x] Dim stage before auto-lock, fade to black on lock, fade in on wake

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L power --output-on-failure
build/bin/tessera-shot --state '{"powerMenuOpen":true,"locked":false}' --after-ms 1200 --out modules/power/screens/power-sheet.png
for m in light dark; do
  build/bin/tessera-shot --$m --state '{"powerMenuOpen":true,"locked":false}' --after-ms 1200 --out modules/power/screens/power-sheet-$m.png
  build/bin/tessera-shot --$m --state '{"powerMenuOpen":true,"locked":false}' --script '[{"wait":1000},{"drag":{"from":[52,108],"to":[200,108],"ms":400,"release":false}},{"wait":100}]' --out modules/power/screens/power-sheet-drag-$m.png
done
build/bin/tessera-shot --state '{"powerMenuOpen":true,"locked":false}' --script '[{"wait":1000},{"drag":{"from":[52,108],"to":[200,108],"ms":400,"release":false}},{"wait":100}]' --out modules/power/screens/power-sheet-drag-mid.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
