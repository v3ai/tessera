#!/bin/sh
# tessera-time-sync against fake timedatectl / systemctl / curl / date (no network, no root).
#   sh packaging/pmos/tests/time_sync_test.sh packaging/pmos/postmarketos-ui-tessera/tessera-time-sync [shell]
set -u
script="${1:?usage: $0 path/to/tessera-time-sync [shell]}"
sh_="${2:-sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/timesync-test-XXXXXX")"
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
realdate="$(command -v date)"
bin="$tmp/bin"
mkdir -p "$bin" "$tmp/zoneinfo/Europe" "$tmp/home/.config/tessera"
: >"$tmp/zoneinfo/Europe/Lisbon"

cat >"$bin/timedatectl" <<EOF
#!/bin/sh
echo "timedatectl \$*" >>"$tmp/calls"
case "\$*" in
"show -p NTP --value") cat "$tmp/ntp" ;;
"show -p NTPSynchronized --value") cat "$tmp/synced" ;;
"show -p Timezone --value") cat "$tmp/zone" ;;
esac
exit 0
EOF
cat >"$bin/systemctl" <<EOF
#!/bin/sh
echo "systemctl \$*" >>"$tmp/calls"
EOF
cat >"$bin/sleep" <<EOF
#!/bin/sh
echo sleep >>"$tmp/sleeps"
EOF
# curl -sI URL -> fake headers; curl -sf URL -> fake zone body.
cat >"$bin/curl" <<EOF
#!/bin/sh
for a; do url="\$a"; done
echo "curl \$url" >>"$tmp/calls"
case "\$*" in
*-sI*) [ -f "$tmp/headers" ] && cat "$tmp/headers" ;;
*) [ -f "$tmp/zonebody" ] && cat "$tmp/zonebody" ;;
esac
exit 0
EOF
# date: -s is recorded (and not applied), the rest is the real date.
cat >"$bin/date" <<EOF
#!/bin/sh
case "\$*" in
"-u -s "*) echo "date \$*" >>"$tmp/calls"; exit 0 ;;
esac
exec "$realdate" "\$@"
EOF
chmod +x "$bin"/*

reset() { # ntp synced zone
    rm -f "$tmp/calls" "$tmp/sleeps" "$tmp/headers" "$tmp/zonebody" "$tmp/state"
    rmdir "$tmp/lock.d" 2>/dev/null
    echo "$1" >"$tmp/ntp"
    echo "$2" >"$tmp/synced"
    echo "$3" >"$tmp/zone"
    echo '{"datetime.automatic": true}' >"$tmp/home/.config/tessera/settings.json"
}
# shellcheck disable=SC2086 # $sh_ may be "busybox sh"
run() {
    PATH="$bin:$PATH" TESSERA_TIME_STATE="$tmp/state" TESSERA_TIME_LOCK="$tmp/lock" TESSERA_TIME_WAIT=3 \
        TESSERA_ZONEINFO="$tmp/zoneinfo" TESSERA_SETTINGS_GLOB="$tmp/home/.config/tessera/settings.json" \
        TESSERA_TIME_FOREGROUND=1 TESSERA_DATE_URLS="https://a.test/ https://b.test/" \
        TESSERA_ZONE_URLS="https://z.test/tz" $sh_ "$script" "$@" >/dev/null 2>&1
}
calls() { cat "$tmp/calls" 2>/dev/null; }
has() { calls | grep -q -- "$1" && echo yes || echo no; }
state() { sed -n "s/^$1=//p" "$tmp/state" 2>/dev/null; }
future="$(TZ=UTC "$realdate" -u -d "@$(($("$realdate" +%s) + 3600))" "+%a, %d %b %Y %H:%M:%S GMT")"
now="$(TZ=UTC "$realdate" -u "+%a, %d %b %Y %H:%M:%S GMT")"

# NTP already synced: timesyncd is restarted, state says ntp, no HTTPS, no sleeping.
reset yes yes UTC
run
check "ntp: exit" 0 $?
check "ntp: timesyncd restarted" yes "$(has 'systemctl restart systemd-timesyncd')"
check "ntp: source" ntp "$(state source)"
check "ntp: no https" no "$(has 'curl https://a.test')"

# Automatic time off: nothing at all.
reset no no UTC
run
check "auto off: nothing restarted" no "$(has 'systemctl')"
check "auto off: no state" "" "$(state source)"

# NTP blocked: waits, then sets the clock from the Date header (1 h ahead).
reset yes no UTC
printf 'HTTP/2 204\r\nDate: %s\r\nServer: x\r\n\r\n' "$future" >"$tmp/headers"
run
check "https: waited" 3 "$(wc -l <"$tmp/sleeps" | tr -d ' ')"
check "https: clock set" yes "$(has 'date -u -s ')"
check "https: source" https "$(state source)"

# Header within 5 s: not set, still recorded.
reset yes no UTC
printf 'HTTP/2 204\r\nDate: %s\r\n\r\n' "$now" >"$tmp/headers"
run
check "close enough: clock untouched" no "$(has 'date -u -s ')"
check "close enough: source" https "$(state source)"

# Garbage / ancient headers are ignored.
reset yes no UTC
printf 'HTTP/2 204\r\nDate: Thu, 01 Jan 1970 00:00:00 GMT\r\n\r\n' >"$tmp/headers"
run
check "1970 header: clock untouched" no "$(has 'date -u -s ')"
check "1970 header: no state" "" "$(state source)"

# Time zone from geo-IP.
reset yes yes UTC
echo "Europe/Lisbon" >"$tmp/zonebody"
run
check "zone: set" yes "$(has 'timedatectl set-timezone Europe/Lisbon')"
check "zone: state" Europe/Lisbon "$(state zone)"

# Same zone: no call. Unknown / malformed answer: no call.
reset yes yes Europe/Lisbon
echo "Europe/Lisbon" >"$tmp/zonebody"
run
check "zone unchanged: no call" no "$(has 'set-timezone')"
reset yes yes UTC
echo "<html>rate limited</html>" >"$tmp/zonebody"
run
check "zone garbage: no call" no "$(has 'set-timezone')"
echo "Mars/Olympus" >"$tmp/zonebody"
run
check "zone unknown: no call" no "$(has 'set-timezone')"

# Automatic time zone switched off in Settings: no lookup at all.
reset yes yes UTC
echo "Europe/Lisbon" >"$tmp/zonebody"
echo '{"datetime.autoZone": false}' >"$tmp/home/.config/tessera/settings.json"
run
check "autoZone off: no lookup" no "$(has 'curl https://z.test')"
check "autoZone off: no call" no "$(has 'set-timezone')"

# Dispatcher semantics: lo, down, connectivity-change without FULL do nothing; up does.
reset yes yes UTC
run lo up
check "dispatcher lo: nothing" no "$(has 'systemctl')"
run wlan0 down
check "dispatcher down: nothing" no "$(has 'systemctl')"
CONNECTIVITY_STATE=LIMITED run wlan0 connectivity-change
check "dispatcher limited: nothing" no "$(has 'systemctl')"
run wlan0 up
check "dispatcher up: runs" yes "$(has 'systemctl restart')"
reset yes yes UTC
CONNECTIVITY_STATE=FULL run wlan0 connectivity-change
check "dispatcher full: runs" yes "$(has 'systemctl restart')"

# A second run while one is active is a no-op.
reset yes yes UTC
mkdir "$tmp/lock.d"
run
check "locked: nothing" no "$(has 'systemctl')"

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
[ "$fails" -eq 0 ]
