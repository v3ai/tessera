#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Camera benchmark for the Fairphone 4 (any phone whose cameras go through libcamera).
#
# Run it ON THE PHONE as the session user, over ssh or in the terminal app, with the Camera app
# closed and the phone plugged in (about 3 minutes for all three cameras):
#
#   sh fp4-camera-bench.sh [output-dir]        # installed as /usr/share/tessera/camera/ too
#
# It only reads: the sole thing it writes is its output directory (default
# ~/tessera-camera-bench/<date-time>). For every camera it measures
#   - time to first frame: `cam` on libcamera directly, `gst-launch libcamerasrc`, and (once, for
#     the camera the app opens first) the app itself, from its camera.log phase lines
#   - frame rate at the size the app tries first ("full") and at a smaller size, with the
#     process CPU use while streaming
#   - whether the software ISP ran on the GPU (EGL) or the CPU, from libcamera's debug log
#   - convergence: the first 60 frames after start, mean brightness and R/G/B ratios per frame,
#     and how many frames / ms until both stay within 5 % of where they settle
#   - which tuning file and sensor helper libcamera used
# and writes report.md plus every raw file into the output directory, then prints where it is.
# Aim the camera at an evenly lit grey or white sheet for the colour numbers to mean something.
#
# Knobs (environment): DUR=8 (seconds per frame rate run), CONV_FRAMES=60, APP_SECS=15,
# CAMS="0 1 2" (indices from `cam -l`), SKIP_APP=1, GREYCARD=1 (judge G/R and G/B).
# Needs: coreutils or busybox, libcamera-tools (cam), gstreamer1.0-tools (gst-launch-1.0).
# python3 is not used.

out="${1:-$HOME/tessera-camera-bench/$(date +%Y%m%d-%H%M%S 2>/dev/null || echo run)}"
mkdir -p "$out" || exit 2
res="$out/results.txt"
: > "$res"
dur="${DUR:-8}"
convn="${CONV_FRAMES:-60}"
appsecs="${APP_SECS:-15}"
tick="$(getconf CLK_TCK 2>/dev/null || echo 100)"
cw=96
ch=54

have() { command -v "$1" >/dev/null 2>&1; }
say() { printf '%s\n' "$*"; }
rec() { printf '%s=%s\n' "$1" "$2" >> "$res"; }
getres() { sed -n "s/^$1=//p" "$res" | tail -n 1; }

