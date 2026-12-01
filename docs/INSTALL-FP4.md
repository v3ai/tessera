# Installing Tessera on the Fairphone 4

Status: images build and the package test suite passes under QEMU, but nothing
has been booted on real hardware yet. Steps marked VERIFY come from the
postmarketOS and Fairphone documentation and were not exercised by us. Flashing
wipes the phone. Back up first.

## 1. Unlock the bootloader (Fairphone's official flow)

1. Update to the latest Fairphone OS first (Settings > System > System update);
   the firmware blobs postmarketOS needs come from that vendor firmware state.
2. Enable developer options (Settings > About phone > tap "Build number" 7x),
   then in Developer options enable **OEM unlocking** and **USB debugging**.
3. Get your unlock code from Fairphone: open the support page
   "Unlocking the bootloader of your Fairphone" (fairphone.com/support), enter
   the phone's IMEI/serial as asked, and receive the **unlock code by e-mail**.
   (On FP4 the code is bound to the device; each code works only for its phone.)
4. Reboot to the bootloader: `adb reboot bootloader` (or power off, then hold
   Volume Down + Power).
5. On the PC (`android-tools`, package `fastboot`):
   ```sh
   fastboot devices                       # the phone must be listed
   fastboot flashing unlock               # confirm on the phone with the volume keys
   ```
   Follow Fairphone's instructions if they require the code at this step
   (`fastboot oem unlock <code>` on older models; FP4 uses the on-device
   confirmation, and the code is only needed for the web flow). VERIFY against
   the current Fairphone page. Unlocking factory-resets the phone and the screen
   shows an "unlocked bootloader" warning at every boot (normal).
6. Boot Android once more and re-enable nothing; you are done with Android.

## 2. Flash

Images are in `tessera-fp4-image/` (see end of this file for what was built):
`boot.img` (kernel + initramfs, goes to the boot partition) and
`fairphone-fp4.img` (rootfs, goes to `userdata`), exported by `pmbootstrap export`.

Reboot to the bootloader and verify `fastboot devices`, then either use
pmbootstrap or plain fastboot.

pmbootstrap (recommended; it knows the slots and sparse format):

```sh
pmbootstrap flasher flash_rootfs --partition userdata
pmbootstrap flasher flash_kernel
pmbootstrap flasher flash_vbmeta      # required: disables verified boot
fastboot erase dtbo_a                 # required: see below
fastboot reboot
```

**Erasing `dtbo` is required** (postmarketOS wiki): the stock Android device-tree
overlays in `dtbo` do not apply to the mainline device tree. Erase it for the
active slot (`dtbo_a`). The original `dtbo` is in Fairphone's factory image if
you go back to Android.

**Open issue (2026-12-01):** on the first real FP4, `fastboot boot boot.img` fails
with `Failed to load/authenticate boot image: Load Error` even with vbmeta
disabled and dtbo erased. The release ships `fp4-boot-tests.tar.zst` (five
boot-image variants plus `run-tests.sh`, RAM-boot only) to find which property
the bootloader rejects.

**The vbmeta step is required.** The stock Android `vbmeta` still verifies the
boot partition; without a verification-disabled vbmeta the bootloader rejects
the postmarketOS boot image and the phone keeps dropping back into fastboot.

Plain fastboot equivalent (FP4 is A/B; pmOS boots slot `a`):

```sh
fastboot set_active a
fastboot flash boot_a  boot.img
fastboot flash userdata fairphone-fp4.img        # sparse image, flashed as-is
fastboot flash vbmeta_a vbmeta-disabled.img      # required (see above)
fastboot erase dtbo_a                            # required (see above)
fastboot reboot
```

`vbmeta-disabled.img` is attached to each release. It is the image
`pmbootstrap flasher flash_vbmeta` generates:
`avbtool make_vbmeta_image --flags 2 --padding_size 4096 --output vbmeta-disabled.img`
(flags 2 = verification disabled, no descriptors).

