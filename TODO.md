# To do

Open items with their current status, so work can pick up where it stopped. Move an item to
**Done** with the commit or release that finished it; drop it from Done after the next release.
Last updated 2026-12-12.

## Waiting on information from the phone

- [ ] **Web installer: FP4 install fails at "Write the system"** (0.7.5).
  `Bootloader replied with FAIL: Requested download size is more than max allowed` on
  `fastboot flash userdata`; set_active, erase dtbo_a and the kernel (boot_a) steps before it
  worked.
  - Checked: replayed the installer's exact path on the real `vera-0.7.5-fairphone-fp4.img`
    (sparse, 963 328 blocks of 4 KiB, 9 274 chunks): `site/js/flash.js` piece size
    `min(64 MiB, limit/4)` -> `site/js/sparse.js` `rechunk()` -> `site/vendor/fastboot.mjs`
    `splitBlob(blob, min(limit, 1 GiB))`. For limits 128 MiB .. 1 GiB every download stays under
    the limit (largest margin 3.5 KB at 128 MiB). So the splitting is not it.
  - Real but not the cause here: fastboot.js `splitBlob` checks a chunk's data against the
    space left without counting that chunk's 12-byte header or the closing 12-byte skip chunk,
    so a download can exceed the limit by up to 24 bytes. Worth fixing anyway (see Installer
    hardening below).
  - Remaining explanations: (a) the phone reports a `max-download-size` the installer reads
    differently from what it enforces (fastboot.js parses it as hex and caps at 1 GiB; a
    decimal answer would read as huge -> 1 GiB downloads); (b) the bootloader was in a bad
    state (see the next item: from the command line it then refused normal commands).
  - Need: the installer log line starting `connected:` (it records `maxDownload`) and the lines
    before the failure; and `fastboot getvar all` (see next item).
- [ ] **FP4 bootloader refusing commands from the command line** (after the failed web install).
  `fastboot set_active a` -> `unknown command`; `fastboot erase dtbo_a` -> `Check device
  console.`; `fastboot flash boot_a` -> "boot_a partition size: 0", then the transfer hung. A
  working FP4 bootloader accepts all of these (the web installer did, minutes before), so the
  bootloader was not answering normally.
  - Try: restart fully into the bootloader (hold Volume Down + Power until it reboots; close
    the installer tab so nothing else holds the USB device), then the same commands. Command
    line `fastboot` splits the 2.7 GB userdata image itself.
  - Need, after that restart: `fastboot getvar all 2>&1 | grep -iE "max-download|unlocked|current-slot|slot-count|is-userspace|partition-size:(boot_a|userdata)|version-bootloader"`
    (`is-userspace: yes` would mean fastbootd, not the bootloader).
- [ ] **No audio** (FP4, 0.7.5). Not found in code yet; which sounds are missing is not known.
  - What the image has: `postmarketos-ui-tessera` hard-depends on pipewire, pipewire-pulse,
    wireplumber, postmarketos-base-ui-audio, callaudiod, feedbackd. Vera does not start or
    check the PipeWire user services (left to postmarketOS presets / socket activation;
    `shell/session/tessera-session.target` does not want them). Nothing FP4-specific (UCM,
    q6 firmware) is added by Vera; that comes from device-fairphone-fp4.
  - Vera hides a missing server: the volume control (`modules/services/src/audio.cpp`
    161-214, also `apps/settings/src/audioservice.cpp` 54-76) picks `wpctl`/`pactl` only by
    whether the program exists and ignores exit codes, so with PipeWire down the slider looks
    fine and does nothing.
  - Not implemented at all: ringtone, notification and lock sounds (`apps/settings/README.md`
    53, 170: no consumer, no sound assets). If "no audio" means "the phone does not ring",
    that is this (see Features).
  - Known FP4 caveat: call audio routing is fragile (`docs/INSTALL-FP4.md` 244-247).
  - Need, on the phone: `systemctl --user status pipewire wireplumber pipewire-pulse --no-pager | head -30; wpctl status | head -40; aplay -l; wpctl get-volume @DEFAULT_AUDIO_SINK@`
    and `pw-play /usr/share/sounds/freedesktop/stereo/bell.oga` (sound or not), plus which
    sound is missing (media/volume clicks, calls, ringtone/notifications).
    `docs/device-testing/vera-report.sh` collects most of it.
- [ ] **Search bar sometimes "glitches down below where you can reach it"**. Not reproduced.
  - Checked: the pull-down search field (`modules/search/qml/SearchOverlay.qml`, header at
    `safeArea.top + spacing.xs`) and the App Library search bar (`modules/applibrary/qml/
    AppLibrary.qml` 435, `safeArea.top + spacing.s`) are both at fixed positions; only the
    results list depends on the keyboard. The home screen's Search pill (`HomeScreen.qml`
    579, `pillY + dockSlide`) moves at most 24 pt down while it fades out towards Today / the
    App Library, so it can sit lower if the pager ever rests between pages.
  - Need: which search bar (pull-down search, App Library, the Search pill above the dock),
    what was done just before, ideally a screenshot or screen recording.

