# Devices: profiles, capabilities, performance tiers

One codebase runs on every supported phone. What differs between phones lives in **data** (a device
profile, below) and in **runtime probes** (`DeviceCapabilities`), never in `if (device == "...")` code;
ctest `legal.device_literals` keeps it that way. The Fairphone 4 bring-up notes follow in
"Fairphone 4" further down; they double as the template for any new phone.

## Profile selection

`Session` picks one profile at startup, first match wins:

1. `--device <name|path.json>` or `TESSERA_DEVICE` (`session.conf` can set it);
2. `/etc/tessera/device` (one word, an administrator's choice);
3. the postmarketOS codename (`deviceinfo_codename` in `/usr/share/deviceinfo/deviceinfo`, else
   `/etc/deviceinfo`), when a profile of that name exists;
4. the device-tree board: the strings of `/proc/device-tree/compatible` (most specific first) are matched
   against each profile's optional `compatible` list. This is how the generic SoC images (one image for
   many phones, e.g. qcom-msm8916) find the right profile;
5. nothing named: on the phone (eglfs/linuxfb, `TESSERA_SESSION=1`) the profile is derived from the
   panel ("auto", below); in mock runs, tests and screenshots it is `reference`, the 393 x 851 pt design
   canvas (`modules/core/assets/devices/reference.json`). Mock runs never look at the host, so tests are
   the same on every machine.

Profiles are looked up in `/etc/tessera/devices/<name>.json` (local tweaks) before the bundled
`modules/core/assets/devices/<name>.json`. `Session.profileSource` says which rule applied ("env",
"file", "deviceinfo", "compatible", "default"); the startup log names the profile. Functions:
`Session::systemDeviceName`, `codenameFromDeviceinfo`, `profileForCompatible` (unit-tested in
`core.tst_device`).

## Profile schema

A profile is a JSON object. **Every field is optional**: what a profile omits is filled in from the
auto-derived values for the probed panel (`Session::mergeProfile`; the profile wins for every key it has).
A profile that only knows the corner radius and the cutout is a valid profile.

| Field | Type | Default (auto) | Meaning |
|-------|------|----------------|---------|
| `name` | string | file name | profile id, normally the pmOS codename |
| `displayName` | string | `name` | product name; Settings > About shows it as the model (`TESSERA_DEVICE_MODEL`) |
| `compatible` | string[] | none | device-tree compatible strings that select this profile (rule 4) |
| `physicalWidth`, `physicalHeight` | px | probed panel | panel size, portrait |
| `dpi` | number | EDID | physical density; only used to derive `scale` |
| `scale` | number | `dpi / 160` or `width / 393`, step 0.25 | shell scale (`QT_SCALE_FACTOR`) |
| `logicalWidth`, `logicalHeight` | pt | px / scale | the canvas the shell lays out |
| `outputScale` | int | ceil(scale) | `wl_output.scale` clients render at |
| `cornerRadius` | pt | 0 | display corner radius |
| `cutout` | `{shape, x, y, width, height}` (pt) | `{shape: "none"}` | camera cutout; shape `none`, `waterdrop`, `notch`, `punchhole` |
| `hasCutout` | bool | from `cutout` | override for the capability (a cutout too small to matter) |
| `statusBarHeight` | pt | 44 | status bar (should clear the cutout) |
| `statusBarContentY` | pt | `statusBarHeight / 2 + 1` | vertical centre of the clock/glyphs |
| `homeIndicatorHeight` | pt | 21 | home indicator strip |
| `volumeKeysSide` | `left` / `right` | `right` | where the volume HUD appears |
| `volumeKeysCenterY` | pt | 35 % of the height | centre of the volume rocker |
| `tier` | `full` / `lite` / `minimal` | the tier rule | pins the performance tier (below) |
| `capabilities` | object | probed | overrides of capability keys: `camera`, `modem`, `haptics`, `ambientLight`, `proximity`, `accelerometer`, `cutout` (bool), `gpu` (renderer string), `gpuClass`, `ramMb`, `bigCores` (`"6-7"`) |
| `notes` | string | | free text: what is estimated, what was verified |

Example of a partial profile for a phone whose panel probes fine:

