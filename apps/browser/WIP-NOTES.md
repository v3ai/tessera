# Browser: faster start, work in progress (paused a second time)

Branch `browser/fast`, from `main` 384b39d. Delete this file when the work is finished; the
lasting parts belong in `README.md`.

## Measurement setup (dev host, no phone)

* QtWebEngine 6.10.2 is unpacked privately in `~/.local/var/browser-we/root` (not installed
  system wide: other worktrees build with `AUTO`). Build with it into `build-we/`:
  `W=~/.local/var/browser-we/root/usr; BUILD=build-we scripts/build.sh -DCMAKE_PREFIX_PATH=$W
  -DQT_ADDITIONAL_PACKAGES_PREFIX_PATH=$W -DTESSERA_BROWSER_WEBENGINE=ON`. `build/` is the
  normal build without the engine.
* Scratch tools in `~/.local/var/browser-we/tools` (not in the repo): `env.sh`, `run1.sh`,
  `bench.py` (cold / warm start, `--throttle`), `scenario.sh`, `firstmap.sh`, and **`e2e.sh`**:
  the real thing end to end: weston headless, the nested shell (no `--mock`, so clients are
  real), background start, `AppModel.launch` at 8 s, close at 16 s, launch at 22 s.
  `DIR=<dir>` reuses a profile (warm shader caches), `THROTTLE=1`, `FLAGS=...`.
  Heavy page: `../pages/heavy` (`genpage.py`).
* `TESSERA_BROWSER_TRACE=1`: `browser-trace: <ms since exec> <event>` (engine-init, app,
  view-created, window-visible / hidden, activated, scene-graph-ready, first-sync, first-frame,
  frame-after-activate, load-started, load-finished, first-paint, first-contentful-paint, and
  `frames n= fps= p50= p95= max= over20= over34=` per burst).
* The host ran at load average 70-130 during all of this: single numbers are +-30 % or worse.

## Numbers

Cold start, heavy local page, ms since exec (medians of 3):

| Run | first frame | load finished | first contentful paint |
|-----|-------------|---------------|------------------------|
| host, fresh profile | 449 | 560 | 586 |
| host, warm profile | 732 | 936 | 965 |
| throttled (2 CPUs, 50 %), fresh | 1860 | 2597 | 2869 |
| throttled, warm | 912 | 1505 | 1684 |

Through the nested shell (`e2e.sh`, restored tab = the heavy page, ms after the launch):

| Launch | first frame | first contentful paint |
|--------|-------------|------------------------|
| cold (as before this work, one run) | ~1500 | ~2000 |
| engine started in the background, fresh caches | 400-600 | 430-480 |
| same, warm shader / profile caches (3 runs) | 265-530 | 360-570 |
| same, page already loaded while hidden (experiment, removed) | 225-305 | 195-265 |
| engine kept after closing the window (page frozen) | **6-96** | already there |

Launcher run time 17-22 ms.

**The first map of a background engine** (the "650 ms"): it is not Chromium. `show()` takes
35-50 ms (surface, round trips), 150-250 ms pass until the scene graph is ready (render thread,
EGL context: llvmpipe here), 155-185 ms more for the first rendered frame (shaders, glyphs,
textures); loading the restored page adds 100-250 ms on top. A Qt Quick window cannot start its
scene graph before it is exposed, so this stays; every later launch is a few frames. Fresh
shader caches (a new profile dir per run) cost another ~150 ms, which the phone pays once.

Not measured yet: touch scroll / pinch frame pacing, memory (PSS), Chromium switches, other
engines.

## Decision

Stay on QtWebEngine; a launch is a window map of an engine that stays alive. (Reasons and the
WebKitGTK / WPE note: first version of this file, commit 62651b6.)

## Done

Browser (`apps/browser`):
* Launcher (`launcher/launcher.cpp`, libc only) + engine (`tessera-app-browser-engine`);
  socket messages `show`, `open <address>`, `ping`, `close`, `quit`
  (`tessera-app-browser --close | --quit`). `--background` is a no-op in mock mode / with
  `TESSERA_BROWSER_KEEPALIVE=0`; a hidden engine that cannot get the socket quits.
* `BrowserEnv`: socket server, `startHidden`, `keepAlive`, `activateRequested`,
  `closeRequested`, page picture (`saveSnapshot`, `clearSnapshot`), trace. Mock runs now use a
  temp folder of their own (`QTemporaryDir`) for downloads and the picture: that was the real
  reason `tst_browser` / `tst_browsercore` failed here (`/tmp/tessera-browser-mock-downloads`
  belongs to another user), not `~/Downloads`.
