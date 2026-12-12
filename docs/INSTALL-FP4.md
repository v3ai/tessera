# Installing Vera on the Fairphone 4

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
fastboot erase dtbo_a                 # required: see below
pmbootstrap flasher flash_vbmeta      # optional: see below
fastboot reboot
```

**Erasing `dtbo` is required, before the first boot.** With the stock Android
`dtbo` present, the bootloader applies its overlays to the mainline device tree,
that fails, and it drops into fastboot without resetting (Fairphone ABL
`LinuxLoader.c`: a returning `BootLinux` falls through to fastboot). Erasing it
makes the bootloader use the device tree appended to the kernel. The original
`dtbo` is in Fairphone's factory image if you go back to Android.

**After a failed boot, restart into fastboot before testing anything.** When a
boot fails and the phone falls back to fastboot by itself, every `fastboot boot`
in that session fails with `Failed to load/authenticate boot image: Load Error`,
whatever the image (verified on a real FP4, 2026-12-01; the boot state handed to
the keymaster is apparently accepted once per power-on). Run
`fastboot reboot bootloader` first, then `fastboot boot boot.img` works.

**The vbmeta step is optional.** postmarketOS's own FP4 procedure does not flash
vbmeta: on an unlocked FP4 the bootloader accepts the boot image with the stock
vbmeta (it shows the unlocked warning and boots). The verification-disabled
vbmeta also works; it was used on the first device that booted Vera.

Plain fastboot equivalent (FP4 is A/B; pmOS boots slot `a`):

```sh
fastboot set_active a
fastboot flash boot_a  boot.img
fastboot flash userdata fairphone-fp4.img        # sparse image, flashed as-is
fastboot erase dtbo_a                            # required (see above)
fastboot flash vbmeta_a vbmeta-disabled.img      # optional (see above)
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
To test a boot image without flashing it: `fastboot reboot bootloader`, then
`fastboot boot boot.img` (RAM only).

The partitions pmOS uses on the FP4: `boot_a`/`boot_b` (kernel), `userdata`
(rootfs, ext4 with a 512 MB `/boot` inside the image: `deviceinfo_boot_size` is 512 MB),
`vbmeta_*` gets the verification-disabled image. The Android `super`
partition and modem/firmware partitions are not touched. To go back to Android
use Fairphone's official recovery image / "Fairphone OS installer".

## 3. First boot

- First boot takes about a minute (initramfs unlocks and resizes the rootfs;
  the screen shows the postmarketOS splash, then the Vera lock screen /
  first-run setup).
- User: `user`, **password `147147`** (also the lock screen passcode: the PAM
  service `tessera` checks the account password). SSH over USB networking:
  `ssh user@172.16.42.1` (the phone is the DHCP server, the PC gets 172.16.42.2).
- Change the passcode (= the account password, also used for SSH and the console):
  Settings > Passcode. Settings goes through the setuid helper
  `/usr/libexec/tessera/tessera-chauthtok` and the PAM service `tessera-passwd`, which
  accept 4 or more digits. Over SSH, `passwd` works too, but the distribution's own
  `passwd` rules want at least 6 characters. Use digits only: the lock keypad has no
  letters. The lock screen follows immediately because it uses PAM.
  Forgot it? It is also the SSH password, so the way back in is `sudo passwd user` from
  an SSH session that is still open, or reflashing.
- Time: the phone has no usable battery-backed clock, so after a reboot it shows the
  last saved time until `systemd-timesyncd` reaches an NTP server. Connect Wi-Fi or
  mobile data once and check `timedatectl` (`System clock synchronized: yes`).
- Wi-Fi: `nmcli device wifi connect <SSID> password <pw>` over USB networking.
- Expected: Vera lock screen, swipe up, home screen. Status bar clears the
  waterdrop notch. If the screen stays black, SSH in and read the log (below).

## 4. Updating Vera

From the build host (aarch64 packages are in `$(pmbootstrap config work)/packages/`):

