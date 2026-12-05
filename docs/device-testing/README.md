# Testing Vera on the phone with a coding agent

A test plan for a coding agent running on a computer that is
connected to a Vera phone (Fairphone 4). Hand the agent this file:

```sh
git clone https://github.com/v3ai/tessera && cd tessera
<your coding agent> "Follow docs/device-testing/README.md: test Vera on my phone and write the report."
```

Everything below the line is written to the agent.

---

## Your job

You are testing **Vera**, a phone OS (Qt 6 / QML Wayland compositor "Tessera" on postmarketOS),
on a real **Fairphone 4**. The developers could only test on a desktop. Your report is what tells them
how the phone really behaves. Your goals:

1. Measure how smooth and fast it is (frames, GPU, CPU, memory, boot), with numbers.
2. Check every feature with the person holding the phone, and record what fails and how.
3. Explain **why** things fail where the logs show it, and say **how to make Vera better**: concrete,
   ranked, pointing at the module or file in this repository when you can find it.

The person holding the phone does every touch. You can't tap the screen. Give them **one short step at a time**,
wait for their answer, and keep it friendly. Number the steps, and ask yes/no or "how many out of
10" questions they can answer quickly. While they act, watch the logs over SSH.

### Ground rules

- **Read-only by default.** Don't reflash, change partitions, edit files under `/etc` or `/usr`,
  change kernel settings, or enable or disable services.
- **Exceptions:**
  - You may change Vera's own settings in `~/.config/tessera/settings.json` (see "Settings"). Write down the
    original values and put them back at the end.
  - You may install the small debugging packages listed below with `apk add`. Ask the person first and
    use `doas`/`sudo` only then.
- **Privacy:** never put Wi-Fi names, phone numbers, contacts, messages, photos or the passcode into
  the report. `vera-report.sh` already leaves those out; check anything else you paste.
- Keep the phone plugged in to a charger or the computer. Long tests drain the battery.
- If something crashes or freezes, write down exactly what was on screen and the last 50 lines of
  `journalctl --user -b`, then continue with the next area.
- Prefer measurements to impressions. Where you only have the person's impression, say so.

## 1. Connect

1. Connect the phone to the computer with a USB-C data cable. The phone should be unlocked.
2. postmarketOS brings up USB networking: the computer gets a new network interface with an
   address in `172.16.42.x`, and the phone is at **172.16.42.1**:
   ```sh
   ssh user@172.16.42.1
   ```
   The account is `user`. The password is the one set when the image was flashed (the release default is
   `147147`). If the person changed it, ask them.
3. If there's no USB network:
   - **Check the computer:** run `ip addr`. A new `usb0` or `enx...` interface should appear when the cable is plugged in.
     If it has no address, run `sudo dhclient <iface>` or `sudo ip addr add 172.16.42.2/24 dev <iface>`.
   - **Fall back to Wi-Fi:** have the person open the **Bash** app on the phone and run `ip -4 addr show wlan0`.
     Then `ssh user@<that address>` from the computer, on the same network.
4. Copy your key over so you aren't asked again: `ssh-copy-id user@172.16.42.1`.
5. Check what you're talking to:
   ```sh
   ssh user@172.16.42.1 'cat /etc/os-release; apk info -v | grep -E "^(tessera|postmarketos-ui-tessera)-[0-9]"; uptime'
   ```
   Record the Vera version, from the `tessera` package and the release notes the person flashed.
6. Optional debugging tools. Ask before installing:
   ```sh
   doas apk add libinput-tools evtest jq python3 htop
   ```
   `libinput debug-events` and `evtest` show raw touch reports: coordinates, rate, and where a swipe from the
   bezel is first seen.

## 2. Baseline report

Copy and run the collector, then fetch the result:

```sh
scp docs/device-testing/vera-report.sh user@172.16.42.1:/tmp/
ssh user@172.16.42.1 'sh /tmp/vera-report.sh baseline'
scp 'user@172.16.42.1:/tmp/vera-report-baseline-*.tar.gz' ./
```

