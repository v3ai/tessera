#!/bin/sh
# tessera-session-boost against a fake cgroup tree.
#   sh packaging/tests/session_boost_test.sh packaging/deb/tessera-phone/files/tessera-session-boost [shell]
set -u
script="${1:?usage: $0 path/to/tessera-session-boost [shell]}"
sh_="${2:-sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/boost-test-XXXXXX")"
trap 'rm -rf "${tmp:?}"' EXIT
fails=0
check() { # name, expected, actual
    if [ "$2" = "$3" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1: expected '$2', got '$3'"
        fails=$((fails + 1))
    fi
}
# The session as logind makes it, and the user's service manager next to it.
user=user.slice/user-1000.slice
scope=$user/session-3.scope
mkdir -p "$tmp/bin" "$tmp/proc/77" "$tmp/proc/self"
echo "0::/$scope" > "$tmp/proc/77/cgroup"
echo "0::/system.slice/vera-session.service" > "$tmp/proc/self/cgroup"
printf '#!/bin/sh\necho "$*" >> "%s/systemctl"\n' "$tmp" > "$tmp/bin/systemctl"
chmod +x "$tmp/bin/systemctl"
tree() { # fresh tree
    rm -rf "${tmp:?}/cg" "$tmp/systemctl"
    mkdir -p "$tmp/cg/$scope" "$tmp/cg/$user/user@1000.service"
    for d in user.slice "$user" "$scope" "$user/user@1000.service"; do
        echo "0.00" > "$tmp/cg/$d/cpu.uclamp.min"
    done
}
# shellcheck disable=SC2086 # $sh_ may be "busybox sh"
run() { PATH="$tmp/bin:$PATH" TESSERA_CGROUP_FS="$tmp/cg" TESSERA_PROC="$tmp/proc" TESSERA_CGROUP="${CG:-}" MAINPID=77 $sh_ "$script" "$@" >/dev/null 2>&1; }

# Default: 20 % on the scope of the main process and its slices, the sibling untouched.
tree
run
check "exit status" 0 $?
check "session floor" 20 "$(cat "$tmp/cg/$scope/cpu.uclamp.min")"
check "slice allows it" 20 "$(cat "$tmp/cg/user.slice/cpu.uclamp.min")"
check "user slice allows it" 20 "$(cat "$tmp/cg/$user/cpu.uclamp.min")"
check "CPU weight of the scope" "set-property --runtime session-3.scope CPUWeight=400 ManagedOOMPreference=avoid" "$(cat "$tmp/systemctl")"
check "sibling untouched" 0.00 "$(cat "$tmp/cg/$user/user@1000.service/cpu.uclamp.min")"

# Explicit value; a higher ancestor value is kept.
tree
echo "50.00" > "$tmp/cg/user.slice/cpu.uclamp.min"
run 30
check "explicit value" 30 "$(cat "$tmp/cg/$scope/cpu.uclamp.min")"
check "higher parent kept" 50.00 "$(cat "$tmp/cg/user.slice/cpu.uclamp.min")"

# Without uclamp files (kernel without CONFIG_UCLAMP_TASK_GROUP): nothing, exit 0.
rm -rf "${tmp:?}/cg"
mkdir -p "$tmp/cg/$scope"
run
check "no uclamp: exit 0" 0 $?
check "no uclamp: nothing written" "" "$(ls "$tmp/cg/$scope")"

# Garbage argument and root cgroup: exit 0, nothing written.
tree
run abc
check "bad argument: exit 0" 0 $?
check "bad argument: untouched" 0.00 "$(cat "$tmp/cg/$scope/cpu.uclamp.min")"
CG=/ run
check "root cgroup: exit 0" 0 $?
CG="/$user/../../x" run
check "path with ..: exit 0, untouched" "0 0.00" "$? $(cat "$tmp/cg/user.slice/cpu.uclamp.min")"

# Not a session scope (the service without a logind session): no unit property is touched.
tree
CG="/$user/user@1000.service" run
check "other cgroup: no set-property" no "$([ -e "$tmp/systemctl" ] && echo yes || echo no)"

# Over 100 is clamped.
tree
run 250
check "clamped to 100" 100 "$(cat "$tmp/cg/$scope/cpu.uclamp.min")"

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
[ "$fails" -eq 0 ]
