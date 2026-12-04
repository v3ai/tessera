# Tessera.Osd (osd)

Volume/brightness HUD shown on hardware keys.

Status: implemented (volume/brightness pill, ringer and top toasts).

## Owner scope

The agent owning this module may edit only:

- `modules/osd/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/osd.md` (requests for changes in core, the shell or other modules)

Shell slot: `osd` (z 80).

## Public QML API (`import Tessera.Osd`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Osd**
  - `kind: string` "volume" | "brightness" | ""
  - `show(kind)`; `hide()` (`show` is ignored while `suppressed`: CC or the power sheet is open)
  - `brightnessKey(up)`: one brightness key press (steps `Display.brightness` by `brightnessStep`, 1/16, and shows the HUD)
  - `toast(text, iconName)`, `toastText`, `toastShown` (small capsule under the status bar; also fired by silent-mode and orientation-lock changes)
  - `hideDelay` (1500 ms after the last key), `touchHideDelay` (2000 ms after the finger lifts), `toastDelay` (2000 ms),
    `keySide` ("right" unless the device profile sets `volumeKeysSide`), `keysCenterY` (`Session.device.volumeKeysCenterY`, else 0.35 H),
    `suppressed` (readonly), `appearValue` / `appearing` (readonly, the slide-in spring)
  - child objectNames `osdHud` (pill), `osdCapsule`, `osdTrack`, `osdFill`, `osdIcon`, `osdSilentBadge`, `osdPillTouch`, `osdToast`, `osdToastText`

