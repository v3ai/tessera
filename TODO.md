# To do

Open items with their current status, so work can pick up where it stopped. Move an item to
**Done** with the commit or release that finished it; drop it from Done after the next release.
Last updated 2026-12-15.

## In progress

- [ ] **Ubuntu base: apt, our own kernel, no postmarketOS** (decided 2026-12-13; design in
  `docs/OS-BASE.md`). On main: kernel, Fairphone 4 firmware and device package, all .debs, image
  builder, apt repository scripts, CI; `packaging/pmos`, apk and pmbootstrap are gone.
  - **First image built 2026-12-13** (`images.yml` run 49150301982, commit 4390412; artifact
    `image-fairphone-fp4`, kept until 2026-12-27). Compared with the 0.7.5 boot image, which starts
    on a real phone: same header, addresses, page size and device tree.
  - **First start on the phone, 2026-12-14** (run 49360862937): the splash, then a black screen. Cause:
    `vera-session.service` killed its own session (systemd hangs up the terminal before every command of
    a unit, so the `ExecStartPost=` commands sent it SIGHUP). Fixed; the same image with the fixed units
    reaches the welcome screen in a virtual machine (`boot-test.yml`). Do not flash that image again.
  - **Flash next:** `images.yml` run 49638255328 (commit ff13617, artifact `image-fairphone-fp4`, kept until
    2026-12-29): apps on the GPU through the rebuilt qt6-wayland. In the virtual machine: welcome screen,
    `client buffers: linux-dmabuf-unstable-v1`, no restarts (boot-test run 49645763086). Do not flash runs
    49606865648 or 49624351693 (the first draws apps on the CPU, the second crashes the session).
  - The welcome greeting shows empty boxes for one script: a font is missing from the Ubuntu image
    (`qt.text.font.db: OpenType support missing for "Inter", script 11`).
  - **Started on the phone 2026-12-15** (run 49401946795, commit aa244f0): boots to the shell, which draws on
    the GPU at 60 fps, but slower than 0.7.5 in apps. The phone's report: every app has `gpu=0` (no
    /dev/dri open), `client buffers: Qt default`, Mesa `failed to create dri2 screen` in each app.
    Music first shows a larger layout, then fits the screen (cause not known yet; a `WAYLAND_DEBUG`
    capture was asked for). hexagonrpcd writes 1672 journal lines in 6 min; 81voltd fails.
  - `boot-test.yml` starts a finished image in a virtual machine and keeps its journal and pictures of the
    screen (`gh workflow run boot-test.yml -f run=<images run>`). To do: make it a step of `images.yml`,
    so an image that does not reach the welcome screen fails the build.
  - **Apps draw on the CPU** (confirmed on the phone): Ubuntu's `qt6-wayland` is built without the
    linux-dmabuf client buffer plugin (its configure test runs before EGL is looked for: "Failed because
    EGL::EGL not found" in the Debian build log), and Mesa 26 lacks what Qt's default one needs
    (`EGL_WL_bind_wayland_display`). Fixed by `packaging/deb/qt6-wayland` (Ubuntu's source plus a
    one-line patch, the "qt-wayland" part of `images.yml`); that plugin version also stops without
    the extension unless `QT_WAYLAND_IGNORE_BIND_DISPLAY=1`, which the shell now sets; with that set,
    `wayland-egl` must not be loaded (it crashed the session on the first app buffer: boot-test run
    49633711783, 21 restarts). Check on the phone: `session.log` says
    `client buffers: linux-dmabuf-unstable-v1` and apps have /dev/dri open.
  - The kernel can freeze before the splash on some starts of the Fairphone 4 (MDSS reset, 7 of 44 in the
    report): carry sm6350-mainline/linux pull request 16 in `packaging/kernel/qcom-sm6350`.
  - Next: (1) flash it on the Fairphone 4 (the test phone may be erased) and note here what works;
    (2) SSH with its own password (below); (3) only then a release.
  - The website is deployed by hand (`pages.yml`) and describes the newest release, not the Ubuntu
    images. Put the push trigger back after the first release on the new base.
  - Phones running the old images cannot upgrade, they must be flashed again (data is erased).
  - Only the Fairphone 4 has an image. Others need a kernel per SoC family
    (`packaging/kernel/<soc>`) and a device package; Snapdragon 845 (OnePlus 6/6T, SHIFT6mq, Poco
    F1) would bring several phones at once.
  - Lost for now: the quad-Bayer patch of libcamera 0.8 (Ubuntu has 0.7).
  - Known limits of this Fairphone 4 kernel, from reading its device tree: no call audio, no
    microphone or earpiece, no hardware video decoding.
  - Decided 2026-12-13: the images keep Fairphone's proprietary firmware (from FairBlobs, which
    states no licence). It stays out of any apt repository.
  - Updates that change only the initramfs do not rewrite the boot partition; kernel updates do.

