# postmarketOS packaging

Two source packages:

- `tessera/` - the shell (binary, QML modules, `tessera-session`, PAM services
  `tessera` and `tessera-passwd`, the setuid passcode helper, the systemd --user
  session files) plus subpackages: `tessera-tools` (`tessera-shot`,
  `tessera-testclient`), `tessera-kit` (Tessera.Kit toolkit), one
  `tessera-app-<name>` per app (browser, calculator, calendar, camera, clock,
  contacts, files, messages, music, notes, phone, photos, reminders, settings,
  weather; each depends on `tessera-kit` plus its own runtime deps),
  `tessera-app-bash` (the terminal, below; noarch, depends on `bash`, `foot`,
  `font-dejavu`), `tessera-face` (face unlock engine and models, below),
  `tessera-appimage` (AppImage support, below) and `tessera-dev-apps` (Kit Gallery, app template;
  nothing depends on it). calendar and contacts are `DEV` in their CMakeLists, so the
  build passes `-DTESSERA_INSTALL_DEV_APPS=ON`.
- `postmarketos-ui-tessera/` - the pmOS UI meta package: depends on `tessera`, the 16
  `tessera-app-*` packages, `tessera-face`, the system services it
  talks to (NetworkManager, ModemManager, BlueZ, upower, feedbackd, iio-sensor-proxy,
  callaudiod, PipeWire/WirePlumber), `xdg-desktop-portal` + `xdg-desktop-portal-gtk`
  and `xwayland-satellite` + `xwayland`. It starts the
  session with **tinydm** (as the sway/weston/cage UIs do; `tinydm.service`
  autologs the default user in on tty1 through PAM, giving a logind session
  with DRM/input access), ships a udev rule making backlight and torch LEDs
  writable by group `video`, a polkit rule for the clock (below), and puts the
  default user in `video`, `input`, `feedbackd`. Its `-systemd` subpackage
  (installed automatically on systemd images) enables `systemd-timesyncd`. It also
  ships the Vera boot splash (below).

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

## Terminal: Bash instead of foot's launchers

foot installs three launchers (`foot.desktop`, `footclient.desktop`,
`foot-server.desktop`). `tessera-app-bash` (apps/bash) replaces them with one
"Bash" entry (`org.tessera.Bash`): `/usr/bin/tessera-app-bash` runs
`foot --app-id=org.tessera.Bash --config=/usr/share/tessera/bash/foot.ini -- bash -l`
(DejaVu Sans Mono, dark Tessera palette). foot's package is not touched: Bash
ships NoDisplay copies of the three entries in
`/usr/share/tessera/xdg-override/applications`, and `tessera-session` puts
`/usr/share/tessera/xdg-override` first in `XDG_DATA_DIRS` (for tessera and
the apps it starts; not imported into systemd --user). The first data dir wins
for a desktop id, so the launcher shows Bash only. `apk del tessera-app-bash`
removes the overrides and foot's launchers come back.

Check on the phone:

