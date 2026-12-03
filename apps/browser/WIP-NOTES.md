# Browser: faster start, work in progress (paused)

Branch `browser/fast`, from `main` 384b39d. Delete this file when the work is finished; the
lasting parts belong in `README.md`.

## Measurement setup (dev host, no phone)

* The host has no QtWebEngine and must not get one system wide (other worktrees build with
  `TESSERA_BROWSER_WEBENGINE=AUTO`, and Files detects QtPdf). The Ubuntu 6.10.2 packages are
  unpacked privately in `~/.local/var/browser-we/root` (debs in `../debs`). Build with it:
  `W=~/.local/var/browser-we/root/usr; BUILD=build-we scripts/build.sh -DCMAKE_PREFIX_PATH=$W
  -DQT_ADDITIONAL_PACKAGES_PREFIX_PATH=$W -DTESSERA_BROWSER_WEBENGINE=ON`. `build/` is the normal
  build without the engine.
* Scratch tools, not in the repo, in `~/.local/var/browser-we/tools`: `env.sh` (runtime
  environment for the private engine), `run1.sh` (one traced start under Xvfb + llvmpipe),
  `bench.py` (cold = fresh profile / warm medians, `--throttle` = 2 CPUs at 50 % quota through
  `systemd-run --user --scope`), `scenario.sh` (prewarm, launch, close, relaunch, quit),
  `genpage.py` (the heavy test page in `../pages/heavy`: 160 cards, 40 JPEGs, sticky blurred
  header, fixed bar, 4000 script functions). Its `pss()` helper is broken (prints 1): fix or use
  `smaps_rollup` by pid.
* New in the app: `TESSERA_BROWSER_TRACE=1` prints `browser-trace: <ms since exec> <event>`:
  engine-init, app, view-created, first-frame, load-started, load-finished, first-paint,
  first-contentful-paint (read from the page), activated, frame-after-activate, and
  `frames n= fps= p50= p95= max= over20= over34=` after every burst of frames.

## Numbers so far (heavy local page, medians of 3, ms since exec; the host was under load
## average 20-36 from other builds, so +-30 %)

| Run | engine-init | app | view | first frame | load finished | first contentful paint |
|-----|-------------|-----|------|-------------|---------------|------------------------|
| host, fresh profile | 40 | 154 | 285 | 449 | 560 | 586 |
| host, warm profile | 80 | 304 | 556 | 732 | 936 | 965 |
| throttled, fresh profile | 170 | 578 | 1180 | 1860 | 2597 | 2869 |
| throttled, warm profile | 90 | 313 | 694 | 912 | 1505 | 1684 |

(warm slower than cold on the host is load noise.) The throttled profile is still kinder than
the FP4; expect 3-5 s there for a cold start. Start-up is CPU bound across the whole chain
(dynamic linking + QGuiApplication ~0.5 s throttled, QML + Chromium start ~0.6 s, first frame
~0.7 s, page ~1 s), so no single Chromium switch can make it "instant".

With the new launcher + engine that stays alive (one run, unthrottled host):

