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
| Client buffer scale | `wl_output.scale = 3` (clients render 3x, we downsample to 2.75). App windows are configured in surface units: 393 x 807 pt * 2.75 / 3 = **360 x 740** (fullscreen 360 x 780), so their 1080 px wide buffers map 1:1 to the panel (ctest `shell.nested_client_hidpi`) |
| Buttons | power, volume up, volume down (right side). No home button, no ringer switch |
| Cutout | waterdrop, top centre. Profile estimate: x 172, y 0, 49 x 26 pt - VERIFY |
| Display corners | radius estimate 36 pt - VERIFY |
| Status bar | 44 pt (clears the cutout); home indicator area 21 pt. Its content is centred at `statusBarContentY` (default: one point below the middle, 23 pt); set that key in the profile if the clock and status glyphs sit too high or low next to the real cutout |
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
- a Wayland socket `wayland-0` (first free `wayland-N`; stale sockets of a
  crashed run are reused, as libwayland does), exported to apps it launches
- with `TESSERA_SESSION=1` (set by `tessera-session`) or on eglfs/linuxfb
  without `--mock`: `UpdateActivationEnvironment` on the session bus
  (`WAYLAND_DISPLAY`, `QT_QPA_PLATFORM=wayland`, `GDK_BACKEND=wayland`,
  `XDG_CURRENT_DESKTOP=Tessera`, `XDG_SESSION_TYPE=wayland`; also systemd
  `SetEnvironment` when a user manager exists), and a logind
  `handle-power-key:handle-suspend-key` block inhibitor held for the whole run

`tessera-session` passes the eglfs variables to tessera only (via `env`), so
the session dbus-daemon and D-Bus-activated apps never inherit
`QT_QPA_PLATFORM=eglfs`. It also creates `XDG_RUNTIME_DIR` if it is missing.

Input comes from libinput (eglfs default): touchscreen, `gpio-keys` (power,
volume). Keys arrive as `Qt::Key_PowerOff`/`Key_PowerDown`,
`Key_VolumeUp`, `Key_VolumeDown`; `HardwareKeys` handles all of them.

## Bring-up checklist

1. **Build and install**: `pmbootstrap` with `packaging/pmos/tessera` and
   `packaging/pmos/postmarketos-ui-tessera` copied into your pmaports checkout,
   `packaging/pmos/build-local.sh`, then `pmbootstrap install --add postmarketos-ui-tessera`; see docs/INSTALL-FP4.md.
   Faster iteration: `pmbootstrap build tessera --src=<this repo>` then
   `pmbootstrap sideload tessera`.
2. **Get a shell over USB** (`ssh user@172.16.42.1`), stop the session
   (`sudo systemctl stop tinydm`), run tessera by hand from a VT with the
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
   **Power key vs logind (VERIFY first, before pressing power):** the log must
   say `logind power key handling inhibited`. Check
   `systemd-inhibit --list` / `elogind-inhibit --list` shows Tessera
   `handle-power-key` `block`, and look at `HandlePowerKey=` in
   `/etc/elogind/logind.conf` (and `logind.conf.d/`). If the inhibitor failed
   (polkit) and HandlePowerKey is `poweroff`/`suspend`, set it to `ignore` in
   the UI package until fixed.
7. **Cutout and corners**: take a photo/screenshot with
   `tessera --screenshot /tmp/fp4.png` and compare the status bar with the
   physical notch. Adjust `cutout` and `cornerRadius` in the profile.
8. **Refresh / smoothness**: the log line `tessera: renderer: ...` names the GPU (expect
   `FD619`/freedreno, a threaded render loop = "default" on eglfs, swap interval 1); a warning
   follows when a CPU rasteriser (llvmpipe) draws the session. `QSG_INFO=1` prints more; expect
   `opengl` on freedreno. Qt keeps its pipeline cache in `~/.cache/tessera/` and Mesa its
   shader cache in `~/.cache/mesa_shader_cache`, so shaders compile on the first boot only. Check `MultiEffect` blur cost in Control Center;
   reduce `Theme.blurMax` if frames drop.
9. **Haptics**: `busctl --user introspect org.sigxcpu.Feedback /org/sigxcpu/Feedback`
   should list `org.sigxcpu.Feedback.Haptic`. If not, Tessera falls back to
   `TriggerFeedback` events (`button-pressed` etc.).
