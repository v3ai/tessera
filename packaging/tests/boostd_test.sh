#!/bin/sh
# tessera-boostd against a fake cgroup and devfreq tree (compiled here; needs cc and python3).
#   sh packaging/tests/boostd_test.sh shell/boostd/tessera-boostd.c
set -u
src="${1:?usage: $0 path/to/tessera-boostd.c}"
command -v python3 >/dev/null && command -v "${CC:-cc}" >/dev/null || { echo "skipped: needs cc and python3"; exit 77; }
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/boostd-test-XXXXXX")"
pid=""
cleanup() { [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null; kill $(jobs -p) 2>/dev/null; rm -rf "${tmp:?}"; }
trap cleanup EXIT
fails=0
check() { # name, expected, actual
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; fails=$((fails + 1)); fi
}
${CC:-cc} -std=gnu11 -O2 -Wall -Wextra -Werror -o "$tmp/boostd" "$src" || { echo "FAIL: build"; exit 1; }

me="$(id -u)"
# The exe the daemon will see for a python client: read it the way the daemon does, from another
# process (under QEMU user-mode emulation, as in the aarch64 package build, that is the emulator).
python3 -I -c 'import time; time.sleep(30)' &
probe=$!
n=0
while [ ! -e "/proc/$probe/exe" ] && [ $n -lt 40 ]; do sleep 0.05; n=$((n + 1)); done
pyexe="$(readlink "/proc/$probe/exe")"
kill "$probe" 2>/dev/null; wait "$probe" 2>/dev/null
# The session as logind makes it: the shell's processes are in a scope below the user's slice.
user=user.slice/user-1000.slice
scope=$user/session-3.scope
proc="$tmp/proc"
cg="$tmp/cg" dev="$tmp/dev" sock="$tmp/boost.sock" state="$tmp/state"
tree() {
    rm -rf "$cg" "$dev" "$state" "$proc"
    mkdir -p "$cg/$scope" "$cg/$user/session-4.scope" "$cg/$user/user@1000.service" "$dev/3d00000.gpu" "$dev/soc:cpu-bw"
    echo 0.00 > "$cg/user.slice/cpu.uclamp.min"
    echo 0.00 > "$cg/$user/cpu.uclamp.min"
    echo 20.00 > "$cg/$scope/cpu.uclamp.min"
    echo 20.00 > "$cg/$user/session-4.scope/cpu.uclamp.min"
    echo 0.00 > "$cg/$user/user@1000.service/cpu.uclamp.min"
    echo 253000000 > "$dev/3d00000.gpu/min_freq"
    echo 850000000 > "$dev/3d00000.gpu/max_freq"
    echo "253000000 355000000 430000000 565000000 650000000 800000000 850000000" > "$dev/3d00000.gpu/available_frequencies"
    echo 1 > "$dev/soc:cpu-bw/min_freq"
}
start() { # extra TESSERA_BOOST_* assignments in "$@"
    rm -f "$sock"
    env TESSERA_BOOST_CONF=/nonexistent TESSERA_BOOST_CGROUP_FS="$cg" TESSERA_BOOST_DEVFREQ_DIR="$dev" \
        TESSERA_BOOST_SOCKET="$sock" TESSERA_BOOST_STATE_FILE="$state" TESSERA_BOOST_PROC="$proc" \
        TESSERA_BOOST_SHELL_EXE="$pyexe" TESSERA_BOOST_UID="$me" TESSERA_BOOST_GPU_BOOST=mid "$@" "$tmp/boostd" 2>"$tmp/log" &
    pid=$!
    n=0
    while [ ! -S "$sock" ] && [ $n -lt 100 ]; do sleep 0.05; n=$((n + 1)); done
}
stop() { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; pid=""; }
now() { echo "$(cat "$cg/$scope/cpu.uclamp.min") $(cat "$cg/user.slice/cpu.uclamp.min") $(cat "$dev/3d00000.gpu/min_freq")"; }
# The clients write the /proc/<pid>/cgroup the daemon reads for them ($CG: which cgroup they claim).
cl() { FAKE_PROC="$proc" FAKE_CGROUP="${CG:-/$scope}" python3 -I "$here/boostd_client.py" "$sock" "$cg" "$dev" "$1"; }
last() { awk '{print $NF}'; }
# hold VERB SECONDS: a client that stays connected (pid in $hpid), returned once the daemon has
# had time to see its verb (a python start takes seconds under emulation, so no fixed sleep).
hold() {
    rm -f "$tmp/ready"
    FAKE_PROC="$proc" FAKE_CGROUP="${CG:-/$scope}" python3 -I "$here/boostd_hold.py" "$sock" "$1" "$2" "$tmp/ready" &
    hpid=$!
    n=0
    while [ ! -e "$tmp/ready" ] && [ $n -lt 200 ]; do sleep 0.1; n=$((n + 1)); done
    sleep 0.3
}
REST_CPU="20.00 0.00"
REST="$REST_CPU 253000000"

# touch: level while held, a short tail after release, then the originals
tree; start
check "at rest: untouched" "$REST" "$(cl 'sleep 50;print')"
check "touch: 40 %, slices raised, gpu mid" "40 40 565000000" "$(cl 'send touch;sleep 100;print')"
sleep 0.3
check "disconnect restores" "$REST" "$(now)"
check "sibling untouched" "0.00" "$(cat "$cg/$user/user@1000.service/cpu.uclamp.min")"
check "other devfreq node untouched" 1 "$(cat "$dev/soc:cpu-bw/min_freq")"
check "state file removed" "no" "$([ -e "$state" ] && echo yes || echo no)"
check "release: tail then restore" "40 40 565000000;$REST" \
    "$(cl 'send touch;send release;sleep 100;print;sleep 500;print' | paste -sd';')"
stop

# launch: 60 %, idle ends it, a touch during it stays under it
tree; start
check "launch 60 %" "60 60 565000000" "$(cl 'send launch;sleep 100;print')"
check "idle ends launch" "$REST" "$(cl 'send launch;send idle;sleep 100;print')"
check "touch during launch keeps the launch level" "60 60 565000000" "$(cl 'send launch;send touch;sleep 100;print')"
stop

# expiry without a renewal and without a close
tree; start TESSERA_BOOST_TOUCH_MAX_MS=300 TESSERA_BOOST_LAUNCH_MS=200
check "touch lapses by itself" "40 40 565000000;$REST" "$(cl 'send touch;sleep 100;print;sleep 400;print' | paste -sd';')"
check "launch lapses by itself" "60 60 565000000;$REST" "$(cl 'send launch;sleep 100;print;sleep 300;print' | paste -sd';')"
check "animating <ms> is clamped to the touch max" "$REST" "$(cl 'send animating 100000;sleep 450;print')"
check "animating below the max" "40 40 565000000" "$(cl 'send animating 250;sleep 100;print')"
stop
tree; start TESSERA_BOOST_TOUCH_MAX_MS=999999 TESSERA_BOOST_LAUNCH_MS=999999
# not observable in 2 s, but the daemon must still run and boost (the clamp itself is covered above)
check "huge config values accepted" "40 40 565000000" "$(cl 'send touch;sleep 100;print')"
stop

# garbage: no effect, the client is dropped after a few bad lines, the daemon lives
tree; start
check "garbage verbs do nothing" "$REST" "$(cl 'send boost;send touch now;send animating -1;send animating 1e9;send /etc/passwd;send launch extra;send ../../x;send TOUCH;sleep 100;print')"
python3 -I "$here/boostd_garbage.py" "$sock"
sleep 0.2
check "binary garbage and a long line" "$REST" "$(now)"
check "daemon still serves" "40 40 565000000" "$(cl 'send touch;sleep 100;print')"
stop

# SIGTERM restores; after SIGKILL the boost stays until --restore or the next start
tree; start
hold launch 5
cpid=$hpid
check "boosted while the client lives" "60 60 565000000" "$(now)"
kill -TERM "$pid"; wait "$pid" 2>/dev/null; pid=""
check "SIGTERM restores" "$REST" "$(now)"
kill "$cpid" 2>/dev/null
tree; start
hold launch 5
cpid=$hpid
kill -KILL "$pid"; wait "$pid" 2>/dev/null; pid=""
check "SIGKILL leaves the boost, state file saved" "60 60 565000000 yes" "$(now) $([ -e "$state" ] && echo yes || echo no)"
env TESSERA_BOOST_CONF=/nonexistent TESSERA_BOOST_CGROUP_FS="$cg" TESSERA_BOOST_DEVFREQ_DIR="$dev" \
    TESSERA_BOOST_STATE_FILE="$state" "$tmp/boostd" --restore 2>/dev/null
check "--restore after a crash" "$REST" "$(now)"
kill "$cpid" 2>/dev/null
tree; start
hold launch 5
cpid=$hpid
kill -KILL "$pid"; wait "$pid" 2>/dev/null; pid=""
kill "$cpid" 2>/dev/null
start
check "a restart recovers the originals first" "$REST" "$(cl 'sleep 50;print')"
stop

# line parser: an overlong line is discarded up to its newline, not parsed in pieces
tree; start
check "overlong line: the tail is not a verb" "$REST" "$(cl 'rawA 64;raw touch\n;sleep 100;print')"
check "the next line after it still works" "40 40 565000000" "$(cl 'rawA 200;raw \n;send touch;sleep 100;print')"
check "bad lines are forgiven by a good one" "40 40 565000000" \
    "$(cl 'send x;send x;send x;send x;send x;send x;send x;send release;send x;send x;send x;send x;send x;send x;send x;send touch;sleep 100;print')"
check "eight bad lines in a row drop the client" "$REST" \
    "$(cl 'send x;send x;send x;send x;send x;send x;send x;send x;send x;send x;sleep 100;send touch;sleep 100;print' 2>/dev/null)"
stop

# only the shell may connect: right uid and exe, and no more than two connections
tree; start TESSERA_BOOST_SHELL_EXE=/usr/bin/tessera
check "another program of the session user is refused" "$REST" "$(cl 'send touch;sleep 150;print' 2>/dev/null)"
stop
tree; start TESSERA_BOOST_UID=$((me + 1))
check "another user is refused" "$REST" "$(cl 'send touch;sleep 150;print' 2>/dev/null)"
stop
tree; start TESSERA_BOOST_SHELL_EXE="$pyexe (deleted)x"
check "a different exe string is refused" "$REST" "$(cl 'send touch;sleep 150;print' 2>/dev/null)"
stop
tree; start
hold release 20
h1=$hpid
hold release 20
h2=$hpid
check "a third connection cannot boost while two are open" "$REST" "$(cl 'send touch;sleep 150;print' 2>/dev/null)"
kill "$h1" "$h2" 2>/dev/null; wait "$h1" "$h2" 2>/dev/null
sleep 0.2
check "slots free again after they close" "40 40 565000000" "$(cl 'send touch;sleep 100;print')"
stop

# originals are read again before each boost; "max" counts as 100 %
tree; start
cl 'send touch;sleep 100' ; sleep 0.3
echo 30.00 > "$cg/$scope/cpu.uclamp.min"
echo 355000000 > "$dev/3d00000.gpu/min_freq"
cl 'send touch;sleep 100' ; sleep 0.3
check "restores what the files held before the boost, not the value from the start" "30.00 0.00 355000000" "$(now)"
echo max > "$cg/$scope/cpu.uclamp.min"
check "uclamp max is never lowered" "max" "$(cl 'send launch;sleep 100;print' | awk '{print $1}')"
sleep 0.3
check "and is put back as max" "max" "$(cat "$cg/$scope/cpu.uclamp.min")"
stop

# SIGTERM while idle ends the daemon at once
tree; start
sleep 0.2
kill -TERM "$pid"
n=0
while kill -0 "$pid" 2>/dev/null && [ $n -lt 20 ]; do sleep 0.05; n=$((n + 1)); done
check "SIGTERM while idle: exits within 1 s" "gone" "$(kill -0 "$pid" 2>/dev/null && echo alive || echo gone)"
wait "$pid" 2>/dev/null; pid=""

# the session's cgroup comes from the process that connects
other="$cg/$user/session-4.scope/cpu.uclamp.min"
tree; start
check "the middle level is raised too" "40" "$(cl 'send touch;sleep 100' ; cl 'send touch;sleep 5000' & sleep 1; cat "$cg/$user/cpu.uclamp.min"; kill $! 2>/dev/null)"
sleep 0.3
CG="/$user/session-4.scope" hold launch 20
check "another session of the user: its own scope is raised" "60 20.00" "$(cat "$other") $(cat "$cg/$scope/cpu.uclamp.min")"
check "the session that speaks is the one boosted" "60 60 565000000" "$(cl 'send launch;sleep 100;print')"
check "and the one before is put back" "20.00" "$(cat "$other")"
kill "$hpid" 2>/dev/null; wait "$hpid" 2>/dev/null
sleep 0.2
hold launch 20
rm -rf "${cg:?}/$scope"
kill "$hpid" 2>/dev/null; wait "$hpid" 2>/dev/null
sleep 0.2
check "a session whose cgroup is gone: the rest is put back" "0.00 0" "$(cat "$cg/user.slice/cpu.uclamp.min") $(grep -c 'could not' "$tmp/log")"
stop
tree; start
for bad in / /../etc "/$user/../../x" "/$scope (deleted)" "$scope" ""; do
    check "cgroup '$bad' refused, gpu still boosted" "$REST_CPU 565000000" "$(CG="${bad:-none}" cl 'send touch;sleep 100;print')"
done
stop
tree; start TESSERA_BOOST_CGROUP="/$user/session-4.scope"
check "CGROUP= overrides the shell's own" "20.00 40" "$(cl 'send touch;sleep 100;print' | awk '{print $1}') $(cl 'send touch;sleep 2000' & sleep 0.7; cat "$other"; kill $! 2>/dev/null)"
stop

# variants
tree; rm -f "$cg/$scope/cpu.uclamp.min"; start
check "no uclamp: no CPU boost, gpu still boosted" "- 0.00 565000000" "$(cl 'send touch;sleep 100;print')"
stop
tree; start TESSERA_BOOST_GPU_BOOST=off
check "gpu off" "40 40 253000000" "$(cl 'send touch;sleep 100;print')"
stop
tree; start TESSERA_BOOST_GPU_BOOST=max
check "gpu max" "850000000" "$(cl 'send touch;sleep 100;print' | last)"
stop
tree; start TESSERA_BOOST_GPU_BOOST=600000000
check "gpu by frequency: next one up" "650000000" "$(cl 'send touch;sleep 100;print' | last)"
stop
tree; echo 700000000 > "$dev/3d00000.gpu/min_freq"; start
check "never lowers an already higher gpu floor" "700000000" "$(cl 'send touch;sleep 100;print' | last)"
stop
tree; printf '# comment\nCPU_TOUCH_PCT = 10\nCPU_LAUNCH_PCT=75\n' > "$tmp/c.conf"; start TESSERA_BOOST_CONF="$tmp/c.conf"
check "config file: touch 10 % is below the 20 % floor" "20.00" "$(cl 'send touch;sleep 100;print' | awk '{print $1}')"
check "config file: launch 75 %" "75" "$(cl 'send launch;sleep 100;print' | awk '{print $1}')"
stop

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
