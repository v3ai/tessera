# App launch: end-to-end review (December 2026)

What happens between a tap on an icon and the app's first useful frame, what it costs, and what
to do about it, ranked by expected gain per app category. Measured on the desktop dev host
(32 threads, shared with other builds: load average 12-110 during the runs), so read the numbers
relative to each other. The FP4 is roughly 4-5x slower per core (`docs/PERF-ROADMAP.md`);
"phone" estimates below are host numbers times 4 and **must be confirmed on the device** (last
section). Older notes: `docs/WIP-fast-launch.md` (per-app work, numbers before this review),
`apps/kit/runner/README.md` (the prewarmed host), `docs/PERF-ROADMAP.md` (P1-P15).

## The path

| # | step | where | cost on the host | state before this review |
|---|---|---|---|---|
| 1 | tap -> `AppModel.launch()` | `HomeScreen.launch()`, `AppLibrary`, Control Center, notifications | synchronous, < 0.1 ms | fine |
| 2 | splash zoom (window colour + icon, then the launch snapshot) | `AppSwitcher.startSplash()` via `Qt.callLater` on `ShellState.launchSerial` | first splash frame in the tap's frame + 1 | fine; snapshot `Image` is asynchronous |
| 3 | process start on the shell's GUI thread | `AppModel::startCommand()`, `AppPrewarmer::spawnNow()` | **8-17 ms per exec launch and per host respawn (fork of the compositor)**, 0.2 ms per hand-over | fixed here: 0.3-0.9 ms |
| 4a | exec path: dynamic linking, QGuiApplication, Wayland, engine, Kit import, fonts | `tessera::runApp()` | 70-120 ms to first frame in the nested shell (`launch-bench`) | AppImages, the browser, any launch while no host is idle |
| 4b | host path: hand-over to the idle `tessera-apphost` | `runHost()` | 20-60 ms to first frame | first-party Kit apps |
| 5 | the app's QML: compile units (cached by qmlcachegen), plugin load, **object creation of the first screen** | each app's `Main.qml` | 23 ms of a 27 ms hosted Notes launch is loading and creating `Main` (`TESSERA_APP_PERF=1`) | fixed here in part: overlays built on first use |
| 6 | first buffer -> splash fades into the window | `AppWindowModel` trace, `AppSwitcher.splashCheck()` | one frame | fine |
| 7 | content settled (data, images, entry animations) | `KitSettings.startupDone`, deferred tabs/sheets | app specific (`app-perf.sh`: `mainToContentMs`) | see per-app list |

The log line `tessera: window N of pid P: toplevel after X ms, first frame after Y ms` gives step
3-6 per launch on the phone (`journalctl --user -t tessera | grep 'first frame after'`). Until this
change it started counting *after* the fork, so an exec launch was 8-17 ms (host) slower than it
said; it now counts from before the process start.

## Implemented in this change (before -> after, host)

### 1. Start processes with vfork semantics instead of forking the compositor

`AppModel::startCommand()` (every exec'd launch: AppImages, the browser, desktop apps, a second
launch within 3 s of the first) and `AppPrewarmer::spawnNow()` (the idle host, 3 s after every
hosted launch) forked the whole shell process: the kernel copies the page tables of the
compositor (GL driver, textures, QML engine) while the GUI thread waits. With
`QProcess::UnixProcessFlag::UseVFork` the child borrows the address space until it execs.
Same pid, session (`CreateNewSession` for the host), stdin socket, `oom_score_adj` 200 and journal
stream; `core.tst_prewarm` now also checks the host's `oom_score_adj` and that it is not the
shell's child. `TESSERA_LAUNCH_VFORK=0` restores fork.

GUI-thread time per start (new debug lines on `tessera.launch`, A/B in the same build,
interleaved, `TESSERA_LAUNCH_VFORK=0` vs default):

| start | fork | vfork |
|---|---|---|
| exec launch (`launch-bench --prewarm 0`, 6 apps x 4 runs, medians per app) | 8.6-17.4 ms | 0.55-0.9 ms (one outlier 3.3) |
| host respawn (`--prewarm 1 --verbose`, 15 spawns each) | 8.2-14.2 ms | 0.31-0.65 ms |

On the phone that is an estimated 30-70 ms of shell stall, i.e. two to four dropped frames at the
start of every exec'd launch's zoom, and again while the person uses the app just launched (the
respawn). The app's own first frame does not move (the child was never waiting for the fork);
the shell's frames do.

### 2. Kit `ActionSheet`, `Alert`, `ContextMenu` build their chrome at the first presentation

