# Performance roadmap: instant and smooth

What makes a phone UI feel instant, what Vera already does, and what is next. Based on research
into the reference phone OSes, Android/Pixel, Qt and mainline Linux (December 2026; sources in
`docs/research/smooth-instant-ui.md`). Launch-specific leftovers stay in `docs/WIP-fast-launch.md`.

## What the fast platforms actually do

- **Hide launch time; don't eliminate it.** The reference OS targets the app's first frame within
  400 ms of the tap. Something correct is on screen immediately (zoom, launch screen, or the
  snapshot of the app's last state, also after the app was killed). Android draws a starting
  window on tap and shows the task snapshot on a warm return.
- **Resume instead of launch.** Recent apps stay in memory, frozen, with compressed memory.
  Processes are pre-started (the reference OS loads the libraries, then suspends before app code
  runs; Android forks from the zygote / USAP pool).
- **Animations off the app's main thread where possible.** The reference OS's classic springs
  run in its render server; Android's RenderThread runs some animations. **Finger-following
  gestures still need the main thread every frame on both.** The work there is keeping that
  thread light.
- **Clock boosts tied to interaction and frame deadlines.** Pixel:
  - a touch boost for about 2 s;
  - a LAUNCH hint setting top-app `uclamp.min` 612/1024 for up to 5 s;
  - a PID controller that turns frame-time overruns into `uclamp.min` (ADPF).

  The reference OS's controller picks CPU frequency and core type per thread group against frame
  deadlines.
- **Measure hitches, not fps.** The reference OS uses hitch time per second (under 5 ms/s is
  good, over 10 ms/s needs action); Android uses FrameTimeline jank causes.
- **Render as late as possible.** KWin and Mutter predict render time and start compositing just
  before vblank. A Qt compositor renders right after the page flip, which costs an estimated
  8-10 ms of touch-to-photon latency at 60 Hz.
- **Hardware composition.** Overlay planes or direct scanout skip GPU composition of full-screen
  content. The Qt Wayland Compositor has no direct scanout or KMS plane support. The FP4's DPU
  has 4 source pipes (1 VIG, 3 DMA) to check with `drm_info` on the phone.
- **Touch handling.** Android batches touches per frame, resamples them to 5 ms before the frame
  time, and caps extrapolation at 8 ms. The reference OS uses coalesced and predicted touches.

The hardware gap stays: the FP4 is about 4-5.7x slower per CPU core and 13-24x slower on GPU
benchmarks than current reference phones, with a fixed 60 Hz LCD. The target is "never drops a
frame and answers within one frame", not matching their speed.

## Already in Vera

- **Splash:** a zoom on tap (window colour + icon, `AppSwitcher.qml`), fading into the window on
  its first buffer, plus launch snapshots of the last cold start (`modules/core/src/launchsnapshots.h`).
- **Prewarmed app host** (`apps/kit/runner/README.md`): launch to first frame, for example
  settings 415 -> 135 ms on the dev host.
- **Background apps** stay alive with a card and are frozen (SIGSTOP) 30 s after leaving the
  screen (`shell/src/appsuspender.h`), with zram swap underneath.
- **Flat session `cpu.uclamp.min` 20 %** and `CPUWeight=400` (`packaging/pmos/README.md`).
- **QML compiled ahead of time** with qmlcachegen; efficient blur (half resolution, captured on
  change, reduced-resolution proxy).
- **Performance overlay and `perf.log`** (fps, frame times, drops, GPU load).

## Next

Status: `agent` = an agent is working on it (branch), `later` = waits for phone numbers or a
decision.

| # | Item | Expected impact | Status |
|---|---|---|---|
| P1 | **Interaction and launch boost.** Raise the CPU floor on app launch (for example uclamp.min about 60 % for up to 1.5 s or until the first frame) and while a finger is down / a gesture animates; raise the GPU devfreq `min_freq` during interaction; restore at rest. Small privileged helper, the shell signals it. | High on the first frames of every gesture and launch (simple_ondemand polls every 50 ms; schedutil ramps slowly from idle). Battery-neutral at rest. | agent `perf/boost` |
| P2 | **Hitch metrics.** Hitch time (ms/s) per interaction, a launch timeline (tap -> splash frame -> first app buffer -> settled) and a GUI-thread stall detector in `perf.log` and the overlay. | Enabler: tells which of the rest matter on the phone. | agent `perf/metrics` |
| P3 | **Render late.** Experiment: delay the compositor's frame start so it renders just before vblank (predicted render time + margin), behind a setting, default off until measured on the phone. | Estimated 8-10 ms less touch-to-photon latency at 60 Hz. Risk of missed frames if the prediction is wrong. | agent `perf/render-late` |
| P4 | **Touch resampling.** Resample touch points to a fixed offset before the frame time and use the resampled series for finger-following positions and release velocities. | Smoother finger-following on a panel whose report rate does not match 60 Hz; steadier fling velocities. | agent `gestures/resampling` |
| P5 | Kit `ActionSheet` / `ContextMenu` / `Alert` build chrome lazily (see `docs/WIP-fast-launch.md` item 3). | Launch: largest remaining Kit-level win. | done (`docs/APP-LAUNCH.md`); `Sheet` / `Popover` later |
| P6 | Render-thread Animators for fire-and-forget transitions (opacity, scale, position) with spring-shaped easing curves. Conflicts with the springs rule in `AGENTS.md` (springs run on the GUI thread); needs a decision on an exception. | Transitions keep moving when the GUI thread stalls. | later (decision) |
| P7 | Direct scanout / overlay planes for full-screen apps. Needs compositor work Qt does not offer. | GPU and power during full-screen apps; frees GPU time. | later (large) |
| P8 | Snapshot an app when it leaves the screen, not only after a cold start, so a frozen or killed app shows its last state. | Warm return looks instant after a kill. | later |
| P9 | Real-time priority for the compositor's render thread (and input), like Android's SCHED_FIFO input and the reference OS's real-time render threads. | Fewer missed frames under background load. | later (measure first) |
| P10 | Measure on the phone: touch report rate, `drm_info` planes, per-action frame times, launch times (`docs/device-testing/`). | Ground truth for the order of P3-P9. | waiting for a device report |
| P11 | **Keep the shell's GUI thread nearly idle during gestures and launches**: no Loader/instantiation, binding storms or JS work while a finger is down or a launch animates; defer to idle. P2's stall log points at the offenders. | Highest-ranked lever in the research: finger-following can only be smooth if this thread keeps up. | after P2 |
| P12 | **Launch choreography**: size the window before its first draw, make the opening curve front-loaded (the reference OS's latest curve reaches about 90 % of the screen when the old one was halfway), let a launch be grabbed mid-flight, cross-fade on the first frame. | Perceived launch speed. | later |
| P13 | **Fewer GPU passes and less bandwidth**: lower-resolution blur levels, freeze the backdrop during gestures, mark opaque app windows opaque. | GPU-bound frames on the Adreno 619 (about 17 GB/s memory bandwidth). | later |
| P14 | **Warm the shader/pipeline cache** once after install or a Mesa upgrade, so the first use of each effect doesn't stutter. | First-use hitches. | later |
| P15 | **Residency**: check that zram really uses zstd (some postmarketOS kernels silently fell back), consider the cgroup v2 freezer, freeze sooner than 30 s, kill in order of importance, preload frequent apps. | More resumes, fewer cold starts. | later |

Notes from the research:
- **The flat 20 % floor never moves the shell onto the two fast cores.** By the device tree's capacities (A55 1024 vs A77 1894) it only raises little-core clocks, so P1's launch level should be high enough to qualify for the big cores. This is arithmetic, not a measurement.
- **P6 goes through a core-request.** Run post-release and launch springs on the render thread with a spring-shaped Animator curve or a custom node; finger-following itself stays on the GUI thread, as it does on the reference OS.