# milliseconds of uptime, no fork (/proc/uptime has 10 ms resolution)
now_ms() {
    read -r _up _ < /proc/uptime
    _f="${_up#*.}"
    echo $(( ${_up%.*} * 1000 + ${_f#0} * 10 ))
}

# stamped <log> <command...>: the command's stdout+stderr, every line prefixed with the uptime in
# seconds; the first line is "@start <uptime>". Stderr is unbuffered, so debug lines are timed well.
stamped() {
    _log="$1"; shift
    read -r _up _ < /proc/uptime
    echo "@start $_up" > "$_log"
    "$@" 2>&1 | while IFS= read -r _l; do
        read -r _up _ < /proc/uptime
        printf '%s %s\n' "$_up" "$_l"
    done >> "$_log"
}

# run_for <seconds> <command...>: stop it with SIGINT (gst-launch -e then flushes) after that long
run_for() {
    _s="$1"; shift
    if have timeout; then
        timeout -s INT "$_s" "$@"
    else
        "$@" &
        _p=$!
        ( sleep "$_s"; kill "$_p" 2>/dev/null ) &
        _w=$!
        wait "$_p"
        kill "$_w" 2>/dev/null
    fi
}

# cpu_snap: "busy total" jiffies of the whole machine
cpu_snap() { awk 'NR==1 { t=0; for (i=2;i<=9;i++) t+=$i; print t-$5-$6, t; exit }' /proc/stat; }
# proc_snap <pid>: utime+stime jiffies
proc_snap() { sed -e 's/^.*) //' "/proc/$1/stat" 2>/dev/null | awk '{ print $12 + $13 }'; }

# ---------------------------------------------------------------------------------------------
{
    say "Tessera camera bench, $(date 2>/dev/null)"
    say "device: $(tr -d '\0' < /sys/firmware/devicetree/base/model 2>/dev/null)"
    say "kernel: $(uname -r)   cores: $(grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
} | tee "$out/env.txt"
have dpkg-query && dpkg-query -W -f='${db:Status-Abbrev} ${Package} ${Version}\n' 'libcamera0*' 'linux-image-*' 'gstreamer1.0-plugins-base' 'gstreamer1.0-tools' 'tessera-app-camera' 2>/dev/null | awk '$1 == "ii" { print $2 " " $3 }' >> "$out/env.txt"
for t in cam gst-launch-1.0 gst-inspect-1.0; do
    have "$t" || say "MISSING: $t (sudo apt install libcamera-tools gstreamer1.0-tools)"
done
have cam || { say "no cam: nothing to measure"; exit 2; }

cam -l > "$out/cam-list.txt" 2> "$out/cam-list.err"
camlines="$(grep -E '^ *[0-9]+: ' "$out/cam-list.txt" | sed -e 's/^ *//')"
[ -n "$camlines" ] || { say "cam -l lists no camera, see $out/cam-list.err"; exit 2; }
fps_sink=0
have gst-inspect-1.0 && gst-inspect-1.0 fpsdisplaysink >/dev/null 2>&1 && fps_sink=1
rec env.fpsdisplaysink "$fps_sink"
rec env.top "$(have top && echo 1 || echo 0)"

idx_list="${CAMS:-$(printf '%s\n' "$camlines" | sed -e 's/:.*//')}"

for i in $idx_list; do
    line="$(printf '%s\n' "$camlines" | grep "^$i: " | head -n 1)"
    [ -n "$line" ] || continue
    camid="$(printf '%s\n' "$line" | sed -n 's/^.*(\([^()]*\))$/\1/p')"
    model="$(printf '%s\n' "$line" | grep -o -i -E 'imx[0-9]+|ov[0-9]+|gc[0-9]+' | head -n 1)"
    [ -n "$model" ] || model="cam$i"
    p="cam$i"
    say ""
    say "=== camera $i: $line"
    rec "$p.line" "$line"
    rec "$p.id" "$camid"
    rec "$p.model" "$model"

    cam -c "$i" -I > "$out/$p-info.txt" 2>&1
    # largest size the camera lists = the app's first ("full") attempt
    big="$(grep -o -E '[0-9]{3,5}x[0-9]{3,5}' "$out/$p-info.txt" | awk -Fx '{ a=$1*$2; if (a>m) { m=a; s=$0 } } END { print s }')"
    case "$model" in
        imx582) [ -n "$big" ] || big=4000x2256 ;;
        imx576) [ -n "$big" ] || big=2880x2156 ;;
    esac
    fw="${big%x*}"; fh="${big#*x}"
    sw=1280; sh_=720
    if [ -n "$fw" ] && [ "$fw" -gt 0 ] 2>/dev/null && [ "$fh" -gt 0 ] 2>/dev/null && [ $((fw * 1000 / fh)) -lt 1400 ]; then
        sw=960; sh_=720
    fi
    rec "$p.full" "${big:-unknown}"
    rec "$p.small" "${sw}x${sh_}"
    say "sizes: full ${big:-unknown}, small ${sw}x${sh_}"

    # ---- libcamera with debug log: tuning file, sensor helper, GPU or CPU ISP -----------------
    say "libcamera debug log ..."
    LIBCAMERA_LOG_LEVELS='*:DEBUG' LIBCAMERA_LOG_FILE="$out/$p-libcamera-debug.log" \
        run_for 40 cam -c "$i" --capture=12 > "$out/$p-cam-debug.out" 2>&1
    dbg="$out/$p-libcamera-debug.log"
    [ -s "$dbg" ] || cp "$out/$p-cam-debug.out" "$dbg"
    grep -i -E 'tuning file|configuration file|uncalibrated|sensor helper|camerasensorhelper|colourGains|kernel driver needs|Unable to get rectangle|black ?level' "$dbg" \
        | sed -e 's/^\[[^]]*\] \[[0-9]*\] *//' | sort -u > "$out/$p-tuning-lines.txt"
    grep -i -E 'egl|gpu|debayer|softwareisp|software isp|opengl|gles|mesa|llvmpipe' "$dbg" | head -n 60 > "$out/$p-isp-lines.txt"
    if grep -q -i -E 'debayeregl|egl.*(initiali|context|created|using)|using gpu|gpu ?isp' "$out/$p-isp-lines.txt" \
        && ! grep -q -i -E 'egl.*(fail|unable|not (available|supported))|falling back to cpu|gpu.*fail' "$out/$p-isp-lines.txt"; then
        isp=GPU
    elif grep -q -i -E 'debayercpu|using cpu|cpu (debayer|isp)|falling back to cpu' "$out/$p-isp-lines.txt"; then
        isp=CPU
    else
        isp=unknown
    fi
    rec "$p.isp" "$isp"
    tf="$(grep -i -E "using tuning file|tuning file '|loading.*(tuning|yaml)" "$out/$p-tuning-lines.txt" | head -n 1)"
    nf="$(grep -i -E "not found|falling back" "$out/$p-tuning-lines.txt" | head -n 1)"
    hl="$(grep -i -E 'sensor helper|camerasensorhelper' "$out/$p-tuning-lines.txt" | head -n 1)"
    rec "$p.tuning" "${tf:-no tuning-file line}${nf:+ | $nf}"
    rec "$p.helper" "${hl:-no sensor helper line in the log}"
    rec "$p.awb_parse_fail" "$(grep -c -i 'Failed to parse .colourGains' "$out/$p-tuning-lines.txt")"
    say "software ISP: $isp"

    # ---- cam: time to first frame and frame rate ----------------------------------------------
    say "cam first frame ..."
    LIBCAMERA_LOG_LEVELS='*:INFO' stamped "$out/$p-cam-timing.log" run_for 30 cam -c "$i" --capture=40
    awk -v p="$p" '
        function ms(u) { return int(u * 1000 + 0.5) }
        /^@start/ { t0 = $2; next }
        /Using camera/ && !used { used = $1 }
        $2 ~ /^[0-9]+\.[0-9]+$/ && $3 ~ /^\([0-9.]+$/ {
            n++
            if (n == 1) first = $1
            f = substr($3, 2) + 0
            if (n >= 6) { sum += f; k++ }
        }
        fmt == "" && match($0, /[0-9]+x[0-9]+-[A-Za-z0-9_]+/) { fmt = substr($0, RSTART, RLENGTH) }
        END {
            if (n) printf "%s.cam.first_frame_ms=%d\n%s.cam.frames=%d\n", p, ms(first - t0), p, n
            if (used) printf "%s.cam.enumerate_ms=%d\n", p, ms(used - t0)
            if (k) printf "%s.cam.fps=%.1f\n", p, sum / k
            if (fmt != "") printf "%s.cam.format=%s\n", p, fmt
        }' "$out/$p-cam-timing.log" >> "$res"

    # ---- gst-launch ---------------------------------------------------------------------------
    if have gst-launch-1.0; then
        say "gst first frame ..."
        GST_DEBUG_NO_COLOR=1 GST_DEBUG='2,basesink:5' stamped "$out/$p-gst-first.log" \
            run_for 30 gst-launch-1.0 -e libcamerasrc camera-name="$camid" num-buffers=1 ! fakesink
        awk -v p="$p" '
            function ms(u) { return int(u * 1000 + 0.5) }
            /^@start/ { t0 = $2; next }
            { last = $1 }
            !hit && /basesink/ && (/[Pp]reroll/ || /render/ || /got buffer/ || /[Hh]andling buffer/) { hit = $1 }
            END { if (hit) printf "%s.gst.first_frame_ms=%d\n", p, ms(hit - t0); printf "%s.gst.one_buffer_total_ms=%d\n", p, ms(last - t0) }
        ' "$out/$p-gst-first.log" >> "$res"

        # frame rate at "full" (raw out of libcamerasrc), at "full" scaled like the app, and at small
        for variant in full app small; do
            [ -n "$fw" ] || continue
            case "$variant" in
                full)  caps="video/x-raw,width=$fw,height=$fh"; rest="" ;;
                app)   caps="video/x-raw,width=$fw,height=$fh"; rest="! queue max-size-buffers=1 leaky=downstream ! videoconvert ! videoscale ! video/x-raw,width=$sw,height=$sh_" ;;
                small) caps="video/x-raw,width=$sw,height=$sh_"; rest="" ;;
            esac
            say "frame rate $variant ($caps) ..."
            if [ "$fps_sink" = 1 ]; then
                sinkp="! fpsdisplaysink video-sink=fakesink text-overlay=false signal-fps-measurements=true"
            else
                sinkp="! fakesink"
            fi
            f="$out/$p-gst-fps-$variant.log"
            ( stamped "$f" run_for "$dur" gst-launch-1.0 -e -v libcamerasrc camera-name="$camid" ! $caps $rest $sinkp ) &
            bg=$!
            sleep 3
            pid="$(pidof gst-launch-1.0 2>/dev/null | awk '{ print $1 }')"
            c0="$(cpu_snap)"; q0="$(proc_snap "${pid:-0}")"
            w0="$(now_ms)"
            if [ "$dur" -gt 5 ]; then sleep $((dur - 5)); else sleep 1; fi
            c1="$(cpu_snap)"; q1="$(proc_snap "${pid:-0}")"
            w1="$(now_ms)"
            have top && top -b -n 1 > "$out/$p-top-$variant.txt" 2>&1
            wait "$bg"
            echo "$c0 $c1 ${q0:-0} ${q1:-0} $w0 $w1" | awk -v p="$p" -v v="$variant" -v hz="$tick" '{
                dt = ($8 - $7) / 1000; if (dt <= 0) exit
                busy = $3 - $1; tot = $4 - $2
                if (tot > 0) printf "%s.gst.%s.cpu_system_pct=%.0f\n", p, v, 100 * busy / tot
                if ($5 + $6 > 0) printf "%s.gst.%s.cpu_process_pct=%.0f\n", p, v, 100 * ($6 - $5) / (hz * dt)
            }' >> "$res"
            if [ "$fps_sink" = 1 ]; then
                grep 'last-message' "$f" | tail -n 1 | sed -n 's/.*average: \([0-9.]*\).*/\1/p' \
                    | awk -v p="$p" -v v="$variant" '{ printf "%s.gst.%s.fps=%s\n", p, v, $1 }' >> "$res"
                grep 'last-message' "$f" | tail -n 1 | sed -n 's/.*dropped: \([0-9]*\).*/\1/p' \
                    | awk -v p="$p" -v v="$variant" '{ printf "%s.gst.%s.dropped=%s\n", p, v, $1 }' >> "$res"
            fi
        done

        # ---- convergence: the first N frames after start, as tiny RGB files ------------------
        for variant in full small; do
            [ -n "$fw" ] || continue
            case "$variant" in
                full)  caps="video/x-raw,width=$fw,height=$fh" ;;
                small) caps="video/x-raw,width=$sw,height=$sh_" ;;
            esac
            say "convergence $variant, $convn frames ..."
            cdir="$out/$p-conv-$variant"
            rm -rf "$cdir"; mkdir -p "$cdir"
            run_for $((convn * 2 + 40)) gst-launch-1.0 -e -m libcamerasrc camera-name="$camid" num-buffers="$convn" ! $caps \
                ! videoconvert ! videoscale ! "video/x-raw,format=RGB,width=$cw,height=$ch" \
                ! multifilesink post-messages=true location="$cdir/f%03d.rgb" > "$cdir/messages.txt" 2> "$cdir/stderr.txt"
            # per-frame means: index R G B
            : > "$cdir/means.txt"
            n=0
            for fr in "$cdir"/f*.rgb; do
                [ -f "$fr" ] || continue
                od -An -v -tu1 "$fr" | awk -v n="$n" '{ for (i = 1; i <= NF; i++) { s[c] += $i; c++; if (c == 3) { c = 0; px++ } } }
                    END { if (px) printf "%d %.3f %.3f %.3f\n", n, s[0] / px, s[1] / px, s[2] / px }' >> "$cdir/means.txt"
                n=$((n + 1))
            done
            # running time (ms) per frame from the multifilesink messages, empty if absent
            sed -n 's/.*running-time=(guint64)\([0-9]*\).*/\1/p' "$cdir/messages.txt" > "$cdir/times.txt"
            awk -v p="$p" -v v="$variant" -v tfile="$cdir/times.txt" '
                BEGIN { while ((getline x < tfile) > 0) t[nt++] = x / 1e6 }
                function rel(a, b,   d) { d = (a - b) / b; return (d < 0 ? -d : d) }
                { n = $1 + 1; Y[n] = 0.299 * $2 + 0.587 * $3 + 0.114 * $4
                  gr[n] = ($2 > 0) ? $3 / $2 : 0; gb[n] = ($4 > 0) ? $3 / $4 : 0 }
                END {
                    printf "%s.conv.%s.frames=%d\n", p, v, n
                    if (n < 12) exit
                    k = 10; for (i = n - k + 1; i <= n; i++) { ry += Y[i] / k; rr += gr[i] / k; rb += gb[i] / k }
                    printf "%s.conv.%s.final_brightness=%.1f\n%s.conv.%s.final_g_over_r=%.2f\n%s.conv.%s.final_g_over_b=%.2f\n", p, v, ry, p, v, rr, p, v, rb
                    printf "%s.conv.%s.first_brightness=%.1f\n%s.conv.%s.first_g_over_r=%.2f\n", p, v, Y[1], p, v, gr[1]
                    if (ry <= 0) exit
                    s = n + 1
                    for (i = n; i >= 1; i--) {
                        if (rel(Y[i], ry) <= 0.05 && (rr <= 0 || rel(gr[i], rr) <= 0.05) && (rb <= 0 || rel(gb[i], rb) <= 0.05)) s = i; else break
                    }
                    if (s > n - 2) { printf "%s.conv.%s.stable_frame=never\n", p, v; exit }
                    printf "%s.conv.%s.stable_frame=%d\n", p, v, s - 1
                    if (nt >= n) printf "%s.conv.%s.stable_ms_from_first=%d\n%s.conv.%s.stable_ms_from_play=%d\n", p, v, t[s - 1] - t[0], p, v, t[s - 1]
                }' "$cdir/means.txt" >> "$res"
        done
    fi
