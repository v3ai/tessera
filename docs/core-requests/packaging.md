# Packaging requests

What the packaging group (packaging/, shell/session/) needs from the shell, core,
services, settings and the Android work. Interfaces packaging provides are listed at
the end; they are the contract the other groups code against.

## Android in the image: tessera-android-images, first-boot init (done)

- New aport `packaging/pmos/tessera-android-images` (aarch64): Waydroid's VANILLA system + MAINLINE vendor images in
  `/usr/share/waydroid-extra/images`, the F-Droid APK in `/usr/share/tessera/android/store`, `SOURCES` (origins,
  licences, source links) in `/usr/share/licenses`. Pinned by URL + sha512 (+ the upstream SHA-256 in `prepare()`).
  Recommended by `postmarketos-ui-tessera` (`_pmb_recommends`); built by `build-local.sh` without `--force`.
- `tessera-android`: `tessera-android-init.service` / `/etc/init.d/tessera-android-init` run
  `tessera-android-setup firstboot` before the container service (enabled by preset and post-install).
- Helper: `vanilla` is offline when the packaged images exist (and deletes earlier downloads), `gapps` downloads next
  to them through `tessera-waydroid-init --download`, `firstboot` initialises once and never uses the network. The
  packaged store APK is used in place when it matches the pinned SHA-256.
- Tests: `packaging.android_setup` (bundled / gapps beside bundled / back to vanilla / firstboot / the units),
  `packaging.android_download` (`--download`).
- Details, sizes, licences: `packaging/pmos/README.md`, "Android apps".

## Android setup: download wrapper and the bundled store (done)
- Status: done (packaging/android, APKBUILD `android()`; ctest `packaging.android_setup`, `packaging.android_download`)
- `tessera-android` installs `/usr/libexec/tessera/tessera-waydroid-init` next to the setup helper (python3, loads
  waydroid's package from `/usr/lib/waydroid` and replaces its image download: 60 s stall timeout, resume, six
  attempts, flushed progress; falls back to plain unbuffered `waydroid` when that package is not there). New
  depends: `python3` (waydroid needs it anyway), `curl` (the store download).
- The helper's new lines: `stage=download image=<system|vendor> total=<bytes>`, `retry=<n>/<max> <reason>`,
  `stage=store`, `store=ready <path>` / `store=failed <reason>`; `error=4 <why>` now carries the reason (no network,
  damaged download, no space). A second run ends a first one that is still going (`/run/tessera-android-setup.pid`).
- F-Droid (GPL-3.0-or-later) is downloaded from f-droid.org by the helper, pinned by version code and SHA-256 in the
  helper (`store_version`, `store_sha256`), to `/var/lib/tessera/android/store/F-Droid.apk`; the shell installs it with
  `waydroid app install`. It is not in the package and not redistributed by Tessera. To update the pin: new version
  code and `sha256sum` of `https://f-droid.org/repo/org.fdroid.fdroid_<code>.apk`.

## Install the session files from shell/CMakeLists.txt and register their tests
- Status: done (shell/CMakeLists.txt installs them, plus `tessera-x11.conf` for tmpfiles.d; ctest `shell.session_env`, `packaging.android_setup`; the APKBUILD no longer installs them by hand)
- Need: in `shell/CMakeLists.txt`:
  ```cmake
  install(FILES session/tessera-session.target session/tessera-xwayland.service
          DESTINATION ${CMAKE_INSTALL_PREFIX}/lib/systemd/user)
  install(PROGRAMS session/tessera-xwayland DESTINATION ${CMAKE_INSTALL_LIBEXECDIR}/tessera)
  install(FILES session/tessera-portals.conf DESTINATION ${CMAKE_INSTALL_DATADIR}/xdg-desktop-portal)
  add_test(NAME shell.session_env
           COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/session/tests/session_env_test.sh"
                   "${CMAKE_CURRENT_SOURCE_DIR}/session")
  set_tests_properties(shell.session_env PROPERTIES LABELS shell)
  ```
  and, wherever packaging tests should live (root CMakeLists or a `packaging/CMakeLists.txt`):
  ```cmake
  add_test(NAME packaging.android_setup
           COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/android/tests/android_setup_test.sh"
                   "${CMAKE_SOURCE_DIR}/packaging/android/tessera-android-setup")
  set_tests_properties(packaging.android_setup PROPERTIES LABELS packaging)
  ```
  The `tessera` APKBUILD already has `python3` in `checkdepends` for `shell.session_env`
  (the test makes real Unix sockets with it; without python3 it prints SKIP and passes).
