#!/bin/sh
# Session integration of tessera-session and tessera-xwayland, with fake
# tessera / systemctl / dbus-update-activation-environment / xwayland-satellite.
#
#   session_env_test.sh <shell/session dir> [shell to run the scripts with]
#
# The second argument (default sh) lets the scripts run under the device's
# shell too, e.g. "busybox sh".
#
# Checks:
#  - tessera gets the eglfs/KMS environment and --socket <picked name>;
#  - once the socket exists, the client environment (WAYLAND_DISPLAY,
#    XDG_CURRENT_DESKTOP=Tessera, XDG_SESSION_TYPE=wayland, QT_QPA_PLATFORM=wayland)
#    is imported into systemd --user and D-Bus activation, never QT_QPA_EGLFS_*,
#    and only then tessera-session.target is started;
#  - when tessera exits, the target is stopped, the variables are unset and
#    tessera's exit status is returned; SIGTERM to the session ends tessera
#    the same way;
#  - without systemd --user nothing is started and tessera still runs;
#  - tessera-xwayland picks a free display, publishes DISPLAY (systemd, D-Bus,
#    $XDG_RUNTIME_DIR/tessera-xwayland-display) and withdraws it on exit;
#  - it starts nothing when tessera already serves X11 (display file + live lock).
set -u
dir="$(cd "$1" && pwd)"
SH="${2:-sh}"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT
bin="$tmp/bin"
run="$tmp/run"
log="$tmp/log"
mkdir -p "$bin" "$run" "$tmp/x11" "$tmp/locks"
fail=0
ok() { echo "ok $1"; }
no() { echo "FAIL $1"; fail=1; }
check() { # name command...
    name="$1"; shift
    if "$@"; then ok "$name"; else no "$name"; fi
}
has() { grep -qx -- "$2" "$1" 2>/dev/null; }
hasre() { grep -q -- "$2" "$1" 2>/dev/null; }

command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 needed to make a Unix socket"; exit 0; }

