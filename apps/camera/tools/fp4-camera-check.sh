#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Camera check for the Fairphone 4 (works on any phone whose cameras go through libcamera).
#
# Run it ON THE PHONE as the session user (not root), over ssh or in the terminal app, with the
# Camera app closed:
#
#   sh fp4-camera-check.sh [output-dir]          # installed as /usr/share/tessera/camera/ too
#
# It walks the camera stack from the bottom up and says which layer fails:
#   1 kernel     sensor / CAMSS / CCI drivers, device tree, probe messages
#   2 access     device nodes and /dev/udmabuf for this user
#   3 libcamera  `cam -l`, then a few frames from every camera into files
#   4 GStreamer  libcamerasrc, the device list the app sees, one JPEG per camera
#   5 app        what the Camera app logged the last time it ran
# Every step prints PASS / FAIL / SKIP; the output directory (default
# ~/tessera-camera-check) gets report.txt plus the captured frames, to look at or send along.
# Exit status: 0 when no step failed, 1 otherwise.

out="${1:-$HOME/tessera-camera-check}"
mkdir -p "$out" || exit 2
report="$out/report.txt"
: > "$report"
fails=0
frames="${FRAMES:-8}"

say() { printf '%s\n' "$*" | tee -a "$report"; }
head1() { say ""; say "== $* =="; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; fails=$((fails + 1)); }
skip() { say "SKIP  $*"; }
have() { command -v "$1" >/dev/null 2>&1; }
# run <seconds> <command...>: output into the report, a time limit when `timeout` exists.
run() {
    t="$1"; shift
    say "\$ $*"
    if have timeout; then timeout "$t" "$@" >> "$report" 2>&1; else "$@" >> "$report" 2>&1; fi
}

say "Tessera camera check, $(date 2>/dev/null)"
say "device: $(cat /sys/firmware/devicetree/base/model 2>/dev/null | tr -d '\0')"
say "kernel: $(uname -r)   user: $(id -un) ($(id -nG))"
[ "$(id -u)" = 0 ] && say "NOTE  running as root: the access checks say nothing about the session user"

# ---------------------------------------------------------------------------------------------
head1 "1 kernel"
mods=""
for m in qcom_camss imx582 imx576 i2c_qcom_cci v4l2_cci; do
    if [ -d "/sys/module/$m" ]; then mods="$mods $m"; fi