- Why: a desktop `cmake --install` should give the same session as the package; the two
  scripts are behavioural tests (fake tessera/systemctl/waydroid) and pass on the host
  (dash, `busybox sh`, bash).
- Workaround meanwhile: `packaging/pmos/tessera/APKBUILD` `package()` installs the four
  session files from the source tree; the tests are run by hand
  (`sh shell/session/tests/session_env_test.sh shell/session`,
  `sh packaging/android/tests/android_setup_test.sh packaging/android/tessera-android-setup`).
  Once CMake installs them, drop the four `install` lines from `package()`.

## Do not hand the compositor's eglfs environment to apps (core AppModel, shell main)
- Status: done (childEnvironment drops every `QT_QPA_EGLFS_*`, TESSERA_SESSION, TESSERA_SOCKET; main.cpp unsets `QT_QPA_EGLFS_*` and TESSERA_SESSION after the first frame, since eglfs reads some while it creates the window surface)
- Need: (1) `AppModel::childEnvironment()` removes every variable starting with
  `QT_QPA_EGLFS_` (today it misses `QT_QPA_EGLFS_KMS_ATOMIC`), plus `TESSERA_SESSION` and
  `TESSERA_SOCKET`. (2) `shell/main.cpp` `qunsetenv`s `QT_QPA_EGLFS_*` and `TESSERA_SESSION`
  once `QGuiApplication` exists, so no child (QProcess, `--exec`) inherits them.
- Why: device evidence, `session/app-launch-environ-messages.txt`: a shell-launched app had
  `QT_QPA_EGLFS_KMS_ATOMIC=1` and `TESSERA_SESSION=1` in its environment. Apps given the
  compositor environment try to drive DRM themselves:
  `Failed to commit atomic request (code=-13)` (SUMMARY.md, apps-compositor-env pass).
- Proposed API: none.
- Workaround meanwhile: `tessera-session` passes the eglfs variables to the tessera process
  only (`env(1)`), passes the socket as `--socket` (not `TESSERA_SOCKET`), and imports into
  systemd --user / D-Bus activation only an explicit list of client variables
  (`SESSION_VARS` in the script) with client values (`QT_QPA_PLATFORM=wayland`).

## X11 apps: give launched apps DISPLAY when xwayland-satellite runs (core AppModel)
- Status: done (DISPLAY from TESSERA_X11_DISPLAY, else from the display file). Integration note: tessera runs xwayland-satellite itself when it finds the binary and then writes the display file; `tessera-xwayland` steps aside when that file names a display whose lock is held, so only one X server runs
- Need: `AppModel::childEnvironment()` currently removes `DISPLAY`. When the file
  `$XDG_RUNTIME_DIR/tessera-xwayland-display` exists, set `DISPLAY` to its first line
  (e.g. `:0`); otherwise keep removing it.
- Why: X11-only apps (and Waydroid-adjacent tools) need the X display that
  `tessera-xwayland.service` starts.
- Proposed API: read the file at launch time (it appears a moment after the session starts
  and disappears when the X server stops). The same value is in the systemd --user and
  D-Bus activation environments as `DISPLAY`.
- Workaround meanwhile: apps started by systemd or D-Bus activation get `DISPLAY`;
  shell-launched apps run Wayland only.

## tessera-faced: D-Bus activation through systemd, install path (services)
- Status: done (services installs the daemon to libexec/tessera, models from share/tessera/face, and the activation file now has SystemdService=tessera-faced.service)
- Need: `share/dbus-1/services/org.tessera.FaceEngine1.service` with
  `Exec=/usr/libexec/tessera/tessera-faced` **and** `SystemdService=tessera-faced.service`;
  install the daemon to `${CMAKE_INSTALL_LIBEXECDIR}/tessera/tessera-faced` (or leave it in
  `build/bin/tessera-faced`); models looked up in `/usr/share/tessera/face`
  (`face_detection_yunet_2023mar.onnx`, `face_recognition_sface_2021dec.onnx`).