Read it before testing:
- failed units;
- warnings and crashes in the journal;
- CPU governors and the GPU `devfreq` node (name, governor, available frequencies);
- thermal zones;
- memory and swap;
- the shell's resident memory.

Note anything already wrong. Run the collector again at the end with the label `after` and compare.

## 3. Settings you can switch from the computer

Vera's settings live in `~/.config/tessera/settings.json` on the phone:
- the file is nested JSON, so `display.blurQuality` is `{"display": {"blurQuality": ...}}`;
- the shell watches the file and applies changes within about a second;
- write it atomically: write a temp file, then `mv` it over the original;
- keep its mode at `0600`.

With `jq` installed:

```sh
# on the phone
set_vera() {  # set_vera <section> <key> <json value>
  f=~/.config/tessera/settings.json; t=$(mktemp)
  jq --arg s "$1" --arg k "$2" --argjson v "$3" '.[$s][$k] = $v' "$f" > "$t" && chmod 600 "$t" && mv "$t" "$f"
}
set_vera developer perfOverlay true       # fps / frame-time / GPU pill + ~/.local/state/tessera/perf.log
set_vera developer showTouches true       # draws where touches register
set_vera display blurQuality '"full"'     # or '"efficient"' (default)
set_vera accessibility reduceTransparency true
```

Without `jq`, ask the person to flip the switch in Settings instead:
- **Settings › Developer** for Performance Overlay and Show Touches;
- **Settings › Display & Brightness › Blur Quality**;
- **Settings › Accessibility** for Reduce Transparency.

Read the current values first (`cat ~/.config/tessera/settings.json`) and restore them at the end.

**The performance log.**
- With Performance Overlay on, `~/.local/state/tessera/perf.log` gets one line per second while
  something animates, plus an `idle` line when it stops.
- Each line has fps, median and worst frame time, dropped frames (frames over 1.5x the vsync interval), GPU load and GPU clock.
- Since 0.7.0:
  - **Pauses don't count.** A pause between two animations is no longer counted as a frame interval. An interval counts only if it is at most 3 vsyncs, the shell was busy for at least half of it, or a finger was down throughout (up to 250 ms). So `worst_ms` no longer shows pauses.
  - **New `stall_ms`.** It is the longest real stall during an animation. Report `stall_ms` next to `worst_ms`.
  - **New lines.** The `interaction` lines (per gesture) and `launch` lines (tap to first frame) carry the same numbers.
  - **The overlay's own cost.** The GPU probe now runs off the GUI thread. Confirm the overlay's cost is gone by comparing one action with the overlay on against page-flip tracing with it off.
- Page-flip tracing (overlay off) stays the reference: `perf record -k mono -e dpu:dpu_crtc_complete_flip -a`. It gives one event per displayed frame.
- Follow it live with:
  ```sh
  ssh user@172.16.42.1 'tail -F ~/.local/state/tessera/perf.log'
  ```
- Mark each test in it before the person starts, for example `echo "=== MARK home-paging efficient" >> ~/.local/state/tessera/perf.log`.
- If GPU load shows `n/a`, record what `ls /sys/class/devfreq/` and `grep drm-engine /proc/$(pgrep -x tessera)/fdinfo/*` show. That's a bug to report.

## 4. Test areas

For each area: give the steps, collect the numbers, and record pass/fail plus notes. Run the
smoothness tests three times, once per graphics mode:
- `blurQuality` efficient (default);
- `blurQuality` full;
- `reduceTransparency` on.

Compare the three. The developers believe blur is the main GPU cost.

### 4.1 Boot
- Ask the person to reboot (hold **power + volume up** for the power menu, or the power
  button if Vera's voice assistant isn't installed yet). Ask them to watch the screen: is it splash only, with no
  scrolling text? Is the splash ever black, or does it flicker? Time power-on to Home Screen with a stopwatch.
