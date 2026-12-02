# Testing, screenshots and headless runs

## Commands

```sh
scripts/build.sh                         # cmake + ninja into build/
scripts/test.sh                          # all tests, headless, parallel
scripts/test.sh -L lockscreen            # one module (labels = module names)
scripts/test.sh -R tst_core -V           # one test, verbose
rm -rf build && scripts/build.sh && scripts/test.sh   # clean check before handing in
```

## Test kinds

| Kind | Where | Runner | ctest name |
|------|-------|--------|-----------|
| QML (Qt Quick Test) | `modules/<m>/tests/tst_*.qml`, `shell/tests/tst_*.qml` | `build/bin/tessera-qmltest` | `<m>.tst_x` |
| C++ (QtTest) | `modules/<m>/tests/tst_*.cpp` | own executable in `build/tests/` | `<m>.tst_x` |
| Screenshot smoke | `tools/shot/CMakeLists.txt` | `tessera-shot --backend software --strict` | `shot.shell`, `shot.component`, `shot.script` (asserts swipe-up goes home) |
| GL path (only if `Xvfb` exists) | `tools/shot/CMakeLists.txt` | `tessera-shot --backend xvfb --strict` | `shot.shell_gl`, `shot.cc_gl` (label `gl`) |
| Compositor end-to-end | `shell/CMakeLists.txt` | `scripts/run-nested.sh --mode offscreen` | `shell.nested_client` (1x, 393x807), `shell.nested_client_hidpi` (2.75, 360x740), `shell.nested_maximized`, `shell.nested_fullscreen`, `shell.nested_dialog` (label `compositor`) |
| App <-> shell seams | `apps/tests/seams/` | own executables, private D-Bus daemon, helper processes | `seam.*` (label `seam`), see docs/INTEGRATION.md |
| Contracts | `CMakeLists.txt` | `scripts/check-names.sh`, `scripts/check-shellstate-writes.sh` | `legal.names`, `legal.shellstate_writes` |

Environment set for every test (see `cmake/Tessera.cmake`):

```
QT_QPA_PLATFORM=offscreen   TESSERA_MOCK=1   TESSERA_EPHEMERAL=1
TESSERA_FAKE_TIME=2026-06-01T10:30:00       QT_QUICK_CONTROLS_STYLE=Basic
QT_IM_MODULE=qtvirtualkeyboard              QML_IMPORT_PATH=build/qml
```

A test **fails** if its output matches
`QWARN|QCRITICAL|QFATAL|\.qml:[0-9]+|Binding loop|ReferenceError|TypeError`,
i.e. any QML warning counts as a failure even when all asserts pass. This also
covers the real compositor path (`Compositor.qml` + `Main.qml` under
QWaylandCompositor) through the `shell.nested_*` tests, which in addition fail
on a non-zero exit, a client that never maps, a missing screenshot or a wrong
configure size.

The QML tests also pass on the GL renderer (`test_materialFallsBackInSoftware`
skips itself there):

```sh
xvfb-run -a -s '-screen 0 1280x1024x24 +extension GLX' env QT_QPA_PLATFORM=xcb TESSERA_MOCK=1 \
  TESSERA_EPHEMERAL=1 TESSERA_FAKE_TIME=2026-06-01T10:30:00 QT_QUICK_CONTROLS_STYLE=Basic \
  build/bin/tessera-qmltest -input modules/core/tests/tst_core.qml -import build/qml
```

**Waiting for a change on disk.** `ExternalSettings` writes the files the way another process
would, and the shell notices through `QFileSystemWatcher`. Each test process uses 2-3 inotify
instances; with `scripts/test.sh` running `nproc` tests at once next to a desktop session the
per-user limit (`fs.inotify.max_user_instances`, often 128) runs out, and Qt then falls back to
polling once a second. Wait for such a change with at least `3000 * Session.timeoutScale`, never
1 s (that is one poll interval: it failed about 1 run in 50 under full-suite load).

**A slow frame in the middle of a gesture.** On the phone a frame can take longer than a light
flick lasts; the touch reports made meanwhile arrive together afterwards, each with the time it
was written. QtTest stamps events when it sends them, so a test replays that queue itself with
`TestInput` (a context object of `tessera-qmltest`): `lastPointerTimestamp()` after the press,
`stampNextPointerEvent(ms)` before each later event, and `stall(ms)` to keep the GUI thread busy.
See `deviceStroke()` and `test_lightFlicksSurviveASlowFrame` in
`modules/homescreen/tests/tst_paging.qml`.

Run a QML test by hand:

```sh
TESSERA_MOCK=1 TESSERA_EPHEMERAL=1 TESSERA_FAKE_TIME=2026-06-01T10:30:00 QT_QPA_PLATFORM=offscreen \
  build/bin/tessera-qmltest -input modules/lockscreen/tests/tst_lockscreen.qml -import build/qml
```

## Screenshots: tessera-shot

`build/bin/tessera-shot` loads `Tessera.Shell/Main` (or one component) in a
window of the device's logical size, applies state, optionally plays a
touch script, waits for animations and writes a PNG.

Backends (the chosen one is printed on stderr):

