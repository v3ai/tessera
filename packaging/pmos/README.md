# postmarketOS packaging

Two source packages:

- `tessera/` - the shell (binary, QML modules, `tessera-session`, PAM service
  `tessera`) plus subpackages: `tessera-tools` (`tessera-shot`,
  `tessera-testclient`), `tessera-kit` (Tessera.Kit toolkit), one
  `tessera-app-<name>` per app (browser, calculator, calendar, camera, clock,
  contacts, files, messages, music, notes, phone, photos, reminders, settings,
  weather; each depends on `tessera-kit` plus its own runtime deps) and
  `tessera-dev-apps` (Kit Gallery, app template; nothing depends on it).
  calendar and contacts are `DEV` in their CMakeLists, so the build passes
  `-DTESSERA_INSTALL_DEV_APPS=ON`.
- `postmarketos-ui-tessera/` - the pmOS UI meta package: depends on `tessera`, the 15
  `tessera-app-*` packages and the system services it talks to (NetworkManager, ModemManager, BlueZ, upower,
  feedbackd, iio-sensor-proxy, callaudiod, PipeWire/WirePlumber), starts the
  session with **tinydm** (as the sway/weston/cage UIs do; `tinydm.service`
  autologs the default user in on tty1 through PAM, giving a logind session
  with DRM/input access), ships a udev rule making backlight and torch LEDs
  writable by group `video`, and puts the default user in `video`, `input`,
  `feedbackd`. `/etc/pam.d/tessera` (lock screen passcode = account password)
  is installed by `tessera`.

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

## Notes

- The URL and maintainer e-mail are placeholders (`example.invalid`).
- `sha512sums="SKIP"` in the repo; `pmbootstrap checksum` fills them in the
  staged copy only.
- Not yet reviewed by pmaports maintainers: this is a local/out-of-tree package
  set, not a merge request.