If the phone still returns to fastboot, check the slot state:

```sh
fastboot getvar all 2>&1 | grep -E 'unlocked|current-slot|slot-unbootable|slot-retry-count|slot-successful'
```

`unlocked: yes`, `current-slot: a`, `slot-unbootable:a: no` are expected.
`fastboot set_active a` resets a slot the bootloader marked unbootable.

The partitions pmOS uses on the FP4: `boot_a`/`boot_b` (kernel), `userdata`
(rootfs, ext4 with a 512 MB `/boot` inside the image: `deviceinfo_boot_size` is 512 MB),
`vbmeta_*` gets the verification-disabled image. The Android `super`
partition and modem/firmware partitions are not touched. To go back to Android
use Fairphone's official recovery image / "Fairphone OS installer".

## 3. First boot

- First boot takes about a minute (initramfs unlocks and resizes the rootfs;
  the screen shows the postmarketOS splash, then the Tessera lock screen /
  first-run setup).
- User: `user`, **password `147147`** (also the lock screen passcode: the PAM
  service `tessera` checks the account password). SSH over USB networking:
  `ssh user@172.16.42.1` (the phone is the DHCP server, the PC gets 172.16.42.2).
- Change the password: `ssh user@172.16.42.1`, then `passwd`. Use digits only (any length):
  the lock keypad has no letters; confirm with its OK key.
  The lock screen follows immediately because it uses PAM. There is no settings UI for
  the passcode yet. It is on by default when the PAM service is installed; to disable it
  set `passcode=false` under `[lock]` in `~/.config/tessera/lockscreen.conf`.
- Wi-Fi: `nmcli device wifi connect <SSID> password <pw>` over USB networking.
- Expected: Tessera lock screen, swipe up, home screen. Status bar clears the
  waterdrop notch. If the screen stays black, SSH in and read the log (below).

## 4. Updating Tessera

From the build host (aarch64 packages are in `$(pmbootstrap config work)/packages/`):

```sh
packaging/pmos/build-local.sh                  # commit first; builds tessera + UI package
pmbootstrap sideload --host 172.16.42.1 --user user tessera postmarketos-ui-tessera
ssh user@172.16.42.1 'sudo systemctl restart tinydm'     # restarts the session
```

`pmbootstrap sideload` copies the apks over SSH and installs them with apk. If
that fails (no pmbootstrap sideload support in your setup), copy
`packages/edge/aarch64/tessera-*.apk` with `scp` and run
`sudo apk add --allow-untrusted /tmp/tessera-*.apk` on the phone.

## 4a. Apps: install and remove

`postmarketos-ui-tessera` pulls in the core apps. Each app is its own package
(`tessera-app-<name>`) on top of the shared toolkit `tessera-kit`, so any of them can be
removed or re-added over SSH (`ssh user@172.16.42.1`):

| Package | App | Notes |
|---|---|---|
| `tessera-app-phone` | Phone | ModemManager, callaudiod |
| `tessera-app-messages` | Messages | SMS over ModemManager |
| `tessera-app-contacts` | Contacts | |
| `tessera-app-settings` | Settings | NetworkManager, BlueZ, upower |
| `tessera-app-camera` | Camera | libcamera, GStreamer, PipeWire |
| `tessera-app-photos` | Photos | |
| `tessera-app-clock` | Clock | alarms, timers |
| `tessera-app-browser` | Browser | Qt WebEngine (large) |
| `tessera-app-files` | Files | no PDF preview (no Qt PDF in Alpine); PDFs open via xdg-open |
| `tessera-app-calculator` | Calculator | |
| `tessera-app-notes` | Notes | |
| `tessera-app-weather` | Weather | needs network |
| `tessera-app-music` | Music | Qt Multimedia, GStreamer |
| `tessera-app-calendar` | Calendar | |
| `tessera-app-reminders` | Reminders | |
| `tessera-dev-apps` | Kit Gallery, app template | developer apps, not installed by default |

