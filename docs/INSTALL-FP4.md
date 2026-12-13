# Installing Vera on the Fairphone 4

Status: Vera's images are Ubuntu 26.04 with our own kernel (docs/OS-BASE.md). **They have not
been booted on a real phone yet.** An earlier Vera for this phone (postmarketOS-based, since
replaced) did boot on a real Fairphone 4, and the fastboot steps below are the ones it used. Steps
marked VERIFY come from Fairphone's documentation and were not exercised by us.

**If the phone runs an earlier Vera, flash it again with this guide.** There is no upgrade from the
old images to the Ubuntu ones, and flashing erases everything on the phone. Back up first.

## 1. Unlock the bootloader (Fairphone's official flow)

1. Update to the latest Fairphone OS first (Settings > System > System update);
   the firmware Vera needs (modem, Wi-Fi, GPU) is the one that state matches.
2. Enable developer options (Settings > About phone > tap "Build number" 7x),
   then in Developer options enable **OEM unlocking** and **USB debugging**.
3. Get your unlock code from Fairphone: open the support page
   "Unlocking the bootloader of your Fairphone" (fairphone.com/support), enter
   the phone's IMEI/serial as asked, and receive the **unlock code by e-mail**.
   (On FP4 the code is bound to the device; each code works only for its phone.)
4. Reboot to the bootloader: `adb reboot bootloader` (or power off, then hold
   Volume Down + Power).
5. On the PC (package `fastboot` on Ubuntu):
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

