#!/bin/sh
# tessera-android-setup with fake waydroid / systemctl / rc-service (test mode,
# not root). Usage: android_setup_test.sh <tessera-android-setup> [shell]
set -u
helper="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
SH="${2:-sh}"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT
bin="$tmp/bin"
mkdir -p "$bin"
fail=0
check() { # name command...
    name="$1"; shift
    if "$@"; then echo "ok $name"; else echo "FAIL $name"; fail=1; fi
}

if [ "$(id -u)" -eq 0 ]; then
    echo "SKIP: run as a normal user (test mode is ignored for root)"
    exit 0
fi

# waydroid init: logs its arguments, fails when FAKE_INIT_FAIL is set,
# otherwise writes waydroid.cfg like the real one.
cat > "$bin/waydroid" <<'EOF'
#!/bin/sh
echo "waydroid $*" >> "$FAKE_LOG"
[ -n "${FAKE_INIT_FAIL:-}" ] && { echo "[12:00:00] ERROR: ${FAKE_INIT_FAIL}"; exit 1; }
[ -n "${FAKE_INIT_SLEEP:-}" ] && sleep "$FAKE_INIT_SLEEP"
echo "unbuffered=${PYTHONUNBUFFERED:-}" >> "$FAKE_LOG"
echo "[Downloading] 10.00 MB/10.00 MB"
mkdir -p "$TESSERA_ANDROID_SETUP_STATE" && : > "$TESSERA_ANDROID_SETUP_STATE/waydroid.cfg"
EOF
cat > "$bin/systemctl" <<'EOF'
#!/bin/sh
echo "systemctl $*" >> "$FAKE_LOG"
[ "$1" = start ] && [ -n "${FAKE_START_FAIL:-}" ] && exit 1
exit 0
EOF
cat > "$bin/rc-service" <<'EOF'
#!/bin/sh
echo "rc-service $*" >> "$FAKE_LOG"
EOF
cat > "$bin/rc-update" <<'EOF'
#!/bin/sh
echo "rc-update $*" >> "$FAKE_LOG"
EOF
chmod +x "$bin"/*

# The app store APK comes from a local file here, never from the network.
printf 'not really an apk\n' > "$tmp/store.apk"
store_sha="$(sha256sum "$tmp/store.apk" | cut -d' ' -f1)"
setup() { # args... ; env from the caller's assignments
    env PATH="$bin:/usr/bin:/bin" TESSERA_ANDROID_SETUP_TEST=1 \
        TESSERA_ANDROID_SETUP_STATE="$tmp/state" TESSERA_ANDROID_SETUP_INIT="${INIT:-systemd}" \
        TESSERA_ANDROID_STORE_URL="${STORE_URL:-file://$tmp/store.apk}" \
        TESSERA_ANDROID_STORE_SHA256="${STORE_SHA:-$store_sha}" \
        TESSERA_ANDROID_SETUP_WRAPPER="${WRAPPER:-}" \
        TESSERA_ANDROID_BUNDLED_DIR="${BUNDLED:-}" TESSERA_ANDROID_BUNDLED_STORE="${BUNDLED_STORE:-}" \
        FAKE_LOG="$tmp/log" FAKE_INIT_FAIL="${FAKE_INIT_FAIL:-}" FAKE_INIT_SLEEP="${FAKE_INIT_SLEEP:-}" \
        $SH "$helper" "$@"
}
fresh() { rm -rf "$tmp/state" "$tmp/log" "$tmp/out" "$tmp/err"; : > "$tmp/log"; }

# Usage errors.
fresh
setup > /dev/null 2>&1; check "no argument -> 1" [ $? -eq 1 ]
setup foss > /dev/null 2>&1; check "unknown variant -> 1" [ $? -eq 1 ]
setup vanilla gapps > /dev/null 2>&1; check "two arguments -> 1" [ $? -eq 1 ]
env PATH="$bin:/usr/bin:/bin" $SH "$helper" vanilla > /dev/null 2>"$tmp/err"
check "not root without test mode -> 2" [ $? -eq 2 ]
check "not root message" grep -q "error=2" "$tmp/err"
if ! PATH="/usr/bin:/bin" command -v waydroid >/dev/null 2>&1; then
    env PATH="/usr/bin:/bin" TESSERA_ANDROID_SETUP_TEST=1 $SH "$helper" vanilla > /dev/null 2>&1
    check "no waydroid -> 3" [ $? -eq 3 ]
fi

# First install, vanilla, systemd.
fresh
setup vanilla > "$tmp/out" 2>"$tmp/err"
check "vanilla -> 0" [ $? -eq 0 ]
check "init VANILLA without force" grep -qx "waydroid init -s VANILLA" "$tmp/log"
check "container enabled" grep -qx "systemctl enable waydroid-container.service" "$tmp/log"
check "container started" grep -qx "systemctl start waydroid-container.service" "$tmp/log"
check "stages in order" sh -c "grep '^tessera-android-setup: stage=' '$tmp/out' | tr '\n' ' ' | grep -qx 'tessera-android-setup: stage=init variant=vanilla source=download tessera-android-setup: stage=container tessera-android-setup: stage=store tessera-android-setup: stage=done '"
check "waydroid progress passed through" grep -q "Downloading" "$tmp/out"
check "init before start" sh -c "grep -n '' '$tmp/log' | awk -F: '/waydroid init/{i=\$1} /systemctl start/{s=\$1} END{exit !(i && s && i < s)}'"

check "waydroid runs unbuffered" grep -qx "unbuffered=1" "$tmp/log"
check "store ready line" grep -qx "tessera-android-setup: store=ready $tmp/state/store/F-Droid.apk" "$tmp/out"
check "store apk in place" cmp -s "$tmp/store.apk" "$tmp/state/store/F-Droid.apk"
check "store apk readable by the user" sh -c "[ \"\$(stat -c %a '$tmp/state/store/F-Droid.apk')\" = 644 ]"
check "no pid file left" sh -c "! [ -e '$tmp/state/tessera-android-setup.pid' ]"

# The store download failing, or not matching the pinned hash, does not fail the setup.
fresh
STORE_SHA=0000 setup vanilla > "$tmp/out" 2>"$tmp/err"
check "store hash mismatch -> still 0" [ $? -eq 0 ]
check "store hash mismatch reported" grep -q "^tessera-android-setup: store=failed" "$tmp/out"
check "store hash mismatch: no apk kept" sh -c "! ls '$tmp/state/store/' | grep -q apk"
check "store hash mismatch: setup done" grep -qx "tessera-android-setup: stage=done" "$tmp/out"
fresh
STORE_URL="file://$tmp/nowhere.apk" setup vanilla > "$tmp/out" 2>"$tmp/err"
check "store unreachable -> still 0" [ $? -eq 0 ]
check "store unreachable reported" grep -q "^tessera-android-setup: store=failed" "$tmp/out"

# Switch to gapps: forced re-init with the container stopped first.
: > "$tmp/log"
setup gapps > "$tmp/out" 2>&1
check "gapps -> 0" [ $? -eq 0 ]
check "init GAPPS forced" grep -qx "waydroid init -s GAPPS -f" "$tmp/log"
check "container stopped before re-init" sh -c "head -n 1 '$tmp/log' | grep -qx 'systemctl stop waydroid-container.service'"

# Failures.
fresh
FAKE_INIT_FAIL="Failed to get system OTA channel: https://ota.example/VANILLA.json, error: -2" setup gapps > /dev/null 2>"$tmp/err"
check "init failure -> 4" [ $? -eq 4 ]
check "init failure: container not started" sh -c "! grep -q 'start' '$tmp/log'"
check "init failure: network reason" grep -q "error=4 Could not reach the Android download server" "$tmp/err"
fresh
FAKE_INIT_FAIL="Downloaded system image hash doesn't match, expected: abc" setup gapps > /dev/null 2>"$tmp/err"
check "init failure: damaged download reason" grep -q "error=4 The downloaded Android image is damaged" "$tmp/err"
fresh
FAKE_INIT_FAIL="something nobody expected" setup gapps > /dev/null 2>"$tmp/err"
check "init failure: other reasons pass through" grep -q "error=4 something nobody expected" "$tmp/err"

# A second run replaces one that is still going.
fresh
FAKE_INIT_SLEEP=20 setup vanilla > "$tmp/out1" 2>&1 &
first=$!
n=0
while [ ! -s "$tmp/state/tessera-android-setup.pid" ] && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.3
setup vanilla > "$tmp/out" 2>"$tmp/err"
check "second run -> 0" [ $? -eq 0 ]
wait $first
check "first run was ended" [ $? -ne 0 ]
check "first run did not finish" sh -c "! grep -q 'stage=done' '$tmp/out1'"

# With the download wrapper (python3) between the helper and waydroid.
if command -v python3 >/dev/null 2>&1; then
    fresh
    WRAPPER="$(dirname "$helper")/tessera-waydroid-init" setup vanilla > "$tmp/out" 2>"$tmp/err"
    check "through the wrapper -> 0" [ $? -eq 0 ]
    check "wrapper ran waydroid init" grep -qx "waydroid init -s VANILLA" "$tmp/log"
fi
fresh
FAKE_START_FAIL=1 setup vanilla > /dev/null 2>"$tmp/err"
check "container failure -> 5" [ $? -eq 5 ]

# ---- Packaged images (tessera-android-images): no download for vanilla.
images="$tmp/bundled/images"
mkdir -p "$images"
: > "$images/system.img"
: > "$images/vendor.img"
cp "$tmp/store.apk" "$tmp/bundled/F-Droid.apk"
# A stand-in for the download wrapper: logs how it was called, then acts like waydroid.
cat > "$tmp/wrapper" <<'EOF'
import os, subprocess, sys
open(os.environ["FAKE_LOG"], "a").write("wrapper " + " ".join(sys.argv[1:]) + "\n")
sys.exit(subprocess.call(["waydroid"] + [a for a in sys.argv[1:] if a != "--download"]))
EOF

fresh
BUNDLED="$images" BUNDLED_STORE="$tmp/bundled/F-Droid.apk" STORE_URL="file://$tmp/nowhere.apk" \
    WRAPPER="$tmp/wrapper" setup vanilla > "$tmp/out" 2>"$tmp/err"
check "bundled vanilla -> 0" [ $? -eq 0 ]
check "bundled vanilla: says so" grep -qx "tessera-android-setup: stage=init variant=vanilla source=bundled" "$tmp/out"
check "bundled vanilla: plain waydroid init" grep -qx "waydroid init -s VANILLA" "$tmp/log"
check "bundled vanilla: no download wrapper" sh -c "! grep -q '^wrapper' '$tmp/log'"
check "bundled vanilla: container started" grep -qx "systemctl start waydroid-container.service" "$tmp/log"
check "bundled store used where it is, no fetch" grep -qx "tessera-android-setup: store=ready $tmp/bundled/F-Droid.apk" "$tmp/out"
check "bundled store: nothing copied" sh -c "! [ -e '$tmp/state/store/F-Droid.apk' ]"

# A bundled APK that is not the pinned one is not trusted: fetched instead.
fresh
printf 'tampered\n' > "$tmp/bundled/other.apk"
BUNDLED="$images" BUNDLED_STORE="$tmp/bundled/other.apk" setup vanilla > "$tmp/out" 2>"$tmp/err"
check "wrong bundled store -> fetched one" grep -qx "tessera-android-setup: store=ready $tmp/state/store/F-Droid.apk" "$tmp/out"

# Google variant next to the packaged images: a download, through the wrapper with --download.
: > "$tmp/log"
BUNDLED="$images" BUNDLED_STORE="$tmp/bundled/F-Droid.apk" WRAPPER="$tmp/wrapper" setup gapps > "$tmp/out" 2>"$tmp/err"
check "gapps beside bundled -> 0" [ $? -eq 0 ]
check "gapps beside bundled: a download" grep -qx "tessera-android-setup: stage=init variant=gapps source=download" "$tmp/out"
check "gapps beside bundled: wrapper told to download" grep -qx "wrapper --download init -s GAPPS -f" "$tmp/log"
: > "$tmp/log"
BUNDLED="$images" WRAPPER="" setup gapps > "$tmp/out" 2>"$tmp/err"
check "gapps beside bundled without the wrapper -> 4" [ $? -eq 4 ]
check "gapps without the wrapper: waydroid not run" sh -c "! grep -q 'waydroid init' '$tmp/log'"

# Back to vanilla: offline again, and the downloaded images are deleted.
mkdir -p "$tmp/state/images"
: > "$tmp/state/images/system.img"
: > "$tmp/state/images/vendor.img"
: > "$tmp/log"
BUNDLED="$images" BUNDLED_STORE="$tmp/bundled/F-Droid.apk" setup vanilla > "$tmp/out" 2>"$tmp/err"
check "back to bundled vanilla -> 0" [ $? -eq 0 ]
check "back to bundled vanilla: forced" grep -qx "waydroid init -s VANILLA -f" "$tmp/log"
check "downloaded images removed" sh -c "! [ -e '$tmp/state/images/system.img' ] && ! [ -e '$tmp/state/images/vendor.img' ]"
check "packaged images untouched" sh -c "[ -e '$images/system.img' ] && [ -e '$images/vendor.img' ]"

# ---- First boot (tessera-android-init.service): offline, once, container left to the init system.
fresh
BUNDLED="$images" BUNDLED_STORE="$tmp/bundled/F-Droid.apk" STORE_URL="file://$tmp/store.apk" \
    setup firstboot > "$tmp/out" 2>"$tmp/err"
check "firstboot -> 0" [ $? -eq 0 ]
check "firstboot: init from the packaged images" grep -qx "waydroid init -s VANILLA" "$tmp/log"
check "firstboot: bundled" grep -qx "tessera-android-setup: stage=init variant=vanilla source=bundled" "$tmp/out"
check "firstboot: container enabled" grep -qx "systemctl enable waydroid-container.service" "$tmp/log"
check "firstboot: container neither stopped nor started" sh -c "! grep -Eq 'systemctl (start|stop)' '$tmp/log'"
check "firstboot: done" grep -qx "tessera-android-setup: stage=done" "$tmp/out"
# Already initialised (waydroid.cfg + rootfs): nothing happens.
mkdir -p "$tmp/state/rootfs"
: > "$tmp/log"
BUNDLED="$images" setup firstboot > "$tmp/out" 2>"$tmp/err"
check "firstboot again -> 0" [ $? -eq 0 ]
check "firstboot again: skipped" grep -q "^tessera-android-setup: stage=skip already initialised" "$tmp/out"
check "firstboot again: waydroid not run" sh -c "! [ -s '$tmp/log' ]"
# No packaged images: nothing to do, not an error, no download.
fresh
setup firstboot > "$tmp/out" 2>"$tmp/err"
check "firstboot without images -> 0" [ $? -eq 0 ]
check "firstboot without images: skipped" grep -q "^tessera-android-setup: stage=skip no packaged" "$tmp/out"
check "firstboot without images: waydroid not run" sh -c "! [ -s '$tmp/log' ]"
# The store is never fetched at boot.
fresh
BUNDLED="$images" STORE_URL="file://$tmp/store.apk" setup firstboot > "$tmp/out" 2>"$tmp/err"
check "firstboot without a bundled store: no fetch" sh -c "grep -q '^tessera-android-setup: store=failed' '$tmp/out' && ! [ -e '$tmp/state/store/F-Droid.apk' ]"
# A failing init fails the unit (the shell then sets Android up at session start).
fresh
FAKE_INIT_FAIL="binder is missing" BUNDLED="$images" setup firstboot > /dev/null 2>"$tmp/err"
check "firstboot init failure -> 4" [ $? -eq 4 ]

# ---- The first-boot units call the helper as packaged.
units="$(dirname "$helper")"
check "systemd unit runs firstboot" grep -qx "ExecStart=/usr/libexec/tessera/tessera-android-setup firstboot" "$units/tessera-android-init.service"
check "systemd unit: before the container" grep -q "^Before=.*waydroid-container.service" "$units/tessera-android-init.service"
check "systemd unit: only without waydroid.cfg" grep -qx "ConditionPathExists=!/var/lib/waydroid/waydroid.cfg" "$units/tessera-android-init.service"
check "openrc script runs firstboot" grep -q "tessera-android-setup firstboot" "$units/tessera-android-init.initd"
check "openrc script: before the container" grep -q "before waydroid-container" "$units/tessera-android-init.initd"
check "openrc script parses" $SH -n "$units/tessera-android-init.initd"

# OpenRC.
fresh
INIT=openrc setup vanilla > /dev/null 2>&1
check "openrc -> 0" [ $? -eq 0 ]
check "openrc enable" grep -qx "rc-update add waydroid-container default" "$tmp/log"
check "openrc start" grep -qx "rc-service waydroid-container start" "$tmp/log"

exit $fail
