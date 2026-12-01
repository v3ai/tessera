# postmarketOS packaging

Two source packages:

- `tessera/` - the shell (binary, QML modules, `tessera-session`, PAM services
  `tessera` and `tessera-passwd`, the setuid passcode helper, the systemd --user
  session files) plus subpackages: `tessera-tools` (`tessera-shot`,
  `tessera-testclient`), `tessera-kit` (Tessera.Kit toolkit), one
  `tessera-app-<name>` per app (browser, calculator, calendar, camera, clock,
  contacts, files, messages, music, notes, phone, photos, reminders, settings,
  weather; each depends on `tessera-kit` plus its own runtime deps),
  `tessera-face` (face unlock engine and models, below), `tessera-android`
  (Waydroid, below) and `tessera-dev-apps` (Kit Gallery, app template; nothing
  depends on it). calendar and contacts are `DEV` in their CMakeLists, so the
  build passes `-DTESSERA_INSTALL_DEV_APPS=ON`.
- `postmarketos-ui-tessera/` - the pmOS UI meta package: depends on `tessera`, the 15
  `tessera-app-*` packages, `tessera-face`, `tessera-android`, the system services it
  talks to (NetworkManager, ModemManager, BlueZ, upower, feedbackd, iio-sensor-proxy,
  callaudiod, PipeWire/WirePlumber), `xdg-desktop-portal` + `xdg-desktop-portal-gtk`
  and `xwayland-satellite` + `xwayland`. It starts the
  session with **tinydm** (as the sway/weston/cage UIs do; `tinydm.service`
  autologs the default user in on tty1 through PAM, giving a logind session
  with DRM/input access), ships a udev rule making backlight and torch LEDs
  writable by group `video`, a polkit rule for the clock (below), and puts the
  default user in `video`, `input`, `feedbackd`. Its `-systemd` subpackage
  (installed automatically on systemd images) enables `systemd-timesyncd`. It also
  ships the Tessera boot splash (below).

## Session: systemd --user, portals, X11

`tessera-session` (from `shell/session/`, started by tinydm) runs the compositor
with the eglfs/KMS variables given to the `tessera` process only, and picks the
Wayland socket itself (`wayland-N`, passed as `--socket`). Once the socket is up it

1. exports the client environment to D-Bus activation
   (`dbus-update-activation-environment`) and systemd --user
   (`systemctl --user import-environment`): `WAYLAND_DISPLAY`,
   `XDG_CURRENT_DESKTOP=Tessera`, `XDG_SESSION_TYPE=wayland`, `XDG_SESSION_DESKTOP`,
   `QT_QPA_PLATFORM=wayland`, `GDK_BACKEND`, `SDL_VIDEODRIVER`, `CLUTTER_BACKEND`,
   `MOZ_ENABLE_WAYLAND`. Never `QT_QPA_EGLFS_*`.
2. starts `tessera-session.target` (user unit), which `BindsTo=graphical-session.target`.
   On the first device run `graphical-session.target` was never active, so
   `xdg-desktop-portal.service` (`Requisite=graphical-session.target`) failed on every
   app start: `Dependency failed for Portal service.` /
   `Failed to register with host portal ... startup job failed`.

When tessera exits (or tinydm stops the session) the target is stopped, which stops
`graphical-session.target` and the services bound to it, and the variables are
unset again. A target left behind by a crashed session is stopped before the next
session starts. Without systemd --user (OpenRC) the script makes its own bus with
`dbus-run-session` and skips the systemd steps.

The target also pulls in:

- `xdg-desktop-portal.service`. Backends: `/usr/share/xdg-desktop-portal/tessera-portals.conf`
  selects `gtk` (file chooser, app chooser, settings, print, notification; none of
  them needs a wlroots or GNOME compositor) and switches off the interfaces nothing
  can serve here (Inhibit, Screenshot, ScreenCast, RemoteDesktop, InputCapture,
  GlobalShortcuts, Background, Wallpaper).