```json
{ "name": "vendor-board", "displayName": "Vendor Phone", "compatible": ["vendor,board"],
  "cornerRadius": 30, "cutout": { "shape": "punchhole", "x": 180, "y": 10, "width": 24, "height": 24 },
  "capabilities": { "proximity": false } }
```

## Capabilities

`DeviceCapabilities` (core, QML singleton) knows what the phone has. It is created before the QML engine
and probes once:

| Property | Probe | When |
|----------|-------|------|
| `gpuRenderer`, `gpuDriver`, `gpuClass` | the platform driver a GPU is bound to (`/sys/bus/platform/drivers/{adreno,panfrost,panthor,lima,etnaviv-gpu,v3d,vc4_v3d,powervr}`, refined by the device's DT compatible); replaced by `GL_RENDERER` once the scene graph has a context (shell `main.cpp`) | startup, then first frame |
| `softwareRendering` | `gpuClass == "software"` (llvmpipe, softpipe, `QT_QUICK_BACKEND=software`, `LIBGL_ALWAYS_SOFTWARE`) | same |
| `memoryMb` | `MemTotal` in `/proc/meminfo` | startup |
| `cpuCount`, `bigCores` | cpufreq policies: clusters faster than the slowest one (`CpuTopology`, also used by tessera-faced to pin inference) | startup |
| `hasHaptics` | an input device with force feedback, or a legacy `vibrator` class device | startup |
| `hasCamera` | a V4L2 (sub)device named like an image sensor, or a UVC camera | worker thread |
| `hasAmbientLight`, `hasProximity`, `hasAccelerometer` | IIO channels (`in_illuminance*`, `in_proximity*`, `in_accel*`), what iio-sensor-proxy reads | worker thread |
| `hasModem` | ModemManager lists a modem (re-asked when MM appears or adds one; qcom modems come up seconds after boot) | D-Bus, async |
| `hasCutout` | the profile's cutout geometry | profile |

Until a slow probe answers (`probed` false) its flag reads true, so nothing is hidden by mistake during
boot. Each value has three layers, first wins: `TESSERA_FAKE_CAPS` (env), the profile (`tier`,
`hasCutout`, `capabilities`), the probe. Under `TESSERA_MOCK` nothing is probed: the probe layer is a
capable phone (high GPU, 6 GiB, every sensor), so tests are deterministic; `TESSERA_FAKE_CAPS` still
applies on top.

```sh
TESSERA_FAKE_CAPS="tier=minimal"                            # force a tier
TESSERA_FAKE_CAPS="gpu=Mali-400 MP,ramMb=1024,camera=0"     # pretend to be another phone
TESSERA_FAKE_CAPS="gpu=llvmpipe (LLVM 17.0.6, 256 bits),bigCores=4,6-7"   # commas inside a value are fine
```

Apps learn the result from their launch environment (`AppModel::childEnvironment`, and the D-Bus
activation environment): `TESSERA_TIER`, `TESSERA_CAPS=tier=..,camera=1,modem=0,...` and
`TESSERA_DEVICE_MODEL`. Tessera.Kit's `KitDevice` singleton reads them (`hasCamera`, `hasModem`, ...;
present when unknown).

### Missing hardware

What the shell and the apps do when a capability is absent:

| Missing | Behaviour |
|---------|-----------|
| camera | lock screen hides its camera button; Camera app says "Not available on this phone"; Settings > Face Unlock explains that the phone has no camera |
| modem | Settings hides Mobile Data (unless ModemManager has one after all); Phone keypad says "Calls are not available on this phone" |
| haptics | Settings > Sounds & Haptics hides the haptics switches and says the phone has no vibration motor |
| accelerometer | no wallpaper parallax (Settings > Display shows the switch off and disabled); Control Center hides the rotation lock; `Rotation` is unavailable and the shell stays portrait without waiting for sensor data |
| ambient light sensor | Control Center hides the auto-brightness toggle; `Display.autoBrightness` cannot be turned on, brightness stays manual |
| proximity sensor | `Display` never claims or simulates one: the panel is not blanked at the ear during calls (the phone app does not use the sensor itself) |
| flashlight LED (`Flashlight.available` false) | lock screen hides its flashlight button; the Control Center tile is dimmed and says "Not available on this phone" to assistive technology |
| GPU (software rendering) | tier `minimal` (no blur, no translucency, reduced motion) and a warning in the log |

