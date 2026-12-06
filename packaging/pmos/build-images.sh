#!/bin/bash
# Build Vera images for several devices from ONE set of built packages.
#
#   packaging/pmos/build-images.sh [options] [DEVICE...]
#
# DEVICE is a pmbootstrap device name (fairphone-fp4, pine64-pinephonepro, qcom-msm8916 for the
# generic MSM8916 image of device-qcom-msm8916, ...). Without DEVICEs: --devices-file, else
# packaging/devices/devices.yaml (family A+B, status != unsupported; scripts/devices-matrix.py).
#
# Options
#   --devices-file F   text file (one device per line, "#" comments, optional "tier" second
#                      word) or a devices.yaml
#   --seed DIR         where the built packages come from: DIR/packages (the pmbootstrap local
#                      repo, edge/aarch64/*.apk + APKINDEX) and DIR/config_abuild (the key the
#                      apks are signed with). Default: the work dir of the default pmbootstrap
#                      config ($PMBOOTSTRAP), which is where build-local.sh puts them.
#   --skip-build       do not run build-local.sh first (packages already in the seed)
#   -j N               installs in parallel (default 2). Each one has its own work dir
#                      (chroots, ~3-6 GB), so mind the disk and RAM.
#   -o DIR             output directory (default out/ in the repo): out/<device>/...
#   --work-root DIR    per-device config + work dirs (default ~/.cache/vera-images)
#   --tier full|lite   force the tier for every device (default: profile, then devices.yaml)
#   --version V        release string used in file names (default: tessera pkgver)
#   --keep-work        keep the per-device work dirs (default: remove after a successful export)
#   --dry-run          print the plan and the commands, run nothing
#
# Environment: PMBOOTSTRAP (command used for the shared build and to read the seed, default
# "pmbootstrap"), VERA_IMAGE_PASSWORD (default 147147), TESSERA_APPIMAGE_RUNTIME_TARBALL
# (passed to build-local.sh).
#
# How the packages are shared. Packages are device independent (aarch64 + noarch); only the
# device package, kernel, firmware and the initramfs differ. pmbootstrap 3.11 bind-mounts
# $WORK/packages/ into every chroot, so a per-device `pmbootstrap --config C --work W` gets the
# same local repo by hard-linking (cp -al: no extra disk, no copy time) the seed's packages/
# into W/packages, plus config_abuild (signing key; its public half goes into the images'
# /etc/apk/keys) and the downloaded-apk caches. A symlink is not used: pmbootstrap resolves
# and checks mount sources and may write a new APKINDEX there. Work dirs are never shared, so
# installs can run in parallel and never touch each other (nor the default work dir). Device
# packages, kernels and firmware not in the pmOS binary repo are built into the per-device
# W/packages only. `pmbootstrap shutdown` is never run.
#
# Per-device quirks are data in packaging/pmos/images/<device>.env (see default.env):
# TIER (lite = install --no-recommends, i.e. no face unlock / voice stack, for <2 GB RAM),
# KERNEL, PROVIDERS, ADD (install --add), EXTRA_SPACE, INSTALL_OPTS.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"

jobs=2
out="$root/out"
work_root="${HOME}/.cache/vera-images"
dev_file=""
seed=""
build=1
dry=0
keep=0
force_tier=""
ver=""
pmb="${PMBOOTSTRAP:-pmbootstrap}"
password="${VERA_IMAGE_PASSWORD:-147147}"
devices=()

die() { echo "build-images: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --devices-file) dev_file="$2"; shift 2 ;;
        --seed) seed="$2"; shift 2 ;;
        --skip-build) build=0; shift ;;
        -j) jobs="$2"; shift 2 ;;
        -o) out="$2"; shift 2 ;;
        --work-root) work_root="$2"; shift 2 ;;
        --tier) force_tier="$2"; shift 2 ;;
        --version) ver="$2"; shift 2 ;;
        --keep-work) keep=1; shift ;;
        --dry-run) dry=1; shift ;;
        -h|--help) sed -n '2,/^set -eu/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option $1" ;;
        *) devices+=("$1"); shift ;;
    esac
done

[ -n "$ver" ] || ver="$(sed -n 's/^pkgver=//p' "$here/tessera/APKBUILD")"

# --- device list: "<device> [tier]" lines in $plan
plan="$(mktemp)"
trap 'rm -f "$plan"' EXIT
if [ ${#devices[@]} -gt 0 ]; then
    printf '%s\n' "${devices[@]}" > "$plan"
else
    f="${dev_file:-$root/packaging/devices/devices.yaml}"
    [ -e "$f" ] || die "no devices given and $f does not exist"
    case "$f" in
        *.yaml|*.yml) "$root/scripts/devices-matrix.py" --file "$f" --list > "$plan" ;;
        *) sed 's/#.*//' "$f" | awk 'NF' > "$plan" ;;
    esac
