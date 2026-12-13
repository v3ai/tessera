# Installing Vera

Vera's images are Ubuntu 26.04 (arm64) with our own kernel (docs/OS-BASE.md). Today there is
one image: the Fairphone 4 (docs/INSTALL-FP4.md). Other phones wait for their own kernel; the
phone list on the website (https://v3ai.github.io/tessera/#phones) shows which phones have an
image.

**The Ubuntu images have not been started on a real phone yet.** The first person to try one may
find that it does not boot. If it does or does not,
please [send a device report](https://github.com/v3ai/tessera/issues/new?template=device-report.yml).

**A phone that already runs an earlier Vera (the postmarketOS-based images) must be flashed again.**
There is no upgrade from those images to the Ubuntu ones, and flashing erases the phone: back up
what you want to keep first.

Installing erases the phone. Back up first.

## The easy way: the web installer

https://v3ai.github.io/tessera/flash.html installs Vera from Chrome or Edge over USB
(docs/WEB-INSTALLER.md). It lists every phone with a release image.

## By hand, with fastboot

You need `fastboot` (Android platform tools, `fastboot` on Ubuntu) and `zstd`.

1. **Unlock the bootloader** the way the phone maker describes (usually: enable OEM unlocking in
   Developer options, then `fastboot flashing unlock` or `fastboot oem unlock`). Unlocking
   erases the phone.
2. **Download** the phone's files from the
   [newest release](https://github.com/v3ai/tessera/releases) and unpack them:
   ```sh
   zstd -d vera-*-<device>*.img.zst
   ```
   A file split into `.part-00`, `.part-01`, ... is joined first:
   `cat vera-...img.zst.part-* | zstd -d -o vera-...img`.
3. **Start the phone in fastboot mode** (with Android running: `adb reboot bootloader`;
   otherwise a button combination, usually Volume Down and Power while it is off) and check
   that `fastboot devices` lists it.
4. **Flash** the boot image and the system. The system file is an Android sparse image, which
   `fastboot` sends in pieces. The exact partitions are in `packaging/devices/flash.json`; for
   the Fairphone 4:
   ```sh
   fastboot --set-active=a
   fastboot erase dtbo_a
   fastboot flash boot_a   vera-X.Y.Z-fairphone-fp4-boot.img
   fastboot flash userdata vera-X.Y.Z-fairphone-fp4.img
   fastboot reboot
   ```
   docs/INSTALL-FP4.md has the details.

## If the phone comes back to fastboot

- **Erase the Android device tree overlay.** Some bootloaders apply Android's `dtbo` to the
  mainline device tree, fail, and drop back into fastboot. That is the case on the Fairphone 4
  (docs/INSTALL-FP4.md). On A/B phones: `fastboot erase dtbo_a` (or `dtbo_b`, the active slot of
  `fastboot getvar current-slot`), on others `fastboot erase dtbo`. Going back to Android later
  means flashing the maker's factory image anyway.
- **Disable verified boot** if the bootloader refuses the boot image: write a vbmeta image with
  verification disabled
  (`avbtool make_vbmeta_image --flags 2 --padding_size 4096 --output vbmeta-disabled.img`, then
  `fastboot flash vbmeta vbmeta-disabled.img`).
- **After a failed boot**, `fastboot reboot bootloader` before trying again.

Then tell us what happened, with a device report, so the next person doesn't have to find out.

## First start

The first start takes about a minute: the root file system grows to fill the partition. User
`user`, password **`147147`** (also the lock screen passcode until you choose your own in
setup). See the "First boot" section of docs/INSTALL-FP4.md for SSH over USB, the clock and other
details.

## Updates

`sudo apt update && sudo apt full-upgrade` updates the Ubuntu system. A new Vera is installed by
flashing the new image, which erases the phone (its own package repository is on hold).