- `tessera-xwayland.service`: `/usr/libexec/tessera/tessera-xwayland` runs
  `xwayland-satellite :N` on the first free display and publishes `DISPLAY=:N` in
  systemd --user, in D-Bus activation and in `$XDG_RUNTIME_DIR/tessera-xwayland-display`;
  all three are withdrawn when it stops.

Check on the phone:

```sh
systemctl --user status tessera-session.target graphical-session.target xdg-desktop-portal
systemctl --user show-environment       # WAYLAND_DISPLAY, XDG_CURRENT_DESKTOP=Tessera, DISPLAY
cat $XDG_RUNTIME_DIR/tessera-xwayland-display
```

## Passcode = account password

The lock-screen passcode is the Unix password of the user running the shell.

- `/etc/pam.d/tessera` (installed by cmake from `packaging/pam.d/tessera`): verify;
  `nodelay` because Tessera applies its own escalating delays.
- `/etc/pam.d/tessera-passwd` (`packaging/pam.d/tessera-passwd`): change, used only by
  `/usr/libexec/tessera/tessera-chauthtok` (built by modules/services, installed setuid
  root 4755 by `package()`; `options="suid"`). It changes only its caller's password,
  allows 4-digit codes (`minlen=4`) and hashes with sha512 (musl has no yescrypt).
- Check: `tar -tvzf tessera-*.apk | grep -e pam.d -e chauthtok` shows both PAM files and
  `-rwsr-xr-x ... usr/libexec/tessera/tessera-chauthtok`.

## Face unlock: tessera-face

`tessera-faced` (modules/services, built only when OpenCV and libcamera are found:
`makedepends` has `opencv-dev` and `libcamera-dev`), its D-Bus activation file
(`org.tessera.FaceEngine1`, with `SystemdService=tessera-faced.service`), the user unit
`tessera-faced.service` (from `packaging/face/`) and the models:

| File in `/usr/share/tessera/face/` | Source (Hugging Face, pinned commit) | sha256 |
|---|---|---|
| `face_detection_yunet_2023mar.onnx` (MIT) | `opencv/face_detection_yunet` `3cc26e7f1014a5ee5d74a42acee58bafc9d0a310` | `8f2383e4...2552fa4` |
| `face_recognition_sface_2021dec.onnx` (Apache-2.0) | `opencv/face_recognition_sface` `3d7082438a6e4551e840c9b2bb60b71e8da4b524` | `0ba9fbfa...087c34e79` |

The models and both LICENSE files are in `source=` with real sha512 sums; `prepare()`
also checks the sha256 values from `docs/specs/biometrics.md` 2.2. Licences are installed
as `LICENSE-yunet`/`LICENSE-sface` next to the models and in
`/usr/share/licenses/tessera-face/`. Licence field:
`GPL-3.0-or-later AND MIT AND Apache-2.0`. Runtime deps: `libcamera`, `libcamera-ipa`,
`libopencv_{core,imgproc,dnn,objdetect}` (about 70 MB with openblas and the models).
If the daemon was not built, `abuild` prints a warning and the package carries only the
models and unit.

## Android apps: tessera-android

Depends on `waydroid`, `waydroid-systemd`, `waydroid-nftrules`, `waydroid-sensors`,
`waydroid-sensors-systemd` and `lxc`, and enables `waydroid-container.service`
(preset + post-install; OpenRC: `rc-update add waydroid-container`). The container
service waits until Waydroid is initialised. The Android system image (several hundred
MB) is **not** in the image: Settings downloads it when the user turns Android apps on,
through

```sh
pkexec /usr/libexec/tessera/tessera-android-setup vanilla   # or gapps
```

which runs `waydroid init -s VANILLA|GAPPS` (`-f` to switch variants) and restarts the
container. polkit action `org.tessera.android.setup`
(`/usr/share/polkit-1/actions/org.tessera.android.policy`); the rule
`50-tessera-android.rules` allows it without a password for the user of the active
local session. Output and exit codes: `docs/core-requests/packaging.md`
("Interfaces packaging provides").

