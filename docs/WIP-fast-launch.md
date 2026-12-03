# Fast app launch: work in progress (paused)

Branch `apps/fast-launch`, from `main` at 384b39d. Goal: every Kit app opens fast and runs
smoothly on the FP4. This file is the hand-over; delete it when the work is finished.

## Measurements so far (desktop host, heavily loaded: best of N, CPU time where noted)

Cold start, offscreen + software renderer, `TESSERA_APP_PERF=1` (process CPU ms, best of 8):

| app | dyn. link + QGuiApplication | engine | Main.qml loaded | first frame | RSS |
|-----|-----|-----|-----|-----|-----|
| messages   | 11.8 | 13.8 | 74.9 | 87.5 (73 ms wall) | 91 MB |
| settings   | 13.3 | 14.8 | 75.2 | 83.1 (70 ms wall) | 88 MB |
| calculator | 12.2 | 13.7 | 68.3 | 73.4 (61 ms wall) | 81 MB |

From the prewarmed host (same setup; CPU and wall from the hand-over to the first frame):

| app | exec (cold) | prewarmed host | host without warm-up scene |
|-----|-----|-----|-----|
| calculator | 73 ms CPU | 26 ms | 44 ms |
| messages   | 87 ms CPU | 36 ms | 67 ms |
| settings   | 83 ms CPU | 33 ms | 58 ms |

Inside the nested shell (`apps/tools/launch-bench.py notes calculator --runs 1`; the shell's own
"first frame after N ms" trace, launch() to first buffer):

| app | exec | prewarmed host | ratio |
|-----|-----|-----|-----|
| notes      | 125 ms | 36 ms | 0.29 |
| calculator | 124 ms | 38 ms | 0.31 |

The other ten apps, content-ready time, RSS after the change, scroll frame times and the
slowed (one core + CPU quota) profile are **not measured yet**.

## Findings: where launch time goes

* Apps and the Kit already are `qt_add_qml_module`s with qmlcachegen; QML is compiled into
  the libraries. No runtime QML compilation shows up.
* Even Calculator (6 QML files) spends ~55 ms of its 73 ms loading `Main.qml`. Timeline:
  QtQuick/QtQml import resolution and plugin loading ~19 ms, Kit plugin + QtQuick.Shapes /
  Effects / Window plugins ~10 ms, font database ~5 ms, creating the objects ~20 ms. So the
  cost is per process and nearly independent of the app: exactly what a prewarmed host removes.
* With types loaded, the *first* instantiation of Kit components costs about twice the second
  (property caches, binding lookups, text layout): a throw-away warm-up scene in the host
  halves the app's own creation time (see the table above).
* What is left after a hand-over: loading the app's own plugin and types (4-16 ms), creating
  its first page (~10 ms), the first frame.
* Apps already stay alive while they have a switcher card (single instance, `launch()`
  activates the window; `FrameThrottle` stops their rendering when hidden; `ProcessReaper`
  ends them when the card is swiped away). Re-opening is a window activation already.
* The shell already shows a splash (window colour + icon) that zooms from the icon while the
  app has no pixels (`modules/appswitcher/qml/AppSwitcher.qml`, "splash").
* `perf` is not usable on this host (perf_event_paranoid 4), load average was 30-70: use the
  best of N runs and CPU times, never single wall-clock numbers.

## Done (builds; the listed tests pass)

* **Prewarmed app host** `tessera-apphost` (`apps/kit/runner/apprunner.cpp` `runHost`,
  `apphost_main.cpp`): QGuiApplication, QML engine, Kit singletons, all Kit types, fonts, a
  warm-up scene, the GL driver; then waits for one JSON line on stdin and becomes that app
  (argv, /proc comm + cmdline, application name, app_id, `tesseraAppExecutable` property on
  qApp). Ends on end of input; refuses malformed messages (exit 2), exit 3 if the app fails.
* **Shell side** `AppPrewarmer` (`modules/core/src/appprewarmer.{h,cpp}`): keeps one idle host
  (detached, own session, oom_score_adj 200, control socketpair), hands launches to it from
  `AppModel::startCommand`, falls back to exec (no host, dead host, changed environment, app
  already running, foreign app, wrapper command line). Enabled in `shell/main.cpp` as the
  compositor outside mock mode; `TESSERA_APP_PREWARM=0`, `TESSERA_APP_PREWARM_DELAY_MS`,
  `TESSERA_APPHOST=<path>`.
