#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Guided capture of raw sensor frames for the software ISP tuning files (black level, white balance).
#
# Run it ON THE PHONE as the session user, with the Camera app closed:
#
#   sh fp4-camera-calibrate.sh [options]        # installed as /usr/share/tessera/camera/ too
#
#   --out DIR        output directory (default ~/tessera-camera-calibration/<date-time>)
#   --cameras "0 1"  camera indices from `cam -l` (default: all)
#   --lights LIST    comma list of: dark, daylight, warm (default dark,daylight,warm)
#   --wait N         seconds to wait after each prompt when stdin is not a terminal (default 25);
#                    on a terminal it waits for Enter instead
#   --keep N         frames kept per capture (default 3; a 4000x2256 raw frame is 11 MB)
#   --settle N       frames skipped first so AGC/AWB settle (default 20)
#   -y               do not wait at all (cards already in place; for scripted runs)
#
# Each step asks for a scene:
#   dark      cover the lens completely (finger over it in a dark room is enough): black level
#   daylight  a white or mid-grey sheet of paper or card filling the whole frame, in daylight,
#             not in direct sun, no shadows, out of focus is fine and even preferred
#   warm      the same sheet under warm indoor light (a tungsten / warm LED lamp, curtains closed)
# For every camera and light it captures raw Bayer frames with `cam --stream role=raw` (falls back
# to the processed stream and says so in the manifest), keeps the last --keep, and records the
# sensor format, exposure, gain and the colour gains the software ISP used.
#
# Result: DIR/manifest.ini, the frames, the libcamera metadata, and DIR.tar.gz. How to send it
# back: apps/camera/README.md, "Diagnosing on the phone" > "Calibration capture".

out="$HOME/tessera-camera-calibration/$(date +%Y%m%d-%H%M%S 2>/dev/null || echo run)"
cams=""
lights="dark,daylight,warm"
wait_s=25
keep=3
settle=20
yes=0
while [ $# -gt 0 ]; do
    case "$1" in
        --out) out="$2"; shift 2 ;;
        --cameras) cams="$2"; shift 2 ;;
        --lights) lights="$2"; shift 2 ;;
        --wait) wait_s="$2"; shift 2 ;;
        --keep) keep="$2"; shift 2 ;;
        --settle) settle="$2"; shift 2 ;;
        -y) yes=1; shift ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        *) echo "unknown option $1 (see --help)" >&2; exit 2 ;;
    esac
done

have() { command -v "$1" >/dev/null 2>&1; }
say() { printf '%s\n' "$*"; }
have cam || { say "cam not found (sudo apt install libcamera-tools)"; exit 2; }
mkdir -p "$out" || exit 2
manifest="$out/manifest.ini"
total=$((settle + keep))

cam -l > "$out/cam-list.txt" 2>&1
camlines="$(grep -E '^ *[0-9]+: ' "$out/cam-list.txt" | sed -e 's/^ *//')"
[ -n "$camlines" ] || { say "cam -l lists no camera, see $out/cam-list.txt"; exit 2; }
[ -n "$cams" ] || cams="$(printf '%s\n' "$camlines" | sed -e 's/:.*//' | tr '\n' ' ')"

cam -h > "$out/cam-help.txt" 2>&1
meta_opt=""
grep -q -e '--metadata' "$out/cam-help.txt" && meta_opt="--metadata"

{
    echo "[kit]"
    echo "version = 1"
    echo "date = $(date 2>/dev/null)"
    echo "device = $(tr -d '\0' < /sys/firmware/devicetree/base/model 2>/dev/null)"
    echo "kernel = $(uname -r)"
    echo "libcamera = $(have dpkg-query && dpkg-query -W -f='${Package} ${Version}\n' 'libcamera0*' 2>/dev/null | head -n 1)"
    echo "settle_frames = $settle"
    echo "cam_metadata_option = ${meta_opt:-none}"
} > "$manifest"

prompt() { # text
    say ""
    say "==> $1"
    if [ "$yes" = 1 ]; then return; fi
    if [ -t 0 ]; then
        printf 'Press Enter when ready: '
        read -r _ || true
    else
        say "    (no terminal: capturing in $wait_s s)"
        sleep "$wait_s"
    fi
}

# last value of a "Name = value" metadata line (cam --metadata prints "\tName = value")
meta() { # file name
    sed -n "s/^[[:space:]]*$2 = //p" "$1" | tail -n 1
}