Every app declares two to ten of these on its first screen and shows few. Each built its dim,
panels, rows, material and shadow at creation (81 / 47 / 104 items). They now hold one `Loader`
that is activated by the first `present()` / popup and kept, so a second presentation costs
nothing extra. API, objectNames and behaviour after the first presentation are unchanged;
`kit.tst_kitperf` guards it (unpresented overlay <= 4 items, built on present, kept after
dismiss). Before the first presentation their rows are not findable by objectName (no app test
relied on that).

`tessera-kit-bench apps/kit/perf/OverlayBench.qml` (new; GUI-thread CPU per instance, best of 7
batches, robust under load):

| per declared, unpresented overlay | before | after |
|---|---|---|
| ActionSheet (3 actions) | 1357 us, 81 items | 25 us, 3 items |
| ContextMenu (3 rows) | 1702 us, 104 items | 48 us, 3 items |
| Alert (2 actions) | 759 us, 47 items | 53 us, 3 items |
| Alert (2 actions, 1 text field) | 914 us, 50 items | 51 us, 3 items |

The first presentation pays the old creation cost once (1-2 ms host, ~5-7 ms phone, inside the
opening spring's first frame).

Items on the first screen (`TESSERA_APP_PERF=1`, deterministic): messages 420 -> 286, phone
561 -> 339, contacts 628 -> 334, photos 1455 -> 1205, notes 376 -> 301, music 738 -> 604,
calculator 489 -> 430, files 454 -> 381, reminders 507 -> 275, calendar 1078 -> 910, camera
524 -> 449, browser (placeholder engine) 3495 -> 2526, weather 481 -> 422, settings 716 (its alerts live on sub-pages).

Hosted launch, tap -> first frame in the nested shell (`launch-bench --prewarm 1`, origin/main and
this branch interleaved, 2 x 2 runs each, best):

| app | before | after | | app | before | after |
|---|---|---|---|---|---|---|
| phone | 39 | 28 | | reminders | 33 | 26 |
| contacts | 34 | 25 | | music | 45 | 41 |
| messages | 32 | 25 | | weather | 39 | 34 |
| photos | 55 | 45 | | notes | 22 | 19 |
| files | 70 | 63 | | settings (control) | 32 | 32 |
| calendar | 59 | 61 | | clock / calculator | 35 / 25 | 35 / 26 |

Cold start CPU to the first frame (`app-perf.sh --startup-only --sw`, 3 interleaved rounds of 5
runs, medians; settings has no overlay change and shows the noise): phone 96.8 -> 83.0 ms,
contacts 90.4 -> 78.9, messages 84.3 -> 77.7, settings 91.6 -> 87.3 (control). Net of the control:
about -9 / -7 / -2 ms on the host, -30 / -30 / -10 ms estimated on the phone.

### 3. Clock: analog faces of the world clock rows only while shown

Every city row carried a hidden 131-item analog face (5 rows = 655 of 1065 first-screen items).
A `Loader` active while the row shows the analog face: items 1065 -> 415, RSS 90.2 -> 86.7 MB;
CPU to the first frame 86.7 -> 83.0 ms (within the noise of the control). Small CPU win, real
memory win (fewer kills, more warm resumes). `app.clock.tst_clock` checks the face comes and goes.

### 4. Measurement added

- `apps/tools/launch-bench.py` prints `shell exec/host`: the median GUI-thread cost of the launch
  call itself (environment + process start or hand-over).
- Debug lines on `tessera.launch`: `launch of pid N took X ms on the shell's GUI thread (...,
  environment Y ms)` and `starting app host pid N took X ms`.
- `apps/kit/perf/OverlayBench.qml` for `tessera-kit-bench`.

## Ranked review: what is left

Gain = expected saving on the phone (host x 4 unless measured), per launch of the category.
Risk: L(ow) / M(edium) / H(igh).

### First-party Kit apps (prewarmed host)

| rank | item | gain | evidence | risk |
|---|---|---|---|---|
| K1 | **Second launch within 3 s goes through exec** (`AppPrewarmer` respawns 3 s after a hosted launch; one spare only). Respawn sooner now that a spawn no longer stalls the shell (e.g. 1 s, or when the launched app reports `startupDone`), or keep two spares on devices with >= 6 GB. | exec vs host: 50-70 ms host, **200-300 ms phone** for that launch | `launch-bench`: exec 72-119 ms vs host 19-63 ms; respawn delay in `appprewarmer.h` | M: the host's warm-up (~95 ms CPU host) competes with the new app's content phase; measure on the phone with P1 (launch boost) |
| K2 | **Hidden first-screen subtrees per app** (build after `KitSettings.startupDone` or on first use): browser `LibrarySheet` 1426 items, `PageMenu` 494, two `BrowserTab` 224 each; music `NowPlayingCard` 300; camera `zoomDial` 220, `captureReview` 106; photos `albumSheet` 150, `shareSheet` 112, `newAlbumSheet` 48; calendar `calendarsSheet` 112; weather `DetailSheet` 140; phone `CallScreen` 151 (kept on purpose for incoming calls) | 2-10 ms host per app, 10-40 ms phone | `TESSERA_APP_PERF_TREE=1` (`tessera-perf-hidden:` lines) | L per app (app owners; a `Loader` + test updates) |
| K3 | Kit `Sheet` (30 items) and `Popover` (28 items) chrome built on first presentation, like item 2 above. The sheet's *content* belongs to the app and stays; only the grabber, material, dim and shadow move. | 0.5 ms host per declared sheet (2-5 per app): ~1-2.5 ms host, 4-10 ms phone | `OverlayBench`: Sheet 507 us / 30 items, Popover 423 us / 28 items | M: apps reach into sheet internals more than into action sheets |
| K4 | **Warm the window and scene graph in the host**: today the host warms Kit types, fonts and the EGL driver, but the app's `QQuickWindow`, render loop, scene-graph render context, glyph cache and shader pipelines are created after the hand-over. A hidden warm window (render the warm scene once offscreen with the real RHI backend, keep the pipeline cache) moves that out of the launch. | host: ~4 ms of a 27 ms Notes hand-over is the first frame; phone with a real GPU: estimated 15-40 ms (shader/pipeline creation dominates there) | `TESSERA_APP_PERF=1` hosted: `mainToLoaded` 23.4, first frame 27.7 ms | M: GPU memory of an idle host; Wayland surface must not be mapped |
| K5 | **Predictive per-app warm-up**: load the compile units (not the plugin) of the most likely next app (launch history, `AppModel.recentApps`) in the idle host. | 5-10 ms host for the app's own types, 20-40 ms phone | hosted Notes: 23 ms to `Main` created, of which object creation is most | M: an app's static initialisers must still run after the hand-over (`apps/kit/runner/README.md`) - load QML only, never the plugin library |
| K6 | AOT coverage: 62-76 % of bindings compile with qmlsc; `KitTheme` token groups are typed `QtObject`, many helpers untyped. Typed token groups and annotations make the rest compiled code. | unknown until measured: binding evaluation share of creation, per app | `docs/WIP-fast-launch.md` item 4 | M: tied to `kit.token_sync` |
| K7 | Photos: a tap in the first 100 ms after the first frame finds no viewer (deferred). Build it on that tap. | correctness, not speed | `docs/WIP-fast-launch.md` item 6 | L |

### Browser (Qt WebEngine, always exec'd)

| rank | item | gain | evidence | risk |
|---|---|---|---|---|
| B1 | The background engine (`X-Tessera-Prewarm`, started at idle after boot) already turns a launch into "show a window". Check on the phone that it survives memory pressure and that a launch after a kill falls back fast. | seconds vs ~200 ms | `apps/browser`, `AppModel::startBackgroundApps()` | L (measure) |
| B2 | First screen of the browser UI: 2526 items after this change, 2413 hidden (`LibrarySheet` 1426, `PageMenu` 494, two tabs 224 each, `SuggestionList` 125, `ReaderAppearance` 113, `CertificateWarning` 84). Build them on first use. | 2413 of 2526 first-screen items are hidden: most of the QML creation cost of every browser window | perf tree above | L-M (browser owner; touches the address bar work in flight) |
| B3 | Exec'd: item 1 (vfork) applies, the shell no longer stalls when it starts. | done | | |

### Camera

| rank | item | gain | evidence | risk |
|---|---|---|---|---|
| C1 | Measure the pipeline start on the phone: libcamera / GStreamer init and the first preview buffer happen after the first frame and decide perceived launch; nothing on the host exercises them (mock viewfinder). | unknown | `apps/camera/src/gstruntime.cpp`, `pipelinecamera.cpp` | - |
| C2 | Hidden `zoomDial` (220 items) and `captureReview` (106) at the first frame (K2). | ~3 ms host, ~12 ms phone | perf tree | L (camera owner; quality work in flight) |
| C3 | Keep the camera process warm after leaving it (`X-Tessera-Suspend` freezes it; camera hardware must be released, so a resume restarts the pipeline): consider keeping the GStreamer registry and libcamera manager alive while frozen. | 100s of ms on the phone (estimate) | - | M |

### AppImages / desktop apps

| rank | item | gain | evidence | risk |
|---|---|---|---|---|
| A1 | vfork launch (item 1): the shell stays smooth while the app starts. | 30-70 ms of shell stall | above | done |
| A2 | The path is `tessera-appimage run ID` (Qt CLI, 2 ms host) -> `bwrap` (6.6 ms host for a minimal sandbox) -> AppRun in the glibc runtime. AppImages are unpacked at install, so no FUSE mount per launch. Writing the bwrap command line into the desktop entry at install would skip the CLI. | ~2 ms host, ~10 ms phone | `python` timing of `tessera-appimage run --dry-run` and `bwrap ... true` | L, small |
| A3 | The app's own start dominates (GTK / Electron / Qt in the runtime: hundreds of ms to seconds). Fontconfig and Mesa caches live under `$HOME` (bound into the sandbox), so the first launch builds them and later ones reuse them: check that on the phone (`FC_DEBUG=16`, `MESA_SHADER_CACHE_DIR`). | first launch only | `tools/appimage/appimagestore.cpp` | L |
| A4 | Launch snapshots (`LaunchSnapshots`) already cover them after their first cold start: the splash shows the last first screen. | perceived | | done |

### Everything (shell side)

| rank | item | gain | evidence | risk |
|---|---|---|---|---|
| S1 | **P1 launch boost** (`docs/PERF-ROADMAP.md`): raise `uclamp.min` for the launching process for ~1.5 s so it runs on the A77 cores. The 20 % session floor never qualifies for the big cores. | largest single lever for every cold start on the phone (A55 vs A77: ~2x per core) | roadmap research | M (privileged helper; in progress on `perf/boost`) |
| S2 | P8 snapshot on leave, not only after cold start: a killed app's relaunch shows its last state. | perceived | | L-M |
| S3 | P15 residency: freeze sooner than 30 s, zram with zstd, kill by importance: more launches become resumes (instant). | a resume vs a cold start | `shell/src/appsuspender.h` | M |
| S4 | The splash starts one event loop turn after the tap (`Qt.callLater(maybeSplash)`), and `splashReady` polls every 40 ms besides watching `ready`. Both are cheap; leave unless P2's stall log says otherwise. | < 1 frame | `AppSwitcher.qml` | - |
| S5 | `AppModel::childEnvironment()` (every exec launch and every host launch, to compare environments) rebuilds the environment and the device info JSON: measured with the new debug line as part of the 0.2 ms hand-over. Nothing to do. | - | `launch-bench` shell column | - |

## Must be measured on the phone

1. `journalctl --user -t tessera | grep 'first frame after'` for every first-party app, cold
   (after `systemctl --user restart`), hosted (the second launch) and resumed; compare with
   `docs/WIP-fast-launch.md`.
2. `QT_LOGGING_RULES=tessera.launch.debug=true`: the shell's GUI-thread cost of an exec launch
   and a host start with the default (vfork) and with `TESSERA_LAUNCH_VFORK=0`; expected
   30-70 ms -> ~2 ms. Also check that apps and the host still get `oom_score_adj` 200 and
   journal output under their own name (`journalctl --user -t tessera-app-notes`).
3. Launch an app, go home, launch a second one within 3 s: exec or host? (K1)
4. Frame times of the shell during a launch zoom (perf overlay / `perf.log` hitch lines), exec
   vs host, before and after this change.
5. Open each app's action sheets, menus and alerts the first time: the first presentation now
   builds them; the opening spring must not hitch (expected 5-7 ms of creation in its first
   frame).
6. Camera: tap -> first preview buffer (C1). Browser: tap -> window with the background engine
   alive and after it was killed (B1).
7. `TESSERA_APP_PERF=1 tessera-app-<name>` cold, for the absolute numbers next to the host ones.

## How these numbers were taken

```sh
apps/tools/launch-bench.py --runs 4                              # exec vs host, plus the shell column
TESSERA_LAUNCH_VFORK=0 apps/tools/launch-bench.py --prewarm 0    # the fork side of the A/B
apps/tools/app-perf.sh <app> --startup-only --runs 5 --sw        # cold start CPU, items
TESSERA_APP_PERF=1 TESSERA_APP_PERF_EXIT=1 TESSERA_APP_PERF_TREE=1 build/bin/tessera-app-<app>   # hidden subtrees
build/bin/tessera-kit-bench apps/kit/perf/OverlayBench.qml --import build/qml
```

Before/after pairs ran interleaved against a build of origin/main from a second worktree, so
both sides saw the same machine load.
