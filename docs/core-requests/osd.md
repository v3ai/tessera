## Device profile: volume key side
- Status: open
- Need: optional `volumeKeysSide` ("left" | "right", default right) in `assets/devices/*.json`, exposed via `Session.device`
- Why: the HUD pill sits next to the physical volume keys; Osd already reads it and falls back to "right" (FP4)
- Proposed API: `"volumeKeysSide": "right"` in fairphone-fp4.json
- Workaround meanwhile: Osd defaults to right when the field is missing

## Core status (core/requests wave)

- Device profile volume key side: **done.** `"volumeKeysSide": "right"` added to `fairphone-fp4.json`; `Session.device.volumeKeysSide` is read by Osd unchanged. Other profiles may omit it (default right).

## Device profile: volume key centre (spec overlays 7.2, task C-2)
- Status: open
- Need: optional `volumeKeysCenterY` (points from the top of the screen) in `assets/devices/*.json`,
  exposed via `Session.device`. FP4 estimate: 235.
- Why: the HUD capsule is vertically centred on the volume key pair.
- Workaround meanwhile: Osd reads `Session.device.volumeKeysCenterY` and falls back to 0.35 x screen height.

## Hardware brightness keys (spec overlays 7.1)
- Status: open
- Need: `HardwareKeys` maps `Qt::Key_MonBrightnessUp/Down` (and optionally dev keys, e.g. F5/F6) to
  `keyEvent("brightnessUp"|"brightnessDown", pressed)` (auto-repeat as for volume).
- Why: the brightness HUD must appear only for brightness keys, never for programmatic changes.
- Workaround meanwhile: Osd handles `keyEvent` with those names already and, until core maps them,
  catches the keys with application `Shortcut`s ("Monitor Brightness Up/Down"); once HardwareKeys
  consumes them the shortcuts simply stop firing (no double step).

## Spring tokens (spec overlays 2.1, task C-2)
- Status: open
- Need: `Motion.ccPress` {0.25, 0.75} and `Motion.sliderRelease` {0.30, 0.60}.
- Workaround meanwhile: local `pressPreset` / `releasePreset` in `OsdPill.qml`.
