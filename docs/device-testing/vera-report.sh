#!/bin/sh
# vera-report.sh - collect what a Vera phone knows about itself, for a device test report.
#
# Run ON THE PHONE as the normal user (over ssh or in the Bash app):
#     sh vera-report.sh [label]
# Writes /tmp/vera-report-<label>-<time>/ and a .tar.gz of it, prints the path.
# Read-only: changes nothing on the phone. Uses doas/sudo only if they work without a password
# prompt (dmesg, kernel GPU files); everything else runs as the user.
#
# Private data: Wi-Fi names, phone numbers, contacts and the passcode record are NOT collected;
# settings.json is copied with its "passcode" section removed. Read the folder before sharing.
set -u
label=${1:-run}
ts=$(date +%Y%m%d-%H%M%S)
out=/tmp/vera-report-$label-$ts
mkdir -p "$out"
cd "$out" || exit 1

have() { command -v "$1" >/dev/null 2>&1; }
# run <file> <command...>: output and errors into <file>, never fail the script
run() { f=$1; shift; { echo "\$ $*"; "$@"; echo "[exit $?]"; } >>"$f" 2>&1; }
root() {
    if have doas && doas -n true 2>/dev/null; then doas -n "$@"
    elif have sudo && sudo -n true 2>/dev/null; then sudo -n "$@"
    else "$@"; fi
}

echo "collecting into $out ..."

# ---- system and versions
run system.txt date
run system.txt uname -a
run system.txt cat /etc/os-release
run system.txt uptime
run system.txt cat /proc/cmdline
if have apk; then
    apk info -v 2>/dev/null | grep -E '^(tessera|postmarketos-ui-tessera|linux-|qt6-qtbase|qt6-qtdeclarative|qt6-qtwayland|mesa|libcamera|pipewire|wireplumber|gstreamer|gst-plugins|feedbackd|modemmanager|networkmanager)' \
        | sort > packages.txt
fi

# ---- boot
if have systemd-analyze; then
    run boot.txt systemd-analyze
    run boot.txt systemd-analyze blame --no-pager
    run boot.txt systemd-analyze critical-chain --no-pager
fi
run boot.txt systemctl --failed --no-pager
run boot.txt systemctl --user --failed --no-pager

# ---- logs (this boot)
journalctl --user -b --no-pager -o short-monotonic > journal-user.txt 2>&1
journalctl --user -b --no-pager -p warning -o short-monotonic > journal-user-warnings.txt 2>&1
journalctl -b --no-pager -p warning -o short-monotonic > journal-system-warnings.txt 2>&1
grep -iE 'tessera|qml|qt\.|segfault|abort|core dump' journal-user.txt | tail -400 > journal-tessera.txt 2>/dev/null
root dmesg > dmesg.txt 2>&1 || true
grep -iE 'error|fail|timeout|warn' dmesg.txt | tail -200 > dmesg-problems.txt 2>/dev/null
if have coredumpctl; then run crashes.txt coredumpctl list --no-pager; fi

# ---- performance: CPU, GPU, thermal, memory
{
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$p" ] || continue
        echo "$p: cpus=$(cat "$p/related_cpus" 2>/dev/null) gov=$(cat "$p/scaling_governor" 2>/dev/null)" \
             "cur=$(cat "$p/scaling_cur_freq" 2>/dev/null) min=$(cat "$p/scaling_min_freq" 2>/dev/null) max=$(cat "$p/scaling_max_freq" 2>/dev/null)"
    done
    for d in /sys/class/devfreq/*; do
        [ -d "$d" ] || continue
        echo "$d: name=$(cat "$d/name" 2>/dev/null) gov=$(cat "$d/governor" 2>/dev/null) cur=$(cat "$d/cur_freq" 2>/dev/null)" \
             "min=$(cat "$d/min_freq" 2>/dev/null) max=$(cat "$d/max_freq" 2>/dev/null) avail=$(cat "$d/available_frequencies" 2>/dev/null)"
        [ -r "$d/trans_stat" ] && { echo "  trans_stat:"; head -30 "$d/trans_stat"; }
    done
    echo "thermal:"
    for z in /sys/class/thermal/thermal_zone*; do
        [ -d "$z" ] && echo "  $(cat "$z/type" 2>/dev/null) $(cat "$z/temp" 2>/dev/null)"
    done
} > perf-hw.txt 2>&1
run memory.txt free -m
run memory.txt cat /proc/swaps
run memory.txt cat /proc/pressure/memory
run memory.txt cat /proc/pressure/cpu
for pid in $(pgrep -f '^/usr/bin/tessera|tessera-app-' 2>/dev/null); do
    echo "$pid $(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null | cut -c1-80) $(grep -E '^(VmRSS|VmSwap|Threads)' /proc/$pid/status 2>/dev/null | tr '\n' ' ')" >> processes.txt
done
run processes.txt top -b -n 1
# the shell's GPU busy time (msm fdinfo), twice, 2 s apart
shell=$(pgrep -x tessera 2>/dev/null | head -1)
if [ -n "$shell" ]; then
    for i in 1 2; do
        echo "--- sample $i $(date +%s.%N)" >> gpu-fdinfo.txt
        for f in /proc/"$shell"/fdinfo/*; do grep -hE '^drm-(driver|client-id|engine|memory|resident)' "$f" 2>/dev/null; done | sort -u >> gpu-fdinfo.txt
        sleep 2
    done
fi

# ---- display, input, audio, power
run display.txt ls -l /dev/dri /dev/input
[ -r /proc/bus/input/devices ] && cp /proc/bus/input/devices input-devices.txt
if have wpctl; then run audio.txt wpctl status; fi
if have upower; then upower -e 2>/dev/null | grep -i bat | while read -r b; do run power.txt upower -i "$b"; done; fi
for f in capacity status current_now voltage_now power_now energy_now charge_now; do
    v=$(cat /sys/class/power_supply/*battery*/$f 2>/dev/null | head -1)
    [ -n "$v" ] && echo "$f=$v" >> power.txt
done

# ---- Vera's own state and logs
st=${XDG_STATE_HOME:-$HOME/.local/state}/tessera
cfg=${XDG_CONFIG_HOME:-$HOME/.config}/tessera
mkdir -p tessera
for f in perf.log perf.log.1 camera.log camera-libcamera.log camera-gst.log; do
    [ -r "$st/$f" ] && tail -n 2000 "$st/$f" > "tessera/$f"
done
[ -r "$cfg/shell.conf" ] && cp "$cfg/shell.conf" tessera/shell.conf
if [ -r "$cfg/settings.json" ]; then
    if have python3; then
        python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d.pop("passcode",None); d.pop("passcodeBackoff",None); json.dump(d,sys.stdout,indent=1,sort_keys=True)' \
            "$cfg/settings.json" > tessera/settings.json 2>/dev/null
    elif have jq; then
        jq 'del(.passcode, .passcodeBackoff)' "$cfg/settings.json" > tessera/settings.json 2>/dev/null
    else
        echo "(no python3/jq: settings.json not copied)" > tessera/settings.json.txt
    fi
fi

# ---- camera (quick: no capture)
if have cam; then run camera.txt cam -l; fi
run camera.txt ls /usr/lib/libcamera/ipa /usr/share/libcamera/ipa/softisp /etc/libcamera/ipa/softisp
if have gst-inspect-1.0; then gst-inspect-1.0 libcamerasrc 2>&1 | head -12 >> camera.txt; fi

cd /tmp || exit 1
tar -czf "$out.tar.gz" "$(basename "$out")" 2>/dev/null
echo "done: $out  ($out.tar.gz)"