- **PerfOverlay** (developer aid, `objectName: "perfOverlay"`; pill `perfOverlayPill`, text `perfOverlayText`)
  - A translucent pill centred under the status bar (never over the clock) with the last second of frame statistics:
    `63 fps  ·  15.8 / 20.0 ms  ·  drop 0  ·  hitch 2.1 ms/s  ·  GPU 41% 650 MHz` (fps, frame-time median / worst,
    dropped frames = intervals over 1.5 x vsync, hitch time (below), GPU load and clock; the text turns orange from
    5 ms/s of hitch (or any drop) and red above 10 ms/s; "n/a" where the kernel offers none, "idle" instead of the
    numbers while nothing renders). Takes no touches (`enabled: false`, no handlers). `stats` is its `PerfStats`.
  - Loaded by `shell/Main.qml` as slot `perf` (z 115, above the touch visualizer) only while
    `LiveSettings.perfOverlay` (`developer.perfOverlay`, Settings > Developer > Performance Overlay) is on.
  - `PerfStats` (C++, `QML_ELEMENT`): time-stamps `frameSwapped` of its window on the render thread; every
    500 ms, and only while frames keep arriving, it publishes fps / medianMs / worstMs / dropped / gpuLoad /
    gpuMHz. Only intervals in which the UI was working count toward median / worst / dropped / hitch (rule below);
    a pause between two animations, or one repaint 250 ms after things settled, does not (it used to read as a 260 ms
    freeze). It never
    requests a frame: at rest its timer is stopped (no wake-ups), and the one frame its own text update costs
    is recognised and not counted, so showing the numbers cannot start a repaint loop (guard: `tst_perfstats`
    `noRepaintLoop`: 0 frames in 2 s idle, <= 6 republishes in ~3 s of animation, 0 frames after it ends).
  - Which intervals count (`judgeFrame`, `hitch.h`): an interval between two swaps is a frame interval when it is at
    most 3 vsyncs, or the work inside it (GUI thread busy + render + present) is at least half of it, or a finger was
    down at both swaps and it is at most 250 ms. So a 120 ms GUI stall or an 80 ms GPU-bound frame counts, a 250 ms pause
    does not. The GUI thread's busy time is a heartbeat: while frames flow a helper thread posts a queued call to the GUI
    thread every 10 ms and the time it waited is time the GUI thread was unresponsive (the event dispatcher's `awake` signal
    cannot be used: glib emits it after the timers ran). The heartbeat sleeps when the UI is idle. Touch state comes from
    an event filter on the window (press/release only). Resolution is about one beat (10 ms) and a loaded host adds
    ~1-2 ms of noise per beat.
  - GPU probe thread: `GpuProbe::read()` blocks on small files and /proc, so `PerfStats` runs it on its own worker
    thread (`GpuSampler`); `publish()` only posts a request and shows the last result (test: `probeNeverRunsOnTheGuiThread`
    asserts the thread). The DRM fds are found once (`readlink` of `/proc/self/fd/*` -> `/dev/dri/*`, re-resolved only
    when the number of fds changes) and only their fdinfo is read; the devfreq directories are looked up once.
  - `GpuProbe` (C++): clock from devfreq `cur_freq` (`/sys/class/devfreq/*gpu*`, `/sys/class/drm/card*/device/devfreq/*`)
    or kgsl `clock_mhz`; load from kgsl `gpu_busy_percentage`, a devfreq `gpu_load` / `load` file, else (mainline
    freedreno, which has none) the shell's own busy time: `drm-engine-gpu` (any `drm-engine-*`) of its msm DRM fds in `/proc/self/fdinfo`
    between two reads over the wall time between them. The load is therefore the shell process's GPU share.
  - Log: one `fps=... hitch=...` line per second while busy (and one `idle` line per still period) to
    `~/.local/state/tessera/perf.log` (`$XDG_STATE_HOME`, `$TESSERA_PERF_LOG` overrides; none under
    `TESSERA_EPHEMERAL`, i.e. tests and mock runs), rotated at 64 KB to `perf.log.1`. Share it from Files.
    Besides the per-second lines, three kinds of event lines (all only while `developer.perfOverlay` is on; with
    it off the overlay is not loaded: no signal connections, no timers):
    - `hitch=<ms/s> hitch_gui= hitch_render= hitch_present=`: **hitch time**, the late time per second of interaction
      (`hitch.h`). A frame is late when its interval from the previous swap (`frameSwapped`, screen refresh rate)
      exceeds 1.5 vsync; lateness is the interval beyond one vsync. Reference scale: < 5 ms/s good, 5-10 noticeable,
      > 10 act. Each late frame is attributed to its longest phase: `gui` = previous swap -> end of synchronize
      (animations, polish, sync; GUI thread), `render` = synchronize end -> `afterRendering` (render thread CPU),
      `present` = `afterRendering` -> swap done (waiting for GPU, buffer or vsync). The stamps come from
      `beforeSynchronizing` / `afterSynchronizing` / `afterRendering` / `frameSwapped`, all emitted on the render
      thread in the threaded loop (synchronize runs there while the GUI thread waits); they only store an atomic
      timestamp. A frame without usable stamps counts toward hitch but has no cause.
    - `interaction name=<a+b> dur=<ms> frames= hitch=<ms/s> worst=<ms> late= gui= render= present=`: one line per
      interaction = frames flowing without a 500 ms gap (gesture or transition), written when it ends. `name` joins
      the things the overlay saw start in it (`PerfOverlay.qml` watches ShellState: `switcher-open`, `cc-close`,
      `home-page`, `app-open`, `gesture:<activeGesture>`, ...; `-` when unknown). Segments of under 3 frames are not
      logged; the first frame after a still period has no interval and is not a hitch.
    - `launch app=<id> splash= firstBuffer= shown= settled=` (ms since the launch request, `n/a` = never seen, `warm=1`
      if a window of the app existed): `ShellState.launchSerial` is the tap; `splash` = first frame presented after
      it; `firstBuffer` = the app window's surface got content (`QWaylandSurface::hasContent`; a mock or already
      running window: at the tap); `shown` = first frame presented after that; `settled` = the app's last buffer commit
      (`redraw`) before it was quiet for 500 ms (an app's own startupDone is not available). Written 500 ms after
      the last commit, or 10 s after the tap. Windows are followed through `AppWindowModel.windowAdded`, no hook in
      appswitcher or core.
    - `stall <ms> [during=<names>]`: the GUI thread was unresponsive for more than 2 vsyncs inside one frame interval
      (heartbeat, see above) while an interaction ran (>= 3 frames); at most one per 500 ms. The longest such time is
      also `stall_ms=` in the per-second line, `stall=` in the `interaction` line and `PerfStats.stallMs`: the longest
      stall during animation, separate from `worst_ms` (the longest counted frame interval).
  - Tests: `tst_perfstats` (C++: stats math on fed timestamps, hitch math / attribution / segments / stall /
    launch timeline on synthetic stamps, GPU probe on fake sysfs trees, no repaint loop, log, inactive = no effect),
    `tst_perfoverlay` (QML: position, text, taps go through, a mock-window launch leaves its `launch` line, a
    gesture leaves a named `interaction` line); `shell.tst_shell` checks the setting loads and unloads the slot.
  - Screens: `screens/perf-overlay.png` (home screen, xvfb), `screens/perf-overlay-hitch.png` (a GUI-thread stall every
    120 ms: hitch in red).

## Performance

Overlay cost (`tst_perfstats` `publishCostOnTheGuiThread`, fake tree shaped like the FP4: 79 fds, 4 DRM, tmpfs on a
busy host): one GPU sample read on the GUI thread the old way (all 79 fdinfo files) 0.8-1.2 ms, with the cached 4 DRM
fds 0.08-0.13 ms (and now on the worker thread); `publish()` on the GUI thread, worst of 20 calls: 0.01-0.46 ms
(it only posts the request). On the phone the old way was ~15 ms per sample because reading a DRM fdinfo makes the
kernel walk every GEM object of the client; that walk is not modelled here, the real saving is larger. The remaining
GUI-thread cost of the overlay is the heartbeat (a queued call every 10 ms, only while frames flow: ~0.1 ms per beat
on a loaded host), the text update twice a second (one frame, recognised and not counted), and the log write once a
second. Overlay off: none of it exists.

The pill and the toast are Materials whose `backdrop` is one core `MaterialBackdrop` of the underlay,
active while either is on screen, instead of each blurring on its own: sliding in, stretching and
bouncing then cost no re-capture and re-blur (capture + five blur passes) per frame. Volume key on the
home screen (xvfb/llvmpipe at 2.75x): 4.8 -> 1.25 offscreen passes per frame; resting pills match the
old pixels exactly. Software rendering / Reduce Transparency: the Materials blur on their own. Guard:
`test_glassSharesOneBlur`.

## ShellState

Reads: Services: Audio (volume, muted, silentMode), Display (brightness); the PerfOverlay (developer aid) observes ShellState overlay/app/gesture changes, `launchSerial` / `launchingAppId` and `AppWindowModel.windowAdded`

Writes: - (ShellState: none; drags the pill write Audio.volume, Audio.muted (cleared when dragged above 0) and Display.brightness; brightness keys step Display.brightness)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Volume keys show the HUD and it hides after ~1.5 s (test exists)
- Only hardware keys show the HUD (volume keys; brightness keys). Changes from Control Center, Settings or the HUD's own
  drag never do, and nothing appears while `ccOpen` or `powerMenuOpen` (the level still changes). No key haptics.
- Compact capsule (10 x 148 pt, 6 pt from the edge) on key presses, expanded (48 x 180 pt, 12 pt from the edge, growing
  toward the screen centre only) while a finger is on it; vertically centred on the volume keys
- Drag is relative to the touch-down level, 1:1 over the capsule height; past the ends it stretches (rubber band) and
  springs back; a key press at 0 / 100 % stretches it 6 % and plays one `impact(Rigid)` per limit arrival
- Hides 1.5 s after the last key or 2 s after the finger lifts; a horizontal flick toward the edge hides it at once;
  red silent badge while the ringer is off (expanded); Reduce Motion: fades only
- Toasts dismiss on tap or swipe up
- Toast style (overlays spec 7.4, OSD-3): 40 pt capsule, top edge at status bar + 6 pt, 16 pt padding, 18 pt
  glyph, 8 pt gap, DemiBold text, light / dark glass; silent mode shows a red slashed bell (drawn here,
  original work), the ringer a plain bell; appears from 20 pt above at scale 0.9 with the bouncy spring,
  a replacing toast pulses 6 %; Reduce Motion fades only
- Screens: `osd-volume.png`, `osd-volume-held.png`, `osd-volume-dark.png`, `osd-volume-held-dark.png`, `osd-toast.png`, `osd-toast-dark.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L osd` passes with no QML warnings
- Existing tests in `modules/osd/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/osd/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Compact while keys are pressed, expands under a finger
- [x] Drag the pill to change volume
- [x] Silent-mode indicator

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L osd --output-on-failure
build/bin/tessera-shot --script '[{"key":"volumeUp"},{"wait":700}]' --out modules/osd/screens/osd-volume.png
build/bin/tessera-shot --dark --script '[{"key":"volumeUp"},{"wait":700}]' --out modules/osd/screens/osd-volume-dark.png
build/bin/tessera-shot --script '[{"key":"volumeUp"},{"wait":700},{"drag":{"from":[360,320],"to":[360,280],"ms":300,"release":false}},{"wait":400}]' --out modules/osd/screens/osd-volume-held.png
build/bin/tessera-shot --script '[{"wait":600},{"js":"Audio.silentMode = true"},{"wait":700}]' --out modules/osd/screens/osd-toast.png
build/bin/tessera-shot --dark --script '[{"wait":600},{"js":"Audio.silentMode = true"},{"wait":700}]' --out modules/osd/screens/osd-toast-dark.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
