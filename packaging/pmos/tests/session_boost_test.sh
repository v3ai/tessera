#!/bin/sh
# tessera-session-boost against a fake cgroup tree.
#   sh packaging/pmos/tests/session_boost_test.sh packaging/pmos/postmarketos-ui-tessera/tessera-session-boost [shell]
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
tree() { # fresh tree: system.slice/tinydm.service and a sibling service
    rm -rf "${tmp:?}/cg"
    mkdir -p "$tmp/cg/system.slice/tinydm.service" "$tmp/cg/system.slice/other.service"
    for d in system.slice system.slice/tinydm.service system.slice/other.service; do
        echo "0.00" > "$tmp/cg/$d/cpu.uclamp.min"
    done
}
# shellcheck disable=SC2086 # $sh_ may be "busybox sh"
run() { TESSERA_CGROUP_FS="$tmp/cg" TESSERA_CGROUP="${CG:-/system.slice/tinydm.service}" $sh_ "$script" "$@" >/dev/null 2>&1; }

# Default: 20 % on the service and its slice, the sibling untouched.
tree
run
check "exit status" 0 $?
check "service floor" 20 "$(cat "$tmp/cg/system.slice/tinydm.service/cpu.uclamp.min")"
check "slice allows it" 20 "$(cat "$tmp/cg/system.slice/cpu.uclamp.min")"
check "sibling untouched" 0.00 "$(cat "$tmp/cg/system.slice/other.service/cpu.uclamp.min")"

# Explicit value; a higher ancestor value is kept.
tree
echo "50.00" > "$tmp/cg/system.slice/cpu.uclamp.min"
run 30
check "explicit value" 30 "$(cat "$tmp/cg/system.slice/tinydm.service/cpu.uclamp.min")"
check "higher parent kept" 50.00 "$(cat "$tmp/cg/system.slice/cpu.uclamp.min")"

# Without uclamp files (kernel without CONFIG_UCLAMP_TASK_GROUP): nothing, exit 0.
rm -rf "${tmp:?}/cg"
mkdir -p "$tmp/cg/system.slice/tinydm.service"
run
check "no uclamp: exit 0" 0 $?
check "no uclamp: nothing written" "" "$(ls "$tmp/cg/system.slice/tinydm.service")"

# Garbage argument and root cgroup: exit 0, nothing written.
tree
run abc
check "bad argument: exit 0" 0 $?
check "bad argument: untouched" 0.00 "$(cat "$tmp/cg/system.slice/tinydm.service/cpu.uclamp.min")"
CG=/ run
check "root cgroup: exit 0" 0 $?

# Over 100 is clamped.
tree
run 250
check "clamped to 100" 100 "$(cat "$tmp/cg/system.slice/tinydm.service/cpu.uclamp.min")"

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
[ "$fails" -eq 0 ]