done

# ---- the app itself ---------------------------------------------------------------------------
statedir="${XDG_STATE_HOME:-$HOME/.local/state}/tessera"
sz() { if [ -f "$1" ]; then wc -c < "$1"; else echo 0; fi; }
if [ "${SKIP_APP:-0}" = 1 ] || ! have tessera-app-camera; then
    rec app.run "skipped"
elif pidof tessera-app-camera >/dev/null 2>&1; then
    say "the Camera app is running: close it and rerun to time it"
    rec app.run "app was running"
else
    [ -n "${XDG_RUNTIME_DIR:-}" ] || XDG_RUNTIME_DIR="/run/user/$(id -u)"
    export XDG_RUNTIME_DIR
    if [ -z "${WAYLAND_DISPLAY:-}" ]; then
        for s in "$XDG_RUNTIME_DIR"/wayland-*; do
            case "$s" in *.lock) continue ;; esac
            if [ -S "$s" ]; then WAYLAND_DISPLAY="${s##*/}"; break; fi
        done
    fi
    export WAYLAND_DISPLAY
    say "app: tessera-app-camera for $appsecs s on ${WAYLAND_DISPLAY:-no display} ..."
    s1="$(sz "$statedir/camera.log")"; s2="$(sz "$statedir/camera-libcamera.log")"; s3="$(sz "$statedir/camera-gst.log")"
    read -r up0 _ < /proc/uptime
    tessera-app-camera > "$out/app-stdout.log" 2>&1 &
    apid=$!
    sleep "$appsecs"
    kill "$apid" 2>/dev/null
    wait "$apid" 2>/dev/null
    for f in camera.log camera-libcamera.log camera-gst.log; do
        case "$f" in camera.log) o="$s1" ;; camera-libcamera.log) o="$s2" ;; *) o="$s3" ;; esac
        if [ -f "$statedir/$f" ]; then
            if [ "$(sz "$statedir/$f")" -lt "$o" ]; then o=0; fi
            tail -c +$((o + 1)) "$statedir/$f" > "$out/app-$f"
        fi
    done
    rec app.run "ran ${appsecs}s, started at uptime $up0"
    # phase lines (newer builds): anything naming a phase or the first frame
    grep -i -E 'phase|first.?frame|time to|startup' "$out/app-camera.log" 2>/dev/null | head -n 60 > "$out/app-phases.txt"
    rec app.phase_lines "$(wc -l < "$out/app-phases.txt")"
    ff="$(grep -i -E 'first.?frame' "$out/app-camera.log" 2>/dev/null | head -n 1)"
    rec app.first_frame_line "${ff:-none (older build, or the camera never produced a frame)}"
    appms="$(printf '%s\n' "$ff" | grep -o -E '[0-9]+(\.[0-9]+)? ?ms' | head -n 1 | tr -d ' ms')"
    [ -n "$appms" ] && rec app.first_frame_ms "$appms"
    grep -i -E 'attempt|pipeline|timeout|error|warn' "$out/app-camera.log" 2>/dev/null | head -n 40 > "$out/app-attempts.txt"