- Why: packaging ships the systemd user unit `tessera-faced.service` (Type=dbus,
  BusName=org.tessera.FaceEngine1, NoNewPrivileges, AF_UNIX/AF_NETLINK only, stops with the
  graphical session), so the daemon runs in its own unit and is logged under its name.
- Workaround meanwhile: the `tessera-face` split function moves whatever cmake installed,
  falls back to `build/bin/tessera-faced`, writes the D-Bus service file if none was
  installed and appends `SystemdService=` when it is missing.

## tessera-chauthtok install path (services)
- Status: done (services installs it to libexec/tessera; the APKBUILD sets 4755)
- Need: the helper at `usr/libexec/tessera/tessera-chauthtok` after `cmake --install`
  (plain 0755; packaging sets 4755 root:root), or in `build/bin/tessera-chauthtok`.
- Why: `options="suid"`, `chmod 4755` in `package()` (biometrics PK-2).
- Workaround meanwhile: `package()` installs it from `build/bin` when cmake did not, and
  prints an abuild warning when neither exists.

## Network time: SetTime is refused while NTP is on (services)
- Status: open (information for the cellular-time work, device bug P2)
- Need: none from packaging. The polkit rule `50-tessera-time.rules` lets the active
  session user call `org.freedesktop.timedate1` `SetTime`, `SetTimezone`, `SetNTP` without a
  password. Note that timedated refuses `SetTime` with
  `org.freedesktop.timedate1.AutomaticTimeSyncEnabled` while NTP is enabled; systemd-timesyncd
  is enabled on the image. Setting the clock from the modem therefore needs
  `SetNTP(false)`, `SetTime`, `SetNTP(true)` (timesyncd then keeps syncing when online), or
  only `SetTimezone` from the network.
- Workaround meanwhile: timesyncd syncs as soon as the phone is online.

## Register the session boost test (root CMakeLists)
- Status: done (integrate/round3): ctest `packaging.session_boost`.
- Need: next to `packaging.android_setup` in the root `CMakeLists.txt`:
  ```cmake
  add_test(NAME packaging.session_boost
           COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/session_boost_test.sh"
                   "${CMAKE_SOURCE_DIR}/packaging/pmos/postmarketos-ui-tessera/tessera-session-boost")
  set_tests_properties(packaging.session_boost PROPERTIES LABELS "packaging" TIMEOUT 60)
  ```
- Why: `tessera-session-boost` (the uclamp touch boost run by tinydm.service, README
  "Device tuning") is tested against a fake cgroup tree; it passes under dash and
  `busybox sh` and needs nothing but a shell.
- Workaround meanwhile: run by hand.

## Apps should be the OOM killer's first choice, not the compositor (core AppModel)
- Status: done (integrate/round3): `AppModel::startCommand()` writes 200 to the child's
  `/proc/self/oom_score_adj` before exec (`tst_launch` checks a real child).
- Need: in `AppModel::startCommand()`, give each launched app a higher
  `oom_score_adj` than the compositor, e.g. a `QProcess::setChildProcessModifier`
  that writes `200` to `/proc/self/oom_score_adj` before exec (raising it needs no
  privilege; the double-forked app keeps it).
- Why: the first device run had tessera at 603 MB RSS, the largest process, with every
  app at 190-340 MB. The kernel OOM killer picks by RSS + `oom_score_adj`, so under
  memory pressure it kills tessera, i.e. the whole session, before any app.
  systemd-oomd works per cgroup and the whole session is one cgroup (tinydm.service),
  which the packaging now marks `ManagedOOMPreference=avoid`; inside it only the kernel
  decides.
- Proposed API: none (private to the launcher).
- Workaround meanwhile: none on the packaging side; `OOMScoreAdjust=` on tinydm.service
  would be inherited by every app and change nothing between them.

