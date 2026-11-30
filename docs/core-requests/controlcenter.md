## Timer and flashlight icons in the shared icon themes
- Status: open
- Need: the freedesktop symbolic themes installed on the target have no flashlight or timer glyph.
- Why: Control Center small tiles need them.
- Proposed API: none required; optionally a `Theme.iconSize` or bundled icon set in core.
- Workaround meanwhile: original SVGs in `modules/controlcenter/assets/`, loaded through `Icon { name: ":/qt/modules path" }`.

## Brightness/volume slider drags vs. the close swipe
- Status: open (informational)
- Need: nothing. Slider `DragHandler`s refuse takeover (`grabPermissions` without `ApprovesTakeOverByAnything`), which keeps the panel's swipe-up-to-close from stealing them. If core changes default grab policy, re-run `controlcenter.tst_controlcenter`.

## Write access to Network.vpnActive (or a connect/disconnect API)
- Status: open
- Need: the VPN cell in the expanded connectivity module is display-only; it cannot connect or disconnect.
- Why: iOS lets the user toggle VPN from Control Center.
- Proposed API: `Network.setVpnActive(bool)` (or make `vpnActive` writable) backed by NetworkManager's active VPN connection, degrading to a no-op when no VPN profile exists.
- Workaround meanwhile: the cell shows state only and is dimmed.

## Core status (core/requests wave)

- Timer and flashlight icons: **declined (no core change).** The module-local SVGs are the intended solution.
- Slider drags vs. close swipe: **informational.** Core did not change the default grab policy.
- Network.vpnActive write access: **declined for core.** Belongs to the services-connectivity owner (`modules/services`).