- [ ] **Rename the repository to `v3ai/vera`, with the first Ubuntu release** (decided 2026-12-13).
  Not while a build runs. GitHub redirects the repository's links, but not its Pages address.
  1. `gh repo rename vera -R v3ai/tessera`; never create another repository named `tessera`.
  2. Replace `v3ai/tessera` and `v3ai.github.io/tessera` in the tree (`git grep`: README, docs,
     `site/`, `site/js/release.js` `REPO`, `packaging/apt/vera.sources`, the phone package).
  3. Update the website's text: "Not Android" (built on Ubuntu 26.04, `apt` updates it, a new Vera
     is flashed) and "Phones" (which phones have an image, what is untested). Put the push trigger
     back in `pages.yml`, deploy it and try the web installer at `v3ai.github.io/vera/`.
  4. New public repository `v3ai.github.io` with pages under `tessera/` that forward to the new
     address (`index.html`, `flash.html`).
  Package, program and D-Bus names stay `tessera`.
- [ ] **Updates without reflashing: signing key and Vera's apt repository** (on hold by decision,
  2026-12-13: until then a new Vera means flashing, which erases the phone). The scripts and the
  workflow job exist and were tried with a throwaway key only. To turn it on:
  1. `packaging/apt/gen-key.sh`; private half into the secret `VERA_APT_KEY` and an offline backup,
     public half committed as `packaging/apt/vera-archive-keyring.asc` (`docs/RELEASING.md`).
  2. Bring the package `vera-archive-keyring` back (key, `vera.sources`, `vera.pref`): it was in
     `packaging/deb/tessera-phone` until the commit "packaging: hold the Vera apt repository"; add it to
     `tessera-phone`'s Depends and to the checks of `build-image.sh`.
  3. `images.yml`, job `repo`: also on tags. Texts: RELEASING, INSTALL*, OS-BASE, site/index.html.
  4. Phones flashed before that need the key installed by hand, or one more flash.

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

- [ ] **Music (v3ai/music)**: starts (runs on the host libraries on the Ubuntu base), plays, keeps playing with
  the screen off, shows on the lock screen and in Control Center (its own MPRIS), "play music" by
  voice opens it. Needs the first Ubuntu image.
  - Follow-ups: v3ai/music has no LICENSE file (the package says `license="custom"`); bump
    `version` + sha512 in `packaging/deb/tessera-app-music/sources` for each music release
    (could be automated); songs in `~/Music` have no player any more.

- [ ] **Icon packs** (Settings > Home Screen > Icon Pack, docs/ICON-PACKS.md): downloading a pack on the phone, the
  Home Screen following at once, the icon styles (dark, tinted) next to a pack.
- [ ] **eSIM on a real phone** (Settings > Mobile Data > eSIM, built and tested against a fake `lpac` only):
  does the chip answer (`LPAC_APDU=qmi_qrtr LPAC_APDU_QMI_UIM_SLOT=2 lpac chip info`), does a carrier's code install, does the
  network come up after "Use This eSIM" without a restart (ModemManager must notice the card change), and does the
  modem go back to the physical SIM. Can the fixed-focus camera read a QR code from a screen?

## Open questions

- [ ] The lock screen's own 10 s blank (`PowerController.lockedTimeoutMs`) is unchanged by the
  2 min auto-lock default; longer too?

## Bugs

- [ ] **Qt 6.12.1 JIT**: Vera runs JavaScript in the interpreter on Qt 6.12.1 only
  (`modules/core/src/qtquirks.h`; the shell, Kit app host, tessera-qmltest, tessera-shot).
  That release's V4 JIT miscompiles hot JS functions (lock screen swipe, OSD toast text and
  wallpaper tilt broke; all pass with `QV4_FORCE_INTERPRETER=1`; likely qtdeclarative
  5f22a7236a). Follow-ups: report upstream with a small reproducer; the
  Ubuntu base has Qt 6.10, so the rule does not apply there.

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
- [ ] **SSH in Settings, over Wi-Fi, with its own random password** (next after the first image).
  - Today: SSH is on in every image and reachable over USB only (nftables rules of
    `packaging/deb/tessera-phone`); the password is the account password = lock-screen passcode
    (147147 until setup changes it).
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
  - Decided 2026-12-13: the SSH password is not the passcode; the passcode no longer logs in over
    SSH (only the generated password or a key).

- [ ] **Power-off slider: check on the phone** that the light over the label and the fade are smooth
  while dragging (restyled 2026-12-14, only seen on a computer). The pictures in
  `modules/power/screens/` still show the old one.
- [ ] **Voice assistant back on by default** (switched off for now, 2026-12-14): `voice.enabled` in
  `modules/core/src/livesettings.*` and the fallback in `apps/settings/qml/VeraPage.qml`. Turn it on by
  hand in Settings > Vera. Its speech files (about 100 MB) are still in the image: keyboard dictation uses them.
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

- 2026-12-14: power-off slider restyled (bigger knob, shorter inset track that shrinks behind the knob, soft light over
  the label, the rest of the screen fades and darkens with the knob); the voice assistant is off by default.
- 2026-12-14: icon packs, added from a GitHub project in Settings (Vera packs and Android launcher packs), and the
  icon style (default, dark, automatic, tinted) is a setting. In the image of run 49360862937.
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
