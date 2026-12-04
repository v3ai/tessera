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
| Tap near the bottom of an app | tap reaches the app | |

For failures, ask where the touch dot first appeared. From the raw events, report:
- the lowest y the panel ever reports (is the bottom edge of the glass covered at all?);
- the touch report rate in Hz;
- how many pixels a quick graze lasts before lift.

These numbers tell the developers how to tune `Theme.edge` in `modules/core/qml/Theme.qml`
and `tune` in `modules/appswitcher/qml/AppSwitcher.qml`. Do the same for closing the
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