10. **Apps**: launch from the home screen. Apps see `WAYLAND_DISPLAY`,
    `QT_QPA_PLATFORM=wayland`, `GDK_BACKEND=wayland`, `SDL_VIDEODRIVER=wayland`,
    `MOZ_ENABLE_WAYLAND=1`, `XDG_CURRENT_DESKTOP=Tessera`. Also start one app
    through D-Bus activation (e.g. `gdbus call --session --dest org.gnome.Calculator ...`
    or a portal file chooser) and confirm it opens inside Tessera, not on a
    blank VT. Check a GL client (EGL buffer sharing, untested headless) and
    `--fullscreen` video.
11. **Text input**: focus a text field in a GTK and a Qt app; the on-screen
    keyboard must come up and type into the app (unproven: see the keyboard
    module README).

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

## Auto profile (any other phone)

Profile selection (`--device`, `TESSERA_DEVICE`, `/etc/tessera/device`, else the pmOS deviceinfo codename):

- a bundled or `/etc/tessera/devices/<name>.json` profile is used verbatim (`fairphone-fp4` is exactly the
  numbers above);
- `auto`, `generic-phone` (an alias, there is no JSON for it), no name at all on a device session, or a name
  with no profile (a warning is logged) derives the profile from the panel. The old behaviour, silently
  using Fairphone 4 geometry for any unknown phone, is gone.

Derivation (`Session::deriveAutoProfile`, pure, unit-tested in `tst_shellcore`):

1. Panel pixels and DPI: before the application exists (eglfs, where `QT_SCALE_FACTOR` must be set early) from
   the connected DSI/eDP/LVDS connector in `/sys/class/drm` (first mode, EDID size); with a `QScreen` (nested
   runs) from the primary screen; otherwise 1080x2340 with unknown DPI. Always turned portrait.
2. `scale = dpi / 160` rounded to 0.25, clamped to 1..4, accepted only if the logical width lands in
   360..430 pt; otherwise (DPI unknown, tablet) `scale = width_px / 393` rounded to 0.25, clamped to 1..4.
   Examples: 1080x2340 @ 410 dpi -> 2.75 (393x851), 720x1440 @ 300 -> 2.0 (360x720), 1080x2400 -> 2.75
   (393x873), a 1600x2560 tablet -> 4.0 (400x640, phone UI).
3. Logical size = px / scale; no cutout, corner radius 0, status bar 44 pt, home indicator 21 pt.
4. `outputScale = ceil(scale)`: clients render at that integer `wl_output.scale` and are downsampled
   (`Compositor.qml`: `scaleFactor = ceil(devicePixelRatio)`, with a small epsilon so 2.0000001 stays 2).
   Same rule for the JSON profiles (FP4: 2.75 -> 3).

One line is logged at startup: `tessera: device profile auto (drm panel): 1080x2340 px at 410 dpi -> scale 2.75
(width) -> 393x851 pt, output scale 3`. Add a JSON profile (below) once the real corner radius and cutout are
known; it overrides auto.

## Porting to another phone

Add a device JSON: copy `modules/core/assets/devices/fairphone-fp4.json` to `<codename>.json` (the pmOS
`deviceinfo_codename`, or install it as `/etc/tessera/devices/<name>.json` for local tweaks), set `name`,
`physicalWidth/Height`, `scale`, `logicalWidth/Height` (px / scale), `outputScale` (ceil of scale),
`cornerRadius`, `cutout`, `statusBarHeight`, `volumeKeys*`, then select it with `--device <name>` or
`/etc/tessera/device`. Check it with `tessera-shot --device <name>`.

Hardware assumptions still tuned to the Fairphone 4 (not changed by the auto profile; VERIFY each on a new phone):

- Display power (DPMS): `modules/power/src/powercontroller.cpp` uses the first `/sys/class/backlight/*` and
  blanks through `fb0`.
- Face unlock (faced): `modules/services/faced/model_opencv.cpp` (~line 61) assumes the big cores for inference.
- Front camera: `camera_libcamera.cpp` (~line 114) guesses the `imx576` sensor as the front camera.
- Haptics: effect strengths/durations are tuned to the FP4 vibra motor.
- KMS output: the connector/mode comes from `/etc/tessera/kms.json` (`QT_QPA_EGLFS_KMS_CONFIG`); a phone whose
  panel needs a rotation or a specific connector needs its own file.
- Cutout, corner radius and volume-key position are estimates in every profile (VERIFY values).