Download the two files of the [newest release](https://github.com/v3ai/tessera/releases) and
unpack them with `zstd -d`: `vera-X.Y.Z-fairphone-fp4-boot.img.zst` (kernel and initramfs in an
Android boot image, goes to the boot partition) and `vera-X.Y.Z-fairphone-fp4.img.zst` (the root
file system as an Android sparse image, goes to `userdata`). The web installer
(docs/WEB-INSTALLER.md) does the same steps from the browser.

Reboot to the bootloader and check `fastboot devices`, then:

```sh
fastboot set_active a
fastboot erase dtbo_a                 # required: see below
fastboot flash boot_a   vera-X.Y.Z-fairphone-fp4-boot.img
fastboot flash userdata vera-X.Y.Z-fairphone-fp4.img        # sparse image, flashed as-is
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
`fastboot reboot bootloader` first, then `fastboot boot vera-X.Y.Z-fairphone-fp4-boot.img` works.

**vbmeta is not flashed.** On an unlocked FP4 the bootloader accepts the boot image with the
stock vbmeta (it shows the unlocked warning and boots). If a bootloader still refuses, a vbmeta
image with verification disabled
(`avbtool make_vbmeta_image --flags 2 --padding_size 4096 --output vbmeta-disabled.img`, then
`fastboot flash vbmeta_a vbmeta-disabled.img`) is the fallback.

If the phone still returns to fastboot, check the slot state:

```sh
fastboot getvar all 2>&1 | grep -E 'unlocked|current-slot|slot-unbootable|slot-retry-count|slot-successful'
```

`unlocked: yes`, `current-slot: a`, `slot-unbootable:a: no` are expected.
`fastboot set_active a` resets a slot the bootloader marked unbootable.
To test a boot image without flashing it: `fastboot reboot bootloader`, then
`fastboot boot vera-X.Y.Z-fairphone-fp4-boot.img` (RAM only).

Partitions: `boot_a`/`boot_b` (kernel; the image is made for a 96 MiB partition), `userdata`
(root file system: ext4, label `vera-root`, `/boot` inside it, grown to the whole partition on the
first start). The Android `super` partition and modem/firmware partitions are not touched. To go
back to Android use Fairphone's official recovery image / "Fairphone OS installer".

## 3. First boot

- First boot takes about a minute (the initramfs grows the root file system to
  the partition; the screen shows Vera's splash, then the lock screen /
  first-run setup).
- User: `user`, **password `147147`** (also the lock screen passcode: the PAM
  service `tessera` checks the account password). SSH over USB networking:
  `ssh user@172.16.42.1` (the phone is the DHCP server, the PC gets 172.16.42.2).
- Change the passcode (= the account password, also used for SSH and the console):
  Settings > Passcode. Settings goes through the setuid helper
  `/usr/libexec/tessera/tessera-chauthtok` and the PAM service `tessera-passwd`, which
  accept 4 or more digits. Over SSH, `passwd` works too, but the distribution's own
  `passwd` rules want a longer password. Use digits only: the lock keypad has no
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

The phone updates over the network from the signed apt repository
(`https://v3ai.github.io/tessera/apt`, set up by `vera-archive-keyring`):

```sh
ssh user@172.16.42.1 'sudo apt update && sudo apt full-upgrade'
```

Kernel updates rewrite the boot image themselves (`qcom-phone-utils`). Restart the session with
`sudo systemctl restart vera-session` (or reboot) to run a new shell.

To try a package you built, copy the `.deb` files with `scp` (build: `packaging/deb/build.sh`,
docs/HOST-DEPS.md) and install them with `sudo apt install ./tessera_*.deb`.

## 4a. Apps: install and remove

`tessera-phone` pulls in the core apps. Each app is its own package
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
| `tessera-app-files` | Files | |
| `tessera-app-calculator` | Calculator | |
| `tessera-app-notes` | Notes | |
| `tessera-app-weather` | Weather | needs network |
| `tessera-app-music` | Music | [v3ai/music](https://github.com/v3ai/music) (YouTube Music, downloads, lyrics); its AppImage, preinstalled (needs `tessera-appimage`) |
| `tessera-app-calendar` | Calendar | |
| `tessera-app-reminders` | Reminders | |
| `tessera-app-bash` | Bash | bash in the foot terminal; hides foot's own three launchers (removing it brings them back) |
| `tessera-dev-apps` | Kit Gallery, app template | developer apps, not installed by default |

```sh
sudo apt install tessera-app-browser      # install (or re-install) one app
sudo apt remove tessera-app-browser       # remove it; the launcher entry disappears
dpkg -l 'tessera*' 'vera-*'               # what is installed
```

Removing an app keeps `tessera-kit` and the shell. Because `tessera-phone` depends on the core
apps, `apt remove` of an app removes that meta package too (apt lists this before asking). That is
harmless, but `sudo apt-mark manual tessera tessera-kit tessera-app-phone ...` first keeps the
rest of the UI from being offered by `apt autoremove`.

## 4b. Apps from AppImages

Vera runs AppImages as ordinary apps. They must be built for aarch64 (arm64); an x86_64
AppImage is refused with "built for x86-64 PCs". Download one on the phone (Browser offers
**Install** when an AppImage download finishes) or copy it over, then tap it in Files and tap
**Install App**. It appears on the Home Screen and in the App Library with its own icon and name.

To delete it, remove it from the Home Screen ("Delete App") or use Settings > Downloaded Apps.
On the phone the apps run directly on Ubuntu's libraries (`tessera-appimage`).

By hand over SSH:

```sh
tessera-appimage list                       # installed AppImages and their ids
tessera-appimage info FILE.AppImage         # architecture, type 2?, runs here?
tessera-appimage run --dry-run <id>         # the command that would start the app
tessera-appimage remove <id>
dpkg -l 'tessera-appimage*'                 # what is installed
```

Not needed? `sudo apt remove tessera-appimage` removes AppImage support.

## 4c. Face unlock models

`tessera-face` carries the face engine and its two models (YuNet detector, SFace
recogniser, from the OpenCV model zoo; licences in `/usr/share/doc/tessera-face/`).
Nothing is downloaded on the phone. Face data stays in `~/.local/share/tessera/face/`.

## 5. Logs

Vera runs as the system service `vera-session.service`; the shell's output goes to a file and to
the journal:

```sh
less ~/.local/state/tessera/session.log   # current session (stdout + stderr of tessera)
journalctl -b -u vera-session             # service start/stop, crashes, restarts
journalctl --user -b                      # user services: pipewire, wireplumber, dbus, feedbackd ...
systemctl --user status tessera-session.target graphical-session.target xdg-desktop-portal
journalctl --user -b -u tessera-xwayland -u tessera-faced -u xdg-desktop-portal-gtk
journalctl -b -u ModemManager -u NetworkManager -u bluetooth
dmesg | tail -n 100                       # kernel (needs sudo)
```

More verbose Vera logging: add to `/etc/tessera/session.conf` (read by
`tessera-session`):

```sh
QT_LOGGING_RULES="tessera.*.debug=true"
TESSERA_SHOW_TOUCHES=1
```

then `sudo systemctl restart vera-session`. To run by hand from SSH, stop the session
first (`sudo systemctl stop vera-session`) and start `tessera-session` from the
physical VT; see `docs/DEVICE.md` for the bring-up checklist.

## 6. Known FP4 hardware caveats (mainline status as presented at FOSDEM 2026)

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
- Vera itself: the Ubuntu images are not booted yet, so cutout/corner values, power-key
  handling and the on-screen keyboard are unverified (`docs/DEVICE.md` VERIFY items).

## Untested

The Ubuntu images themselves: nothing in them has run on the phone yet (kernel, firmware
packages, the boot image from `qcom-phone-utils`, the session service). What an earlier build
showed on the phone is described in `docs/DEVICE.md`.