The three sensor rows follow `DeviceCapabilities` (probe, profile `capabilities`, `TESSERA_FAKE_CAPS`) as well as what
iio-sensor-proxy reports, so a profile can switch a misreporting sensor off.

Tests of absent hardware: a QML test file whose first lines contain `// TESSERA_FAKE_CAPS: accelerometer=0,camera=0`
runs under that environment (`cmake/Tessera.cmake`); see `modules/services/tests/tst_nohardware.qml`.

### Reporting a phone

Settings > General > About > Device shows the profile id (and which rule selected it), the tier and why, GPU, RAM, big
cores and which sensors were found; "Copy Device Report" puts the same facts, the Vera version, OS and kernel on the
clipboard as plain text (no serial number or IMEI). The shell passes the facts to apps as `TESSERA_DEVICE_INFO` (JSON);
`KitDevice.report()` formats them. The GitHub issue form `.github/ISSUE_TEMPLATE/device-report.yml` asks for that report;
its device dropdown is generated from `devices.yaml` by `scripts/devices-issue-template.py` (ctest
`devices.issue_template_in_sync`).

### Tier switches in Settings

The tier-driven keys have switches that show the tier's default until the user chooses: `display.parallax`
(Display & Brightness > Wallpaper Parallax), `apps.prewarm` (Battery > Keep Apps Ready), `face.prewarm` (Face & Passcode >
Keep Face Unlock Ready).

## Performance tiers

`DeviceCapabilities.tier` is `full`, `lite` or `minimal`.

### Tier rule

`DeviceCapabilities::tierFor(gpuClass, memoryMb)`, unless `TESSERA_FAKE_CAPS` or the profile sets `tier`:

1. software rendering, or a `low` GPU -> **minimal**
2. less than 1.5 GiB of RAM -> **minimal**
3. a `high` GPU with at least 3.5 GiB (a "4 GB" phone) -> **full**
4. everything else -> **lite**

GPU classes (`gpuClassFor`, from the renderer string):

| Class | GPUs |
|-------|------|
| high | Adreno 6xx and newer, Mali Valhall (G57, G68, G77, G78, G610, G710 ...), desktop GPUs |
| mid | Adreno 4xx/5xx, Mali Bifrost (G31, G51, G52, G72, G76), Mali-T7xx/T8xx, Vivante GC7000, V3D, virgl |
| low | Adreno 2xx/3xx, Mali-T6xx, Mali-400/450 (lima), older Vivante, VC4, PowerVR, Tegra |
| software | llvmpipe, softpipe, swrast, lavapipe |
| unknown | anything else (treated like mid) |

Examples (`core.tst_device` tierRule): FD618 / "Adreno (TM) 618" with 6 GB -> full; Mali-G52 -> lite;
Vivante GC7000 -> lite; Mali-400 MP -> minimal; llvmpipe -> minimal. The Fairphone 4 profile pins `full`.

### What a tier changes

A tier sets **defaults** of existing settings, nothing else (`modules/core/assets/tiers.json`, one table
for the shell and the apps). `SettingsStore` answers a settings.json key nobody stored with the tier's
value (`setDefaults`), `ShellState` does the same for shell.conf keys (`setTierDefaults`, never written to
the file), Kit's `KitSettings` and the Settings app's `PrefsStore` read the same table for `TESSERA_TIER`.
A value the user set always wins; removing it brings the tier's default back.

| Key | full | lite | minimal |
|-----|------|------|---------|
| `display.blurQuality` | efficient | efficient | efficient |
| `accessibility.reduceTransparency` | off | off | **on** (no blur, opaque materials) |
| `reduceMotion` (shell.conf) | off | off | **on** |
| `display.parallax` | on | off | off |
| `apps.prewarm` (idle tessera-apphost, background apps) | on | on | off |
| `face.prewarm` (face engine prepared at lock) | on | off | off |
| `voice.wakeWord` | on | off | off |