n=0
for i in $cams; do
    line="$(printf '%s\n' "$camlines" | grep "^$i: " | head -n 1)"
    [ -n "$line" ] || { say "no camera $i, skipped"; continue; }
    camid="$(printf '%s\n' "$line" | sed -n 's/^.*(\([^()]*\))$/\1/p')"
    model="$(printf '%s\n' "$line" | grep -o -i -E 'imx[0-9]+|ov[0-9]+|gc[0-9]+' | head -n 1)"
    [ -n "$model" ] || model="cam$i"
    cam -c "$i" -I > "$out/cam$i-info.txt" 2>&1
    say ""
    say "##### camera $i: $line"
    for light in $(printf '%s' "$lights" | tr ',' ' '); do
        case "$light" in
            dark) prompt "camera $i ($model): COVER THE LENS completely (dark room if you can)" ;;
            daylight) prompt "camera $i ($model): point at a white or grey sheet filling the frame, in daylight (no direct sun, no shadows)" ;;
            warm) prompt "camera $i ($model): the same sheet under WARM indoor light (lamp on, daylight blocked)" ;;
            *) say "unknown light $light, skipped"; continue ;;
        esac
        n=$((n + 1))
        d="$out/cap$n-cam$i-$light"
        mkdir -p "$d"
        kind=raw
        say "capturing $total frames (raw) ..."
        cam -c "$i" --stream role=raw --capture="$total" --file="$d/frame-#.raw" $meta_opt > "$d/cam.log" 2>&1
        if ! ls "$d"/frame-*.raw >/dev/null 2>&1; then
            kind=processed
            say "no raw stream on this camera: capturing the processed stream instead (no black level from it)"
            cam -c "$i" --capture="$total" --file="$d/frame-#.raw" $meta_opt > "$d/cam.log" 2>&1
        fi
        # keep the last $keep frames
        cnt=0
        for f in $(ls "$d"/frame-*.raw 2>/dev/null | sort -r); do
            cnt=$((cnt + 1))
            [ "$cnt" -gt "$keep" ] && rm -f "$f"
        done
        first="$(ls "$d"/frame-*.raw 2>/dev/null | sort | head -n 1)"
        fmt="$(grep -o -E '[0-9]+x[0-9]+-[A-Za-z0-9_]+' "$d/cam.log" | head -n 1)"
        size="${fmt%%-*}"; pix="${fmt#*-}"
        width="${size%x*}"; height="${size#*x}"
        bytes=0
        [ -n "$first" ] && bytes="$(wc -c < "$first")"
        stride=""
        [ -n "$height" ] && [ "$height" -gt 0 ] 2>/dev/null && stride=$((bytes / height))
        {
            echo ""
            echo "[capture$n]"
            echo "camera = $i"
            echo "camera_id = $camid"
            echo "sensor = $model"
            echo "light = $light"
            echo "kind = $kind"
            echo "pixelformat = $pix"
            echo "width = $width"
            echo "height = $height"
            echo "bytes_per_frame = $bytes"
            echo "stride = $stride"
            echo "dir = cap$n-cam$i-$light"
            echo "files = $(ls "$d"/frame-*.raw 2>/dev/null | sed -e 's|^.*/||' | sort | tr '\n' ' ')"
            echo "exposure_us = $(meta "$d/cam.log" ExposureTime)"
            echo "analogue_gain = $(meta "$d/cam.log" AnalogueGain)"
            echo "colour_gains = $(meta "$d/cam.log" ColourGains)"
            echo "colour_temperature = $(meta "$d/cam.log" ColourTemperature)"
            echo "sensor_black_levels = $(meta "$d/cam.log" SensorBlackLevels)"
            echo "fixed_exposure = no (cam cannot pin it; the values above are what AGC settled on)"
        } >> "$manifest"
        say "  $kind $fmt, $keep frame(s), exposure $(meta "$d/cam.log" ExposureTime) us, gain $(meta "$d/cam.log" AnalogueGain)"
    done
done

say ""
say "manifest: $manifest"
if have tar && (cd "$(dirname "$out")" && tar czf "$out.tar.gz" "$(basename "$out")" 2>/dev/null); then
    say "archive:  $out.tar.gz ($(wc -c < "$out.tar.gz") bytes)"
    say "from the computer:  scp user@172.16.42.1:${out#"$HOME"/}.tar.gz ."
fi
say "then: python3 apps/camera/tools/analyze_raw.py <extracted dir>"
