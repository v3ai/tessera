## Timer and flashlight icons in the shared icon themes
- Status: open
- Need: the freedesktop symbolic themes installed on the target have no flashlight or timer glyph.
- Why: Control Center small tiles need them.
- Proposed API: none required; optionally a `Theme.iconSize` or bundled icon set in core.
- Workaround meanwhile: original SVGs in `modules/controlcenter/assets/`, loaded through `Icon { name: ":/qt/modules path" }`.

## Brightness/volume slider drags vs. the close swipe
- Status: open (informational)
- Need: nothing. Slider `DragHandler`s refuse takeover (`grabPermissions` without `ApprovesTakeOverByAnything`), which keeps the panel's swipe-up-to-close from stealing them. If core changes default grab policy, re-run `controlcenter.tst_controlcenter`.