`full` is exactly what every setting defaulted to before tiers existed, so phones that land in `full` (the
Fairphone 4) behave as before. Live: a tier change (e.g. the real `GL_RENDERER` turns out to be llvmpipe)
updates the defaults at once.

## Device lint

`scripts/check-device-literals.sh` (ctest `legal.device_literals`) counts phone names, pmOS codenames, SoC
names, GPU models and drivers, camera sensor part numbers and the reference panel's numbers (2340, 2.75) in
the code of `modules/`, `shell/`, `apps/` and `tools/` (comments, tests, screenshot scenes and the profiles
are exempt, as is the GPU classifier in `devicecapabilities.cpp`). Like the JS ratchet a file's count may
only go down (`scripts/device-literals-baseline.txt`; `--update` lowers it, `--list` shows the matches).
A new device difference goes into a profile field or a probe, never into a literal.

## Smoke test at other screen sizes

ctest `shell.profile_*` loads the whole shell (`shell/tests/profiles/tst_profilesmoke.qml`) at synthetic
profiles: 720x1440 @2 (360 x 720 pt), 480x854 @1.5 (320 x 569 pt, also at the minimal tier) and
1080x2340 @2.75 with a punch hole. It fails on any QML warning and on any visible text or image of the home
screen, lock screen, status bar or Control Center that sticks out of the screen. Add a profile JSON there
and a line in `shell/CMakeLists.txt` to cover another size.

## Fairphone 4

Status: **not yet run on hardware.** Everything below is the plan plus values
derived from the panel spec; items marked VERIFY must be checked on the phone
and fed back into `modules/core/assets/devices/fairphone-fp4.json`.

### Device facts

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

### Launch command (what the session runs)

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

### Bring-up checklist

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

### Session permissions

eglfs needs DRM master and read access to `/dev/input/*`. The pmOS UI package
starts Tessera through tinydm as the logged-in user, whose elogind session on
the active VT grants both. When running by hand over SSH, run from the
physical VT (or `sudo -u user` with the user in `video` and `input` groups).

### Known gaps

- No screen blanking / DPMS yet (power module TODO): screen stays on.
- No suspend handling, no lid/proximity sensor handling during calls.
- Rotation follows `Rotation` service only once the services module wires
  iio-sensor-proxy; until then the shell is portrait only.

## Auto profile (any phone without a profile)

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
(width) -> 393x851 pt, output scale 3`. The same derivation fills the gaps of a partial profile.

## Porting to another phone

1. Boot it with no profile: the auto profile and the probes already give a working shell. Check the log
   lines `tessera: device profile ...` and `tessera: device capabilities: ...` (tier, GPU, RAM, big cores,
   then the hardware flags).
2. Write `modules/core/assets/devices/<codename>.json` (or `/etc/tessera/devices/<codename>.json` to try it
   on the phone) with only what auto gets wrong: `displayName`, `cornerRadius`, `cutout`, `statusBarHeight`,
   `volumeKeys*`, `compatible` for a generic SoC image, `capabilities` for a probe that misreads the hardware,
   `tier` when the rule misjudges the phone. Check it with `tessera-shot --device <file>` and
   `scripts/test.sh -L profiles` after adding a smoke-test profile of the same size.
3. Never add the phone's name, SoC or panel numbers to code; `legal.device_literals` fails if you do.

Hardware assumptions still to check on each new phone (VERIFY):

- Display power (DPMS): `modules/power/src/powercontroller.cpp` uses the first `/sys/class/backlight/*` and
  blanks through `fb0`.
- Front camera for face unlock: `camera_libcamera.cpp` takes the camera libcamera reports at the front, else
  the smallest sensor that does not face the back (set the engine's camera id when that guess is wrong).
- Haptics: effect strengths/durations are tuned to an eccentric-mass vibra motor.
- KMS output: the connector/mode comes from `/etc/tessera/kms.json` (`QT_QPA_EGLFS_KMS_CONFIG`); a phone whose
  panel needs a rotation or a specific connector needs its own file.
- Cutout, corner radius and volume-key position are estimates in every profile (VERIFY values).
- The camera probe recognises sensors by their V4L2 names (imx*, ov*, s5k*, gc*, hi*, ...); a sensor with an
  unusual name needs `"capabilities": {"camera": true}` in its profile.