- After the reconnect, run `systemd-analyze`, `systemd-analyze blame | head -20`, and
  `journalctl -b -o short-monotonic | grep -m1 -i tessera`. Note when the shell started and when the first frame
  showed (the journal has the shell's own lines).

### 4.2 Smoothness and loading (the most important area)
Turn Performance Overlay on and write a MARK before each action. The person repeats each action
10 times at their normal speed:

1. Swipe between Home Screen pages.
2. Open an app from the Home Screen (Settings, Notes, Browser), then swipe home.
3. Open and close Control Center (swipe down from the top right).
4. Open and close Notification Center (swipe down from the top left or middle).
5. Open the app switcher: swipe up from the bottom and pause. Scroll the cards and dismiss one.
6. Open and close a folder.
7. Swipe to the App Library (past the last page) and scroll it.
8. Pull down on the Home Screen for Search, and type a few letters.
9. In Notes, tap the text so the keyboard slides up, type, and dismiss it.
10. Scroll a long list in Settings, then the Browser on a real web page.
11. Tilt the phone slowly on the Home Screen (wallpaper parallax).

For each action and graphics mode, report from `perf.log`:
- median fps;
- median and worst frame time;
- dropped frames per second;
- GPU load and clock.

Also ask the person to score each action from 1 to 5 for smoothness. Note what is slow to *load*,
meaning time from tap to content: launch time per app with a stopwatch, or journal timestamps.

While idle (screen on, nothing touched for 30 s), the overlay must show `idle` and `perf.log` must stop
growing. If it keeps logging frames at rest, something redraws for no reason. Find out what: turn
things off one at a time (overlay, wallpaper tilt by laying the phone flat, open apps).

Also record:
- `cat /sys/class/thermal/thermal_zone*/temp` before and after the run;
- CPU usage of the shell (`top -b -n 3 -d 2 | grep tessera`) during scrolling;
- whether frequencies hit their maximum (`scaling_cur_freq`, devfreq `cur_freq`).

### 4.3 Swipe from the bottom (home gesture)
Turn Show Touches on. Optionally run `doas libinput debug-events --show-keycodes` (or `evtest`
on the touchscreen) in a second SSH session, to log raw touch coordinates and the report rate. Ask
the person to do each kind of swipe 10 times from inside an app (Notes), and count how many work:

| Swipe | Expected | Works /10 |
|---|---|---|
| Light graze up from the very bottom edge | goes home | |
| Start on the black bezel below the glass, then up | goes home | |
| Angled thumb swipe, about 30–45° (right thumb up-left, left thumb up-right) | goes home | |
| Slow long swipe up, then hold still | app switcher | |
| Quick sideways swipe along the bottom edge | switches to the previous app | |
| Fast scroll flick that starts a finger's width above the bottom | scrolls the app (does not go home) | |
| Steep diagonal (60–80° from vertical) from each bottom corner, then up | the app follows the finger in x and y, goes home | |
| Start sideways along the bottom, then curve up | goes home (decided at release, not at the start) | |
| Start up, then curve sideways and stay low | switches to the neighbour app | |
| Fast flat thumb swipe (about 20° above horizontal) on a bottom tab bar or carousel, 2–4 finger-widths above the edge | stays with the app (checks the 70° zone above the strip) | |
| On the Home Screen: swipe from the bottom left, right, down | the newest app follows the finger; right brings it in, left and down settle back | |
| Tap near the bottom of an app | tap reaches the app | |

For failures, ask where the touch dot first appeared. From the raw events, report:
- the lowest y the panel ever reports (is the bottom edge of the glass covered at all?);
- the touch report rate in Hz;
- how many pixels a quick graze lasts before lift.

These numbers tell the developers how to tune `Theme.edge` in `modules/core/qml/Theme.qml`
(`lateMinSpeed`, `lateSideRatio`, `bottom`) and the `SheetGesture` tokens (`AppSwitcher.sheet.*`,
listed in `docs/specs/gestures-home-bar.md` section 7). The bottom swipe is a "sheet of paper"
since 0.7.0: it follows the finger 1:1 in x and y and only decides at release. Also report whether
the card ever lags behind or jumps away from the finger. Do the same for closing the
Notification Center by swiping up from the bottom.

### 4.4 Keyboard
- Does the keyboard look smeared or blurry while it slides up? (It should show a plain tint while
  moving, then fade into the glass.)
- Is there input lag while typing fast?
- Are there wrong keys at the screen edges?
- Check autocorrect and word predictions.
- In the Browser address bar the bottom row should read `123 · space · . · return`.
- Key vibration and click sounds should be off by default.

### 4.5 Lock screen and passcode
- Can the thumb reach the keypad comfortably?
- Does unlock work every time?
- Face unlock, if enrolled: how fast, and how many tries succeed out of 5?
- Check what shows on the lock screen: notifications, media.

### 4.6 Camera
Follow `apps/camera/README.md` › "Diagnosing on the phone": open the camera once, close it, run the
command block over SSH, and copy back `/tmp/f-*.bin`, `/tmp/g-*.jpg` and the
`~/.local/state/tessera/camera*.log` files. Report:
- **Colour:** is the picture green? Is a plain `cam` capture also green?
- **Libraries:** which tuning file does libcamera use? Is the software ISP on the GPU or CPU? Is the IPA module loaded?
- **Errors:** which error the app shows, if any.
- **Speed:** frame rate of the preview, shutter-to-saved time, and the front camera.

Then measure it (with the Camera app closed, the back camera aimed at an evenly lit white or grey
sheet, the phone on the charger; about 3 minutes, writes only its own directory):

```sh
ssh user@172.16.42.1 'GREYCARD=1 sh /usr/share/tessera/camera/fp4-camera-bench.sh'
scp -r user@172.16.42.1:tessera-camera-bench/<directory it printed> ./camera-bench
```

Read `camera-bench/report.md` (summary table first) and quote it in "Camera findings". Good is:
- first frame under 1.5 s (`cam` and `gst-launch` columns; the app's phase lines in the App section);
- preview at least 24 fps (the "fps app-like" column), software ISP on the GPU;
- brightness and colour within 5 % of their final value within 10 frames ("frames to stable");
- no green cast: G/R and G/B between 0.8 and 1.25 after AWB on the grey sheet (verdict `grey:PASS`).
If the numbers are bad, say which layer the report points at (ISP on the CPU, tuning file missing,
`colourGains` parse failure, low fps at the full size). For tuning data, run
`fp4-camera-calibrate.sh` instead and send the archive back as described in
`apps/camera/README.md` > "Calibrating".

### 4.7 Apps and system features (quick pass, note anything broken)
- Phone call in and out (audio both ways, earpiece and speaker, proximity blanking).
- SMS in and out.
- Mobile data, Wi-Fi, Bluetooth audio.
- GPS in Maps, auto-brightness, rotation.
- Notifications (banner, sound, lock screen), alarms and timers (do they ring when locked?).
- Music playback with the screen off.
- The Files, Photos, Weather, Calendar, Contacts, Reminders, Calculator and Clock apps.
- AppImage install (optional): the music app's ARM64 AppImage from github.com/v3ai/music
  releases, installed through Files.
- Crashes: `coredumpctl list` and `journalctl --user -b -p err` after this pass.

### 4.8 Battery and idle
- Screen off, phone still, 15 minutes, unplugged if the person agrees.
- Read battery energy/percentage and `current_now` (from `upower -i` or
  `/sys/class/power_supply/*battery*/`) before and after. Report % per hour, and whether the phone
  stayed awake (journal activity, CPU time of `tessera` from `/proc/<pid>/stat` before and after).
- Screen on, idle Home Screen, 5 minutes: same numbers.

### 4.9 Memory
After using many apps, run `free -m`, check swap use, and the RSS of the shell and each app
(`processes.txt` from a second `vera-report.sh` run). Do apps get killed? Does going back to one
reload it?

### 4.10 Checks for 0.7.0 (fixes for issues #9–#21)

**First:** confirm `apk info -v tessera` shows 0.7.0 and Settings › General › About shows "Vera version 0.7.0".

**Smoothness.** Re-run the #20 page-flip measurements (same injected gestures, overlay off, 10× each) and put the table next to the one in #20:
- launch Settings and Notes, then go home (#16, #17);
- app switcher (#17, #19);
- App Library scroll, and launching from inside the App Library;
- Search plus typing;
- Notification Center.

**Profile.** Run `perf record -g` again during launches and the switcher, and check:
- `QSGDefaultPainterNode` / `ContinuousRect::paint` no longer appear;
- `QQmlIncubator` shows no work during a launch;
- `BackdropSampler` / `grabToImage` appear only at rest.

**Boost helper.**
- Run `systemctl status tessera-boost.socket tessera-boost.service` and `journalctl -u tessera-boost`.
- During a launch, `cat /sys/fs/cgroup/<shell cgroup>/cpu.uclamp.min` should show 60, and 40 while a finger moves.
- If nothing changes, report the journal lines: the systemd hardening (`ProtectSystem=strict` plus the `/sys` paths) may be too tight.

**Browser (#9).** Open it, go home, open it again, three times. It shows every time.

**X11 (#10).**
- `systemctl --user status tessera-xwayland` shows no restart loop.
- `coredumpctl list` shows no new `xwayland-satellite` dumps.
- Start an X11 app if one is installed, e.g. `xeyes`.

**Clock (#11).** Change the timezone (`timedatectl set-timezone Europe/Berlin`, then back). The status bar and lock screen follow within a second.

**Parallax (#13).** Hold the phone in a hand on the Home Screen for 30 s with the overlay on. `perf.log` should stay `idle`; at most one line per minute for the clock.

**Face unlock (#14).**
- Wake the screen 10 times, with face unlock off and then on.
- With it off: no `tessera-faced` start in the journal.
- With it on, while locked:
  - `ls -l /proc/$(pidof tessera-faced)/fd | grep video`;
  - the camera privacy LED;
  - the sensors' runtime PM, e.g. `cat /sys/bus/i2c/devices/*/power/runtime_status`.

  If video nodes stay open, or the pipeline stays powered while locked, that's a release blocker.

**Logs (#15).**
- App output and the shell's lines are in `journalctl --user`, with timestamps.
- There's no duplicate `wp_viewporter`.
- The `toplevel after N ms` lines measure from the tap.

**Bottom swipe.** Use the table in 4.3, including the new rows. Report especially the 70° zone (does it steal fast flat swipes?) and the App Library: does a bottom swipe go home from inside it (#15 item 4)?

**Power off.** Launch two apps, then power off within 5 s. After the reboot, their launch order is kept in App Library Suggestions.

## 5. Finish

1. Restore every setting you changed, and run `vera-report.sh after`.
2. Write the report as `vera-device-report-<YYYY-MM-DD>.md` (layout below) and put it next to the
   two `.tar.gz` files.
3. Give it to the developers. Either:
   - paste it into the chat, or
   - if `gh` is authenticated for this repository: push a branch `device-report/<date>` with
     `docs/device-reports/<date>/` (report + tarballs) and open a pull request titled
     `Device report <date>`.

### Report layout

```markdown
# Vera device report <date>
Phone: Fairphone 4, Vera <version> (tessera <pkg version>), kernel <uname -r>, tester: <person's first name or "owner">

## Summary
3-6 sentences: how it feels overall, the biggest problems, the best wins.

## Top issues, ranked by how much they hurt daily use
1. **<issue>** - what happens, how often (n/10), evidence (numbers, log lines), likely cause
   (module/file if found), suggested fix.
2. ...

## Measurements
### Smoothness (perf.log), per action x graphics mode
| Action | Efficient fps / median ms / worst ms / drops/s / GPU % @ MHz | Full ... | Reduce Transparency ... | Person's score 1-5 |
### Bottom swipe success (n/10) and raw touch facts (lowest y, report rate)
### Boot, launch times, idle redraws, thermal, battery %/h, memory

## Feature checklist
| Area | Result | Notes |

## Camera findings

## Logs worth reading
Short excerpts with timestamps (no private data).

## Ideas to make Vera better
Concrete suggestions beyond bugs: what felt slow or awkward and how a phone users love would do
it, with the most impact first.
```
