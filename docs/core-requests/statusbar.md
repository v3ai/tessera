# statusbar core requests

1. Privacy sensors: a service reporting camera / microphone use (e.g. `Privacy.cameraActive`,
   `Privacy.microphoneActive`). StatusBar exposes `cameraActive` / `microphoneActive`
   properties (green / orange dots next to the cutout) that the shell can bind meanwhile.
2. Alarm and location state: `Clock.nextAlarm` (or an Alarm service) and a `Location.active`
   flag for the `alarmSet` / `locationActive` indicators.
3. Optional: `ShellState.statusBarLight` (or per-window luminance) so the shell can tell the bar
   when an edge-to-edge surface with a light backdrop is behind it; today StatusBar has
   `lightBackdrop` for that.
4. Tap on the status bar -> scroll-to-top needs a client protocol; not started.

## Shell integration (needed, shell/Main.qml owner)

Nothing in `shell/` currently writes the StatusBar inputs, so adaptive colour, privacy dots, alarm/location
indicators and the two new signals are unreachable until the shell wires them. Proposed:

```qml
ShellSlot { name: "statusbar"; z: 60; sourceComponent: Component { StatusBar {
    backdropLuminance: surfaceBehindBarLuminance     // luminance (0..1) of the surface behind the bar,
                                                     // e.g. a light sheet / edge-to-edge light app => ~1
    onTapped: ShellState.scrollToTopRequested()      // or the client protocol (item 4)
    onCallPillTapped: { /* show CallOverlay / in-call screen */ }
} } }
```

6. `ShellState.statusBarLuminance` (real 0..1, written by the shell from the topmost surface) so StatusBar can
   bind itself; until then the shell sets `backdropLuminance` on the slot item.
7. Call return: CallOverlay should expose a way to be re-presented while a call is active
   (e.g. `CallOverlay.present()`), used from `onCallPillTapped`.
8. Mock telephony cannot simulate a missing SIM (`simulateSim` only sets the lock state); a
   `simulateSimPresent(bool)` would let statusbar test the "No SIM" path through the service.

## Core status (core/requests wave)

- 1. Privacy sensors, 2. alarm and location state: **declined for core** (services).
- 3 / 6. `ShellState.statusBarLuminance` / per-window luminance: **deferred** with the content-aware indicator work (appswitcher.md).
- 4. Tap to scroll to top: **deferred** (client protocol).
- Shell integration: the `call` slot is mounted (services.md). Wiring `backdropLuminance` and `onTapped` is deferred.
- 7. `CallOverlay.present()`: **declined for core** (services).
- 8. `simulateSimPresent(bool)`: **already done** by the integration pass.

## Battery percentage setting (overlays SB-1)
- Status: open
- Need: a `LiveSettings.batteryPercentage` (bool, default true) written by Settings > Battery.
- Why: the percentage is drawn inside the battery body only when the setting is on (spec 3.3).
- Workaround meanwhile: `StatusBar.showBatteryPercent` (default true) for the shell to bind.

## Scroll to top (motion S1, needs core C4)
- Status: open
- Need: `AppWindowModel.requestScrollToTop()` (core C4) so a tap on the bar reaches the foreground app.
- Why: motion spec S1; the bar already emits `tapped()` (excluding the call pill).
- Workaround meanwhile: none in the bar; the shell may connect `tapped()` once C4 lands.

## Text size in tessera-shot (F-21 screenshot)
- Status: open
- Need: a way to set `LiveSettings.textSize` from `tessera-shot --set` (it is read-only from shell.conf).
- Why: foundations F-21 asks for `statusbar-ax.png` at the largest text size; the behaviour is covered by
  `test_clockIsTabularAndIgnoresTextSize` meanwhile.
