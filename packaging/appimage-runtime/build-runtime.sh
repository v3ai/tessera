#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the glibc runtime AppImages run in on Vera (postmarketOS is musl; AppImages are glibc
# programs): a small Debian system with the libraries AppImages expect the host to have (GTK 3,
# Mesa, Wayland/X11 client libraries, ALSA through PulseAudio/PipeWire, NSS, fonts config), and
# nothing that runs on its own. tessera-appimage puts it at / for the app with bubblewrap and
# binds the phone's /dev, /sys, /run, $HOME, $XDG_RUNTIME_DIR, fonts and network config into it
# (tools/appimage/README.md).
#
#   packaging/appimage-runtime/build-runtime.sh [--arch arm64|amd64] [--suite trixie] OUT
#
# OUT ending in .tar.zst writes a tarball (the source of packaging/pmos/tessera-appimage-runtime),
# anything else a directory (try it on a glibc PC with TESSERA_APPIMAGE_RUNTIME=OUT
# TESSERA_APPIMAGE_MODE=sandbox). Needs mmdebstrap; a foreign --arch needs qemu-user binfmt.
# Without newuidmap (package uidmap) run it as root: MMDEBSTRAP_MODE=root sudo -E ...
set -eu

arch=arm64
suite=trixie
mirror=${DEBIAN_MIRROR:-http://deb.debian.org/debian}
while [ $# -gt 1 ]; do
	case "$1" in
	--arch) arch=$2; shift 2 ;;
	--suite) suite=$2; shift 2 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
[ $# -eq 1 ] || { sed -n '12,17p' "$0" >&2; exit 2; }
out=$1
mmdebstrap=${MMDEBSTRAP:-mmdebstrap}

# What AppImages link against without shipping it (the "excludelist" of AppImage tooling: glibc,
# GL/EGL, X11/Wayland, fontconfig, ALSA, ...) plus GTK 3 and what Electron and Flutter apps load.
pkgs="
	ca-certificates
	libgtk-3-0t64 librsvg2-common gsettings-desktop-schemas adwaita-icon-theme hicolor-icon-theme
	shared-mime-info libgdk-pixbuf2.0-bin fontconfig fonts-dejavu-core
	libgl1 libegl1 libgles2 libgbm1 libgl1-mesa-dri libglx-mesa0 libegl-mesa0 libvulkan1 mesa-vulkan-drivers
	libwayland-client0 libwayland-cursor0 libwayland-egl1 libxkbcommon0 libdecor-0-0
	libx11-6 libx11-xcb1 libxcb1 libxcb-shm0 libxcb-xfixes0 libxcursor1 libxext6 libxfixes3
	libxi6 libxinerama1 libxrandr2 libxrender1 libxss1 libxtst6 libxcomposite1 libxdamage1 libxshmfence1
	libasound2t64 libasound2-plugins libpulse0 libpipewire-0.3-0t64 libjack-jackd2-0
	libnss3 libnspr4 libsecret-1-0 libcups2t64 libatspi2.0-0t64 libdbus-1-3 libnotify4
	libusb-1.0-0 libgmp10 libgpg-error0 libcom-err2 libuuid1 libfuse2t64
	libstdc++6 libgcc-s1 zlib1g libpng16-16t64 libjpeg62-turbo libfreetype6 libharfbuzz0b
	libgstreamer1.0-0 libgstreamer-plugins-base1.0-0 gstreamer1.0-plugins-base gstreamer1.0-plugins-good
	xdg-utils
"
pkgs=$(echo $pkgs | tr ' ' ',')

# Placeholders tessera-appimage binds the phone's files onto (bubblewrap needs a regular file or
# directory to mount on), ALSA through the phone's sound server, and less to carry. The packages'
# copyright files stay (/usr/share/doc/*/copyright): the tarball is redistributed.
hook=$(mktemp)
trap 'rm -f "$hook"' EXIT
cat > "$hook" <<'EOF'
set -e
r="$1"; suite="$2"; arch="$3"
for f in resolv.conf hosts localtime machine-id passwd group hostname; do
	rm -f "$r/etc/$f"; : > "$r/etc/$f"
done
mkdir -p "$r/usr/local/share/fonts" "$r/run/dbus" "$r/run/udev" "$r/run/media"
printf 'pcm.!default pulse\nctl.!default pulse\n' > "$r/etc/asound.conf"
rm -rf "$r/var/cache/apt" "$r/var/lib/apt/lists" "$r/var/log"/* "$r/var/cache/debconf"/*-old
find "$r/usr/share/locale" -mindepth 1 -maxdepth 1 ! -name locale.alias -exec rm -rf {} + 2>/dev/null || true
find "$r/usr" -xdev -type f -perm /6000 -exec chmod ug-s {} +
echo "Tessera AppImage runtime: Debian $suite $arch, built $(date -u +%F)" > "$r/etc/tessera-appimage-runtime"
EOF

# Hosts whose qemu binfmt entry lacks the F flag look for the interpreter inside the chroot:
# QEMU_USER=/usr/bin/qemu-aarch64 (a static build) is copied to that path while the packages
# are set up and removed afterwards (with arch-test missing, add --skip=check/qemu).
qemu_hooks=""
if [ -n "${QEMU_USER:-}" ]; then
	case "$arch" in arm64) qarch=aarch64 ;; amd64) qarch=x86_64 ;; *) qarch=$arch ;; esac
	interp=$(sed -n 's/^interpreter //p' "/proc/sys/fs/binfmt_misc/qemu-$qarch")
	[ -n "$interp" ] || { echo "no binfmt entry for qemu-$qarch" >&2; exit 1; }
	qemu_hooks="--setup-hook=mkdir -p \"\$1$(dirname "$interp")\" && cp $QEMU_USER \"\$1$interp\""
	echo "rm -f \"\$r$interp\"" >> "$hook"
fi

case "$out" in
*.tar.zst) target=$out ;;
*) mkdir -p "$out"; target=$out ;;
esac

# MMDEBSTRAP_OPTS: extra options, e.g. --skip=check/qemu where arch-test is missing.
# shellcheck disable=SC2086
"$mmdebstrap" --mode="${MMDEBSTRAP_MODE:-auto}" ${MMDEBSTRAP_OPTS:-} --variant=essential --arch="$arch" \
	--include="$pkgs" \
	--dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
	--dpkgopt='path-exclude=/usr/share/man/*' --dpkgopt='path-exclude=/usr/share/info/*' \
	${qemu_hooks:+"$qemu_hooks"} \
	--customize-hook="sh $hook \"\$1\" $suite $arch" \
	"$suite" "$target" "$mirror"

echo "runtime: $out"
