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
fastboot reboot
```

Plain fastboot equivalent (FP4 is A/B; pmOS boots slot `a`):

```sh
fastboot set_active a
fastboot flash boot_a  boot.img
fastboot flash userdata fairphone-fp4.img        # sparse image, flashed as-is
fastboot flash vbmeta_a --disable-verity --disable-verification vbmeta.img   # only if the bootloader refuses to boot, VERIFY
fastboot reboot
```

The partitions pmOS uses on the FP4: `boot_a`/`boot_b` (kernel), `userdata`
(rootfs, ext4 with a 512 MB `/boot` inside the image: `deviceinfo_boot_size` is 512 MB),
`vbmeta_*` is left alone unless verification blocks boot. The Android `super`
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
  soft. Tessera ships no camera app.
- Cellular data and SMS work via ModemManager; the SIM may need an APN set once.
- Suspend and wake-on-call/alarm are supported by the kernel but occasionally
  fail to wake the display; the shell has no suspend logic of its own yet.
- Fingerprint (side button), NFC and the FM radio are unsupported.
- GPU: freedreno (Adreno 619) on mainline; blur effects may cost frames
  (`docs/DEVICE.md`, item 8).
- Tessera itself: first hardware boot, so cutout/corner values, power-key
  handling and the on-screen keyboard are unverified (`docs/DEVICE.md` VERIFY items).

## Untested on aarch64

The package build runs the test suite under QEMU, where 10 of 53 tests are
skipped, so these have no aarch64 coverage yet: applibrary.tst_applibrary,
search.tst_search, osd.tst_osd, setup.tst_setup, homescreen.tst_homescreen and
appswitcher.gesture_{flick-home,medium-flick,close-card,relaunch,tap-stop}.
Keyboard focus in search, setup and overlays in particular may misbehave on the
phone; please report it. See `packaging/pmos/README.md`.

## Built images (this repository state)

`/home/rhett/projects/cld/tessera-fp4-image/` (symlinks made by `pmbootstrap export`
into the pmbootstrap work dir): `boot.img` (27 MB), `fairphone-fp4.img`
(1.36 GB rootfs, sparse-flashable), `initramfs`, `vmlinuz`, `dtbs/`. Built with
`pmbootstrap install --password 147147 --add postmarketos-ui-tessera` (edge,
systemd, `ui = none`: the UI package comes in as an extra package, so
`tinydm.service` starts Tessera). No `vbmeta.img` is produced; the vbmeta line
above is only needed if the bootloader rejects the boot image.