```sh
packaging/pmos/build-local.sh                  # commit first; builds tessera + UI package
pmbootstrap sideload --host 172.16.42.1 --user user tessera postmarketos-ui-tessera \
    tessera-face tessera-appimage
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
| `tessera-app-music` | Music | [v3ai/music](https://github.com/v3ai/music) (YouTube Music, downloads, lyrics); its AppImage, preinstalled (needs `tessera-appimage`) |
| `tessera-app-calendar` | Calendar | |
| `tessera-app-reminders` | Reminders | |
| `tessera-app-bash` | Bash | bash in the foot terminal; hides foot's own three launchers (`apk del` brings them back) |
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

## 4b. Apps from AppImages

Vera runs AppImages as ordinary apps. They must be built for aarch64 (arm64); an x86_64
AppImage is refused with "built for x86-64 PCs". Download one on the phone (Browser offers
**Install** when an AppImage download finishes) or copy it over, then tap it in Files and tap
**Install App**. It appears on the Home Screen and in the App Library with its own icon and name.

To delete it, remove it from the Home Screen ("Delete App") or use Settings > Downloaded Apps.
On the phone the apps run in a Debian-based runtime (`tessera-appimage-runtime`)
through bubblewrap; both come with `tessera-appimage`.

By hand over SSH:

```sh
tessera-appimage list                       # installed AppImages and their ids
tessera-appimage info FILE.AppImage         # architecture, type 2?, runs here?
tessera-appimage run --dry-run <id>         # the command that would start the app
tessera-appimage remove <id>
apk info -vv | grep appimage                # tessera-appimage, tessera-appimage-runtime
```

Not needed? `sudo apk del tessera-appimage tessera-appimage-runtime` removes AppImage support.

## 4c. Face unlock models

`tessera-face` carries the face engine and its two models (YuNet detector, SFace
recogniser, from the OpenCV model zoo; licences in `/usr/share/licenses/tessera-face/`).
Nothing is downloaded on the phone. Face data stays in `~/.local/share/tessera/face/`.

## 5. Logs

Vera runs under tinydm, which redirects the session output to a file:

```sh
less ~/.local/state/tinydm.log        # current session (stdout + stderr of tessera)
less ~/.local/state/tinydm.log.old    # previous session
journalctl -b -u tinydm               # service start/stop, crashes, restarts
journalctl --user -b                  # user services: pipewire, wireplumber, dbus, feedbackd ...
systemctl --user status tessera-session.target graphical-session.target xdg-desktop-portal
journalctl --user -b -u tessera-xwayland -u tessera-faced -u xdg-desktop-portal-gtk
journalctl -b -u ModemManager -u NetworkManager -u bluetooth
dmesg | tail -n 100                   # kernel (needs sudo)
```

More verbose Vera logging: add to `/etc/tessera/session.conf` (read by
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
- **eSIM**: Settings > Mobile Data > eSIM adds and switches eSIMs (`lpac`). Not tried on a phone yet. To move a
  number from another phone, ask the carrier for a new eSIM code for this one (they may want the EID, shown there, and the
  IMEI, in About): the eSIM in the old phone cannot be copied. The camera has no autofocus, so typing the
  details can be quicker than scanning. Check from a terminal with
  `LPAC_APDU=qmi_qrtr LPAC_APDU_QMI_UIM_SLOT=2 lpac chip info`, log: `journalctl --user | grep tessera.esim`.
- Suspend and wake-on-call/alarm are supported by the kernel but occasionally
  fail to wake the display; the shell has no suspend logic of its own yet.
- Fingerprint (side button), NFC and the FM radio are unsupported.
- GPU: freedreno (Adreno 619) on mainline; blur effects may cost frames
  (`docs/DEVICE.md`, item 8).
- Vera itself: first hardware boot, so cutout/corner values, power-key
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
`tinydm.service` starts Vera). `pmbootstrap export` produces no vbmeta image;
the release attaches `vbmeta-disabled.img` (optional, see above).
