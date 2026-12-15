# Vera's operating system base

Vera's images are Ubuntu 26.04 LTS ("resolute", arm64) with a kernel we build, phone definitions
kept in this repository, and Vera's own packages from a signed apt repository. `apt` is the
package manager. Nothing is taken from postmarketOS at build time; the few files that started
there are in the tree with their origin and licence (`packaging/devices/*/ORIGIN.md`).

| Layer | Comes from |
|---|---|
| Base system, Qt, Mesa, ModemManager, PipeWire, phone tools (`qcom-phone-utils`, `hexagonrpcd`, `tqftpserv`, `81voltd`, ...) | Ubuntu, `ports.ubuntu.com`, main + universe |
| Kernel | `packaging/kernel/`: pinned source + our config, one directory per SoC family |
| Firmware, sound profiles, udev rules, boot settings of one phone | `packaging/devices/<device>/` |
| Vera, its apps, and what Ubuntu lacks or has too old | `packaging/deb/<source>/` |
| Images | `packaging/image/build-image.sh` |
| Updates | Ubuntu's packages: `apt`. Vera: flash the new image; its own apt repository (`packaging/apt/`) is on hold, see `TODO.md` |

## Layout

```
packaging/
  deb/build.sh               builds source directories into .debs (see below)
  deb/<source>/              one directory per Debian source package
      debian/                control, rules, *.install, maintainer scripts, copyright
      version                upstream version + revision ("0.8.0-1vera1"), or @PROJECT@
      sources                pinned downloads: "<sha512> <file name> <url>" per line (optional)
      prepare.sh             optional: unpack/patch into the work directory
  kernel/<soc>/              the same layout, for a kernel (qcom-sm6350)
  devices/<device>/          the same layout, for a phone, plus device.conf (data for the image)
  image/build-image.sh       root file system and boot image of one phone
  apt/                       publish.sh, gen-key.sh, vera.sources, vera.pref, vera-archive-keyring.*
```

### Source packages

| Source | Binary packages |
|---|---|
| `deb/tessera` | `tessera` (shell, session, boost helper), `tessera-kit`, `tessera-tools`, `tessera-dev-apps`, `tessera-face`, `tessera-appimage`, `tessera-app-<name>` |
| `deb/tessera-phone` | `tessera-phone`: what a Vera phone has installed (dependencies) and the system settings |
| `deb/tessera-app-music` | `tessera-app-music` (the bundled AppImage) |
| `deb/tessera-voice-models` | `tessera-voice-models`, `tessera-voice-wake` |
| `deb/sherpa-onnx` | `sherpa-onnx`, `sherpa-onnx-dev` |
| `deb/libcamera` | Ubuntu's libcamera source package with our sensor patches and tuning files, same binary package names |
| `deb/qt6-wayland` | Ubuntu's qt6-wayland source package with the linux-dmabuf client buffer plugin (Ubuntu's build leaves it out, so apps would draw on the CPU), same binary package names, no documentation |
| `deb/xwayland-satellite`, `deb/lpac`, `deb/libssc`, `deb/iio-sensor-proxy` | same names; not in Ubuntu, or (`iio-sensor-proxy`) built there without Qualcomm sensor hub support |
| `kernel/qcom-sm6350` | `linux-image-<release>`, `linux-image-vera-qcom-sm6350` (depends on the current one) |
| `devices/fairphone-fp4` | `vera-device-fairphone-fp4`, `vera-firmware-fairphone-fp4` (in the images, not in the apt repository) |

### `packaging/deb/build.sh`

```
packaging/deb/build.sh [--out DIR] [--work DIR] [--version-suffix S] SOURCE_DIR...
```

Runs as root on Ubuntu 26.04 arm64 (CI: the `ubuntu:26.04` container on an arm64 runner). For each
source directory, in order: copy it to the work directory, download and check `sources`, run
`prepare.sh` (current directory = the package's work directory, `VERA_ROOT` = repository root),
write `debian/changelog` from `version`, install build dependencies (`apt-get build-dep ./`),
`dpkg-buildpackage -b -us -uc`, move the `.deb`s to `--out`. The output directory is itself an apt
source during the run, so later packages can build against earlier ones. `@PROJECT@` is the
version in `CMakeLists.txt`; a build that is not a release tag passes `--version-suffix
"~git<date>.<commit>"`, which sorts before the release.

## Fixed facts

- Default user: `user`, uid 1000, groups `feedbackd input video audio render netdev plugdev sudo
  dialout bluetooth` (those that exist). Password as before (`VERA_IMAGE_PASSWORD`, default 147147).
- Session: `vera-session.service`, a system unit in `tessera` in the manner of Debian's
  `phosh.service` (`User=user`, `PAMName=login`, tty7, `Alias=display-manager.service`,
  `Restart=always`) that runs `/usr/bin/tessera-session`. Log:
  `~/.local/state/tessera/session.log` and the journal. No separate display manager.
- The boost helper finds the session's cgroup from the process that connects (its
  `/proc/<pid>/cgroup`), not from a fixed path; `CGROUP=` in `boost.conf` still overrides it.
- `/usr/lib/tessera`, `/usr/share/tessera`, `/etc/tessera`, desktop ids and D-Bus names do not change.
- The device profile name is in `/etc/tessera/device` (written by `vera-device-<device>`).
- USB: the phone is `172.16.42.1` on a USB network (NCM) and hands the computer an address. SSH is
  reachable over USB only (nftables); Wi-Fi access waits for the Settings page.
- Boot: Android boot image (`mkbootimg`) = `Image.gz` + appended dtb + initramfs. Ubuntu's
  `qcom-phone-utils` rewrites it on kernel updates; it reads `mobile.qcomsoc=`,
  `mobile.vendor=`, `mobile.model=` and `mobile.root=` from the kernel command line and the dtb from
  `/usr/lib/linux-image-<release>/`. The kernel must not be an EFI zboot image (`EFI_ZBOOT=n`).
- Root file system: ext4 (4096-byte blocks), label `vera-root`, directly in `userdata`, `/boot`
  inside it; grown to the partition on first boot.
- Image files: `vera-<version>-<device>-boot.img.zst` (raw) and `vera-<version>-<device>.img.zst`
  (Android sparse), the names `packaging/devices/flash.json` and the web installer use.
- `packaging/devices/devices.yaml` has an `image` key: the directory below `packaging/devices/`
  that builds the phone's image, or null. Only phones with an image appear in the web installer.

### `device.conf`

A shell fragment, sourced by `build-image.sh`; the only place with phone facts the image needs:

```sh
DEVICE=fairphone-fp4
DEVICE_NAME="Fairphone 4"
PACKAGES="vera-device-fairphone-fp4"          # pulls in kernel, firmware, phone services
DTB=qcom/sm7225-fairphone-fp4                  # below /usr/lib/linux-image-<release>/, without .dtb
BOOTIMG_ARGS="--header_version 0 --base 0x0 --kernel_offset 0x8000 ..."   # mkbootimg
CMDLINE="mobile.qcomsoc=qcom/sm7225 mobile.vendor=fairphone mobile.model=fp4 mobile.root=LABEL=vera-root ..."
INITRAMFS_FILES="qcom/a619_gmu.bin ..."         # optional; the build fails when one is not in the initramfs
BOOT_PARTITION_SIZE=100663296                  # bytes; the build fails when boot.img is larger
```

## Adding a phone

A phone needs a kernel directory (or an existing one for its SoC family), a device directory and a
`flash.json` entry, then `image:` in `devices.yaml`. postmarketOS's pmaports is a good place to find
the definitions: copy what is needed, pin the sources, and note origin and licence in `ORIGIN.md`.