* launcher run time: 17-22 ms (it waits for the engine's "ok").
* prewarmed with `--background`, first launch with a URL: activated -> first frame 650-700 ms,
  first contentful paint ~1.1 s after the launch. The first map of the window still pays for
  the scene graph / GL start and the new tab's view. Not yet looked into (ideas below).
* window closed and launched again (engine kept, page frozen): activated -> frame **8 ms**, the
  page is there as it was. One launcher call took 278 ms that time (answer was late: check
  whether the GUI thread was busy resting the tabs, or just load).
* scroll frames (Qt frames while the bar animated, llvmpipe): 59-63 fps, p50 16 ms, p95 25 ms.
  Not a touch scroll measurement yet.
* Memory: not measured properly yet (the RSS sums double count; PSS helper broken).

## Found

* **Engine initialised late.** The generated `main()` uses nothing from the app library, so with
  `--as-needed` (default on Ubuntu and Alpine) the executable did not link it; it was loaded
  with the QML module, after `QGuiApplication`. `QtWebEngineQuick::initialize()` then ran late
  (Qt prints "called with QCoreApplication object already created") and the shared GL context /
  `AA_ShareOpenGLContexts` setup happened after the application object. Fixed with
  `LINKER:--no-as-needed` on the engine executable. Effect on the phone's GPU path unknown:
  check there.
* The shell needs no change for launches: `AppModel.launch` runs `Exec` when no window exists
  and finds windows by app id, and Kit asks the shell for the safe area over D-Bus when
  `TESSERA_SAFE_AREA` is not in the environment.

## Decision so far

Stay on QtWebEngine and make launch a window map: it is the only engine that takes our own Kit
chrome in QML, is in Alpine/postmarketOS, and already has the features (tabs, private profile,
downloads, text input). A kept-alive engine opens in one frame, which no other engine's cold
start can match. WebKitGTK (Epiphany) / WPE (Cog) were not measured: Cog is not packaged on
this host, WebKitGTK would need GTK 4 unpacked privately; both would mean a separate non-Kit
UI. If numbers are wanted, unpack `libwebkitgtk-6.0-4` + deps like the Qt debs and time its
MiniBrowser. Saving real pages with wget was refused by the sandbox; the synthetic page is used.

## Done (compiles in `build-we`, tried by hand with `scenario.sh`)

* `launcher/launcher.cpp`: `tessera-app-browser` is now a libc-only launcher. It sends
  `show` / `open <address>` / `ping` (for `--background`) / `close` / `quit` to
  `$XDG_RUNTIME_DIR/tessera-browser.sock` (`TESSERA_BROWSER_SOCKET` overrides) and exits, or
  `execv`s `tessera-app-browser-engine` (the old executable, renamed through `OUTPUT_NAME`).
  Mock mode, `TESSERA_APP_SHOT` and `TESSERA_BROWSER_KEEPALIVE=0` always exec the engine.
* `BrowserEnv`: the socket server (`QLocalServer`, Qt Network added), `startHidden`
  (`--background`), `keepAlive`, `activateRequested`, `closeRequested`, `parseControl()`,
  `setQuitOnLastWindowClosed(false)` while keeping alive; last page picture
  (`saveSnapshot(item, url)`, `clearSnapshot()`, `snapshotUrl`, `snapshotSource`, stored in
  `$XDG_CACHE_HOME/tessera/browser/last-page.{jpg,json}`); the trace.
* `Main.qml`: hidden start, `onClosing` -> `BrowserRoot.enterBackground()`, show on activation.
* `BrowserRoot`: `inBackground`, `enterBackground()` (picture of the current page, private tabs
  closed, tabs saved, pages rested), `leaveBackground()`; tabs are not `current` / visible in
  the background, so a restored tab loads only when the window first shows (no network use
  while prewarmed).
* `BrowserTab`: `rest(keep)`, the `lastPagePicture` image over a restored tab until its load
  finishes (8 s cap). `WebPane.rest()`: current page `Frozen`, others `Discarded`.
* `CMakeLists.txt`: launcher target, engine output name, `--no-as-needed`, Qt Network,
  `X-Tessera-Prewarm=true` appended to the desktop files.

## Half done / not done

* **Not run:** `scripts/build.sh` on `build/` after these changes and `scripts/test.sh`. Expect
  work: `PageView.qml` has no `rest()` (guarded, fine), tests that start
  `build/bin/tessera-app-browser` now go through the launcher, the APKBUILD `_move_app` does not
  move `usr/bin/tessera-app-browser-engine` into the browser subpackage yet
  (`packaging/pmos/tessera/APKBUILD`), `apps/cmake/tests/check_desktop.cmake` may dislike the
  extra desktop key.
* `launcher.cpp`: `--close` / `--quit` are handled only when not in mock mode; move the check
  before `direct`.
* Nothing starts `--background` yet. Plan: a small generic shell change (documented in
  `docs/core-requests/kit-browser.md`): `DesktopEntry.prewarm` from `X-Tessera-Prewarm`,
  `AppModel.prewarmApps()` running `Exec --background` with `environmentFor(appId)` and no
  pending-launch state, called from `shell/Main.qml` a few seconds after `bootSlotsLoaded`.
  Another agent works on app launching in core: keep it to those ~40 lines or hand it over as
  a core request.
* Chromium switches not tuned yet. Candidates to measure, then check on the phone:
  `--enable-gpu-rasterization`, `--ignore-gpu-blocklist`, `--renderer-process-limit=4`,
  no `--enable-zero-copy` (needs native buffers QtWebEngine does not have here). Do not disable
  the sandbox. `performanceChromiumSwitches()` next to `mobileChromiumSwitches()`, unit tested
  like the others.
* The prewarmed first launch (650 ms to the first frame on the host): find what it is (scene
  graph start on first expose, the new view, late answer) and whether a spare
  renderer / first-map preparation while hidden helps.
* Touch scroll / pinch measurement: a trace scenario driver (synthetic touch through
  `QTest::touchEvent`, frame bursts labelled) is planned, not written.
* Tests to write: `parseControl`, socket round trip and the launcher (fake server, exec
  fallback through `TESSERA_BROWSER_ENGINE`), `saveSnapshot` / `clearSnapshot`,
  `enterBackground()` in `tst_browser.qml` (private tabs closed, tabs not current,
  `leaveBackground()` restores). Make `tst_browser` / `tst_browsercore` independent of
  `~/Downloads` (they fail on this host for that reason).
* README: launcher / engine, keep alive, trace, picture; remove this file.
* Memory after close: one frozen renderer is kept. Measure PSS; consider dropping it after some
  minutes in the background.

## Phone-only checks (later)

Cold and prewarmed start with `TESSERA_BROWSER_TRACE=1`; that the engine survives closing the
card in the switcher and the next launch maps at once; frozen page resumes (and audio stops on
close); GPU raster / compositing actually on FD619 (`chrome://gpu`); typing in the address bar
and in pages; memory of the idle engine; touch scroll and pinch frame pacing.