fi
[ -s "$plan" ] || die "empty device list"

# --- shared package build
if [ "$build" -eq 1 ] && [ -z "$seed" ]; then
    if [ "$dry" -eq 1 ]; then
        echo "+ PMBOOTSTRAP='$pmb' $here/build-local.sh   (builds the shared apks once)"
    else
        PMBOOTSTRAP="$pmb" "$here/build-local.sh"
    fi
fi
if [ -z "$seed" ]; then
    # shellcheck disable=SC2086
    seed="$($pmb config work 2>/dev/null)" || die "cannot read the pmbootstrap work dir (set --seed)"
fi
[ "$dry" -eq 1 ] || [ -d "$seed/packages" ] || die "$seed/packages does not exist: build first"
[ "$dry" -eq 1 ] || [ -d "$seed/config_abuild" ] || die "$seed/config_abuild does not exist"
# shellcheck disable=SC2086
aports="$($pmb config aports 2>/dev/null)" || die "cannot read the pmbootstrap aports path"
ncpu="$(nproc)"
pjobs=$(( ncpu / jobs )); [ "$pjobs" -ge 1 ] || pjobs=1

mkdir -p "$out"

# pmbootstrap leaves its chroot mounts (proc, dev, bind mounts of the work dir's caches) in
# place until `pmbootstrap shutdown`, which we must not run (it unregisters the shared qemu
# binfmt). Unmount whatever is mounted below one work dir instead, deepest first; rm -rf on a
# work dir with live mounts would walk into them.
umount_work() {
    local m
    findmnt -rno TARGET | awk -v p="$1/" 'index($0, p) == 1' | sort -r | while read -r m; do
        sudo umount "$m" 2>/dev/null || sudo umount -l "$m" || true
    done
}