done
say "loaded camera modules:${mods:- none}"
if [ -d /sys/module/qcom_camss ] || ls /sys/bus/platform/drivers/qcom-camss/*.camss >/dev/null 2>&1 \
   || ls /sys/bus/platform/drivers/qcom-camss/* 2>/dev/null | grep -q camss; then
    pass "CAMSS driver is there"
else
    if have modinfo && modinfo qcom-camss >/dev/null 2>&1; then
        fail "qcom-camss exists but is not loaded (try: sudo modprobe qcom-camss)"
    else
        fail "this kernel has no qcom-camss driver"
    fi
fi
sensors=0
for d in /sys/bus/i2c/devices/*; do
    [ -e "$d/of_node/compatible" ] || continue
    c="$(tr '\0' ' ' < "$d/of_node/compatible")"
    case "$c" in
    *imx582*|*imx576*)
        sensors=$((sensors + 1))
        if [ -e "$d/driver" ]; then
            pass "sensor $c at $(basename "$d"): bound to $(basename "$(readlink "$d/driver")")"
        else
            fail "sensor $c at $(basename "$d"): no driver bound (module missing, or its probe failed: see dmesg below)"
        fi ;;
    esac
done
[ "$sensors" -gt 0 ] || fail "the device tree has no imx582 / imx576 sensor on an I2C (CCI) bus"
if ls /dev/media* >/dev/null 2>&1; then
    pass "media controller: $(ls /dev/media* | tr '\n' ' ')"
else
    fail "no /dev/media* node: the camera subsystem did not register (sensor or CAMSS probe failed or still deferred)"
fi
say "video4linux nodes:"
for v in /sys/class/video4linux/*; do
    [ -e "$v/name" ] && say "  $(basename "$v")  $(cat "$v/name")"
done
if have media-ctl; then
    for m in /dev/media*; do run 10 media-ctl -d "$m" -p; done
    say "(media graph above in report.txt)"
else
    skip "media-ctl is not installed (sudo apt install v4l-utils for the full media graph)"
fi
say "dmesg (camera lines):"
if dmesg >/dev/null 2>&1; then
    dmesg | grep -i -E 'camss|imx5[78]|cci|csiphy|csid|vfe|camcc' | tail -n 40 | tee -a "$report"
elif have journalctl; then
    journalctl -k -b --no-pager 2>/dev/null | grep -i -E 'camss|imx5[78]|cci|csiphy|csid|vfe|camcc' | tail -n 40 | tee -a "$report"
else
    skip "cannot read the kernel log as this user (sudo dmesg | grep -i -e camss -e imx5)"
fi

# ---------------------------------------------------------------------------------------------
head1 "2 access"
bad=0
for n in /dev/media* /dev/video* /dev/v4l-subdev*; do
    [ -e "$n" ] || continue
    if [ ! -r "$n" ] || [ ! -w "$n" ]; then
        bad=$((bad + 1))
        say "  no access: $(ls -l "$n")"
    fi
done
if [ "$bad" -eq 0 ]; then pass "this user can open the media, video and subdevice nodes"
else fail "$bad camera nodes are not open to this user (group video? id: $(id -nG))"; fi
if [ -e /dev/udmabuf ]; then
    if [ -r /dev/udmabuf ] && [ -w /dev/udmabuf ]; then pass "/dev/udmabuf is open to this user (software ISP buffers)"
    else fail "/dev/udmabuf is not open to this user: $(ls -l /dev/udmabuf) (70-tessera.rules gives it to the active session)"; fi
else
    say "NOTE  no /dev/udmabuf; dma heaps: $(ls /dev/dma_heap 2>/dev/null | tr '\n' ' ')"
fi
if ls /dev/dri/renderD* >/dev/null 2>&1; then
    for r in /dev/dri/renderD*; do
        if [ -r "$r" ] && [ -w "$r" ]; then pass "$r is open to this user (GPU software ISP)"
        else say "NOTE  $r is not open to this user: the software ISP will run on the CPU"; fi
    done
fi

# ---------------------------------------------------------------------------------------------
head1 "3 libcamera"
if have dpkg-query; then
    # installed packages (status "ii") with their versions
    say "packages: $(dpkg-query -W -f='${db:Status-Abbrev} ${Package} ${Version}\n' 'libcamera*' 'gstreamer1.0-libcamera' 'pipewire-libcamera' 'linux-image-*' 'gstreamer1.0-plugins-base' 'libqt6multimedia6' 'tessera-app-camera' 2>/dev/null | awk '$1 == "ii" { print $2 "=" $3 }' | tr '\n' ' ')"
fi
ncam=0
if have cam; then
    cam -l > "$out/cam-list.txt" 2> "$out/cam-list.log"
    cat "$out/cam-list.txt" | tee -a "$report"
    ncam="$(grep -c -E '^[0-9]+: ' "$out/cam-list.txt")"
    if [ "$ncam" -gt 0 ]; then
        pass "libcamera lists $ncam camera(s) (the FP4 has 3: main and ultra-wide imx582, front imx576)"
    else
        fail "libcamera lists no camera: see $out/cam-list.log (kernel layer above, or no pipeline handler for this device)"
        tail -n 15 "$out/cam-list.log" | tee -a "$report"
    fi
    i=1
    while [ "$i" -le "$ncam" ]; do
        say "-- camera $i: formats and controls"
        run 20 cam -c "$i" -I
        run 20 cam -c "$i" --list-properties
        rm -f "$out/cam$i-"*.bin
        say "\$ cam -c $i -C$frames --file=$out/cam$i-#.bin   (log: cam$i.log)"
        if have timeout; then
            LIBCAMERA_LOG_LEVELS='*:INFO' timeout 60 cam -c "$i" -C"$frames" --file="$out/cam$i-#.bin" > "$out/cam$i.log" 2>&1
        else
            LIBCAMERA_LOG_LEVELS='*:INFO' cam -c "$i" -C"$frames" --file="$out/cam$i-#.bin" > "$out/cam$i.log" 2>&1
        fi
        got="$(ls "$out/cam$i-"*.bin 2>/dev/null | wc -l)"
        grep -E 'fps|SoftwareIsp|Debayer|IPAProxy|ERROR|WARN' "$out/cam$i.log" | tail -n 12 >> "$report"
        if [ "$got" -gt 0 ]; then
            last="$(ls "$out/cam$i-"*.bin | tail -n 1)"
            pass "camera $i: $got frames captured ($(wc -c < "$last") bytes each, raw pixels; the stream line of cam$i.log has size and format)"
            grep -m 2 -E 'Using camera|stream0|-> ' "$out/cam$i.log" >> "$report"
            # Raw frames are tens of megabytes each and step 4 writes a JPEG to look at: drop them.
            rm -f "$out/cam$i-"*.bin
        else
            fail "camera $i: no frame captured, see $out/cam$i.log"
            tail -n 12 "$out/cam$i.log" | tee -a "$report"
        fi
        i=$((i + 1))
    done
else
    fail "cam is not installed (sudo apt install libcamera-tools)"
fi

# ---------------------------------------------------------------------------------------------
head1 "4 GStreamer"
if have gst-inspect-1.0 && have gst-launch-1.0; then
    if gst-inspect-1.0 libcamerasrc >/dev/null 2>&1; then pass "libcamerasrc is installed"
    else fail "GStreamer has no libcamerasrc (sudo apt install gstreamer1.0-libcamera)"; fi
    if have gst-device-monitor-1.0; then
        run 20 gst-device-monitor-1.0 Video/Source
        say "(device list with caps and properties in report.txt)"
    fi
    if [ -s "$out/cam-list.txt" ]; then
        # "1: Internal back camera (/base/soc@0/cci@ac4a000/i2c-bus@0/camera@1a)" -> the id
        sed -n 's/^[0-9]*: .*(\(\/[^)]*\))$/\1/p' "$out/cam-list.txt" > "$out/cam-ids.txt"
        i=1
        while read -r id; do
            jpg="$out/gst-cam$i.jpg"
            rm -f "$jpg"
            # What the Camera app asks first, in small: a frame of any size, converted, one JPEG.
            say "\$ gst-launch-1.0 libcamerasrc camera-name=$id num-buffers=$frames ! videoconvert ! jpegenc ! multifilesink location=$jpg"
            if have timeout; then
                timeout 60 gst-launch-1.0 -q libcamerasrc camera-name="$id" num-buffers="$frames" ! videoconvert ! jpegenc \
                    ! multifilesink location="$jpg" > "$out/gst-cam$i.log" 2>&1
            else
                gst-launch-1.0 -q libcamerasrc camera-name="$id" num-buffers="$frames" ! videoconvert ! jpegenc \
                    ! multifilesink location="$jpg" > "$out/gst-cam$i.log" 2>&1
            fi
            if [ -s "$jpg" ]; then pass "camera $i through libcamerasrc: $jpg ($(wc -c < "$jpg") bytes)"
            else
                fail "camera $i through libcamerasrc: no picture, see $out/gst-cam$i.log"
                tail -n 8 "$out/gst-cam$i.log" | tee -a "$report"
            fi
            i=$((i + 1))
        done < "$out/cam-ids.txt"
    else
        skip "no libcamera camera to stream from"
    fi
    if have pw-cli; then
        say "PipeWire camera nodes: $(pw-cli ls Node 2>/dev/null | grep -c -i 'libcamera')"
    fi
else
    fail "gst-launch-1.0 / gst-inspect-1.0 are not installed (sudo apt install gstreamer1.0-tools)"
fi

# ---------------------------------------------------------------------------------------------
head1 "5 the Camera app"
log=""
for f in "$HOME/.local/state/tessera/session.log"; do
    [ -r "$f" ] && grep -q 'tessera.camera' "$f" 2>/dev/null && log="$f"
done
if [ -n "$log" ]; then
    say "last camera lines of $log:"
    grep 'tessera.camera' "$log" | tail -n 40 | tee -a "$report"
elif have journalctl && journalctl --user -b --no-pager 2>/dev/null | grep -q 'tessera.camera'; then
    say "last camera lines of the user journal:"
    journalctl --user -b --no-pager 2>/dev/null | grep 'tessera.camera' | tail -n 40 | tee -a "$report"
else
    skip "no tessera.camera log lines yet: open the Camera app once, then run this again"
fi
say ""
say "What to look for: 'sources: backend libcamera', then 'streaming: libcamera ... full WxH' (the"
say "whole sensor area) or which attempt streamed instead, 'photo: WxH frame' after a shot, and"
say "any 'attempt ... failed' line with its GStreamer / libcamera error."
say "To see the app itself start from this shell:"
say "  QT_LOGGING_RULES='tessera.camera=true' tessera-app-camera 2>&1 | grep tessera.camera"

say ""
if [ "$fails" -eq 0 ]; then say "RESULT: no step failed. Report and frames: $out"
else say "RESULT: $fails step(s) failed. Report and frames: $out"; fi
[ "$fails" -eq 0 ]
