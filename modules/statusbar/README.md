# Tessera.StatusBar (statusbar)

Clock, connectivity, battery; respects the cutout; hidden while Control Center is open.

Status: implemented. Every glyph is own-drawn (signal, wifi, battery, DND, rotation lock, alarm, location, airplane): no icon-theme dependency. Indicators, privacy dots and the call pill spring in and out (scale + fade, the row reflows), cutout-aware layout, call pill, privacy dots, indicators, Control Center fade.

## Owner scope

The agent owning this module may edit only:

- `modules/statusbar/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/statusbar.md` (requests for changes in core, the shell or other modules)

Shell slot: `statusbar` (z 60).

## Public QML API (`import Tessera.StatusBar`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **StatusBar**
  - `foreground: color` - icon/text color (default Theme.onWallpaper)
  - `backdropLuminance: real` (0..1) - bind to the surface behind the bar; `lightBackdrop` follows it (> 0.6) unless set explicitly
  - `lightBackdrop: bool` - content turns dark (cross-faded) for a light surface behind the bar
  - `tapped()` - signal: the bar was tapped (shell implements scroll-to-top); not emitted while the bar is hidden
  - `callPillTapped()` - signal: the call pill was tapped; light haptic. The bar also acts on it by itself
    (`returnToCall()`): while the shell's in-call screen is parked (`Telephony.callScreenParked`, set by the
    minimise button of the in-call screen) it launches the first installed app of `callApps`
    (`org.tessera.Phone`, the mock install's phone), which shows the call from the modem; without one it un-parks the shell's own screen
  - `callApps: var` - app ids tried by the pill, in order
  - `telephonyAvailable`, `simPresent: bool` - bindings to Telephony, overridable by tests/previews
  - `cameraActive`, `microphoneActive`, `alarmSet`, `locationActive: bool` - privacy dots / indicators with no service yet (core-request)
  - child objectNames: `statusBar`, `clock`, `batteryPercent`, `batteryGlyph`, `batteryFill`, `batteryBolt`, `signalBars`, `wifiGlyph`, `technology`, `callPill`, `privacyDots`, `dndIndicator`, `rotationLockIndicator`, `alarmIndicator`, `locationIndicator`, `airplaneIndicator`, `leftZone`, `rightZone`
  - also `BatteryGlyph`, `SignalBars`, `WifiGlyph` (reusable glyphs)

## ShellState

Reads: ccOpen, ccProgress, locked, appVisible, appFullscreen, darkMode, foregroundAppId, editMode (the bar fades out while the
Home Screen is in edit mode: its "+" and "Done" take the band); Services: Battery, Network, Telephony, Bluetooth, Audio

Writes: - (read only)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Left: clock; right: cellular bars, wifi, battery glyph + percent; nothing under the cutout (Theme.cutout)
- Foreground: light content by default; `lightBackdrop` flips it dark. The shell sets it from the backdrop's luminance, and over an app at rest from the app's style (Kit apps report one, other clients: their sampled top colour). There is no black band behind apps any more
- Hidden while `appFullscreen` (test it)
- Screens: `statusbar-home.png`, `statusbar-app-light.png`, `statusbar-lowbattery.png` (+ `-app-dark`, `-charging-dark`, `-app-other-client`)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L statusbar` passes with no QML warnings
- Existing tests in `modules/statusbar/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/statusbar/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Battery glyph with fill level, charging bolt, low-power yellow, low-battery red
- [x] Cellular signal bars + technology label
- [x] Wifi strength arcs
- [x] Item set per overlays spec 3.2: left ear = clock + one mode glyph (DND moon wins over the location arrow);
      right ear = privacy dot (green camera wins over orange microphone), cellular bars (airplane glyph replaces them,
      "No SIM" without a SIM), technology label only without Wi-Fi and with mobile data on, Wi-Fi only when connected,
      battery with the percentage inside the body (knocked out of the fill; `showBatteryPercent`, default on) and the
      charging bolt left of it. Rotation lock and alarm are not on the bar (Control Center status row).
- [x] Overflow: technology label drops first, then the privacy dot moves to the left ear, then Wi-Fi draws two arcs;
      battery and cellular never drop (`dropTechnology`, `privacyInLeftEar`, `wifiTwoArcs`)
- [x] Content centred at `Theme.statusBarContentY` (23 on a 44 pt bar; a device profile may set
      `statusBarContentY`), 7 pt gaps, 20 pt minimum edge inset, more where the display's rounded corner
      (`Theme.displayCornerRadius`) still curves at the height of the content (`sideInset`, `cornerInset()`)
- [x] Every glyph is drawn inside its item (`WifiGlyph.inkRect`: the outer Wi-Fi arc used to be cut flat at the top)
- [x] Locked or cover sheet open: the left ear shows the carrier (`carrierLabel`: operator, "Mobile", "No SIM",
      or the Wi-Fi network without telephony) instead of the time; a call keeps its pill (lockscreen SB-1)
- [x] Fixed styles (foundations F-21): clock, call text, technology and "No SIM" ignore the text size setting;
      the clock and battery number use tabular figures
- [x] Tap status bar -> `tapped()` signal (the shell/app protocol for scroll-to-top is a core-request)
- [x] Call pill: a green capsule behind the clock (springs in, never pushes it), alternating every 4 s between the call
      duration and the clock ("Calling" while dialing, "On hold"), tappable
- [x] Charging bolt scales in; battery percentage toggle property (`showBatteryPercent`; settings key is a core-request)
- [x] Fade out as CC is pulled

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L statusbar --output-on-failure
build/bin/tessera-shot --out modules/statusbar/screens/statusbar-home.png
build/bin/tessera-shot --windows notes --out modules/statusbar/screens/statusbar-app-light.png
build/bin/tessera-shot --set '{"Battery":{"level":0.08}}' --out modules/statusbar/screens/statusbar-lowbattery.png
build/bin/tessera-shot --dark --windows notes --out modules/statusbar/screens/statusbar-app-dark.png
build/bin/tessera-shot --windows maps --out modules/statusbar/screens/statusbar-app-other-client.png
build/bin/tessera-shot --script '[{"js":"Telephony.dial(\"5550100\"); Telephony.simulateRemoteAnswer(); Telephony.advanceClock(65000); Telephony.parkCallScreen()"},{"wait":900}]' --out modules/statusbar/screens/statusbar-call.png
build/bin/tessera-shot --state '{"doNotDisturb":true}' --set '{"Network":{"wifiConnected":false},"Battery":{"charging":true,"level":0.55}}' --out modules/statusbar/screens/statusbar-indicators-light.png
build/bin/tessera-shot --dark --state '{"doNotDisturb":true}' --set '{"Network":{"wifiConnected":false},"Battery":{"charging":true,"level":0.55}}' --out modules/statusbar/screens/statusbar-indicators-dark.png
build/bin/tessera-shot --dark --windows notes --set '{"Battery":{"charging":true,"level":0.35}}' --out modules/statusbar/screens/statusbar-charging-dark.png
build/bin/tessera-shot --state '{"locked":true}' --after-ms 800 --out modules/statusbar/screens/statusbar-locked.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```

## Battery colour precedence

`BatteryGlyph.fillColor`: charging (green) > low-power mode (yellow) > level <= 20% (red) > `color`.
Charging wins over red on purpose: a low battery that is charging is no longer a warning. Covered by `test_batteryPrecedence`.

## Adaptive foreground

The shell sets `backdropLuminance` (or `lightBackdrop`) from the surface behind the bar; the content colour cross-fades.
Today nothing in `shell/Main.qml` writes it (it is not statusbar-owned): the exact bindings are filed in
`docs/core-requests/statusbar.md`. The same applies to `cameraActive`, `microphoneActive`, `alarmSet`, `locationActive`.