## To check on the phone

- [ ] **Music (v3ai/music)**: starts (GTK/Flutter in the Debian runtime), plays, keeps playing with
  the screen off, shows on the lock screen and in Control Center (its own MPRIS), "play music" by
  voice opens it. Test image: the `image-fairphone-fp4` artifact of images run 48423604001
  (branch `apps/music-appimage`), or `sudo apk upgrade` after the next release.
  - Follow-ups: v3ai/music has no LICENSE file (the package says `license="custom"`); bump
    `pkgver` + sha512 in `packaging/pmos/tessera-app-music/APKBUILD` for each music release
    (could be automated); songs in `~/Music` have no player any more.

- [ ] **eSIM on a real phone** (Settings > Mobile Data > eSIM, built and tested against a fake `lpac` only):
  does the chip answer (`LPAC_APDU=qmi_qrtr LPAC_APDU_QMI_UIM_SLOT=2 lpac chip info`), does a carrier's code install, does the
  network come up after "Use This eSIM" without a restart (ModemManager must notice the card change), and does the
  modem go back to the physical SIM. Can the fixed-focus camera read a QR code from a screen?

## Open questions

- [ ] The lock screen's own 10 s blank (`PowerController.lockedTimeoutMs`) is unchanged by the
  2 min auto-lock default; longer too?

## Bugs

- [ ] **Images that do not build** (failed for 0.7.3 and 0.7.5, not caused by those releases):
  - Pixel 3a XL (`google-bonito`): "Selected kernel (stable) is not valid for device
    google-bonito"; needs a `packaging/pmos/images/google-bonito.env` with the right `KERNEL`.
  - Librem 5 (`purism-librem5`): apk install into the rootfs fails with exit 5 (a package or
    dependency conflict); the detailed pmbootstrap log is not uploaded. Upload
    `work/log.txt` on failure, then look.
  - Poco F1 (`xiaomi-beryllium`): 0.7.5 died on a pmaports download 502 (twice); the 0.7.3
    failure was never looked at. Re-run it once on its own.
- [ ] **Qt 6.12.1 JIT**: Vera runs JavaScript in the interpreter on Qt 6.12.1 only
  (`modules/core/src/qtquirks.h`; the shell, Kit app host, tessera-qmltest, tessera-shot).
  That release's V4 JIT miscompiles hot JS functions (lock screen swipe, OSD toast text and
  wallpaper tilt broke; all pass with `QV4_FORCE_INTERPRETER=1`; likely qtdeclarative
  5f22a7236a). Follow-ups: report upstream with a small reproducer; drop the rule once
  postmarketOS ships a fixed Qt; check on the phone that the interpreter costs nothing visible.

## Features and polish

- [ ] **Turning the phone sideways** (planned, not started). Today the sensor side works
  (`modules/services/src/rotation.cpp` -> `ShellState.orientation`, rotation lock tile in Control
  Center) but nothing reads the orientation: the screen never turns
  (`docs/core-requests/services-system.md` deferred it). Plan, as the specs already describe
  (`docs/specs/foundations.md` 170-176: shell stays portrait, apps rotate):
  0. On the phone first: does the FP4 report an accelerometer at all? `monitor-sensor`,
     `busctl introspect net.hadess.SensorProxy /net/hadess/SensorProxy`, `ls /sys/bus/iio/devices/*/in_accel*`.
     Qualcomm phones often have the sensors behind the sensor hub (hexagonrpcd), not IIO; the
     shell's capability probe (`devicecapabilities.cpp` 490-507) only looks at IIO, so it
     may need to trust iio-sensor-proxy instead. Check the mount matrix (does "right-up" mean right-up).
  1. Edge swipes compute direction in screen space (`EdgeSwipeArea.qml`, `AppSwitcher.qml`):
     map through the rotated parent first.
  2. Core: desktop key `X-Tessera-Orientations=portrait|all|landscape` (default portrait),
     `org.tessera.Shell1.SetOrientations`, landscape configure size and landscape safe area
     (44 pt sides, 0 top, 21 bottom) in `AppWindowModel`.
  3. Shell (`shell/Main.qml`): a `uiOrientation` that is 0 when locked, rotation-locked, on the
     home screen / switcher / call screen or for portrait-only apps; rotate the app, switcher
     and keyboard slots (the output stays portrait; touch already maps through items); status bar
     hidden in landscape.
  4. Kit: `AppWindow.supportedOrientations`; Photos and Browser first; Camera stays portrait.
  5. Later: landscape keyboard height, Control Center / Notification Center in landscape, cross-fade.
  Tests: tst_edgetoedge, tst_surfacetouch, tst_edgeswipearea, tst_shell with `orientation = 90`.