fi

# ---- report -----------------------------------------------------------------------------------
verdict() { # value, op (lt|ge), limit
    if [ -z "$1" ] || [ "$1" = never ]; then echo "n.a."; return; fi
    awk -v v="$1" -v op="$2" -v l="$3" 'BEGIN { ok = (op == "lt") ? (v + 0 < l + 0) : (v + 0 >= l + 0); print ok ? "PASS" : "FAIL" }'
}
report="$out/report.md"
{
    echo "# Camera bench"
    echo
    sed -e 's/^/    /' "$out/env.txt"
    echo
    echo "Good means: first frame under 1500 ms, preview at least 24 fps, converged within 10 frames,"
    echo "G/R and G/B between 0.8 and 1.25 on a grey card after AWB (judged only with GREYCARD=1)."
    echo
    echo "## Summary"
    echo
    echo "| camera | ISP | cam first frame ms | gst first frame ms | fps full | fps app-like | fps small | frames to stable | G/R | G/B | verdict |"
    echo "|---|---|---|---|---|---|---|---|---|---|---|"
    for i in $idx_list; do
        p="cam$i"
        [ -n "$(getres "$p.id")" ] || continue
        ff="$(getres "$p.cam.first_frame_ms")"
        gf="$(getres "$p.gst.first_frame_ms")"; [ -n "$gf" ] || gf="$(getres "$p.gst.one_buffer_total_ms")"
        f1="$(getres "$p.gst.full.fps")"; f2="$(getres "$p.gst.app.fps")"; f3="$(getres "$p.gst.small.fps")"
        [ -n "$f1" ] || f1="$(getres "$p.cam.fps")"
        sf="$(getres "$p.conv.full.stable_frame")"
        gr="$(getres "$p.conv.full.final_g_over_r")"; gb="$(getres "$p.conv.full.final_g_over_b")"
        best="$f2"; [ -n "$best" ] || best="$f1"
        v="first:$(verdict "$ff" lt 1500) fps:$(verdict "$best" ge 24) conv:$(verdict "$sf" lt 11)"
        if [ "${GREYCARD:-0}" = 1 ] && [ -n "$gr" ] && [ -n "$gb" ]; then
            v="$v grey:$(awk -v a="$gr" -v b="$gb" 'BEGIN { print (a >= 0.8 && a <= 1.25 && b >= 0.8 && b <= 1.25) ? "PASS" : "FAIL" }')"
        fi
        echo "| $i ($(getres "$p.model")) | $(getres "$p.isp") | ${ff:--} | ${gf:--} | ${f1:--} | ${f2:--} | ${f3:--} | ${sf:--} | ${gr:--} | ${gb:--} | $v |"
    done
    echo
    for i in $idx_list; do
        p="cam$i"
        [ -n "$(getres "$p.id")" ] || continue
        echo "## Camera $i: $(getres "$p.line")"
        echo
        echo "* libcamera id: \`$(getres "$p.id")\`; sizes: full $(getres "$p.full"), small $(getres "$p.small"); cam stream: $(getres "$p.cam.format")"
        echo "* tuning: $(getres "$p.tuning")"
        echo "* sensor helper: $(getres "$p.helper")"
        echo "* Awb colourGains parse failures: $(getres "$p.awb_parse_fail")"
        echo "* software ISP: **$(getres "$p.isp")** (lines in \`$p-isp-lines.txt\`)"
        echo "* cam: enumerate $(getres "$p.cam.enumerate_ms") ms, first frame $(getres "$p.cam.first_frame_ms") ms, $(getres "$p.cam.fps") fps"
        echo "* gst: first frame $(getres "$p.gst.first_frame_ms") ms (one-buffer run $(getres "$p.gst.one_buffer_total_ms") ms in all)"
        for v in full app small; do
            echo "* gst $v: $(getres "$p.gst.$v.fps") fps, dropped $(getres "$p.gst.$v.dropped"), CPU of the process $(getres "$p.gst.$v.cpu_process_pct") % of one core, whole machine $(getres "$p.gst.$v.cpu_system_pct") %"
        done
        for v in full small; do
            echo "* convergence $v: $(getres "$p.conv.$v.frames") frames; brightness $(getres "$p.conv.$v.first_brightness") -> $(getres "$p.conv.$v.final_brightness"); G/R $(getres "$p.conv.$v.first_g_over_r") -> $(getres "$p.conv.$v.final_g_over_r"), G/B final $(getres "$p.conv.$v.final_g_over_b"); stable from frame $(getres "$p.conv.$v.stable_frame") ($(getres "$p.conv.$v.stable_ms_from_first") ms after the first frame, $(getres "$p.conv.$v.stable_ms_from_play") ms after PLAYING)"
        done
        echo
        echo "Tuning and helper lines from libcamera:"
        echo
        sed -e 's/^/    /' "$out/$p-tuning-lines.txt"
        echo
    done
    echo "## App"
    echo
    echo "* $(getres app.run)"
    echo "* first frame line: $(getres app.first_frame_line)"
    echo "* phase lines: $(getres app.phase_lines)"
    if [ -s "$out/app-phases.txt" ]; then echo; sed -e 's/^/    /' "$out/app-phases.txt"; fi
    echo
    echo "Raw files: results.txt (all numbers), *-cam-timing.log, *-gst-*.log, *-libcamera-debug.log, *-conv-*/ (per-frame means.txt)."
} > "$report"

say ""
say "report: $report"
say "all files: $out"
