#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Makes the images of one phone: Ubuntu 26.04 with Vera, and the Android boot image that starts
# it (docs/OS-BASE.md).
#
#   packaging/image/build-image.sh [--version V] [--out DIR] --debs DIR DEVICE
#
#   --version V   for the file names (default: the version in CMakeLists.txt)
#   --out DIR     results (default out/image/<device>)
#   --debs DIR    Vera's packages, the kernel's and the phone's included (packaging/deb/build.sh)
#   DEVICE        a directory below packaging/devices/ with a device.conf
#
# Writes vera-<version>-<device>-boot.img.zst (raw), vera-<version>-<device>.img.zst (Android
# sparse image), vera-<version>-<device>.packages.txt and SHA256SUMS. VERA_IMAGE_PASSWORD is the
# password of the user "user" (default 147147).
#
# Runs as root on Ubuntu 26.04 arm64, in CI in a privileged container: it mounts /proc and the
# like, but needs no loop devices (mke2fs fills the file system from a directory).
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
version=
out=
debs=
device=

die() { echo "build-image: $*" >&2; exit 1; }
step() { echo; echo "=== $*"; }

while [ $# -gt 0 ]; do
	case "$1" in
	--version) version=$2; shift 2 ;;
	--out) out=$2; shift 2 ;;
	--debs) debs=$2; shift 2 ;;
	-*) die "unknown option: $1" ;;
	*) [ -z "$device" ] || die "one phone at a time"; device=$1; shift ;;
	esac
done
[ -n "$device" ] && [ -n "$debs" ] || die "usage: $0 [--version V] [--out DIR] --debs DIR DEVICE"
[ "$(id -u)" = 0 ] || die "needs root"
conf=$repo/packaging/devices/$device/device.conf
[ -r "$conf" ] || die "no $conf"
[ -n "$version" ] || version=$(sed -n 's/^project([A-Za-z0-9_]* VERSION \([0-9][0-9.]*\).*/\1/p' "$repo/CMakeLists.txt")
[ -n "$version" ] || die "no version"

# DEVICE, PACKAGES, DTB, BOOTIMG_ARGS, CMDLINE, BOOT_PARTITION_SIZE; INITRAMFS_FILES (optional):
# names that must be in the initramfs, e.g. "qcom/a619_gmu.bin some-panel.ko".
INITRAMFS_FILES=
# shellcheck disable=SC1090
. "$conf"
[ "$DEVICE" = "$device" ] || die "$conf is for $DEVICE"

out=${out:-$repo/out/image/$device}
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
debs=$(cd "$debs" && pwd -P)
phone_deb=$(find "$debs" -maxdepth 1 -name 'tessera-phone_*.deb')
[ -f "$phone_deb" ] || die "expected one tessera-phone package in $debs, found: ${phone_deb:-none}"

name=vera-$version-$device
work=$out/work
root=$work/root
label=vera-root

# Nothing below the root file system may still be mounted when the work directory is deleted.
unmount() {
	local m
	awk -v p="$root/" 'index($2, p) == 1 { print $2 }' /proc/mounts | sort -r | while read -r m; do
		umount "$m" 2>/dev/null || umount -l "$m"
	done
}
trap unmount EXIT
unmount
rm -rf "${work:?}"
mkdir -p "$work"

# Programs of the new system, with nothing of the container's environment.
in_root() {
	env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LANG=C.UTF-8 LC_ALL=C.UTF-8 \
		DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true \
		chroot "$root" "$@"
}

step "Tools"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
	android-sdk-libsparse-utils apt-utils ca-certificates diffutils e2fsprogs mkbootimg \
	mmdebstrap mount python3 ubuntu-keyring zstd

step "Ubuntu base system"
cat > "$work/ubuntu.sources" <<'EOF'
Types: deb
URIs: http://ports.ubuntu.com/ubuntu-ports/
Suites: resolute resolute-updates resolute-security
Components: main universe
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
# minbase: tessera-phone names what a phone needs; Ubuntu's larger sets are for servers.
mmdebstrap --mode=root --variant=minbase --format=directory --architectures=arm64 \
	--aptopt='Acquire::Retries "5"' \
	resolute "$root" "$work/ubuntu.sources"
chmod 755 "$root"