## Do not render while the panel is off (shell / power)
- Status: partly done (integrate/round3): the smaller step below is in (core `Clock` stops its 1 s
  tick while `ShellState.screenOn` is false and refreshes `now` on wake). Holding the render loop or
  DPMS off through KMS is still open.
- Need: while `ShellState.screenOn` is false, the output window should not render or page
  flip (e.g. skip `update()`/hold the render loop, or DPMS off through KMS), and render
  once on wake.
- Why: the panel goes dark through the backlight (Display writes brightness 0); the CRTC
  stays on, so any property change still renders and flips a full frame of the shell:
  each `Clock` tick, each status bar change, and until this branch four `Media.position`
  ticks a second during music in the pocket. An invisible `Text` whose text changes
  renders a frame on Qt 6.10 as well (measured: 8 frames in 2 s for a 4 Hz change of a
  hidden item). services now stops its own ticks and sensor reports while the screen is off.
  Measured on the whole nested shell (home screen, real backends, 10 s idle, screen off):
  1.1 frames/s with or without music, i.e. the remaining frames come from `Clock.now`
  (1 s timer, the home screen's clock widgets), not from services.
- Smaller step (core Clock): `Clock._timer.running: !frozen && ShellState.screenOn`, and
  `now = new Date()` on `screenOnChanged`; that alone removes the screen-off frames.
- Proposed API: none.

## Interfaces packaging provides
- **Session environment** (tessera-session): in systemd --user and the D-Bus activation
  environment while a session runs: `WAYLAND_DISPLAY`, `XDG_CURRENT_DESKTOP=Tessera`,
  `XDG_SESSION_TYPE=wayland`, `XDG_SESSION_DESKTOP` (from tinydm), `QT_QPA_PLATFORM=wayland`,
  `GDK_BACKEND=wayland`, `SDL_VIDEODRIVER=wayland`, `CLUTTER_BACKEND=wayland`,
  `MOZ_ENABLE_WAYLAND=1`. `tessera-session.target` (user) is active while tessera runs and
  BindsTo `graphical-session.target`; user units that need the session use
  `PartOf=graphical-session.target` / `After=graphical-session.target`.
- **X display** (tessera-xwayland.service): `DISPLAY=:N` in systemd --user and D-Bus
  activation, and `$XDG_RUNTIME_DIR/tessera-xwayland-display` containing `:N`.
- **Portals**: `/usr/share/xdg-desktop-portal/tessera-portals.conf`, gtk backend for file
  chooser, app chooser, settings, print, notification; Inhibit, Screenshot, ScreenCast,
  RemoteDesktop, InputCapture, GlobalShortcuts, Background, Wallpaper are "none".
- **Android setup** (android group): `pkexec /usr/libexec/tessera/tessera-android-setup
  vanilla|gapps`, polkit action `org.tessera.android.setup`, allowed without a password for
  the active local session user. Runs `waydroid init -s VANILLA|GAPPS` (`-f` when Waydroid
  was initialised before, after stopping the container), then enables and (re)starts
  `waydroid-container`. Stdout: `tessera-android-setup: stage=init variant=<v> source=<bundled|download>`, `stage=skip <reason>` (argument `firstboot`: nothing to do),
  `stage=container`, `stage=done`, with waydroid's own output (download progress lines such
  as `[Downloading] 120.54 MB/1007.42 MB`, `\r`-separated) in between. Stderr on failure:
  `tessera-android-setup: error=<code> <message>`. Exit: 0 done, 1 usage, 2 not root,
  3 waydroid missing, 4 `waydroid init` failed, 5 container service failed. The user
  session (`waydroid session start`, app launch) is not part of the helper.
- **Passcode**: `/etc/pam.d/tessera` (`auth required pam_unix.so nodelay`),
  `/etc/pam.d/tessera-passwd` (`password required pam_unix.so sha512 shadow minlen=4`),
  `/usr/libexec/tessera/tessera-chauthtok` mode 4755 root.
- **Face**: package `tessera-face`: daemon, D-Bus service, user unit, models and licences
  in `/usr/share/tessera/face/`, licences also in `/usr/share/licenses/tessera-face/`.
