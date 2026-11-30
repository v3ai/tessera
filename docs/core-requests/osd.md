## Device profile: volume key side
- Status: open
- Need: optional `volumeKeysSide` ("left" | "right", default right) in `assets/devices/*.json`, exposed via `Session.device`
- Why: the HUD pill sits next to the physical volume keys; Osd already reads it and falls back to "right" (FP4)
- Proposed API: `"volumeKeysSide": "right"` in fairphone-fp4.json
- Workaround meanwhile: Osd defaults to right when the field is missing

## Core status (core/requests wave)

- Device profile volume key side: **done.** `"volumeKeysSide": "right"` added to `fairphone-fp4.json`; `Session.device.volumeKeysSide` is read by Osd unchanged. Other profiles may omit it (default right).