# Fake tessera: records argv and env, serves the --socket name as a real Unix
# socket, then runs until $run/quit appears (exit 3) or it is terminated (exit 0).
cat > "$bin/tessera" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$FAKE_LOG/tessera.args"
env | sort > "$FAKE_LOG/tessera.env"
sock=
while [ $# -gt 0 ]; do [ "$1" = --socket ] && sock="$2"; shift; done
[ -n "$sock" ] && [ -z "${FAKE_NO_SOCKET:-}" ] &&
    python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$XDG_RUNTIME_DIR/$sock"
trap 'echo terminated >> "$FAKE_LOG/tessera.events"; exit 0' TERM
i=0
while [ ! -e "$XDG_RUNTIME_DIR/quit" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done
exit 3
EOF
# Fake systemctl: logs "<args>" and, for import-environment, the imported values.
cat > "$bin/systemctl" <<'EOF'
#!/bin/sh
[ -n "${FAKE_NO_SYSTEMD:-}" ] && exit 1
echo "$*" >> "$FAKE_LOG/systemctl"
if [ "$2" = import-environment ]; then
    shift 2
    for v in "$@"; do eval "echo \"$v=\${$v:-}\"" >> "$FAKE_LOG/imported"; done
fi
exit 0
EOF
cat > "$bin/dbus-update-activation-environment" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_LOG/dbus-env"
EOF
# Fake xwayland-satellite: creates the X socket for its display argument.
cat > "$bin/xwayland-satellite" <<'EOF'
#!/bin/sh
echo "$1" > "$FAKE_LOG/satellite.args"
n="${1#:}"
python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$TESSERA_X11_DIR/X$n"
trap 'exit 0' TERM
while [ ! -e "$FAKE_LOG/satellite.quit" ]; do sleep 0.1; done
exit 0
EOF
chmod +x "$bin"/*

reset() {
    rm -rf "$log" "$run"
    mkdir -p "$log" "$run"
}
session() { # extra env assignments...
    exec env -i PATH="$bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS=x \
        FAKE_LOG="$log" QT_QPA_PLATFORM=wayland TESSERA_SESSION_JOURNAL=0 TESSERA_SESSION_LOG="${LOGFILE:-0}" "$@" $SH "$dir/tessera-session"
}
wait_for() { # file pattern: up to 10 s
    i=0
    while [ $i -lt 100 ]; do
        grep -q -- "$2" "$1" 2>/dev/null && return 0
        sleep 0.1
        i=$((i + 1))
    done
    return 1
}

# 1. Normal session: start, import, target, exit status, stop.
reset
session > "$log/out" 2>&1 &
spid=$!
check "target started" wait_for "$log/systemctl" "^--user start tessera-session.target$"
check "tessera on eglfs" has "$log/tessera.env" "QT_QPA_PLATFORM=eglfs"
check "tessera gets KMS integration" has "$log/tessera.env" "QT_QPA_EGLFS_INTEGRATION=eglfs_kms"
check "tessera gets --socket" has "$log/tessera.args" "--socket"
check "socket name wayland-0" has "$log/tessera.args" "wayland-0"
check "no TESSERA_SOCKET leaked to tessera" sh -c "! grep -q '^TESSERA_SOCKET=' '$log/tessera.env'"
check "imported WAYLAND_DISPLAY" has "$log/imported" "WAYLAND_DISPLAY=wayland-0"
check "imported XDG_CURRENT_DESKTOP" has "$log/imported" "XDG_CURRENT_DESKTOP=Tessera"
check "imported XDG_SESSION_TYPE" has "$log/imported" "XDG_SESSION_TYPE=wayland"
check "imported client QPA" has "$log/imported" "QT_QPA_PLATFORM=wayland"
check "no eglfs variable imported" sh -c "! grep -q 'EGLFS\|=eglfs' '$log/imported' '$log/systemctl' '$log/dbus-env'"
check "D-Bus activation env updated" hasre "$log/dbus-env" "WAYLAND_DISPLAY"
check "import before start" sh -c "grep -n '' '$log/systemctl' | awk -F: '/import-environment/{i=\$1} /start tessera-session.target/{s=\$1} END{exit !(i && s && i < s)}'"
touch "$run/quit"
wait "$spid"
status=$?
check "exit status of tessera returned" [ "$status" -eq 3 ]
check "target stopped at exit" sh -c "tail -n 2 '$log/systemctl' | grep -qx -- '--user stop tessera-session.target'"
check "environment unset at exit" sh -c "tail -n 1 '$log/systemctl' | grep -q '^--user unset-environment WAYLAND_DISPLAY .*DISPLAY'"
check "session quiet" [ ! -s "$log/out" ]

# 1b. The log also goes to session.log; the one before is kept as session.log.old.
reset
state="$tmp/.local/state/tessera"
LOGFILE=1 session LIBGL_ALWAYS_SOFTWARE=1 > "$log/out" 2>&1 &
spid=$!
check "log file: session up" wait_for "$log/tessera.args" "wayland-0"
check "log file written" wait_for "$state/session.log" "LIBGL_ALWAYS_SOFTWARE=1 is set"
check "log also on stdout (the journal)" wait_for "$log/out" "LIBGL_ALWAYS_SOFTWARE=1 is set"
check "log pipe removed" sh -c "! ls '$run' | grep -q tessera-session-log"
touch "$run/quit"
wait "$spid"
check "log file: exit status kept" [ $? -eq 3 ]
reset
LOGFILE=1 session > "$log/out" 2>&1 &
spid=$!
wait_for "$log/systemctl" "start tessera-session.target" || no "log file: second session up"
sleep 0.3
check "log of the session before kept" hasre "$state/session.log.old" "LIBGL_ALWAYS_SOFTWARE=1 is set"
check "log file starts empty" [ ! -s "$state/session.log" ]
kill -TERM "$spid"
wait "$spid"
check "log file: SIGTERM ends tessera" has "$log/tessera.events" "terminated"

# 2. SIGTERM to the session (systemctl stop vera-session) ends tessera and cleans up.
reset
session > "$log/out" 2>&1 &
spid=$!
wait_for "$log/systemctl" "start tessera-session.target" || no "target started (term)"
sleep 0.3 # the fake sets its TERM trap just after it serves the socket
kill -TERM "$spid"
wait "$spid"
check "tessera terminated" has "$log/tessera.events" "terminated"
check "target stopped after SIGTERM" sh -c "grep -c 'stop tessera-session.target' '$log/systemctl' | grep -qx 2"

# 3. Taken socket: wayland-0.lock held by someone else -> wayland-1.
reset
if command -v flock >/dev/null 2>&1; then
    flock "$run/wayland-0.lock" sleep 30 &
    holder=$!
    sleep 0.2
    session > "$log/out" 2>&1 &
    spid=$!
    check "picks next free socket" wait_for "$log/imported" "WAYLAND_DISPLAY=wayland-1"
    touch "$run/quit"
    wait "$spid"
    kill "$holder" 2>/dev/null
    wait "$holder" 2>/dev/null
fi

# 4. Explicit --socket wins and is not passed twice.
reset
env -i PATH="$bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS=x \
    FAKE_LOG="$log" TESSERA_SESSION_JOURNAL=0 $SH "$dir/tessera-session" --socket mine-7 > "$log/out" 2>&1 &
spid=$!
check "explicit socket imported" wait_for "$log/imported" "WAYLAND_DISPLAY=mine-7"
check "--socket given once" sh -c "grep -cx -- '--socket' '$log/tessera.args' | grep -qx 1"
touch "$run/quit"
wait "$spid"

# 5. No systemd --user: tessera runs, nothing started, status kept.
reset
session FAKE_NO_SYSTEMD=1 > "$log/out" 2>&1 &
spid=$!
check "tessera runs without systemd" wait_for "$log/tessera.args" "wayland-0"
check "D-Bus activation env still updated" wait_for "$log/dbus-env" "WAYLAND_DISPLAY"
touch "$run/quit"
wait "$spid"
status=$?
check "status without systemd" [ "$status" -eq 3 ]
check "no systemctl calls" [ ! -s "$log/systemctl" ]

# 5b. Software rendering asked for: the session log says so (case 1 checks it stays quiet otherwise).
reset
session LIBGL_ALWAYS_SOFTWARE=1 > "$log/out" 2>&1 &
spid=$!
check "tessera runs with software GL" wait_for "$log/tessera.args" "wayland-0"
touch "$run/quit"
wait "$spid"
check "software rendering reported" hasre "$log/out" "LIBGL_ALWAYS_SOFTWARE=1 is set"

# 6. Compositor that never serves its socket: no target, clean exit.
reset
session FAKE_NO_SOCKET=1 > "$log/out" 2>&1 &
spid=$!
sleep 0.5
touch "$run/quit"
wait "$spid"
check "no target without socket" sh -c "! grep -q 'start tessera-session.target' '$log/systemctl'"

# 7. tessera-xwayland: display :0 is held by a live server -> :1.
reset
echo "$$" > "$tmp/locks/.X0-lock"            # this shell: alive
echo "999999999" > "$tmp/locks/.X1-lock"     # stale
env -i PATH="$bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY=wayland-0 FAKE_LOG="$log" \
    TESSERA_X11_DIR="$tmp/x11" TESSERA_X11_LOCK_DIR="$tmp/locks" \
    $SH "$dir/tessera-xwayland" > "$log/xout" 2>&1 &
xpid=$!
check "xwayland display file" wait_for "$run/tessera-xwayland-display" "^:1$"
check "satellite on :1" has "$log/satellite.args" ":1"
check "DISPLAY in systemd env" hasre "$log/systemctl" "^--user set-environment DISPLAY=:1$"
check "DISPLAY in D-Bus env" hasre "$log/dbus-env" "^DISPLAY=:1$"
touch "$log/satellite.quit"
wait "$xpid"
check "xwayland exit status" [ $? -eq 0 ]
check "DISPLAY withdrawn" hasre "$log/systemctl" "^--user unset-environment DISPLAY$"
check "display file removed" [ ! -e "$run/tessera-xwayland-display" ]

# 9. tessera serves X11 itself (display file, lock held by a live process): no second satellite.
reset
rm -f "$tmp/locks/.X1-lock" "$log/satellite.args"
echo "$$" > "$tmp/locks/.X0-lock"
echo ":0" > "$run/tessera-xwayland-display"
env -i PATH="$bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY=wayland-0 FAKE_LOG="$log" \
    TESSERA_X11_DIR="$tmp/x11" TESSERA_X11_LOCK_DIR="$tmp/locks" \
    $SH "$dir/tessera-xwayland" > "$log/xout" 2>&1
check "xwayland steps aside for tessera" [ $? -eq 0 ]
check "no second satellite" [ ! -e "$log/satellite.args" ]
check "tessera's display file kept" hasre "$run/tessera-xwayland-display" "^:0$"
rm -f "$run/tessera-xwayland-display" "$tmp/locks/.X0-lock"

# 8. tessera-xwayland without WAYLAND_DISPLAY refuses.
env -i PATH="$bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$run" FAKE_LOG="$log" $SH "$dir/tessera-xwayland" > /dev/null 2>&1
check "xwayland needs WAYLAND_DISPLAY" [ $? -eq 1 ]

# 8b. tessera-xwayland stands down (exit 0, no satellite) when the compositor offers
#     xdg_wm_base v1, and runs the satellite for v2 and newer (or without wayland-info).
cat > "$bin/wayland-info" <<'EOF'
#!/bin/sh
echo "interface: 'wl_compositor',                      version:  5, name:  1"
echo "interface: 'xdg_wm_base',                        version:  ${FAKE_WM_VERSION:-1}, name: 28"
EOF
chmod +x "$bin/wayland-info"
reset
rm -f "$log/satellite.args"
env -i PATH="$bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY=wayland-0 FAKE_LOG="$log" FAKE_WM_VERSION=1 \
    TESSERA_X11_DIR="$tmp/x11" TESSERA_X11_LOCK_DIR="$tmp/locks" \
    $SH "$dir/tessera-xwayland" > "$log/xout" 2>&1
check "xwayland stands down on xdg_wm_base v1 (exit 0)" [ $? -eq 0 ]
check "no satellite on v1" [ ! -e "$log/satellite.args" ]
check "v1 logged" hasre "$log/xout" "xdg_wm_base v1"
reset
env -i PATH="$bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY=wayland-0 FAKE_LOG="$log" FAKE_WM_VERSION=2 \
    TESSERA_X11_DIR="$tmp/x11" TESSERA_X11_LOCK_DIR="$tmp/locks" \
    $SH "$dir/tessera-xwayland" > "$log/xout" 2>&1 &
xpid=$!
check "xwayland runs the satellite on v2" wait_for "$log/satellite.args" "^:0$"
touch "$log/satellite.quit"
wait "$xpid"
rm -f "$bin/wayland-info"

# 9b. Logs go to the journal: with a journal socket and systemd-cat the session runs again
#     under "systemd-cat -t tessera-session"; JOURNAL_STREAM set (already there) or
#     TESSERA_SESSION_JOURNAL=0 leaves it alone.
python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$tmp/journal-sock"
cat > "$bin/systemd-cat" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_LOG/systemd-cat.args"
[ "$1" = -t ] && shift 2
# A journal that cannot be reached: systemd-cat fails before it runs anything.
[ -n "${FAKE_CAT_FAIL:-}" ] && exit 1
exec "$@"
EOF
chmod +x "$bin/systemd-cat"
reset
env -i PATH="$bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS=x FAKE_LOG="$log" \
    QT_QPA_PLATFORM=wayland TESSERA_JOURNAL_STDOUT="$tmp/journal-sock" FAKE_NO_SOCKET=1 \
    "$dir/tessera-session" > "$log/out" 2>&1 &
spid=$!
check "journal: session re-run under systemd-cat" wait_for "$log/systemd-cat.args" "^-t tessera-session .*tessera-session"
check "journal: tessera started inside" wait_for "$log/tessera.args" "^--socket$"
touch "$run/quit"
wait "$spid"
# A socket that exists but systemd-cat cannot use: the session starts without the wrapper.
reset
env -i PATH="$bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS=x FAKE_LOG="$log" \
    QT_QPA_PLATFORM=wayland TESSERA_JOURNAL_STDOUT="$tmp/journal-sock" FAKE_NO_SOCKET=1 FAKE_CAT_FAIL=1 \
    "$dir/tessera-session" > "$log/out" 2>&1 &
spid=$!
check "journal: unreachable, session still starts" wait_for "$log/tessera.args" "^--socket$"
touch "$run/quit"
wait "$spid"
reset
env -i PATH="$bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS=x FAKE_LOG="$log" \
    QT_QPA_PLATFORM=wayland TESSERA_JOURNAL_STDOUT="$tmp/journal-sock" JOURNAL_STREAM=8:1234 \
    "$dir/tessera-session" > "$log/out" 2>&1 &
spid=$!
check "journal: already on the journal, no systemd-cat" wait_for "$log/tessera.args" "^--socket$"
check "journal: no wrapper" [ ! -e "$log/systemd-cat.args" ]
touch "$run/quit"
wait "$spid"
rm -f "$bin/systemd-cat"

# 10. Desktop entry overrides (Bash hides foot's launchers): the override data
#     dir goes first in tessera's XDG_DATA_DIRS, once, and only when it exists.
reset
mkdir -p "$tmp/xdg-override/applications"
session TESSERA_XDG_OVERRIDE_DIR="$tmp/xdg-override" > "$log/out" 2>&1 &
spid=$!
check "override: session up" wait_for "$log/systemctl" "^--user start tessera-session.target$"
check "override first, XDG defaults after" has "$log/tessera.env" "XDG_DATA_DIRS=$tmp/xdg-override:/usr/local/share:/usr/share"
check "override knob not leaked" sh -c "! grep -q '^TESSERA_XDG_OVERRIDE_DIR=' '$log/tessera.env'"
check "XDG_DATA_DIRS not imported" sh -c "! grep -q 'XDG_DATA_DIRS' '$log/imported' '$log/systemctl' '$log/dbus-env'"
touch "$run/quit"
wait "$spid"
reset
session TESSERA_XDG_OVERRIDE_DIR="$tmp/xdg-override" XDG_DATA_DIRS="/opt/share:/usr/share" > "$log/out" 2>&1 &
spid=$!
wait_for "$log/tessera.args" "wayland-0" || no "override: tessera runs (given dirs)"
check "override before given dirs" has "$log/tessera.env" "XDG_DATA_DIRS=$tmp/xdg-override:/opt/share:/usr/share"
touch "$run/quit"
wait "$spid"
reset
session TESSERA_XDG_OVERRIDE_DIR="$tmp/xdg-override" XDG_DATA_DIRS="/opt/share:$tmp/xdg-override:/usr/share" > "$log/out" 2>&1 &
spid=$!
wait_for "$log/tessera.args" "wayland-0" || no "override: tessera runs (already listed)"
check "override not added twice" has "$log/tessera.env" "XDG_DATA_DIRS=/opt/share:$tmp/xdg-override:/usr/share"
touch "$run/quit"
wait "$spid"
reset
session TESSERA_XDG_OVERRIDE_DIR="$tmp/missing" > "$log/out" 2>&1 &
spid=$!
wait_for "$log/tessera.args" "wayland-0" || no "override: tessera runs (no dir)"
check "no override dir: XDG_DATA_DIRS untouched" sh -c "! grep -q '^XDG_DATA_DIRS=' '$log/tessera.env'"
touch "$run/quit"
wait "$spid"

exit $fail
