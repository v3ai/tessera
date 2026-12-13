#!/bin/sh
# Upstream 3.9 (3.8, which Ubuntu has, cannot talk to Qualcomm's sensor hub: the SSC drivers
# arrived in 3.9, meson option ssc-support) with Ubuntu's debian/ of 3.8, plus libssc.
# Current directory: the work directory.
set -eu

tar -xzf iio-sensor-proxy_3.9.orig.tar.gz --strip-components=1
tar -xf iio-sensor-proxy_3.8-1.debian.tar.xz

# build with the SSC drivers; the package then depends on libssc2 through shlibdeps
sed -i 's/^\(\s*\)libpolkit-gobject-1-dev,$/\1libpolkit-gobject-1-dev,\n\1libssc-dev,/' debian/control
grep -q libssc-dev debian/control
cat >> debian/rules <<'EOF'

override_dh_auto_configure:
	dh_auto_configure -- -Dssc-support=enabled
EOF
