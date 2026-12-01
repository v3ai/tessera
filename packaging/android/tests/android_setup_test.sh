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
[ -n "${FAKE_INIT_FAIL:-}" ] && { echo "Failed to get system OTA channel" >&2; exit 1; }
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

setup() { # args... ; env from the caller's assignments
    env PATH="$bin:/usr/bin:/bin" TESSERA_ANDROID_SETUP_TEST=1 \
        TESSERA_ANDROID_SETUP_STATE="$tmp/state" TESSERA_ANDROID_SETUP_INIT="${INIT:-systemd}" \
        FAKE_LOG="$tmp/log" $SH "$helper" "$@"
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
check "stages in order" sh -c "grep '^tessera-android-setup: stage=' '$tmp/out' | tr '\n' ' ' | grep -qx 'tessera-android-setup: stage=init variant=vanilla tessera-android-setup: stage=container tessera-android-setup: stage=done '"
check "waydroid progress passed through" grep -q "Downloading" "$tmp/out"
check "init before start" sh -c "grep -n '' '$tmp/log' | awk -F: '/waydroid init/{i=\$1} /systemctl start/{s=\$1} END{exit !(i && s && i < s)}'"

# Switch to gapps: forced re-init with the container stopped first.
: > "$tmp/log"
setup gapps > "$tmp/out" 2>&1
check "gapps -> 0" [ $? -eq 0 ]
check "init GAPPS forced" grep -qx "waydroid init -s GAPPS -f" "$tmp/log"
check "container stopped before re-init" sh -c "head -n 1 '$tmp/log' | grep -qx 'systemctl stop waydroid-container.service'"

# Failures.
fresh
FAKE_INIT_FAIL=1 setup gapps > /dev/null 2>"$tmp/err"
check "init failure -> 4" [ $? -eq 4 ]
check "init failure: container not started" sh -c "! grep -q 'start' '$tmp/log'"
fresh
FAKE_START_FAIL=1 setup vanilla > /dev/null 2>"$tmp/err"
check "container failure -> 5" [ $? -eq 5 ]

# OpenRC.
fresh
INIT=openrc setup vanilla > /dev/null 2>&1
check "openrc -> 0" [ $? -eq 0 ]
check "openrc enable" grep -qx "rc-update add waydroid-container default" "$tmp/log"
check "openrc start" grep -qx "rc-service waydroid-container start" "$tmp/log"

exit $fail
