#!/bin/sh
# Ubuntu's libcamera source package (pinned in sources) plus our sensor patches and
# tuning files. Ubuntu's debian/ is kept as it is, so the binary packages are the same
# and pipewire and the rest of Ubuntu keep working. Current directory: the work directory.
set -eu

tar -xzf libcamera_0.7.0.orig.tar.gz --strip-components=1
tar -xf libcamera_0.7.0-1ubuntu2.debian.tar.xz

# dpkg-source applies debian/patches/series when the package is built
cp patches/*.patch debian/patches/
ls patches | grep '\.patch$' >> debian/patches/series

# The software ISP reads <sensor>.yaml from its data directory; the IPA package ships it
mkdir vera-tuning
cp tuning/*.yaml vera-tuning/
echo 'vera-tuning/*.yaml usr/share/libcamera/ipa/simple' >> debian/libcamera-ipa.install
