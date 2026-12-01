#!/bin/sh
# Build the Tessera postmarketOS packages for aarch64 from this checkout.
#
#   packaging/pmos/build-local.sh [--no-build] [REV]
#
# 1. git archive REV (default HEAD) -> tessera-<pkgver>.tar.gz   (committed
#    files only: commit first, uncommitted changes are NOT in the package)
# 2. stage both APKBUILDs next to the tarball in $(pmbootstrap config aports)/temp/
# 3. pmbootstrap checksum  (rewrites sha512sums in the staged APKBUILDs)
# 4. pmbootstrap build --arch aarch64 --force tessera postmarketos-ui-tessera
#    (runs check(), i.e. the full ctest, under QEMU; takes ~10-15 min)
#
# Results land in $(pmbootstrap config work)/packages/ and are used by
# `pmbootstrap install` automatically. Never run two pmbootstrap commands at once.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
build=1
if [ "${1:-}" = "--no-build" ]; then build=0; shift; fi
rev="${1:-HEAD}"

aports="$(pmbootstrap config aports)"
ver="$(sed -n 's/^pkgver=//p' "$here/tessera/APKBUILD")"
tmp="$aports/temp"

mkdir -p "$tmp/tessera" "$tmp/postmarketos-ui-tessera"
git -C "$root" archive --format=tar.gz --prefix="tessera-$ver/" \
    -o "$tmp/tessera/tessera-$ver.tar.gz" "$rev"
# Plain copies (-L: the post-upgrade entries are symlinks).
cp -L "$here"/tessera/* "$tmp/tessera/"
cp -L "$here"/postmarketos-ui-tessera/* "$tmp/postmarketos-ui-tessera/"
echo "staged $rev as tessera-$ver.tar.gz in $tmp"

pmbootstrap -y checksum tessera postmarketos-ui-tessera
[ "$build" -eq 1 ] || exit 0
pmbootstrap -y build --arch aarch64 --force tessera postmarketos-ui-tessera

# Report what was produced: tessera, its subpackages (tessera-*) and the UI package.
work="$(pmbootstrap config work)"
echo "apks built (bytes, path):"
find "$work/packages" -path '*/aarch64/*' \( -name 'tessera-*.apk' -o -name 'postmarketos-ui-tessera-*.apk' \) \
    -newer "$tmp/tessera/tessera-$ver.tar.gz" -exec ls -l {} + | awk '{printf "%10d  %s\n", $5, $NF}' | sort -k2