step "Vera"
# mmdebstrap's list of sources is replaced by the one the phone keeps.
rm -f "${root:?}/etc/apt/sources.list" "${root:?}"/etc/apt/sources.list.d/*
cp "$work/ubuntu.sources" "$root/etc/apt/sources.list.d/ubuntu.sources"

mount -t proc proc "$root/proc"
mount -t sysfs -o ro sysfs "$root/sys"
mount --bind /dev "$root/dev"
mount -t devpts devpts "$root/dev/pts"
mount -t tmpfs -o mode=755 tmpfs "$root/run"
mount -t tmpfs tmpfs "$root/tmp"
rm -f "${root:?}/etc/resolv.conf"
cat /etc/resolv.conf > "$root/etc/resolv.conf"
# No service is started during the installation.
printf '#!/bin/sh\nexit 101\n' > "$root/usr/sbin/policy-rc.d"
chmod 755 "$root/usr/sbin/policy-rc.d"

# Vera's packages as a local repository, above Ubuntu's: some have the same names. (build.sh may
# have left its own index there; the files may have changed since.)
(
	cd "$debs"
	rm -f Packages Release
	apt-ftparchive packages . > "$work/Packages"
	mv "$work/Packages" Packages
	apt-ftparchive -o APT::FTPArchive::Release::Origin=vera-local release . > "$work/Release"
	mv "$work/Release" Release
)
mkdir -p "$root/run/vera-debs"
mount --bind "$debs" "$root/run/vera-debs"
echo "deb [trusted=yes] file:/run/vera-debs ./" > "$root/etc/apt/sources.list.d/vera-local.list"
printf 'Package: *\nPin: release o=vera-local\nPin-Priority: 1001\n' > "$root/etc/apt/preferences.d/vera-local"

# The fsck hook of initramfs-tools asks the device named in fstab for its file system, and there is
# none while the image is built: name it, or fsck.ext4 stays out of the initramfs.
mkdir -p "$root/etc/initramfs-tools/conf.d"
echo FSTYPE=ext4 > "$root/etc/initramfs-tools/conf.d/vera-fstype"
# systemd grows the file system to its partition at boot (x-systemd.growfs), while it is mounted.
echo "LABEL=$label / ext4 noatime,errors=remount-ro,x-systemd.growfs 0 1" > "$root/etc/fstab"
echo vera > "$root/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 vera\n::1 localhost ip6-localhost ip6-loopback\n' > "$root/etc/hosts"

# Recommended packages are installed for tessera-phone (face unlock, voice, an editor), not for
# everything it pulls in: that would be a desktop. They are named here and then marked as
# automatically installed, as if apt had done it.
recommends=$(dpkg-deb -f "$phone_deb" Recommends | tr ',' '\n' | sed 's/[(|].*//; s/[[:space:]]//g')
in_root apt-get -o Acquire::Retries=5 update
# One transaction: apt works out everything together, and the network is not needed any more
# when the maintainer scripts run (systemd-resolved replaces resolv.conf).
# shellcheck disable=SC2086
in_root apt-get install -y --no-install-recommends \
	-o Acquire::Retries=5 -o APT::Sandbox::User=root -o Dpkg::Use-Pty=0 \
	-o Dpkg::Options::=--force-unsafe-io \
	tessera-phone vera-archive-keyring $PACKAGES $recommends
# shellcheck disable=SC2086
[ -z "$recommends" ] || in_root apt-mark auto $recommends > /dev/null
audit=$(in_root dpkg --audit)
[ -z "$audit" ] || die "packages are not fully installed: $audit"

step "User and settings"
in_root useradd --create-home --uid 1000 --user-group --shell /bin/bash --comment Vera user
for group in feedbackd input video audio render netdev plugdev sudo dialout bluetooth; do
	if in_root getent group "$group" > /dev/null; then
		in_root usermod --append --groups "$group" user
	else
		echo "no group $group"
	fi
done
echo "user:${VERA_IMAGE_PASSWORD:-147147}" | in_root chpasswd
in_root id user

sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' "$root/etc/locale.gen"
in_root locale-gen
locales=$(in_root locale -a)
grep -qix 'en_US.utf8' <<< "$locales" || die "locale en_US.UTF-8 was not made"
in_root update-locale LANG=C.UTF-8
ln -sf /usr/share/zoneinfo/Etc/UTC "$root/etc/localtime"