```sh
tr '\0' '\n' < /proc/$(pidof tessera)/environ | grep XDG_DATA_DIRS   # /usr/share/tessera/xdg-override first
ls /usr/share/tessera/xdg-override/applications                      # foot*.desktop, NoDisplay=true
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

## AppImages: tessera-appimage and tessera-appimage-runtime

AppImages are glibc programs and postmarketOS is musl, so apps run in a small Debian trixie
(glibc) system through bubblewrap. Two packages (tools/appimage/README.md has the behaviour):

- `tessera-appimage`, a subpackage of `tessera` (`appimage()` in `tessera/APKBUILD`): the
  `tessera-appimage` CLI (install, remove, list, info, run). Depends on `bubblewrap`,
  `squashfs-tools` and `tessera-appimage-runtime`. Apps are installed per user under
  `$XDG_DATA_HOME/tessera/appimages/<id>` with a desktop entry carrying `X-Tessera-AppImage=<id>`.
  `squashfs-tools` is also a `checkdepends` of `tessera` (the ctest label `appimage`,
  `tst_appimage`, builds and unpacks small AppImages).
- `tessera-appimage-runtime`, its own aport (aarch64, data only: `!check !strip !tracedeps`):
  the runtime unpacked to `/usr/lib/tessera/appimage-runtime`. Nothing in it runs by itself; the
  CLI mounts it as `/usr`, `/etc`, `/bin` and `/lib` of each app and binds the phone's `/dev`,
  `/sys`, `/proc`, `$HOME`, `$XDG_RUNTIME_DIR` (Wayland, audio, D-Bus), fonts and network config.

`postmarketos-ui-tessera` depends on `tessera-appimage`, so every image can install AppImages.

The shell is not touched: AppImage apps are ordinary Wayland (or Xwayland) clients and the shell
protects their processes through `AppWindowModel::protectContainerClient`. The shell also offers
the KDE server-decoration protocol (`shell/src/serverdecoration.*`) so GTK 3 apps drop their
client-side title bar (`TESSERA_SERVER_DECORATION=0` disables it).

### The runtime tarball

`packaging/appimage-runtime/build-runtime.sh --arch arm64 OUT.tar.zst` builds it with
mmdebstrap (a foreign architecture needs qemu-user binfmt; without newuidmap run it as root with
`MMDEBSTRAP_MODE=root sudo -E`): GTK 3, Mesa, Wayland/X11 client libraries, ALSA through
PulseAudio/PipeWire, NSS, fonts configuration, GStreamer and what Electron and Flutter apps load.

The APKBUILD downloads `tessera-appimage-runtime-<pkgver>-aarch64.tar.zst` from the GitHub
release asset `appimage-runtime-<pkgver>` (`pkgver` is the build date, yyyymmdd). To update:
build the tarball, name it with the new date, set `pkgver` and reset `pkgrel`, upload the file as
the asset of a release called `appimage-runtime-<yyyymmdd>`, then run
`pmbootstrap checksum tessera-appimage-runtime`.

To build without a release (before the asset exists, or offline):

```sh
TESSERA_APPIMAGE_RUNTIME_TARBALL=/path/to/runtime.tar.zst packaging/pmos/build-local.sh
```

`build-local.sh` copies the tarball into pmbootstrap's distfiles cache under the name the
APKBUILD expects and builds `tessera-appimage-runtime` together with `tessera` and the UI package.

### Licences

- The runtime is made of Debian packages, redistributed unmodified apart from the placeholder
  files the build script adds. Every package's copyright and licence text is kept in
  `usr/share/doc/<package>/copyright` inside the runtime
  (`/usr/lib/tessera/appimage-runtime/usr/share/doc/*/copyright`); the package also installs a
  short README pointing there to `/usr/share/licenses/tessera-appimage-runtime/`. Sources are
  Debian's (`https://sources.debian.org`, `deb-src` of trixie).
- `package()` strips setuid/setgid bits from everything in the runtime, so nothing in it can
  gain privileges, and leaves `/dev` empty (the tarball's device nodes are excluded; the phone's
  `/dev` is bound in at run time).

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

- `tessera-time-sync` (`/usr/lib/NetworkManager/dispatcher.d/50-tessera-time-sync`, systemd image) runs
  when a connection comes up (Wi-Fi or mobile data) or connectivity becomes FULL: it restarts
  timesyncd, waits up to 25 s for `NTPSynchronized`, else sets the clock from the HTTPS `Date:`
  header (TLS verified; for networks that block UDP 123), then, unless `datetime.autoZone` is false in
  the user's settings.json, asks `ipapi.co/timezone` (fallback `ipinfo.io/timezone`) for the IANA zone
  over HTTPS and calls `timedatectl set-timezone`. It does nothing while "Set Automatically" is off.
  It writes `/run/tessera-time/state` (`source=ntp|https`, `epoch`, `zone`) which Settings > Date &
  Time shows ("Synced via network"). Privacy: the geo-IP service sees the phone's public IP; the
  switch "Set Time Zone Automatically" turns that off. Test: `packaging.time_sync` (fake curl,
  timedatectl, date). The image's default time zone only matters until the first connection.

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
   waits for, i.e. until the Vera session starts.
5. **Shutdown / reboot**: `plymouth-poweroff/reboot.service` from the rootfs.

Every Plymouth stage used pmOS's theme `pmos-spin` (the distribution default
in `/usr/share/plymouth/plymouthd.defaults`, owned by
`postmarketos-bootsplash`). `postmarketos-ui-tessera` replaces it without
touching any other package's file:

- `/usr/share/plymouth/themes/tessera/`: script theme `tessera`
  (`tessera.plymouth`, `tessera.script`, PNG layers rendered from
  `packaging/branding/` by `packaging/branding/render.sh`). The "Vera"
  wordmark fades in once and stays still while the system boots. Ordinary
  progress messages ("Loading", "Starting") are not drawn; a message is shown
  under the wordmark only once its status is a warning (yellow) or an error
  (red), and password prompts are always shown.
- `/usr/lib/kernel-cmdline.d/30-tessera-splash.conf`:
  `plymouth.splash=tessera logo.nologo` and the quiet-boot options (below).
  `plymouth.splash=` wins over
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

### Quiet boot

From power-on to the Home Screen the screen shows the splash and nothing else:
no kernel messages, systemd status lines, login prompt or cursor. Everything
is still logged (`dmesg`, `journalctl -b`, `/pmOS_init.log` in the initramfs).

- Command line (same drop-in as the splash; pmOS already adds `quiet splash`):
  `loglevel=3` (only critical kernel messages reach the console),
  `systemd.show_status=false rd.systemd.show_status=false` (no `[  OK  ]`
  lines, also from the initramfs), `udev.log_level=3 rd.udev.log_level=3`, and
  `vt.global_cursor_default=0` (no blinking text cursor).
- `/usr/lib/sysctl.d/60-tessera-quiet.conf`: `kernel.printk = 3 4 1 3`, so
  kernel messages stay off the screen after boot too, even if a package adds
  a lower-numbered sysctl file that raises the console level (nothing in the
  image sets it today).
- `/usr/lib/systemd/system/plymouth-quit.service.d/50-tessera.conf` (systemd
  images): `plymouth quit --retain-splash`, so the last splash frame stays on
  the screen until the compositor draws, instead of the text console showing
  in the gap before tinydm starts the session. tinydm already replaces
  `getty@tty1`, so there is no login prompt on tty1.

Debugging: `sudo dmesg -n 7` shows kernel messages on the console again until
the next boot. For a verbose boot, mask the drop-in as above (empty
`/etc/kernel-cmdline.d/30-tessera-splash.conf`; this also brings back
pmos-spin) and run `sudo mkinitfs`. Serial and USB logging are unaffected.

## Device tuning

What `postmarketos-ui-tessera` changes on the system so the phone feels fast, why,
and how to check each change on the phone. The source of the first device run's
numbers is the diagnostics bundle of 2026-11-30 (Mesa 26.3.1, kernel 7.3, Qt 6.12,
systemd 262, 7.4 GB RAM).

| Change | File (installed as) | Why |
|---|---|---|
| Touch boost: `cpu.uclamp.min` 20 % for the session's cgroup | `50-tessera-tinydm.conf` (`/usr/lib/systemd/system/tinydm.service.d/50-tessera.conf`), `tessera-session-boost` (`/usr/libexec/tessera/`) | The kernel has no input boost. After idle, schedutil's load average starts near zero, so the first frames of a gesture can run on the idle clock for tens of milliseconds until it climbs (PELT half-life 32 ms). With uclamp (the kernel has `CONFIG_UCLAMP_TASK_GROUP=y`) any runnable thread of the compositor or an app counts as at least 20 % of the capacity scale: an A55 core then runs at roughly two thirds of its top clock instead of its lowest, and the scheduler places the thread on a core that fits. An idle session has no runnable threads, so it costs nothing at rest. The parent `system.slice` is raised too (a child's floor is capped by its parent's); its other services keep requesting 0. |
| Interaction and launch boost: CPU `cpu.uclamp.min` 40 % while a finger is down, 60 % for up to 1.5 s of an app launch, optionally the GPU devfreq `min_freq` (off by default, see below); everything restored at rest | `packaging/pmos/tessera-boostd/tessera-boostd.c`, built by the `tessera` package (CMake target in `shell/`, an ELF cannot live in the noarch `-systemd` subpackage; abuild's CFLAGS plus PIE, stack protector, full relro) to `/usr/libexec/tessera/tessera-boostd`, `tessera-boost.socket` / `tessera-boost.service` (`/usr/lib/systemd/system/`), `/etc/tessera/boost.conf`; shell side `shell/src/interactionboost.*` | The flat 20 % floor above still leaves the first frames of a gesture or launch at a low clock: schedutil climbs with a 32 ms half-life, and msm's GPU `simple_ondemand` looks at the load only every 25 ms (50 ms by default) and steps up one level per look. Pixel does the same in its power HAL: a LAUNCH hint sets top-app `uclamp.min` 612/1024 (60 %) for up to 5 s and touch boost lasts about 2 s; mainline Linux has no input boost (research and plan: `docs/PERF-ROADMAP.md`, P1). Design: the shell, running as the session user, sends one-line verbs (`launch`, `idle`, `touch`, `release`, `animating <ms>`) on `/run/tessera-boost.sock` (socket-activated, mode 0600, owner uid 10000 = the tinydm user); the helper, root, maps them to the fixed levels of `boost.conf` and never takes a path or a value from the client. Safety: every boost expires by itself (`TOUCH_MAX_MS`/`LAUNCH_MS`, hard cap 2 s, renewed by the shell every 0.8 s only while the finger moves; one touch sequence boosts at most 30 s, and screen off or lock end it); the original values are put back when the last boost lapses, when the shell's connection closes (shell exit or crash), on stop/SIGTERM, and after a crash of the helper itself (`ExecStopPost=... --restore`, or its next start, from `/run/tessera-boost/state`); a boost never lowers a floor (never below the 20 % session floor or an already higher GPU `min_freq`); only the shell may connect (peer uid = `UID`, `/proc/<pid>/exe` = `SHELL_EXE`, checked on accept; any other program of the session user is closed at once, at most 2 connections open); 64-byte lines, an overlong line is discarded up to its newline, 8 bad lines in a row drop the client; the originals are read again before every boost, uclamp `max` counts as 100 %. The unit is sandboxed (`ProtectSystem=strict` with only `/sys/fs/cgroup` and `/sys/devices` writable, `CapabilityBoundingSet=CAP_SYS_PTRACE` for the exe check, syscall filter, private network/devices/tmp). No helper (host, mock, OpenRC, socket disabled) means the shell's calls are no-ops. The effect on the phone is not measured yet: it needs the P2 hitch metrics (`perf.log`) on the device. |
| `CPUWeight=400` for `tinydm.service` | same drop-in | When the CPUs are contended (apk and its triggers, mkinitfs, ...), the session (compositor + apps) gets four times the share of any other system service. Also enables the cpu controller that uclamp needs. Nothing is reniced: apps inherit the compositor's nice value, so a nice value would leak into them. |
| `ManagedOOMPreference=avoid` for `tinydm.service` | same drop-in | postmarketOS turns on systemd-oomd for `system.slice` (kill above 80 % memory pressure). The session is one cgroup there; oomd now picks any other cgroup first. earlyoom is not installed. |
| Transparent huge pages `always` -> `madvise` | `50-tessera-tuning.tmpfiles` (`/usr/lib/tmpfiles.d/50-tessera-tuning.conf`) | The FP4 kernel is built with THP `always`: every large anonymous mapping of tessera and of each app (190-340 MB RSS each on the first run, tessera 603 MB) is backed by 2 MB pages, zeroed in one go on first touch (stalls while apps start) and inflating resident memory. `madvise` is what most distributions use. |
| GPU devfreq polling 50 ms -> 25 ms | `70-tessera.rules` (`/usr/lib/udev/rules.d/`) | msm's `simple_ondemand` re-evaluates the GPU load every 50 ms; at 25 ms the clock follows the start of an animation within about two frames. msm already restores the last clock when the GPU wakes, so this only shortens the first ramp. |
| `/dev/udmabuf` for the session user (`uaccess`) | `70-tessera.rules` | The phone cameras stream through libcamera's software ISP, which allocates its buffers from udmabuf (not open to a normal user by default). Check: `ls -l /dev/udmabuf; getfacl /dev/udmabuf` shows the user; see "Camera check" in apps/camera/README.md. |
| avahi-daemon not started at boot | `tessera.preset` (`/usr/lib/systemd/system-preset/50-tessera.preset`) | mDNS discovery: nothing in Tessera uses it, and it wakes on every multicast packet on Wi-Fi. Presets apply on a fresh install; on an installed phone run `sudo systemctl disable --now avahi-daemon.socket avahi-daemon.service`. |
| journald: 256 MB total, 32 MB files, 48 MB in `/run` | `50-tessera-journald.conf` (`/usr/lib/systemd/journald.conf.d/50-tessera.conf`) | postmarketOS allows 1 GB. Smaller files keep rotation, vacuuming and the boot-time flush short, so journald does not stall services that log through it. Tessera itself logs to `~/.local/state/tinydm.log`. |
| A warning in `tinydm.log` when `LIBGL_ALWAYS_SOFTWARE`, `QT_QUICK_BACKEND`, `QSG_RHI_PREFER_SOFTWARE_RENDERER`, `GALLIUM_DRIVER` or `MESA_LOADER_DRIVER_OVERRIDE` is set | `tessera-session` (shell/session) | Any of them can put the shell and every app (they inherit tessera's environment) on llvmpipe. |

The systemd parts (drop-ins, boost script, journald) are in the `-systemd` subpackage; THP,
the udev rule and the preset are in the main package. On OpenRC images the cgroup tweaks do
not exist.

In the shell itself (modules/services, `tst_idlewakeups`): the light sensor and the
accelerometer are claimed only while the screen is on (iio-sensor-proxy then stops reading
them), `Media.position` ticks once a second instead of four times and not at all while the
screen is off (every tick re-rendered the whole shell, also unlocked, because the lock screen
platter binds it), the brightness poll stops while the panel is dark, and `pactl subscribe`
stream/client events no longer spawn `wpctl`.

### Checked and left as they are

- Render loop: Qt's default on eglfs is the threaded loop with vsync (swap interval 1),
  KMS atomic is on (`QT_QPA_EGLFS_KMS_ATOMIC=1` from `tessera-session`), no MSAA
  (`QSG_SAMPLES` unset), depth and stencil buffers stay (the opaque pass uses the depth
  test to skip overdraw; on the Adreno tiler they live in GMEM). Program binaries are
  cached on disk by Qt and Mesa (`~/.cache/qtshadercache-*`, `~/.cache/mesa_shader_cache*`).
- Client buffers: the compositor offers `linux-dmabuf-v1` (shell, `ClientBuffers`): Mesa 26
  has no `EGL_WL_bind_wayland_display`, and the first run's compositor had no GPU buffer path
  for apps at all.
- Mesa: no debug variables in the profile or the session (`/etc/profile.d`, systemd --user
  environment).
- CPU governor: schedutil on both clusters (kernel default). I/O scheduler: kernel default
  for UFS (mq-deadline; BFQ is not built).
- Memory: zram swap from `postmarketos-zram-swap` (150 % of RAM, zstd, priority 300) with
  `vm.swappiness=180`, `vm.page-cluster=0`, `vm.min_free_kbytes=100000` already set by
  `zramstart`. (lz4 would swap in faster than zstd on the A55s; that is a deviceinfo setting,
  `deviceinfo_zram_swap_algo`, not ours.) `CONFIG_LRU_GEN` (MGLRU) is not built.
- Services left running on purpose: ModemManager, NetworkManager, wpa_supplicant, bluetooth,
  logind, PipeWire/WirePlumber/pipewire-pulse, callaudiod and its idle-suspend workaround,
  rmtfs, tqftpserv, hexagonrpcd (sensors), 81voltd (IMS), q6voiced, routewrangler,
  iio-sensor-proxy, feedbackd, upower, polkit, sshd and unudhcpd (USB debugging),
  systemd-resolved/timesyncd/oomd.
  Socket-activated units (systemd-report*, ...) cost nothing until used.

### Numbers

Measured on the development host (the phone was not reachable); the shell numbers are
counts, so they carry over, only their cost per event is 3-5 times higher on the phone.

| What | Before | After | How |
|---|---|---|---|
| Sensor reports to the shell per second, screen off (auto-brightness on, rotation unlocked) | 40 | 0 | `tst_idlewakeups`, fake sensor proxy at 20 Hz per claimed sensor |
| `Media.position` changes per second while playing, screen on / off | 4 / 4 | 1 / 0 | `tst_idlewakeups` |
| Frames rendered by the idle shell (home screen) in 2 s with a player playing | 8 | 2 | `tst_idleframes` on real backends with a fake MPRIS player |
| Backend timers running with the screen off | 2 (5 s brightness poll, 250 ms position) | 0 | `tst_idlewakeups` |
| `wpctl` processes for 2 s of stream traffic | 2 | 0 | `tst_idlewakeups`, fake `pactl subscribe` |
| Whole nested shell, 10 s idle on the home screen, music playing: frames/s screen on / off | - | 2.1 / 1.1 | `QSG_RENDER_TIMING=1`; the 1.1 left with the screen off is `Clock`'s 1 s timer, the same without music (core request) |
| Touch boost, interaction/launch boost, THP, devfreq, CPU weight, avahi, journald | - | - | device only, see below |

### Check on the phone

Everything applies at the next boot. On a running phone after `apk upgrade`:
`sudo systemctl daemon-reload`, `sudo systemd-tmpfiles --create
/usr/lib/tmpfiles.d/50-tessera-tuning.conf`, `sudo udevadm trigger -s devfreq`,
`sudo systemctl restart systemd-journald`, then restart the session
(`sudo systemctl restart tinydm`).

```sh
# Touch boost and CPU weight (the session is tinydm.service)
systemctl show tinydm -p CPUWeight -p ManagedOOMPreference -p DropInPaths
cat /sys/fs/cgroup/system.slice/tinydm.service/cpu.uclamp.min     # 20.00
cat /sys/fs/cgroup/system.slice/cpu.uclamp.min                    # 20.00
journalctl -b -u tinydm | grep tessera-session-boost              # "cpu.uclamp.min 20% for ..."
# Effect: CPU clocks during a scroll vs. idle (big cluster is policy6)
watch -n 0.2 cat /sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq

# THP
cat /sys/kernel/mm/transparent_hugepage/enabled                    # always [madvise] never
grep AnonHugePages /proc/$(pidof tessera)/smaps_rollup             # ~0 kB after a reboot
ps -o pid,rss,args | grep -e tessera                               # compare RSS with the table above

# GPU clock
cat /sys/class/devfreq/3d00000.gpu/polling_interval                # 25
cat /sys/class/devfreq/3d00000.gpu/governor                        # simple_ondemand
cat /sys/class/devfreq/3d00000.gpu/trans_stat                      # time per clock; idle should sit low

# Apps render on the GPU (an fd on renderD128 with GPU time; llvmpipe apps have none)
for p in $(pidof tessera) $(pgrep tessera-app); do
    echo "$p $(cat /proc/$p/comm): $(grep -h drm-engine-gpu /proc/$p/fdinfo/* 2>/dev/null | head -1)"
done
grep "client buffers" ~/.local/state/tinydm.log                    # linux-dmabuf-v1
# Renderer and render loop: uncomment QSG_INFO=1 in /etc/tessera/session.conf, restart the
# session, then: grep -i -e "renderer" -e "render loop" ~/.local/state/tinydm.log  (FD619)

# Services and journal
systemctl is-enabled avahi-daemon.service avahi-daemon.socket      # disabled
journalctl --disk-usage                                            # <= 256M
systemd-analyze blame | head -20                                   # boot time per unit
systemd-analyze critical-chain tinydm.service

# Idle: nothing should wake much with the screen off (run over ssh, screen off)
top -b -n 2 -d 10 | head -30                                       # tessera ~0 %
cat /sys/class/devfreq/3d00000.gpu/cur_freq                        # lowest clock, not 800 MHz
```

### Interaction and launch boost: configure, disable, check

The GPU part is off by default: on-device measurements (GitHub issue #20) show the shell is CPU-bound,
GPU load under about 36 % at 253 MHz almost all the time while the big cores reach 2.2 GHz during
animations, and no GPU-bound frames were observed. `GPU_BOOST=mid` switches it on to experiment.
Levels and limits are in `/etc/tessera/boost.conf` (documented in the file; `CPU_LAUNCH_PCT`,
`LAUNCH_MS`, `CPU_TOUCH_PCT`, `TOUCH_MAX_MS`, `RELEASE_TAIL_MS`, `GPU_BOOST` = `off` (default) | `mid` | `max` | Hz,
`CGROUP`); after an edit `sudo systemctl restart tessera-boost.service`. Durations are capped at
2000 ms and percentages at 100 in the helper, whatever the file says.

```sh
# Disable (shell calls become no-ops; nothing stays boosted)
sudo systemctl disable --now tessera-boost.socket tessera-boost.service
#   or only the shell side: TESSERA_BOOST_SOCKET=off in /etc/tessera/session.conf
#   the GPU part is already off by default (GPU_BOOST=mid turns it on); the CPU part: CPU_*_PCT=0

# Check
systemctl status tessera-boost.socket                       # listening on /run/tessera-boost.sock
ls -l /run/tessera-boost.sock                               # srw------- <session user>
journalctl -b -u tessera-boost                              # "ready: cpu 60/40 %, ... gpu yes"
# While holding a finger on the screen (second ssh shell), floors rise, then fall ~0.3 s after release:
watch -n 0.1 'cat /sys/fs/cgroup/system.slice/tinydm.service/cpu.uclamp.min /sys/class/devfreq/3d00000.gpu/min_freq'
# (With GPU_BOOST=mid the second file rises to 565000000 too.)
# At rest: 20.00 and the lowest GPU clock (253000000), /run/tessera-boost/state absent.
# Launch an app: 60 for up to 1.5 s (less once the first frame is there). Clocks while scrolling:
watch -n 0.2 cat /sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq /sys/class/devfreq/3d00000.gpu/cur_freq
# Only the shell may connect (uid and /proc/<pid>/exe are checked), so `nc -U` is refused; for a
# manual test set SHELL_EXE= to the interpreter's path in boost.conf, or watch a real touch.
# Does it help? Compare hitch time and launch times in perf.log (P2) with TESSERA_BOOST_SOCKET=off.
```

If the session user is not uid 10000, give the socket to it (`systemctl edit tessera-boost.socket`,
`[Socket]` with an empty `SocketUser=` and then `SocketUser=<name>`) and set `UID=` in `boost.conf`.
The socket's owner could chmod it; that is accepted on purpose, because the daemon verifies every
connection itself (uid and exe), so the file mode is only a first filter. The session's cgroup is
assumed to be `system.slice/tinydm.service` like `tessera-session-boost` does; check
`cat /proc/$(pidof tessera)/cgroup` and set `CGROUP=` if it differs. Tests:
`sh packaging/pmos/tests/boostd_test.sh packaging/pmos/tessera-boostd/tessera-boostd.c`
(fake cgroup and devfreq tree; ctest `packaging.boostd`) and `shell.tst_interactionboost` (fake socket).

To undo a change: `systemctl edit tinydm` (empty `ExecStartPost=` / `CPUWeight=`), an empty
`/etc/tmpfiles.d/50-tessera-tuning.conf`, an empty `/etc/udev/rules.d/70-tessera.rules`
(that also drops the backlight group rule) or an empty
`/etc/systemd/journald.conf.d/50-tessera.conf`; files in `/etc` replace same-named ones in
`/usr/lib`.

## Camera (Fairphone 4): the stock kernel, our libcamera build

The FP4 cameras need CAMSS for SM6350, the CCI controller, the IMX582 / IMX576 sensor drivers and
their device tree nodes, none of which is complete in mainline Linux. All of it is in
`linux-postmarketos-qcom-sm6350` (pmaports `device/community`, built from
github.com/sm6350-mainline/linux, tag `v7.3.0-sm6350` for 7.3.0-r0), which `device-fairphone-fp4`
depends on. So the image gets the kernel side from the stock device package; a kernel of our own
would be a copy of that tree to keep in step by hand, with `deviceinfo_flash_kernel_on_update`
flashing whichever of the two apk prefers.

libcamera is pmaports' `temp/libcamera` (0.8.0 with software-ISP patches) rebuilt from
`libcamera/`: the same APKBUILD, patches and tuning files plus camera sensor helpers and static
properties for the IMX576 / IMX582 (`0003`, `0004`, written for upstream) and software ISP tuning
files `imx576.yaml` / `imx582.yaml` (installed by `libcamera-ipa` to
`/usr/share/libcamera/ipa/softisp/`). Without them the picture starts dark and green and takes
seconds to settle. `pkgrel` is pmaports' + 100, so the local build wins; when pmaports updates
libcamera, copy its APKBUILD again and re-add the lines marked `Tessera:` (`build-local.sh` warns
when the versions differ). `build-local.sh` puts it in place of pmaports' `temp/libcamera` in the
aports checkout (`git -C "$(pmbootstrap config aports)" checkout -- temp/libcamera` restores
theirs) and builds it before `tessera`, only when that version is not built yet: bump `pkgrel`
after changing a patch or tuning file (or `TESSERA_LIBCAMERA_FORCE=1`). Its `sha512sums` are
committed; ctest `packaging.libcamera_tuning` checks them, the patches and the tuning files.
Cross-compiled with crossdirect it builds in a few minutes. Details, the values and how sure each
one is, the phone check and the calibration plan: apps/camera/README.md ("Fairphone 4: the camera
stack", "Tuning the software ISP").

What guards it:

```sh
work="$(pmbootstrap config work)"      # after an install, or any build that pulled the packages
sh packaging/pmos/tests/fp4_camera_kernel_test.sh \
    "$work"/cache_apk_aarch64/linux-postmarketos-qcom-sm6350-*.apk \
    "$work"/cache_apk_aarch64/libcamera-[0-9]*.apk "$work"/cache_apk_aarch64/libcamera-ipa-*.apk \
    "$work"/cache_apk_aarch64/libcamera-gstreamer-*.apk
```

It unpacks the kernel apk and fails when a piece is gone: the `qcom-camss` (with its
`qcom,sm6350-camss` match), `imx582`, `imx576` modules, the built-in `i2c-qcom-cci` and
`camcc-sm6350`, and in `sm7225-fairphone-fp4.dtb` the two imx582 nodes, the imx576 node, CCI,
CAMSS and the sensors' `orientation` / `rotation`; for libcamera the `qcom-camss` entry of the
simple pipeline handler, the software ISP and its IPA module, and `libcamerasrc`. Run it before a
release image when the kernel or libcamera version changed. On the phone,
`/usr/share/tessera/camera/fp4-camera-check.sh` (from `tessera-app-camera`, which also pulls
`libcamera-tools` and `gstreamer-tools` for it) checks the same stack live.

## Voice assistant: sherpa-onnx and tessera-voice-models

Vera's assistant (modules/voice; its README "Engine" has the choices, licences and
measurements) does speech recognition, the "Hey Vera" wake phrase and the spoken replies on the
phone. Two more source packages, both recommended (`_pmb_recommends`) by `postmarketos-ui-tessera`: images
have them, `pmbootstrap install --no-recommends` (the lite tier) leaves them out:

- `sherpa-onnx/` - sherpa-onnx 2.0.3 (k2-fsa, Apache-2.0), only the C API shared library,
  built against Alpine's `onnxruntime` (community, 1.30) instead of the prebuilt one its cmake
  would download. Alpine does not package it. Its fetched C++ dependencies are `source=` entries
  with sha512 sums (their sha256 equal the ones in sherpa-onnx's `cmake/*.cmake`) copied to
  `$builddir/build/`, where its cmake looks first, so the build needs no network. The library is
  installed as `libsherpa-onnx-c-api.so.2` (it has no SONAME; the bare `.so` goes to `-dev`);
  the shell loads it with dlopen, so `tessera` does not depend on it.
- `tessera-voice-models/` (noarch, ~99 MB installed, ~110 MB download): the models in
  `/usr/share/tessera/voice/{asr-zipformer-en,kws-zipformer-en,tts-piper-en}/` fetched from pinned
  Hugging Face commits / GitHub release assets (sha512), plus `kws-keywords.txt` (the wake
  phrase as sentencepiece tokens) and `LICENSE-models.txt` (sources and licences). The wake
  phrase model is the subpackage `tessera-voice-wake` (Apache-2.0; its training data is licensed
  for research only, see LICENSE-models.txt): `postmarketos-ui-tessera` recommends it; an
  image can leave it out, then the engine reports `wakeWordAvailable` false and the assistant
  starts from the power button only. It depends on
  `espeak-ng` (Alpine community), which phonemizes the text for the voice.

`tessera` gained `qt6-qtmultimedia` + `qt6-qtmultimedia-gstreamer` (microphone and speaker
through Qt Multimedia). `build-local.sh` stages and builds the two new packages too.
Not verified here (no aarch64 chroot): a pmbootstrap build of `sherpa-onnx` against Alpine's
onnxruntime 1.30 (sherpa-onnx 2.0.3 was built and tested on x86_64 against its own 1.28.2).

## Versions

The release number lives in three places that must agree:

1. `project(tessera VERSION x.y.z)` in the root `CMakeLists.txt` (shown in Settings > General >
   About as "Vera version", through the `TESSERA_VERSION` define of the settings app);
2. `pkgver=` in `tessera/APKBUILD`;
3. `pkgver=` in `postmarketos-ui-tessera/APKBUILD`.

Releases are named "Vera 0.6.x" in git (tags `v0.6.1`); the packages follow them (0.7.0 is the
next one, set in the same commit as the release notes). To cut a release: change the three
numbers, set `pkgrel=0` in both APKBUILDs, tag `v<version>`. Rebuilding the same release bumps
only `pkgrel`. `build-local.sh` refuses to stage when the APKBUILD and CMake versions differ.

## Build for aarch64 (Fairphone 4)

Prerequisite: an initialised pmbootstrap (`pmbootstrap init`, device
`fairphone-fp4`). Commit your changes (the source tarball is `git archive` of
a commit), then:

```sh
packaging/pmos/build-local.sh          # HEAD
packaging/pmos/build-local.sh my-branch
packaging/pmos/build-local.sh --no-build   # only stage + checksum
```

The script creates `tessera-<pkgver>.tar.gz`, stages the APKBUILDs in
`$(pmbootstrap config aports)/temp/` (and our `libcamera` over pmaports' one, see "Camera"),
runs `pmbootstrap checksum`, builds `libcamera` when needed and then
`pmbootstrap build --arch aarch64 --force` for the Tessera packages. `check()` runs the ctest suite
under QEMU user-mode emulation (`TESSERA_TEST_TIMEOUT_SCALE=4`, `-LE timing`,
`LANG=en_US.UTF-8`; see "Tests on aarch64"). The build is native-under-QEMU (`options="!pmb:crossdirect"`)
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

## Images for many devices, and updates

Packages are device independent (aarch64 + noarch); only the pmbootstrap install and export
differ per device. `build-images.sh` builds the packages once (`build-local.sh`), then for each
device runs install + export in its own pmbootstrap config and work dir, hard-linking the shared
packages in (`cp -al`), and writes `out/<device>/vera-<ver>-<device>.img.zst` + `SHA256SUMS`.
Per-device quirks are data in `images/<device>.env` (`images/default.env` documents every key).
The lite tier (phones under 2 GB RAM) is `pmbootstrap install --no-recommends`: the face unlock
and voice packages are `_pmb_recommends` of `postmarketos-ui-tessera`, so they are in every
image by default and left out by that flag (chosen over a separate "lite" UI package or
hand-edited world files: one UI package, one flag, and an installed phone can still
`apk add tessera-face sherpa-onnx tessera-voice-models tessera-voice-wake`). The shell reports
the voice assistant as not installed without them.

`publish-repo.sh` turns the built apks into a signed apk repository (index signed with the
`VERA_APK_KEY` key) for GitHub Pages; the UI package installs
`/etc/apk/repositories.d/vera.list` (URL = `_repo_url` in its APKBUILD) and
`/etc/apk/keys/vera-release.rsa.pub`, so `apk upgrade` pulls new Vera versions. Pipeline and
one-time setup: `docs/RELEASING.md`. The device-specific bits of the UI package were checked
for other phones: the splash `logo.nologo`, the THP tmpfiles line, the devfreq `*.gpu` rule and
the timesyncd fallback servers are no-ops where the kernel lacks the feature.

## Tests on aarch64

`check()` in `tessera/APKBUILD` runs the whole ctest suite. When pmbootstrap
builds for aarch64 on an x86_64 host, the chroot runs under QEMU user-mode
emulation (detected by `_emulated`: pmbootstrap links
`/usr/bin/qemu-<arch>-static` into foreign chroots). Always (QEMU or not):

- `-LE timing`: tests labelled `timing` are not run (list below). A package build
  never runs on a quiet machine: under QEMU, or on the shared native arm64 runner of
  the images workflow, where `applibrary.tst_edgegesture` failed on wall-clock
  speeds. They run in the host suite.
- `app.notes.tst_notes` runs in a separate pass that does not fail the build
  (see "Unresolved").

Under QEMU `check()` also changes, explained in the comment above `check()`:

- `TESSERA_TEST_TIMEOUT_SCALE=4`: the one knob for slow hosts. It multiplies
  test timeouts (`Session.timeoutScale` in the shell and modules,
  `KitSettings.timeoutScale` in apps) and the nested-compositor delays
  (`run-nested.sh` and `TESSERA_EVAL`).
- `-DTESSERA_TEST_IM_MODULE=none`: under QEMU, Hunspell in the virtual
  keyboard drops synthetic keys. The keyboard's own tests and
  `search.e2e_keyboard` keep `qtvirtualkeyboard`.

### Classification of the first QEMU run

The first run (Qt 6.12, musl, BusyBox) had 20 of 196 tests fail three times
each. "real" means a bug in Tessera or in the packaging. "timing" means the
test depended on wall-clock speed.

| Test | Kind | Cause, and what changed |
|---|---|---|
| `core.tst_launch` | real | LaunchGuard judged BusyBox applet symlinks (`/sbin/poweroff -> /bin/busybox`) as `busybox` and refused them. Multi-call binaries are now judged by the link name. New fake-busybox rows. |
| `keyboard.e2e_selftype` | real | The shell withheld text-input focus during the launch zoom, so the client's request to show the panel was dropped. `AppSurfaceView.focusable`; the test client asks again. It never ran on dev hosts (plugin missing). |
| `search.e2e_keyboard` | real (packaging) | The APKBUILD used `sed` to switch it to `QT_IM_MODULE=none`. That switch is now a CMake option, and this test always keeps the virtual keyboard. |
| `apps.no_member_overrides` | real | Chromium aborted (SIGTRAP) because `/dev/shm` is not writable in the build chroot. The browser adds `--disable-dev-shm-usage` when it is not writable. |
| `app.browser.tst_webengine` | real | Same Chromium abort as above. |
| `app.files.tst_filesbackend` | real | `FilesBackend::remap()` lost the open time of a renamed or moved recent, which then sorted by mtime. The open times (and hidden recents) now move with the file. |
| `app.files.tst_files` | real (test) | Alpine's Qt has QtPdf, but the tests assumed a build without it. `FilesBackend.pdfBuiltIn`; the tests cover both builds. |
| `appswitcher.tst_appswitcher` | timing | Qt printed `QUnifiedTimer::stopAnimationDriver: driver is not running`, an internal warning. `tessera-qmltest` now drops exactly that message. |
| `appswitcher.gesture_home-flick` | timing | The result depends on release velocity measured on the wall clock. Labelled `timing`. |
| `appswitcher.gesture_arc-right` | timing | The result depends on release velocity measured on the wall clock. Labelled `timing`. |
| `homescreen.tst_homescreen` | timing | Fade, peek and widget-tap checks took a single sample after a fixed wait. They now watch every frame and wait for rest. |
| `shell.tst_shell` | timing | The 60 ms test tap ended before the first rendered frame. The tap now waits for a frame. |
| `shell.nested_hidden_frames` | timing | `TESSERA_EVAL` steps ran on unscaled times, before the client was up. They are now scaled, and auto-lock is turned off so the longer timeline does not lock the idle shell. |
| `shell.nested_reap` | timing | Same as above: unscaled `TESSERA_EVAL` times, now scaled. |
| `kit.tst_kitnavigation` | timing | The reduce-motion push check took a single sample after a fixed wait. It now watches every frame. |
| `kit.tst_kitprogress` | timing | The progress animation check took a single sample after a fixed wait. It now watches every frame. |
| `kit.tst_kitoverlays` | timing | Two sheet fling tests measure finger velocity. They skip when `TESSERA_TEST_TIMEOUT_SCALE` > 1. |
| `app.contacts.tst_contacts` | timing | The list was read before it settled, the previous test's view cancelled stale delegates, and timeouts were unscaled. All three are fixed. |
| `app.weather.tst_weather` | timing | The page-dot spring check took a single sample after 50 ms. It now watches every frame. |
| `app.notes.tst_notes` | unresolved | Under QEMU, checklist taps did not toggle (see below). |

Two bugs did not show up as failures in that run: the APKBUILD hid them, or
Alpine's ICU covered them.

- Files sorted names with QCollator numeric mode. That needs ICU and a non-C
  locale, so the APKBUILD set `LANG=en_US.UTF-8` to get around it. Files,
  Contacts, Music and the Settings time-zone list now use
  `KitCollation::naturalCompare`, which is tested with the non-ICU path
  forced (`kit.tst_kitcollation`, `tst_filesbackend`).
- `AppModel` used a case-insensitive QCollator, which a Qt without ICU
  ignores, warning each time.

### Classification of the second QEMU run

After those fixes 3 tests failed three times each, and a few more failed
once. Same columns as above.

| Test | Kind | Cause, and what changed |
|---|---|---|
| `search.e2e_keyboard` | real | `Keyboard.qml` called `Qt.inputMethod.queryFocusObject()`, which QML cannot call in Qt 6 (not invokable). It runs only while the virtual keyboard's input context is loaded: on the phone, and in the package build, not on hosts without `qt6-virtualkeyboard-plugin`. `--strict` failed on the three TypeErrors; on the phone the Enter key never showed the field's type. `KeyboardEngine.focusQuery()` does the query in C++ (`tst_keyboard` covers it). The `--strict` failure of `tessera-shot` now repeats the first warnings. |
| `shell.tst_shell` | timing | The appearance cross-fade refused a snapshot older than 1.5 s; one emulated frame of the whole shell takes about that long. The age limit is multiplied by `Session.timeoutScale`, and the test prints what the shell saw at the release. |
| `homescreen.tst_homescreen` | timing | The reduce-motion fade (200 ms) is now checked by its animation running right after the tap, not by a sampled frame. The peek check skips (below). |
| `shell.tst_idleframes` | timing (test) | The auto-lock dim stage started 25 s after the last input in the middle of a frame count; the slower timeline got there. Not an idle drain: the dim fade ends (new `dimmedScreenComesToRest`). The test runs with auto-lock off and asserts nothing is running when idle. |
| `setup.tst_setup` (once) | timing | Taps on the keypad before the page's column was polished after a phase change. `typeCode()` waits for the polish. |
| `app.phone.tst_lists` (twice) | timing | The info tap landed on a Recents row still growing in (the row clips its button), and the search filter reset the contacts model while a cache-buffer row was being created (`DelegateModel::cancel: index out range`). The tests wait for the row and for the list to fill. |
| `app.contacts.tst_contacts` (once) | timing (unconfirmed) | A contact tap in "add to contact" mode did not push. Not reproducible natively; the test now waits for the stack, the list and its first row to be at rest. |

### Not run under QEMU

Labelled `timing` (`ctest -L timing` lists them):
`appswitcher.gesture_flick-home`, `gesture_medium-flick`, `gesture_home-flick`,
`gesture_arc-right`, `gesture_close-card` and `gesture_hard-stop` depend on
release velocity. `gesture_relaunch`, `gesture_tap-stop` and
`gesture_quick-grab` depend on pauses of 30 to 60 ms. They run on hardware
and on the development hosts.

Skipped inside a test when `TESSERA_TEST_TIMEOUT_SCALE` > 1:
`KitOverlays::test_sheetFlingDownDismisses` and
`test_sheetNotDismissibleSpringsBack` (finger velocity), and
`HomeScreen::test_peekBlurGrowsBeforeCommit` (the peek grows between 0.15 s
and 0.5 s of holding; a host slower than one frame in those 350 ms has no
frame to show it in).

### Unresolved

`app.notes.tst_notes`: in all three QEMU runs, tapping a checklist circle left
the item unchecked, and an already checked disc never settled at full size.
These are `test_tappingACheckboxTogglesIt`, `test_tapBetweenItemsTogglesNearest`,
`test_undoCheckboxToggle`, `test_redo` and `test_checkedCircleUsesTheFilledDisc`.
The geometry test for the same circles passes. The failure does not reproduce
on x86_64 with Qt 6.10, also not on one CPU next to busy loops, with
`QT_IM_MODULE=none`, or at scale 10.

The tests now wait for the toggle. On failure they print the circle's rect,
its checked and pressed state, the disc's opacity and scale, and the mouse
areas under the tap. The first native aarch64 build (images workflow, GitHub's
arm64 runner) fails the same way, so it is not emulation: the box's MouseArea
never sees the press (`pressed false`). That makes it a bug on the phone too
(Alpine, Qt 6.12): issue #32. The file runs in a pass that does not fail the
build on any arch until it is fixed.

### Failed once under QEMU, passed on retry

`shell.tst_idleframes`, `app.calendar.tst_calendar`,
`app.messages.tst_messages`, `app.phone.tst_lists`, `app.browser.tst_browser`
and `keyboard.tst_keyboard` (its failures were the QUnifiedTimer warning, now
filtered). `--repeat until-pass:3` retries a failing test up to twice. A test
that fails three times fails the build.

### Coverage gaps under QEMU

- Typing through the virtual keyboard into text fields outside the keyboard
  module (`QT_IM_MODULE=none` there). Verify typing on the phone.
- The nine `timing` gestures, the two Kit fling functions, the home screen
  peek and Notes' checklist taps (see above).
- WebEngine pages are not exercised beyond the app's own mock-engine tests.

### glibc / GNU userland audit

Checked for musl, BusyBox and no-ICU assumptions:

- Process tools: no `ps`, `ip`, `pgrep`, `stat`, `date` or `readlink -f` is
  called from C++. The shell scripts use only options that BusyBox has.
- `/proc`: `/proc/<pid>/stat` is parsed after the last `)`, and `boot_id`
  is read as text.
- Passwords and accounts: `getpwuid` only, so no NSS is needed (musl reads
  `/etc/passwd`).
- `explicit_bzero` exists in musl.
- No `strerror_r`, `iconv`, `setlocale` or `nl_langinfo`.
- Fixed:
  - Collation: QCollator numeric mode and case-insensitive collators
    (above).
  - LaunchGuard and BusyBox symlinks (above).
  - `apps.imports` used GNU `sed \U` and `grep --include`. It now uses awk
    and find.
  - `legal.names` needs GNU grep. Before, it reported "clean" when grep
    rejected its options; it now fails.
  - Files' Compress needs bsdtar, since BusyBox has `unzip` but no `zip`.
    `libarchive-tools` is now a dependency of `tessera-app-files` and a
    checkdepend, so `zipRoundTrip` runs in the package check.
- Still needs GNU tools on purpose: `legal.names` (GNU grep, a checkdepend).

## Session and helper tests

Shell tests with fakes for tessera, systemctl, D-Bus, xwayland-satellite
and the cgroup tree; they run on any host:

```sh
sh shell/session/tests/session_env_test.sh shell/session [busybox sh]
sh packaging/pmos/tests/session_boost_test.sh packaging/pmos/postmarketos-ui-tessera/tessera-session-boost [busybox sh]
```

(`shell/session/tests/session_env_test.sh` is in ctest as `shell.session_env`; it also covers
`tessera-xwayland` standing down when the compositor offers `xdg_wm_base` v1 and the session log
going to the journal.) The others are not in ctest yet (registration requested in `docs/core-requests/packaging.md`).

## Notes

- The URL and maintainer e-mail are placeholders (`example.invalid`).
- The tarball's sha512 is `SKIP` in the repo (the face models have real sums);
  `pmbootstrap checksum` fills them all in the staged copy only.
- Not yet reviewed by pmaports maintainers: this is a local/out-of-tree package
  set, not a merge request.