* QML: `Main.qml` (hidden start, close -> background, show on activation), `BrowserRoot`
  (`inBackground`, `enterBackground()`, `leaveBackground()`), `BrowserTab` (`rest()`, last page
  picture), `WebPane.rest()` (Frozen / Discarded), `PageView.rest()` (mock records it).
* Engine linked with `--no-as-needed` so QtWebEngine initialises before `QGuiApplication`.
* Tests: `tst_browsercore` 44 cases (control messages, socket, stale socket, launcher exec
  fallback and wake-up, picture save / forget / reload) and 4 new `tst_browser` cases
  (background rests pages and ends private browsing, drops other tabs, nothing loads while in
  the background, restored tab shows its picture). `scripts/test.sh -L app.browser`: 4/4 passed.

Core / shell (separate commit, small): `X-Tessera-Prewarm=true` -> `DesktopEntry::prewarm`;
`AppModel::keepsBackgroundProcess(appId)`, `AppModel::startBackgroundApps()` (runs
`Exec --background`, no app id, so nothing is pending or recorded); `shell/main.cpp` starts them
once after `TESSERA_APP_PREWARM_DELAY_MS` (default 8 s; `TESSERA_APP_PREWARM=0` off, the same
variables as branch `apps/fast-launch`) and exempts such apps' pids from `ProcessReaper` (checked
when the window is added and 300 ms later, because clients set app_id after the toplevel).
`core.tst_launch` has `backgroundAppsAreStartedWithoutALaunch` (passed). Seen working in
`e2e.sh`: background start, launch maps the same pid, close does not kill it, second launch
maps it again, the engine exits when the compositor goes away.

Packaging: `packaging/pmos/tessera/APKBUILD` moves `usr/bin/tessera-app-browser-engine` into
`tessera-app-browser`.

## Half done / state of verification

* After the last edits (launcher `--background` no-op, hidden engine quits without socket,
  reaper exemption timing, extra trace events) only `build-we/` was built. **`scripts/build.sh`
  on `build/` and the browser / core tests must be run again**; the full `scripts/test.sh` has
  not passed yet: the one full run (before the fixes, at load 130) had 12 failures, the browser
  ones are fixed, the others looked like load flakes (homescreen.tst_paging,
  keyboard.tst_wordpredictor, kit.tst_kitoverlays, app.files.tst_files, shell.nested_*,
  shell.startup_budget) and need a rerun on a quieter host to be sure none is ours. Check the
  `shell.nested_*` ones first: a nested run with real apps now starts the browser's
  `--background` after 8 s (a no-op with `TESSERA_MOCK=1` in the environment).
* Merge with `apps/fast-launch`: its `tessera_add_app` writes `X-Tessera-Module` unless the app
  uses WebEngineQuick; on hosts without QtWebEngine the browser would be started from the
  prewarmed host and skip the launcher. Add `NO_PREWARM` to the browser's `tessera_add_app`
  call when both are merged. Both touch `shell/main.cpp` near the reaper / prewarm block and
  `desktopentry.{h,cpp}`, `appmodel.{h,cpp}` (additions only).

## Next steps

1. Rebuild `build/`, run `scripts/test.sh` (QT_PLUGIN_PATH=/tmp/aarch64fix-vkb/plugins), fix
   what is ours.
2. Chromium switches with numbers (`performanceChromiumSwitches()` next to
   `mobileChromiumSwitches()`, unit tested): `--enable-gpu-rasterization`,
   `--ignore-gpu-blocklist`, `--renderer-process-limit`; no `--enable-zero-copy`; sandbox
   stays on. Needs a touch scroll / pinch driver first (synthetic touches through
   `QTest::touchEvent` in a trace scenario, or injected by the nested shell).
3. Memory: PSS of the idle engine and of the frozen page; decide whether to drop the frozen
   page after some minutes.
4. README (launcher / engine, staying alive, trace, picture, the first-map analysis), an entry
   in `docs/core-requests/kit-browser.md` and `docs/CORE-CHANGELOG.md` for the core hook,
   `packaging/pmos/README.md` line; delete this file.
5. Final commits with real messages (squash the two WIP commits of the browser).

## Phone-only checks (later)

`TESSERA_BROWSER_TRACE=1` numbers for cold, background-started and kept launches; the engine
survives closing the card and the next launch maps at once; audio stops on close; GPU raster /
compositing on FD619 (`chrome://gpu`) and whether the earlier engine initialisation changes
anything there; typing in the address bar and in pages; memory of the idle engine; touch scroll
and pinch.
