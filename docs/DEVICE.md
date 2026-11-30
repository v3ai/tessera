# Running Tessera on the Fairphone 4

Status: **not yet run on hardware.** Everything below is the plan plus values
derived from the panel spec; items marked VERIFY must be checked on the phone
and fed back into `modules/core/assets/devices/fairphone-fp4.json`.

## Device facts

| | |
|---|---|
| postmarketOS device | `fairphone-fp4` (SoC SM7225 / Snapdragon 750G, Adreno 619, mainline kernel with msm DRM + freedreno) |
| Panel | 1080 x 2340, ~410 ppi, 60 Hz |
| Shell scale | 2.75 -> 393 x 851 logical points (profile `fairphone-fp4`) |
| Client buffer scale | `wl_output.scale = 3` (clients render 3x, we downsample to 2.75) |
| Buttons | power, volume up, volume down (right side). No home button, no ringer switch |
| Cutout | waterdrop, top centre. Profile estimate: x 172, y 0, 49 x 26 pt - VERIFY |
| Display corners | radius estimate 36 pt - VERIFY |
| Status bar | 44 pt (clears the cutout); home indicator area 21 pt |
| Haptics | vibra motor via feedbackd (`org.sigxcpu.Feedback`) - VERIFY the Haptic interface is present |

## Launch command (what the session runs)

```sh
QT_QPA_PLATFORM=eglfs \
QT_QPA_EGLFS_INTEGRATION=eglfs_kms \
QT_QPA_EGLFS_KMS_ATOMIC=1 \
TESSERA_DEVICE=fairphone-fp4 \
tessera
```

`tessera` itself then sets, unless already set:

- `QT_SCALE_FACTOR=2.75` (from the device profile) and
  `QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough`
- `QT_QPA_EGLFS_HIDECURSOR=1`
- `QT_IM_MODULE=qtvirtualkeyboard` (keyboard runs in-process)
- a Wayland socket `wayland-0` (first free `wayland-N`), exported to apps it launches

Input comes from libinput (eglfs default): touchscreen, `gpio-keys` (power,
volume). Keys arrive as `Qt::Key_PowerOff`/`Key_PowerDown`,
`Key_VolumeUp`, `Key_VolumeDown`; `HardwareKeys` handles all of them.

## Bring-up checklist

1. **Build and install**: `pmbootstrap` with `packaging/pmos/tessera` and
   `packaging/pmos/postmarketos-ui-tessera` copied into your pmaports checkout,
   `pmbootstrap init` with UI `tessera`, `pmbootstrap install`, flash.
   Faster iteration: `pmbootstrap build tessera --src=<this repo>` then
   `pmbootstrap sideload tessera`.
2. **Get a shell over USB** (`ssh user@172.16.42.1`), stop the session
   (`sudo rc-service tinydm stop`), run tessera by hand from a VT with the
   command above and watch the log.
3. **DRM output**: if eglfs picks the wrong connector or mode, write
   `/etc/tessera/kms.json` with `{"device": "/dev/dri/card0", "outputs": [{"name": "DSI-1", "mode": "1080x2340"}]}`
   and set `QT_QPA_EGLFS_KMS_CONFIG=/etc/tessera/kms.json`. VERIFY connector name.
4. **Orientation**: the panel is portrait-native; if the image is rotated set
   `QT_QPA_EGLFS_ROTATION` accordingly. VERIFY.
5. **Touch**: run with `--show-touches` and tap the four corners; touch
   should match. If axes are swapped, fix with a libinput calibration matrix
   udev rule, not in Tessera.
6. **Keys**: `QT_LOGGING_RULES="tessera.keys.debug=true" tessera`, press each
   button; confirm power short press locks, long press (600 ms) opens the
   power sheet, volume shows the HUD.
7. **Cutout and corners**: take a photo/screenshot with
   `tessera --screenshot /tmp/fp4.png` and compare the status bar with the
   physical notch. Adjust `cutout` and `cornerRadius` in the profile.
8. **Refresh / smoothness**: `QSG_INFO=1` prints the renderer; expect
   `opengl` on freedreno. Check `MultiEffect` blur cost in Control Center;
   reduce `Theme.blurMax` if frames drop.
9. **Haptics**: `busctl --user introspect org.sigxcpu.Feedback /org/sigxcpu/Feedback`
   should list `org.sigxcpu.Feedback.Haptic`. If not, Tessera falls back to
   `TriggerFeedback` events (`button-pressed` etc.).
10. **Apps**: launch from the home screen. Apps see `WAYLAND_DISPLAY`,
    `QT_QPA_PLATFORM=wayland`, `GDK_BACKEND=wayland`, `SDL_VIDEODRIVER=wayland`,
    `MOZ_ENABLE_WAYLAND=1`, `XDG_CURRENT_DESKTOP=Tessera`.

## Session permissions

eglfs needs DRM master and read access to `/dev/input/*`. The pmOS UI package
starts Tessera through tinydm as the logged-in user, whose elogind session on
the active VT grants both. When running by hand over SSH, run from the
physical VT (or `sudo -u user` with the user in `video` and `input` groups).

## Known gaps

- No screen blanking / DPMS yet (power module TODO): screen stays on.
- No suspend handling, no lid/proximity sensor handling during calls.
- Rotation follows `Rotation` service only once the services module wires
  iio-sensor-proxy; until then the shell is portrait only.