## Time

The FP4 RTC is not usable (it read `1970-01-03` on the first device run) and the clock
came up at the last saved time, 7 days behind (`System clock synchronized: no`, no
network). `systemd-timesyncd` syncs as soon as the phone is online:

- `postmarketos-ui-tessera-systemd` depends on `systemd-timesyncd`, enables it
  (preset `enable systemd-timesyncd.service` + post-install) and adds
  `/usr/lib/systemd/timesyncd.conf.d/50-tessera.conf` with `pool.ntp.org` fallback
  servers.
- `/usr/share/polkit-1/rules.d/50-tessera-time.rules` lets the active session user call
  `org.freedesktop.timedate1` `SetTime`/`SetTimezone`/`SetNTP` (Settings > Date & Time,
  time zone and clock from the cellular network).

Check: `timedatectl` (`NTP service: active`, `System clock synchronized: yes` once online).

## Boot splash

What the FP4 shows from power-on to the shell, and who draws it:

1. **Bootloader** (Fairphone ABL): the Fairphone logo and the "unlocked
   bootloader" warning. They live in firmware partitions; we do not touch them.
2. **Kernel, early initramfs**: nothing of ours yet. The kernel has
   `CONFIG_LOGO=y`; `logo.nologo` (our command line drop-in) keeps the
   framebuffer console from drawing its boot logo. The pmOS initramfs has no
   splash of its own (no pbsplash any more).
3. **initramfs-extra**: `init_2nd.sh` starts `plymouthd --mode=boot` and sends
   "Loading" / errors with `plymouth display-message` / `update --status`.
   Plymouth, its script plugin and *all of* `/usr/share/plymouth` are put in
   initramfs-extra by `postmarketos-bootsplash`
   (`/usr/share/mkinitfs/files-extra/30-postmarketos-bootsplash.files`).
4. **Rootfs, systemd**: the same plymouthd keeps running through switch-root
   ("Starting") until `plymouth-quit-wait.service`, which `tinydm.service`
   waits for, i.e. until the Tessera session starts.
5. **Shutdown / reboot**: `plymouth-poweroff/reboot.service` from the rootfs.

Every Plymouth stage used pmOS's theme `pmos-spin` (the distribution default
in `/usr/share/plymouth/plymouthd.defaults`, owned by
`postmarketos-bootsplash`). `postmarketos-ui-tessera` replaces it without
touching any other package's file:

- `/usr/share/plymouth/themes/tessera/`: script theme `tessera`
  (`tessera.plymouth`, `tessera.script`, PNG layers rendered from
  `packaging/branding/` by `packaging/branding/render.sh`). The tiles of the
  logo fade in one by one, then a soft dimming wave runs along the "T" while
  the system boots; messages, warnings (yellow), errors (red, tiles dimmed)
  and password prompts are shown under it.
- `/usr/lib/kernel-cmdline.d/30-tessera-splash.conf`:
  `plymouth.splash=tessera logo.nologo`. `plymouth.splash=` wins over
  `/etc/plymouth/plymouthd.conf` and `plymouthd.defaults`; if the theme were
  missing Plymouth falls back to them. `generate-kernel-cmdline` (run by
  boot-deploy) merges the drop-in into the command line baked into `boot.img`.
- `/usr/share/mkinitfs-triggers/tessera-splash`: a file in a directory the
  `postmarketos-mkinitfs` apk trigger watches, so installing, upgrading or
  removing the package regenerates initramfs-extra (theme) and `boot.img`
  (command line). The trigger's own watch on `/usr/share/plymouth` does not
  cover the `themes/tessera/` subdirectory. On the phone, boot-deploy then
  flashes the new boot.img itself (`deviceinfo_flash_kernel_on_update`).