# One device: config, work dir, install, export, compress, checksum. Runs in a subshell.
build_device() {
    local dev="$1" tier_arg="$2"
    local W="$work_root/$dev" cfg="$work_root/$dev/pmbootstrap.cfg" wd="$work_root/$dev/work"
    local o="$out/$dev" log="$out/$dev/build.log"
    local TIER=full KERNEL="" PROVIDERS="" ADD="" EXTRA_SPACE=0 INSTALL_OPTS=""
    # shellcheck disable=SC1091
    . "$here/images/default.env"
    # shellcheck disable=SC1090
    [ -e "$here/images/$dev.env" ] && . "$here/images/$dev.env"
    [ -z "$tier_arg" ] || TIER="$tier_arg"
    [ -z "$force_tier" ] || TIER="$force_tier"
    case "$TIER" in full|lite) ;; *) echo "$dev: bad tier '$TIER'" >&2; return 1 ;; esac

    local pmb_dev
    # shellcheck disable=SC2206
    pmb_dev=($pmb -c "$cfg" -w "$wd" -j "$pjobs" -y)
    local inst=(install --password "$password")
    [ "$TIER" = lite ] && inst+=(--no-recommends)
    [ -z "$ADD" ] || inst+=(--add "$(echo $ADD | tr ' ' ',')")
    # shellcheck disable=SC2206
    [ -z "$INSTALL_OPTS" ] || inst+=($INSTALL_OPTS)
    [ "$EXTRA_SPACE" = 0 ] || pmb_dev+=(-E "$EXTRA_SPACE")

    if [ "$dry" -eq 1 ]; then
        echo "== $dev  tier=$TIER kernel=${KERNEL:-default} providers='${PROVIDERS}' add='${ADD}'"
        echo "   config: $cfg  work: $wd"
        echo "   + sudo cp -al $seed/packages $wd/packages ; sudo cp -a $seed/config_abuild $wd/config_abuild"
        echo "   + ${pmb_dev[*]} ${inst[*]}"
        echo "   + ${pmb_dev[*]} export $o/export"
        echo "   + zstd -19 -T0 <rootfs image> -> $o/vera-$ver-$dev.img.zst ; sha256sum -> $o/SHA256SUMS"
        return 0
    fi

    mkdir -p "$W" "$o"
    {
        echo "[pmbootstrap]"
        echo "aports = $aports"
        echo "device = $dev"
        echo "ui = tessera"
        echo "work = $wd"
        echo "jobs = $pjobs"
        echo "timezone = Etc/UTC"
        [ -z "$KERNEL" ] || echo "kernel = $KERNEL"
        echo
        echo "[providers]"
        for kv in $PROVIDERS; do echo "${kv%%=*} = ${kv#*=}"; done
        echo
        echo "[mirrors]"
    } > "$cfg"

    # Fresh work dir seeded with the shared packages. Hard links: the apks exist once on disk.
    if [ -d "$wd" ]; then
        umount_work "$wd"
        sudo rm -rf "$wd/packages" "$wd/config_abuild"
    fi
    mkdir -p "$wd"
    sudo cp -al "$seed/packages" "$wd/packages"
    sudo cp -a "$seed/config_abuild" "$wd/config_abuild"
    # The seed's packages are signed with the key in config_abuild. The chroots' /etc/apk/keys is
    # work/config_apk_keys, and a fresh work dir only has the Alpine and postmarketOS keys there,
    # so install would reject our apks as UNTRUSTED: trust the signing key's public half.
    sudo mkdir -p "$wd/config_apk_keys"
    for pub in "$seed"/config_abuild/*.pub; do
        [ -e "$pub" ] && sudo cp "$pub" "$wd/config_apk_keys/"
    done
    # `version` marks the work dir layout; without it pmbootstrap wants to migrate (and refuses).
    [ ! -e "$seed/version" ] || sudo cp -a "$seed/version" "$wd/version"
    for c in cache_apk_aarch64 cache_apk_x86_64 apk.static; do
        [ -e "$seed/$c" ] && [ ! -e "$wd/$c" ] && sudo cp -al "$seed/$c" "$wd/$c" || true
    done

    # Each step only after the previous one succeeded: set -e does not apply on the left of
    # `||`, and an export after a failed install publishes the empty image it left behind.
    {
        echo "== $dev: tier=$TIER ($(date -u +%FT%TZ))" &&
        "${pmb_dev[@]}" "${inst[@]}" &&
        rm -rf "$o/export" && mkdir -p "$o/export" &&
        "${pmb_dev[@]}" export "$o/export"
    } > "$log" 2>&1 || {
        umount_work "$wd"
        echo "$dev: FAILED, see $log (work dir kept: $wd/log.txt)" >&2
        tail -5 "$log" >&2
        return 1
    }
    umount_work "$wd"

    # Compress: rootfs image -> vera-<ver>-<dev>.img.zst, boot.img and lk2nd.img beside it.
    # (-L: pmbootstrap export symlinks into the chroot.) Pieces above 1900 MB are split so each
    # fits a GitHub release asset (2 GB); join with `cat part.* | zstd -d`.
    local ex="$o/export" rootimg="" n
    for n in "$dev.img" "$dev-root.img"; do [ -e "$ex/$n" ] && { rootimg="$ex/$n"; break; }; done
    [ -n "$rootimg" ] || { echo "$dev: no rootfs image in $ex" >&2; ls "$ex" >&2; return 1; }
    # A real image has a partition table or a sparse header in its first MiB; all zeros there
    # means the install never wrote to it. Never ship that.
    if [ "$(head -c 1048576 "$(readlink -f "$rootimg")" | tr -d '\000' | head -c 1 | wc -c)" -eq 0 ]; then
        echo "$dev: FAILED, $rootimg is empty (all zeros at the start); see $log" >&2
        return 1
    fi
    rm -f "$o"/vera-"$ver"-"$dev"*.zst "$o"/vera-"$ver"-"$dev"*.zst.part-*
    compress() { # src dest
        zstd -q -19 -T0 -f -L "$1" -o "$2" 2>/dev/null || zstd -q -19 -T0 -f "$(readlink -f "$1")" -o "$2"
        if [ "$(stat -c %s "$2")" -gt $((1900 * 1024 * 1024)) ]; then
            split -b 1900M -d "$2" "$2.part-" && rm -f "$2"
        fi
    }
    compress "$rootimg" "$o/vera-$ver-$dev.img.zst"
    [ ! -e "$ex/boot.img" ] || compress "$ex/boot.img" "$o/vera-$ver-$dev-boot.img.zst"
    [ ! -e "$ex/lk2nd.img" ] || compress "$ex/lk2nd.img" "$o/vera-$ver-$dev-lk2nd.img.zst"
    (cd "$o" && sha256sum vera-"$ver"-"$dev"*.zst* > SHA256SUMS)
    rm -rf "$ex"
    echo "$dev: done: $(ls "$o" | tr '\n' ' ')"
    [ "$keep" -eq 1 ] || sudo rm -rf "$wd"
}

fail=0
running=0
pids=""
while read -r dev tier _; do
    [ -n "$dev" ] || continue
    while [ "$running" -ge "$jobs" ]; do
        wait -n || fail=1
        running=$((running - 1))
    done
    build_device "$dev" "${tier:-}" &
    pids="$pids $!"
    running=$((running + 1))
done < "$plan"
for p in $pids; do wait "$p" || fail=1; done

if [ "$dry" -eq 0 ]; then
    # Flat list for a release (asset names are unique across devices).
    cat "$out"/*/SHA256SUMS > "$out/SHA256SUMS" 2>/dev/null || true
    echo "images in $out:"; ls -l "$out"/*/vera-* 2>/dev/null || true
fi
[ "$fail" -eq 0 ] || die "one or more devices failed"
