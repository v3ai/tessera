# Installing Vera

Every release has images for each phone in `packaging/devices/devices.yaml` that the build
supports (docs/RELEASING.md). Phones that share a chip share one generic image: the release
file is named after the pmbootstrap device (`qcom-msm8953`, ...), not after the phone. The phone
list on the website (https://v3ai.github.io/tessera/#phones) shows which image a phone uses.

Most phones are untested: they get an image because postmarketOS supports them, but nobody has
started Vera on one yet. The Fairphone 4 is the reference phone (docs/INSTALL-FP4.md). If you
try another one, please
[send a device report](https://github.com/v3ai/tessera/issues/new?template=device-report.yml).

Installing erases the phone. Back up first.

## The easy way: the web installer

https://v3ai.github.io/tessera/flash.html installs Vera from Chrome or Edge over USB
(docs/WEB-INSTALLER.md). It lists every phone with a release image; the ones it can't install
yet are shown with their files and how to install them instead.

## By hand, with fastboot

You need `fastboot` (Android platform tools, `android-tools` on Linux) and `zstd`.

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
4. **Flash**, depending on the files the release has for the device:

   **`-boot.img` and `.img`** (most phones):
   ```sh
   fastboot flash boot     vera-X.Y.Z-<device>-boot.img
   fastboot flash userdata vera-X.Y.Z-<device>.img
   fastboot reboot
   ```
   This is what `pmbootstrap flasher flash_kernel` and `flash_rootfs` do. On A/B phones
   `fastboot` writes the active slot's boot partition.

   **`-lk2nd.img` and `.img`** (generic Qualcomm images such as `qcom-msm8953`): lk2nd is a
   small boot loader that starts the system from userdata.
   ```sh
   fastboot flash boot     vera-X.Y.Z-<device>-lk2nd.img
   fastboot flash userdata vera-X.Y.Z-<device>.img
   fastboot reboot
   ```

   **Only `.img`, phone with a microSD slot that starts from it** (PinePhone, PinePhone Pro):
   write the image to a card (`dd if=vera-X.Y.Z-<device>.img of=/dev/sdX bs=4M status=progress`,
   or GNOME Disks / balenaEtcher) and start the phone with the card in.

   Other phones (a separate boot loader, Unisoc `super` partitions, NXP `uuu`): the web installer
   shows a note for each, and the phone's postmarketOS wiki page has the details.

## If the phone comes back to fastboot

- **Erase the Android device tree overlay.** Some bootloaders apply Android's `dtbo` to the
  mainline device tree, fail, and drop back into fastboot. That is the case on the Fairphone 4
  (docs/INSTALL-FP4.md). On A/B phones: `fastboot erase dtbo_a` (or `dtbo_b`, the active slot of
  `fastboot getvar current-slot`), on others `fastboot erase dtbo`. Going back to Android later
  means flashing the maker's factory image anyway.
- **Disable verified boot** if the bootloader refuses the boot image:
  `pmbootstrap flasher flash_vbmeta` writes a vbmeta image with verification disabled
  (`avbtool make_vbmeta_image --flags 2 --padding_size 4096 --output vbmeta-disabled.img`, then
  `fastboot flash vbmeta vbmeta-disabled.img`).
- **After a failed boot**, `fastboot reboot bootloader` before trying again.

Then tell us what happened, with a device report, so the next person doesn't have to find out.

## First start

The first start takes about a minute. User `user`, password **`147147`** (also the lock screen
passcode until you choose your own in setup). See the "First boot" section of
docs/INSTALL-FP4.md for SSH over USB, the clock and other details; they apply to every phone.