- `auto` (default): `xvfb` if `Xvfb` is installed, else `software`.
  `QT_QPA_PLATFORM` is **ignored** (test.sh exports `offscreen`; phones often
  export `wayland`), so you never get the flat fallback by accident.
- `xvfb`: private X server, GLX via llvmpipe. Real shaders: blur, saturation,
  masks look like on the device. **Not pixel-deterministic**: identical runs
  differ by up to 3/255 in a few hundred pixels.
- `software`: offscreen QPA with the Qt Quick software renderer. No shader
  effects (Material shows its flat fallback). Deterministic. Used by ctest.
- `native`: whatever `QT_QPA_PLATFORM` says (e.g. your desktop session).
  Opt-in only; exits 2 with a hint if that platform has no display.

Golden images / md5 comparisons: use `--backend software`, or compare xvfb
output with a fuzz: `compare -metric AE -fuzz 2% a.png b.png null:` (0 = same).

Examples:

```sh
build/bin/tessera-shot --out /tmp/home.png
build/bin/tessera-shot --dark --state '{"locked":true}' --out /tmp/lock-dark.png
build/bin/tessera-shot --windows browser,notes --out /tmp/app.png
build/bin/tessera-shot --component Tessera.Widgets/ClockWidget --implicit --out /tmp/w.png
build/bin/tessera-shot --set '{"Battery":{"level":0.08,"charging":false}}' --out /tmp/low.png
build/bin/tessera-shot --show-touches --script \
  '[{"drag":{"from":[350,4],"to":[350,300],"ms":250,"release":false}},{"shot":"/tmp/cc-mid.png"}]'
```

Output is 2x by default (786x1702 for the FP4 profile). `--scale 2.75` (the
profile's own scale) gives exactly the panel size, 1080x2340: 393 pt * 2.75 is
1080.75 px, and like on the phone the last 0.75 px column is cut off.

Script steps (`--script`, see `--help`) can also **assert**:

```sh
build/bin/tessera-shot --backend software --strict --windows notes --script '[
  {"drag":{"from":[196,845],"to":[196,500],"ms":200}}, {"wait":100},
  {"expect":{"appVisible":false,"foregroundAppId":""}},
  {"expectWindows":1},
  {"expectSingleton":{"Battery":{"level":0.82}}}]'
```

A failed expect writes `--out` (the state at that moment) and exits **6**.
`{"js": "...", "imports": ["Tessera.Notifications"]}` runs JavaScript, e.g. to
post a notification before a screenshot.

## Headless compositor proof: run-nested.sh

```sh
scripts/run-nested.sh                         # weston --backend=headless --renderer=gl parent
scripts/run-nested.sh --mode offscreen        # no weston needed
scripts/run-nested.sh --mode xvfb
scripts/run-nested.sh --mode offscreen --scale 2.75 --expect-size 360x740   # FP4 density
scripts/run-nested.sh --client "foot" /tmp/foot.png       # absolute paths for --client
scripts/run-nested.sh --client "$PWD/build/bin/tessera-testclient --dialog" \
    --expect-final-focus 'focus window 1 '
```

Tessera starts with mock services, launches `tessera-testclient` (a real
Wayland client using wl_shm buffers; `--maximized`, `--fullscreen`, `--dialog`
exercise those requests) on its own socket, configures it to the app area, and
writes `build/screens/nested-compositing.png` (gitignored). The client draws
its configured size ("393 x 807" at 1x, "360 x 740" at 2.75), proving the
configure round trip. The script exits non-zero if tessera fails, the client
never maps, the screenshot is missing, or an `--expect-*` check fails.

`docs/screens/nested-compositing.png` is a tracked reference image. Only the
architect regenerates it, explicitly:
`scripts/run-nested.sh docs/screens/nested-compositing.png`.
Module branches never commit anything under `docs/screens/`.

## Interactive development

```sh
scripts/run-dev.sh                            # window on your desktop (wayland or xcb)
scripts/run-dev.sh --exec foot --show-touches
```

Keys: F1 power (hold for power sheet), F2 volume down, F3 volume up,
F4 / Super home. Mouse drags emulate touch.

## Debug switches

| Variable | Effect |
|----------|--------|
| `TESSERA_MOCK=1` | mock services/apps (also `--mock`) |
| `TESSERA_EPHEMERAL=1` | never write settings |
| `TESSERA_FAKE_TIME=ISO` | freeze `Clock` |
| `TESSERA_DEVICE=name|file.json` | device profile (also `--device`) |
| `TESSERA_DISABLE_SLOTS=a,b` | do not load those shell slots |
| `TESSERA_SHOW_TOUCHES=1` | draw touch points (also `--show-touches`) |
| `TESSERA_APPLICATIONS_DIRS=a:b` | scan only these .desktop dirs (disables mock apps) |
| `TESSERA_ICON_THEME=name` | preferred icon theme |
| `TESSERA_DEV_KEYS=1` | F1-F4 hardware key emulation on any platform |
| `TESSERA_SOCKET=name` | Wayland socket name (also `--socket`) |
| `QT_LOGGING_RULES=tessera.keys.debug=true` | log raw key events |
