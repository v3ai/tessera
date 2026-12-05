#!/bin/sh
# Build the Tessera postmarketOS packages for aarch64 from this checkout.
#
#   packaging/pmos/build-local.sh [--no-build] [REV]
#
# 1. git archive REV (default HEAD) -> tessera-<pkgver>.tar.gz   (committed
#    files only: commit first, uncommitted changes are NOT in the package)
# 2. stage the APKBUILDs next to the tarball in $(pmbootstrap config aports)/temp/
# 3. pmbootstrap checksum  (rewrites sha512sums in the staged APKBUILDs)
# 4. pmbootstrap build --arch aarch64 --force tessera postmarketos-ui-tessera
#    (runs check(), i.e. the full ctest, under QEMU; takes ~10-15 min)
#
# Another pmbootstrap config / work dir: PMBOOTSTRAP="pmbootstrap --config X --work Y".
#
# AppImage runtime (tessera-appimage-runtime, what tessera-appimage depends on): set
# TESSERA_APPIMAGE_RUNTIME_TARBALL=/path/to/runtime.tar.zst (made by
# packaging/appimage-runtime/build-runtime.sh --arch arm64) to stage and build it from that file
# instead of downloading the release asset named in its APKBUILD (it is always built).
#
# Results land in $(pmbootstrap config work)/packages/ and are used by
# `pmbootstrap install` automatically. Never run two pmbootstrap commands at once.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
build=1
if [ "${1:-}" = "--no-build" ]; then build=0; shift; fi
rev="${1:-HEAD}"

pmb="${PMBOOTSTRAP:-pmbootstrap}"
aports="$($pmb config aports)"
ver="$(sed -n 's/^pkgver=//p' "$here/tessera/APKBUILD")"
tmp="$aports/temp"
# The release number must agree with project(tessera VERSION) in the root CMakeLists.txt.
cmver="$(sed -n 's/^project(tessera VERSION \([0-9][0-9.]*\).*/\1/p' "$root/CMakeLists.txt")"
uiver="$(sed -n 's/^pkgver=//p' "$here/postmarketos-ui-tessera/APKBUILD")"
if [ "$cmver" != "$ver" ] || [ "$uiver" != "$ver" ]; then
    echo "version mismatch: CMake $cmver, tessera APKBUILD $ver, postmarketos-ui-tessera APKBUILD $uiver" >&2
    exit 1
fi

mkdir -p "$tmp/tessera" "$tmp/postmarketos-ui-tessera"
# tessera-appimage-runtime is staged with the rest (postmarketos-ui-tessera needs it through
# tessera-appimage); abuild downloads its tarball from the release named in its APKBUILD.
rtver="$(sed -n 's/^pkgver=//p' "$here/tessera-appimage-runtime/APKBUILD")"
mkdir -p "$tmp/tessera-appimage-runtime"
cp -L "$here"/tessera-appimage-runtime/* "$tmp/tessera-appimage-runtime/"
# The voice assistant's speech engine (sherpa-onnx) and models; postmarketos-ui-tessera depends on them.
mkdir -p "$tmp/sherpa-onnx" "$tmp/tessera-voice-models"
cp -L "$here"/sherpa-onnx/* "$tmp/sherpa-onnx/"
cp -L "$here"/tessera-voice-models/* "$tmp/tessera-voice-models/"
pkgs="tessera-appimage-runtime sherpa-onnx tessera-voice-models tessera postmarketos-ui-tessera"
if [ -n "${TESSERA_APPIMAGE_RUNTIME_TARBALL:-}" ]; then
    # abuild takes a source from the distfiles cache when a file of that name is there. The
    # cache belongs to pmbootstrap's build user (uid 12345), hence sudo when cp is refused.
    cache="$($pmb config work)/cache_distfiles"
    dest="$cache/tessera-appimage-runtime-$rtver-aarch64.tar.zst"
    if cp "$TESSERA_APPIMAGE_RUNTIME_TARBALL" "$dest" 2>/dev/null ||
       sudo install -m644 -o 12345 -g 12345 "$TESSERA_APPIMAGE_RUNTIME_TARBALL" "$dest"; then
        echo "staged the AppImage runtime from $TESSERA_APPIMAGE_RUNTIME_TARBALL"
    else
        echo "could not stage $TESSERA_APPIMAGE_RUNTIME_TARBALL: abuild downloads it instead"
    fi
fi
git -C "$root" archive --format=tar.gz --prefix="tessera-$ver/" \
    -o "$tmp/tessera/tessera-$ver.tar.gz" "$rev"
# Plain copies (-L: the post-upgrade entries are symlinks).
cp -L "$here"/tessera/* "$tmp/tessera/"
cp -L "$here"/postmarketos-ui-tessera/* "$tmp/postmarketos-ui-tessera/"
echo "staged $rev as tessera-$ver.tar.gz in $tmp"

# shellcheck disable=SC2086
$pmb -y checksum $pkgs
[ "$build" -eq 1 ] || exit 0
# shellcheck disable=SC2086
$pmb -y build --arch aarch64 --force $pkgs

# Report what was produced: tessera, its subpackages (tessera-*) and the UI package.
work="$($pmb config work)"
echo "apks built (bytes, path):"
find "$work/packages" -path '*/aarch64/*' \( -name 'tessera-*.apk' -o -name 'postmarketos-ui-tessera-*.apk' -o -name 'sherpa-onnx-*.apk' \) \
    -newer "$tmp/tessera/tessera-$ver.tar.gz" -exec ls -l {} + | awk '{printf "%10d  %s\n", $5, $NF}' | sort -k2
