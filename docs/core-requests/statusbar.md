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