* `.desktop` key `X-Tessera-Module=TesseraApp.<Name>` written by `tessera_add_app`
  (`NO_PREWARM` option; left out automatically for apps that use Qt WebEngine, i.e. the
  browser on the phone, because its library must load before QGuiApplication). Parsed into
  `DesktopEntry::tesseraModule`.
* Clock: alarms use the app's own executable path, not `applicationFilePath()` (which is the
  host's when hosted).
* Runner perf line: CPU phase marks (`cpuAtAppMs`, `cpuAtEngineMs`, `cpuAtLoadedMs`),
  `prewarmed`.
* Tests: `core.tst_prewarm` (hand-over, desktop action, exec fallbacks, lost host, disable),
  `kit.tst_apphost` (identity after hand-over, end of input, launch during warm-up, bad
  messages). Both pass, 4 repeats.
* `apps/tools/launch-bench.py`: exec vs host launch latency in the nested shell, `--cpus`,
  `--quota`, `--check baseline`.

## Half-done

* ctest `apps.launch_prewarmed` (label `perf`, `apps/CMakeLists.txt`,
  `apps/tools/launch-baseline.json`): registered, **its first run was interrupted, never seen
  passing**. Run `scripts/test.sh -R launch_prewarmed`; check the 600 s timeout and the
  2.4 s step are enough on a loaded host.
* The full suite (`scripts/test.sh`) has **not been run** with these changes. Likely to need
  attention: `apps.cmake_desktop` (new `@APP_MODULE_LINE@` in `app.desktop.in`),
  `apps.discovery`, `legal.*`, shell nested tests (prewarming is on in nested runs with
  `TESSERA_APPLICATIONS_DIRS`: a host starts 5 s after the shell), `apps.nested_kitgallery`.
* No documentation yet: `apps/kit/runner/README.md` is referenced from `apprunner.h`,
  `appprewarmer.h` and `apps/kit/CMakeLists.txt` but does not exist. Also to update:
  `apps/README.md`, `apps/kit/README.md`, `ARCHITECTURE.md` (process model),
  `docs/CORE-CHANGELOG.md`, and how the browser could use the host (it cannot while
  QtWebEngine must initialise before QGuiApplication; it keeps exec).
* Packaging: `tessera-apphost` has an install rule; check `packaging/pmos/tessera/APKBUILD`
  picks it up into the right subpackage. Nothing was built for aarch64.

## Next steps, in order

1. Run the whole suite, fix fallout, write `apps/kit/runner/README.md` and the doc updates.
2. Measure all 13 apps with `launch-bench.py` (plain, and `--cpus 0 --quota 25` as the phone
   stand-in) and `apps/tools/app-perf.sh <app>` for scroll frame times and RSS; fill the
   before/after table. Add a "content ready"/settled mark to the runner's startup line.
3. Check AOT coverage of bindings (`all_aotstats` target or qmlcachegen warnings): KitTheme
   token groups typed as `QtObject` are known to fall back to the interpreter
   (docs/core-requests/startup-perf.md).
4. Respawn timing: the next host is started 3 s after a launch; consider waiting for the
   launched app's first frame instead, and skipping while the screen is off / low power.
5. Background apps: freeze (SIGSTOP or cgroup freezer) after a grace period when hidden, thaw
   before activation and before forwarding a URL; exclude apps with background work (Music,
   Phone, Clock); memory-pressure policy that closes the least recently used card. Risk to
   handle: a stopped Wayland client does not read events.
6. Launch snapshot: save the first settled frame of each app (per appearance) and show it in
   the switcher's splash on the next cold launch, crossfading on the first real frame.
7. Per-app work from the measurements of step 2 (async data loading, lazy pages, delegate
   cost, Photos thumbnails).

## Phone-only checks (nothing was run on the FP4)

* The host connects to the compositor and creates a GL context on freedreno while idle: check
  it starts, idles at zero wakeups, its RSS/PSS, and that the hand-over shows the right app_id.
* Launch latency from the journal: `tessera: launch ... (prewarmed host)` and
  `window N of pid P: ... first frame after X ms`, hosted against `TESSERA_APP_PREWARM=0`.
* Camera and Browser: Camera is hosted (generic main), the browser is not when built with
  WebEngine; confirm both still start.
