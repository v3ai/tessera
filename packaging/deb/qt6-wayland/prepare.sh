#!/bin/sh
# Ubuntu's qt6-wayland source package (pinned in sources) with the linux-dmabuf client buffer
# plugin built. Ubuntu's build leaves it out: its configure test runs before anything has
# looked for EGL. Without the plugin, and with Mesa no longer offering
# EGL_WL_bind_wayland_display, apps cannot hand the compositor GPU buffers and draw on the CPU.
# The binary packages keep Ubuntu's names; the documentation packages are not built.
# Current directory: the work directory.
set -eu

tar -xJf qt6-wayland_6.10.2.orig.tar.xz --strip-components=1
tar -xJf qt6-wayland_6.10.2-4.debian.tar.xz

# dpkg-source applies debian/patches/series when the package is built
mkdir -p debian/patches
cp patches/*.patch debian/patches/
ls patches | grep '\.patch$' >> debian/patches/series

multiarch='usr/lib/${DEB_HOST_MULTIARCH}'
echo "$multiarch/qt6/plugins/wayland-graphics-integration-server/libqt-wayland-compositor-linux-dmabuf-unstable-v1.so" \
	>> debian/qt6-wayland.install
echo "$multiarch/cmake/Qt6WaylandCompositor/Qt6QWaylandDmabufClientBufferIntegrationPlugin*.cmake" \
	>> debian/qt6-wayland-dev.install

# No documentation: it needs Qt's documentation tools, and the phone has no use for it.
python3 -I - <<'PY'
import re
paras = open('debian/control').read().strip('\n').split('\n\n')
keep = [p for p in paras if not re.search(r'^Package: qt6-wayland-doc', p, re.M)]
src = re.sub(r'^Build-Depends-Indep:.*(\n[ \t].*)*\n', '', keep[0], flags=re.M)
open('debian/control', 'w').write('\n\n'.join([src] + keep[1:]) + '\n')
rules = open('debian/rules').read()
rules = re.sub(r'^override_dh_auto_(build|install)-indep:\n(\t.*\n|[ \t]+.*\n)*\n?', '', rules, flags=re.M)
open('debian/rules', 'w').write(rules)
PY
rm -f debian/qt6-wayland-doc*
grep -q 'linux-dmabuf' debian/qt6-wayland.install
! grep -q '^Package: qt6-wayland-doc' debian/control