# Each phone gets its own SSH host keys. Ubuntu's sshd-keygen.service makes missing keys only on
# what systemd calls the first boot, and a system with an empty /etc/machine-id is not that: run
# it whenever there are no keys.
mkdir -p "$root/etc/systemd/system/sshd-keygen.service.d"
cat > "$root/etc/systemd/system/sshd-keygen.service.d/50-vera.conf" <<'EOF'
# The image has no SSH host keys; the phone makes its own when it starts without any.
[Unit]
ConditionFirstBoot=
ConditionPathIsReadWrite=/etc/ssh
ConditionPathExists=!/etc/ssh/ssh_host_ed25519_key
EOF

# The installation has enabled units package by package. Make the ones Vera's presets name agree
# with the presets.
for preset in "$root"/usr/lib/systemd/system-preset/*{tessera,vera}*.preset; do
	[ -e "$preset" ] || continue
	for unit in $(sed -n 's/^\(enable\|disable\) \+//p' "$preset"); do
		[ -e "$root/usr/lib/systemd/system/$unit" ] || continue
		in_root systemctl preset "$unit" || echo "warning: no preset for $unit"
	done
done

step "Initramfs"
release=$(ls "$root/usr/lib/modules")
[ "$(wc -w <<< "$release")" -eq 1 ] || die "expected one kernel, found: $release"
kernel=$root/boot/vmlinuz-$release
initramfs=$root/boot/initrd.img-$release
dtb=$root/usr/lib/linux-image-$release/$DTB.dtb
[ -s "$kernel" ] || die "no kernel: $kernel"
[ -s "$dtb" ] || die "no device tree: $dtb"
# Hooks (qcom-phone-utils') find out which phone this is from the kernel command line. Show them
# the phone's, so this initramfs is the one the phone would make itself after an update.
echo "$CMDLINE" > "$work/cmdline"
mount --bind "$work/cmdline" "$root/proc/cmdline"
rm -f "$initramfs"
in_root update-initramfs -c -k "$release" 2>&1 | tee "$work/initramfs.log"
umount "$root/proc/cmdline"
[ -s "$initramfs" ] || die "no initramfs was made"
! grep '^W: vera-device-' "$work/initramfs.log" || die "the initramfs is incomplete"
in_root lsinitramfs "/boot/initrd.img-$release" > "$work/initramfs.list"
for file in "lib/modules/$release/" themes/tessera/ fsck.ext4 $INITRAMFS_FILES; do
	grep -qF -- "$file" "$work/initramfs.list" || die "$file is not in the initramfs"
done

step "Boot image"
python3 - "$kernel" "$dtb" <<'EOF'
# The boot loader unpacks gzip and starts what is in it. An EFI "zboot" image (a Windows program
# that unpacks itself, header MZ) or a kernel for something else would leave a black screen.
import gzip, struct, sys
kernel, dtb = sys.argv[1:]
if open(kernel, "rb").read(2) != b"\x1f\x8b":
    sys.exit(f"{kernel} is not compressed with gzip")
if gzip.open(kernel).read(64)[56:60] != b"ARM\x64":
    sys.exit(f"{kernel} has no arm64 Image inside")
data = open(dtb, "rb").read()
if struct.unpack(">II", data[:8]) != (0xD00DFEED, len(data)):
    sys.exit(f"{dtb} is not a device tree")
EOF
cat "$kernel" "$dtb" > "$work/kernel-dtb"
# shellcheck disable=SC2086
mkbootimg $BOOTIMG_ARGS --kernel "$work/kernel-dtb" --ramdisk "$initramfs" \
	--cmdline "$CMDLINE" --output "$work/boot.img"
unpack_bootimg --boot_img "$work/boot.img" --out "$work/unpacked"
cmp "$work/unpacked/kernel" "$work/kernel-dtb"
cmp "$work/unpacked/ramdisk" "$initramfs"
size=$(stat -c %s "$work/boot.img")
echo "boot image: $size bytes of $BOOT_PARTITION_SIZE (initramfs: $(stat -c %s "$initramfs"))"
[ "$size" -le "$BOOT_PARTITION_SIZE" ] || die "the boot image does not fit its partition"

step "Checks"
[ -x "$root/usr/bin/tessera" ] || die "no /usr/bin/tessera"
libraries=$(in_root ldd /usr/bin/tessera)
! grep 'not found' <<< "$libraries" || die "/usr/bin/tessera lacks libraries"
for file in etc/tessera/device etc/apt/sources.list.d/vera.sources etc/apt/preferences.d/vera.pref \
	usr/share/keyrings/vera-archive-keyring.asc; do
	[ -s "$root/$file" ] || die "no /$file"
done
for unit in vera-session.service NetworkManager.service ModemManager.service nftables.service; do
	[ "$(in_root systemctl is-enabled "$unit" || true)" = enabled ] || die "$unit is not enabled"
done
ssh=$(in_root systemctl is-enabled ssh.socket ssh.service || true)
grep -qx enabled <<< "$ssh" || die "SSH is not enabled"
[ "$(in_root systemctl get-default)" = graphical.target ] || die "the default target is not graphical.target"
in_root dpkg-query -W -f '${Package}\t${Version}\t${Architecture}\n' > "$out/$name.packages.txt"

step "Cleaning up"
in_root apt-get clean
unmount
rm -f "${root:?}/usr/sbin/policy-rc.d" "${root:?}/etc/apt/sources.list.d/vera-local.list" \
	"${root:?}/etc/apt/preferences.d/vera-local" "${root:?}"/etc/ssh/ssh_host_* \
	"${root:?}/var/lib/systemd/random-seed" "${root:?}/var/lib/NetworkManager/secret_key" \
	"${root:?}"/var/lib/dpkg/*-old "${root:?}"/var/cache/debconf/*-old "${root:?}"/boot/*.bak
find "${root:?}/var/lib/apt/lists" "${root:?}/var/cache/apt" "${root:?}/var/log" -type f -delete
find "${root:?}/tmp" "${root:?}/run" "${root:?}/var/tmp" -mindepth 1 -delete
# Empty, not absent: systemd fills it at the first boot and does not start its setup assistant.
: > "$root/etc/machine-id"
[ -L "$root/var/lib/dbus/machine-id" ] || rm -f "${root:?}/var/lib/dbus/machine-id"
# The name servers in here are the build machine's.
rm -f "${root:?}/etc/resolv.conf" "${root:?}/etc/.resolv.conf.systemd-resolved.bak"
ln -s ../run/systemd/resolve/stub-resolv.conf "$root/etc/resolv.conf"

step "Root file system"
# A quarter more than the content: the first boot grows it to the whole partition. Free space
# costs next to nothing in the compressed image.
used=$(du -sx --block-size=1M "$root" | cut -f1)
mib=$((used * 5 / 4 + 512))
truncate -s "${mib}M" "$work/root.img"
mke2fs -q -t ext4 -b 4096 -m 1 -L "$label" -E root_owner=0:0 -d "$root" "$work/root.img"
e2fsck -fn "$work/root.img"
dumpe2fs -h "$work/root.img" > "$work/root.txt"
grep -Eq "^Filesystem volume name: +$label\$" "$work/root.txt" || die "wrong file system label"
grep -Eq '^Block size: +4096$' "$work/root.txt" || die "wrong block size"
# Growing a mounted ext4 needs room for more group descriptors.
grep -Eq '^Reserved GDT blocks: +[1-9]' "$work/root.txt" || die "the file system could not grow"
echo "root file system: $used MiB in $mib MiB"
# Room for the copies that follow; a runner's disk is small.
rm -rf "${root:?}"
img2simg "$work/root.img" "$work/root.simg" 4096
python3 - "$work/root.simg" "$((mib * 256))" <<'EOF'
import struct, sys
magic, major, _, _, _, block, blocks = struct.unpack("<IHHHHII", open(sys.argv[1], "rb").read(20))
if (magic, major, block, blocks) != (0xED26FF3A, 1, 4096, int(sys.argv[2])):
    sys.exit("img2simg did not write the sparse image it should have")
EOF
rm -f "$work/root.img"

step "Compressing"
zstd -q -f -19 -T0 "$work/boot.img" -o "$out/$name-boot.img.zst"
zstd -q -f -19 -T0 "$work/root.simg" -o "$out/$name.img.zst"
rm -rf "${work:?}"
(cd "$out" && sha256sum "$name-boot.img.zst" "$name.img.zst" > SHA256SUMS && cat SHA256SUMS)
ls -l "$out"
# GitHub takes release files of less than 2 GiB, and the web installer expects one file.
[ "$(stat -c %s "$out/$name.img.zst")" -lt 2147483648 ] || die "the compressed image is 2 GiB or larger"