`pmbootstrap install` skips the trigger and runs `mkinitfs` once at the end, so
a fresh image gets both. Check on the phone:
`cat /proc/cmdline` (has `plymouth.splash=tessera`), and
`plymouth-set-default-theme` still prints `pmos-spin` (expected: the command
line overrides it). To go back to pmos-spin, mask the drop-in with an empty
`/etc/kernel-cmdline.d/30-tessera-splash.conf` (UAPI drop-ins in `/etc`
replace same-named ones in `/usr/lib`) and run `sudo mkinitfs`.

## Build for aarch64 (Fairphone 4)

Prerequisite: an initialised pmbootstrap (`pmbootstrap init`, device
`fairphone-fp4`). Commit your changes (the source tarball is `git archive` of
a commit), then:

```sh
packaging/pmos/build-local.sh          # HEAD
packaging/pmos/build-local.sh my-branch
packaging/pmos/build-local.sh --no-build   # only stage + checksum
```

The script creates `tessera-<pkgver>.tar.gz`, stages both APKBUILDs in
`$(pmbootstrap config aports)/temp/`, runs `pmbootstrap checksum` and
`pmbootstrap build --arch aarch64 --force`. `check()` runs the whole ctest
suite under QEMU user-mode emulation (`TESSERA_TEST_TIMEOUT_SCALE=4`,
`LANG=C.UTF-8`). The build is native-under-QEMU (`options="!pmb:crossdirect"`)
because the cross gcc cannot load `liblto_plugin.so`; expect ~10-15 minutes.

Packages end up in `$(pmbootstrap config work)/packages/`.

`pmbootstrap checksum` and the build download the two face models (39 MB) from
huggingface.co once (cached in pmbootstrap's distfiles); `opencv-dev` pulls a large
build-only dependency set into the build chroot.

## Image

```sh
pmbootstrap config ui none            # custom UI packages are not in pmaports' UI list
pmbootstrap install --password 147147 --add postmarketos-ui-tessera
pmbootstrap export                    # symlinks to boot.img / rootfs in /tmp/postmarketOS-export
```

`pmbootstrap install` finds the locally built packages; `postmarketos-ui-tessera`
carries `pmb:default-systemd`. See `docs/INSTALL-FP4.md` for flashing.

## Tests on aarch64

`check()` runs the whole ctest suite under QEMU except three tests
(`appswitcher.gesture_flick-home`, `gesture_medium-flick`, `gesture_relaunch`: flick
velocity and tap timing come from wall-clock timestamps, so emulation on a busy
host breaks them; they pass alone on an idle host). See the
comment above `check()` in `tessera/APKBUILD` for the four environment
differences from the x86_64 runs and the retry policy. Coverage gaps that result:

- Typing through the Qt virtual keyboard input method into text fields is not
  tested (the tests run with `QT_IM_MODULE=none`, except `modules/keyboard`):
  under QEMU on Alpine Qt 6.12 the Hunspell input method drops all but the first
  synthetic key. Verify typing on the phone.
- Qt PDF is not packaged by Alpine: the Files app is built without PDF preview.
- WebEngine pages are not exercised beyond the app's own mock-engine tests.

## Session and helper tests

Two shell tests use fakes for tessera, systemctl, D-Bus, xwayland-satellite and
waydroid and run on any host:

```sh
sh shell/session/tests/session_env_test.sh shell/session [busybox sh]
sh packaging/android/tests/android_setup_test.sh packaging/android/tessera-android-setup
```

They are not in ctest yet (registration requested in `docs/core-requests/packaging.md`).

## Notes

- The URL and maintainer e-mail are placeholders (`example.invalid`).
- The tarball's sha512 is `SKIP` in the repo (the face models have real sums);
  `pmbootstrap checksum` fills them all in the staged copy only.
- Not yet reviewed by pmaports maintainers: this is a local/out-of-tree package
  set, not a merge request.
