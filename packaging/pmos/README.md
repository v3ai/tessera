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
  is installed by `tessera`. It also ships the Tessera boot splash (below).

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
