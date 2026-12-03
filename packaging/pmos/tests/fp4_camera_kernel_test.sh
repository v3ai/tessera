#!/bin/sh
# Does a Fairphone 4 kernel package carry the camera stack?
#
#   packaging/pmos/tests/fp4_camera_kernel_test.sh <linux-postmarketos-qcom-sm6350-*.apk> [libcamera-*.apk ...]
#
# The FP4 cameras need, in the kernel: CAMSS with SM6350 support, the CCI I2C controller, the
# camera clock controller, the Sony IMX582 (main, ultra-wide) and IMX576 (front) sensor drivers,
# and the device tree nodes that wire them up. Mainline does not have all of it yet; the
# postmarketOS kernel (github.com/sm6350-mainline/linux) does. This checks a kernel .apk before an
# image is built from it, so a kernel update that loses a piece is noticed on the build host and
# not on the phone. Further .apk arguments (libcamera, libcamera-ipa, libcamera-gstreamer) are
# checked for the simple pipeline handler, the software ISP and the GStreamer element.
#
# The apk is where pmbootstrap keeps it after an install or a build:
#   $(pmbootstrap config work)/cache_apk_aarch64/linux-postmarketos-qcom-sm6350-*.apk
# Exit status 0: everything found. Needs tar, zstd (or unzstd) and strings.
set -u
[ $# -ge 1 ] || { echo "usage: $0 <kernel.apk> [libcamera apks...]" >&2; exit 2; }
kernel="$1"; shift
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fails=$((fails + 1)); }

mkdir "$tmp/k"
tar -xzf "$kernel" -C "$tmp/k" 2>/dev/null || { echo "cannot unpack $kernel" >&2; exit 2; }
rel="$(cat "$tmp/k"/usr/share/kernel/*/kernel.release 2>/dev/null | head -n 1)"
echo "kernel package: $(sed -n 's/^pkgname = //p; s/^pkgver = //p' "$tmp/k/.PKGINFO" | tr '\n' ' ') (release ${rel:-unknown})"

# Modules: built as modules or built in (then listed in modules.builtin).
moddir="$(ls -d "$tmp/k"/usr/lib/modules/*/ 2>/dev/null | head -n 1)"
for m in qcom-camss imx582 imx576; do
    if find "$moddir" -name "$m.ko*" 2>/dev/null | grep -q .; then ok "module $m"
    elif grep -q "/$m.ko" "$moddir/modules.builtin" 2>/dev/null; then ok "driver $m (built in)"
    else bad "driver $m is missing"; fi
done
for m in i2c-qcom-cci camcc-sm6350; do
    if find "$moddir" -name "$m.ko*" 2>/dev/null | grep -q . || grep -q "/$m.ko" "$moddir/modules.builtin" 2>/dev/null; then
        ok "driver $m"
    else bad "driver $m is missing"; fi
done
# (CONFIG_UDMABUF, the software ISP's buffer source, is a built-in without a module name: it
# cannot be seen in the package. It is =y in the pmaports config; the phone-side check script
# looks at /dev/udmabuf.)

# The CAMSS module must know the SoC.
camss="$(find "$moddir" -name 'qcom-camss.ko*' 2>/dev/null | head -n 1)"
if [ -n "$camss" ]; then
    case "$camss" in
    *.zst) zstd -dc "$camss" > "$tmp/camss.ko" 2>/dev/null ;;
    *.gz) gzip -dc "$camss" > "$tmp/camss.ko" ;;
    *.xz) xz -dc "$camss" > "$tmp/camss.ko" ;;
    *) cp "$camss" "$tmp/camss.ko" ;;
    esac
    if strings "$tmp/camss.ko" | grep -q 'qcom,sm6350-camss'; then ok "qcom-camss matches qcom,sm6350-camss"
    else bad "qcom-camss has no SM6350 support (no qcom,sm6350-camss match)"; fi
fi

# Device tree: sensors, CCI and CAMSS nodes, with orientation / rotation for libcamera.
dtb="$tmp/k/boot/dtbs/qcom/sm7225-fairphone-fp4.dtb"
if [ -f "$dtb" ]; then
    strings "$dtb" > "$tmp/dtb.txt"
    for c in 'sony,imx582' 'sony,imx576' 'qcom,sm6350-cci' 'qcom,sm6350-camss'; do
        if grep -q "$c" "$tmp/dtb.txt"; then ok "device tree: $c ($(grep -c "$c" "$tmp/dtb.txt") node(s))"
        else bad "device tree: no $c node"; fi
    done
    n="$(grep -c 'sony,imx582' "$tmp/dtb.txt")"
    [ "$n" -ge 2 ] || bad "device tree: $n imx582 node(s), expected 2 (main and ultra-wide)"
    for p in orientation rotation; do
        if grep -q "^$p\$" "$tmp/dtb.txt"; then ok "device tree: sensors carry '$p'"
        else bad "device tree: no '$p' property (libcamera cannot tell front from back)"; fi
    done
else
    bad "no boot/dtbs/qcom/sm7225-fairphone-fp4.dtb in the package"
fi

# libcamera packages, when given.
if [ $# -gt 0 ]; then
    mkdir "$tmp/l"
    for a in "$@"; do tar -xzf "$a" -C "$tmp/l" 2>/dev/null || bad "cannot unpack $a"; done
    lib="$(ls "$tmp/l"/usr/lib/libcamera.so.* 2>/dev/null | head -n 1)"
    if [ -n "$lib" ]; then
        echo "libcamera: $(basename "$lib")"
        if strings "$lib" | grep -q 'qcom-camss'; then ok "libcamera: simple pipeline handler knows qcom-camss"
        else bad "libcamera: the simple pipeline handler does not list qcom-camss"; fi
        if strings "$lib" | grep -q -i 'SoftwareIsp'; then ok "libcamera: software ISP built in"
        else bad "libcamera: no software ISP"; fi
    fi
    if ls "$tmp/l"/usr/lib/libcamera/ipa/ipa_soft*.so >/dev/null 2>&1; then
        ok "libcamera-ipa: software ISP module"
        [ -f "$tmp/l/usr/share/libcamera/ipa/softisp/uncalibrated.yaml" ] && ok "libcamera-ipa: uncalibrated.yaml (used for imx582 / imx576)"
    elif ls "$tmp/l"/usr/lib/libcamera/ipa >/dev/null 2>&1; then
        bad "libcamera-ipa: no software ISP module"
    fi
    if [ -f "$tmp/l/usr/lib/gstreamer-1.0/libgstlibcamera.so" ]; then ok "libcamera-gstreamer: libcamerasrc"; fi
fi

if [ "$fails" -eq 0 ]; then echo "RESULT: the camera stack is in these packages"
else echo "RESULT: $fails piece(s) missing"; fi
[ "$fails" -eq 0 ]