- [ ] **SSH in Settings, over Wi-Fi, with its own random password** (planned, not started).
  - Today: sshd (openssh-server-pam) is on in every image; the pmOS firewall
    (`/etc/nftables.d/50_ssh.nft`) probably already accepts port 22 on Wi-Fi as well as USB
    (to confirm on the phone: `nft list ruleset`), so `ssh user@<phone's Wi-Fi address>` may
    already work; the password is the account password = lock-screen passcode (147147 until
    setup changes it).
  - Plan: a separate password, generated on the phone at first boot (never in the image: every
    download would share it), 16 characters `xxxx-xxxx-xxxx-xxxx`, root-only in
    `/var/lib/tessera/ssh/password`; sshd's PAM stack (`/etc/pam.d/sshd`) checks it with
    `pam_exec` + a small checker instead of the account password (keys keep working; sudo still
    asks for the passcode). A setuid helper `tessera-sshctl` (pattern: tessera-chauthtok) with
    status / reveal / regenerate / SSH on-off / Wi-Fi on-off (an nftables drop-in, off by
    default; USB stays on). Settings > Developer > SSH: switches for SSH and "Allow over Wi-Fi",
    the password behind the passcode with Show and Regenerate, and the `ssh user@...` lines for
    USB and Wi-Fi. Docs, setup and installer texts that say "the passcode is the SSH password"
    change.
  - Decision needed: after this, the passcode no longer logs in over SSH (only the generated
    password or a key); phones that upgrade get a password generated and a notification.
- [ ] **apt instead of apk** (question, not planned). apk is postmarketOS's (Alpine's) package
  manager and the system is built from apk packages against musl; apt and Debian packages
  need a Debian-based system (glibc). Options: (a) keep postmarketOS and add apt for extra apps
  through the Debian runtime Vera already ships for AppImages (a distrobox-like "Debian apps"
  container: `apt install` inside, apps appear on the Home Screen); (b) port Vera to a Debian
  base (Mobian / Droidian for the FP4): .deb packaging, image builds with debos, kernel and
  firmware from that project, every device re-validated: a large project. (a) is the realistic one.

- [ ] **Power-off slider closer to iOS** (`modules/power/qml/PowerSlider.qml`, `PowerSheet.qml`):
  the look and feel of "slide to power off": knob, track, label shimmer, how the rest of the
  sheet fades as the knob moves, the commit. Compare side by side with the reference and list
  the differences first. Not started.
- [ ] **Ringtone, notification and lock sounds**: none are played today (settings keys exist
  without a consumer, no sound assets). Needs original sounds (no third-party phone sounds,
  AGENTS.md) and a player through feedbackd or PipeWire.
- [ ] **Volume control should notice a missing audio server** instead of failing silently
  (`modules/services/src/audio.cpp`): check exit codes, expose "unavailable".
- [ ] **Installer hardening** (`site/js/flash.js`, `site/vendor/fastboot.mjs`): count the chunk
  and closing skip headers when packing downloads (up to 24 bytes over today), keep a safety
  margin under `max-download-size`, and log the parsed limit next to the raw answer. After the
  FP4 log above shows the real cause.
- [ ] **Home pager on the phone**: check the catch / no-jump paging on the FP4 and read the
  `pagingspeed release hand-off` log line; the first-tick spring stall (left out of 0.7.4) only
  if it shows.

- [ ] **eSIM, next**: two SIMs at once, adding from a picture of a QR code, carrier push (SM-DS discovery), an
  eSIM step in the setup assistant.

## Housekeeping

- [ ] Delete the `v0.7.4` tag (its package build failed on Qt 6.12.1; no 0.7.4 release exists).

## Done

- 2026-12-09, 0.7.5 (`ed0bac5`, release with 18 phone images; apk repository serves 0.7.5):
  - Home pager moves like one sheet: catch a moving page, no jump at the start of a swipe,
    resampled finger, App Library backdrop follows the pager, Today page drawn ahead (PR #48).
  - Web installer offers every phone with a release image; phone list no longer stuck on
    "Loading"; the list opens below the box.
  - Qt 6.12.1 JIT workaround (PR #49).
  - Release repo deploy waits until the run lists its Pages artifact (`ef0b88d`): the 0.7.5
    deploy failed three times on "No artifacts named github-pages" before it went through.
- 2026-12-09: Music is v3ai/music, preinstalled from its arm64 AppImage (PR #51, on main): the
  package `tessera-app-music` 1.4.23 replaces the built-in app of the same package name;
  `tessera-appimage install --system` adds preinstalled AppImages (no Delete App). The arm64
  package build and the FP4 image passed (images run 48423604001).
- 2026-12-09: screen turns off after 2 min by default instead of 30 s (PR #50, on main).
- 2026-12-09: this list (`TODO.md`).
