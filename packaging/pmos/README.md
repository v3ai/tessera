# postmarketOS packaging

Two packages:

- `tessera/` - the shell (binary, QML modules, `tessera-session`, PAM service
  `tessera`) plus the `tessera-tools` subpackage (`tessera-shot`,
  `tessera-testclient`).
- `postmarketos-ui-tessera/` - the pmOS UI meta package: depends on `tessera` and
  the system services it talks to (NetworkManager, ModemManager, BlueZ, upower,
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

## Tests not run on aarch64

`check()` skips 10 of 53 tests (the `_skip_tests` regex in the APKBUILD), so the
package build gives no aarch64 coverage of them. The cause under QEMU is not
known (emulation timing, Alpine Qt/musl, or a real bug); keyboard-focus failures
(`activeFocus` staying false) could also appear on the phone.

- applibrary.tst_applibrary
- search.tst_search
- osd.tst_osd
- setup.tst_setup
- homescreen.tst_homescreen
- appswitcher.gesture_flick-home
- appswitcher.gesture_medium-flick
- appswitcher.gesture_close-card
- appswitcher.gesture_relaunch
- appswitcher.gesture_tap-stop

TODO: the module owners should reproduce these on the device or a native
aarch64 runner. Drop the last three appswitcher entries from the regex once the
trunk fixes for them are merged.

## Notes

- The URL and maintainer e-mail are placeholders (`example.invalid`).
- `sha512sums="SKIP"` in the repo; `pmbootstrap checksum` fills them in the
  staged copy only.
- Not yet reviewed by pmaports maintainers: this is a local/out-of-tree package
  set, not a merge request.