```sh
sudo apk add tessera-app-browser          # install (or re-install) one app
sudo apk del tessera-app-browser          # remove it; the launcher entry disappears
apk info -vv | grep '^tessera'            # what is installed
```

`apk del` of an app keeps `tessera-kit` and the shell. Because `postmarketos-ui-tessera`
depends on the core apps, apk removes that meta package together with the app (it lists
this before asking). That is harmless, but to keep the rest of the UI pinned, install the
pieces you want explicitly first:

```sh
sudo apk add tessera tessera-kit tessera-app-phone tessera-app-messages ...   # the apps you keep
sudo apk del postmarketos-ui-tessera tessera-app-browser
```

(The system services the meta package pulled in stay installed.)

## 5. Logs

Tessera runs under tinydm, which redirects the session output to a file:

```sh
less ~/.local/state/tinydm.log        # current session (stdout + stderr of tessera)
less ~/.local/state/tinydm.log.old    # previous session
journalctl -b -u tinydm               # service start/stop, crashes, restarts
journalctl --user -b                  # user services: pipewire, wireplumber, dbus, feedbackd ...
journalctl -b -u ModemManager -u NetworkManager -u bluetooth
dmesg | tail -n 100                   # kernel (needs sudo)
```

More verbose Tessera logging: add to `/etc/tessera/session.conf` (read by
`tessera-session`):

```sh
QT_LOGGING_RULES="tessera.*.debug=true"
TESSERA_SHOW_TOUCHES=1
```

then `sudo systemctl restart tinydm`. To run by hand from SSH, stop the session
first (`sudo systemctl stop tinydm`) and start `tessera-session` from the
physical VT; see `docs/DEVICE.md` for the bring-up checklist.

## 6. Known FP4 hardware caveats (postmarketOS, status as presented at FOSDEM 2026)

- **Calls**: voice calls work, but **call audio routing is fragile**: the
  modem audio path (callaudiod / ModemManager) sometimes needs the speaker or
  earpiece toggled once per call, and the earpiece volume is low. Bluetooth call
  audio is untested. Test calls with an emergency-capable SIM only as a
  secondary phone: do not rely on this as your only phone.
- **Camera**: the rear/front cameras are only partly supported (libcamera
  work in progress); **autofocus does not work**, photos are fixed-focus and
  soft. The Camera app (`tessera-app-camera`) uses libcamera through GStreamer/PipeWire and
  shows "No camera available" when the pipeline cannot start.
- Cellular data and SMS work via ModemManager; the SIM may need an APN set once.
- Suspend and wake-on-call/alarm are supported by the kernel but occasionally
  fail to wake the display; the shell has no suspend logic of its own yet.
- Fingerprint (side button), NFC and the FM radio are unsupported.
- GPU: freedreno (Adreno 619) on mainline; blur effects may cost frames
  (`docs/DEVICE.md`, item 8).
- Tessera itself: first hardware boot, so cutout/corner values, power-key
  handling and the on-screen keyboard are unverified (`docs/DEVICE.md` VERIFY items).

## Untested on aarch64

See `packaging/pmos/README.md` ("Tests not run on aarch64") for the tests the package
build skips under QEMU, if any.

## Built images (this repository state)

`/home/rhett/projects/cld/tessera-fp4-image/` (symlinks made by `pmbootstrap export`
into the pmbootstrap work dir): `boot.img` (27 MB), `fairphone-fp4.img`
(1.36 GB rootfs, sparse-flashable), `initramfs`, `vmlinuz`, `dtbs/`. Built with
`pmbootstrap install --password 147147 --add postmarketos-ui-tessera` (edge,
systemd, `ui = none`: the UI package comes in as an extra package, so
`tinydm.service` starts Tessera). No `vbmeta.img` is produced; the vbmeta line
above is only needed if the bootloader rejects the boot image.
