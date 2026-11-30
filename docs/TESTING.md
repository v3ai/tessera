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
| Screenshot smoke | `tools/shot/CMakeLists.txt` | `tessera-shot --backend software --strict` | `shot.*` |
| Compositor end-to-end | `shell/CMakeLists.txt` | `scripts/run-nested.sh --mode offscreen` | `shell.nested_client` |

Environment set for every test (see `cmake/Tessera.cmake`):

```
QT_QPA_PLATFORM=offscreen   TESSERA_MOCK=1   TESSERA_EPHEMERAL=1
TESSERA_FAKE_TIME=2026-06-01T10:30:00       QT_QUICK_CONTROLS_STYLE=Basic
QT_IM_MODULE=qtvirtualkeyboard              QML_IMPORT_PATH=build/qml
```

A test **fails** if its output matches
`QWARN|QCRITICAL|QFATAL|\.qml:[0-9]+|Binding loop|ReferenceError|TypeError`,
i.e. any QML warning counts as a failure even when all asserts pass.

Run a QML test by hand:

```sh
TESSERA_MOCK=1 TESSERA_EPHEMERAL=1 TESSERA_FAKE_TIME=2026-06-01T10:30:00 QT_QPA_PLATFORM=offscreen \
  build/bin/tessera-qmltest -input modules/lockscreen/tests/tst_lockscreen.qml -import build/qml
```

## Screenshots: tessera-shot

`build/bin/tessera-shot` loads `Tessera.Shell/Main` (or one component) in a
window of the device's logical size, applies state, optionally plays a
touch script, waits for animations and writes a PNG.

Backends:

- `xvfb` (default when `Xvfb` exists): private X server, GLX via llvmpipe.
  Real shaders: blur, saturation, masks look like on the device.
- `software`: offscreen QPA with the Qt Quick software renderer. No shader
  effects (Material shows its flat fallback). Used by ctest.
- `native`: whatever `QT_QPA_PLATFORM` says (e.g. your desktop session).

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

Output is 2x by default (786x1702 for the FP4 profile); use `--scale 2.75`
for device-exact pixels.

## Headless compositor proof: run-nested.sh

```sh
scripts/run-nested.sh                         # weston --backend=headless --renderer=gl parent
scripts/run-nested.sh --mode offscreen        # no weston needed
scripts/run-nested.sh --mode xvfb
scripts/run-nested.sh --client "foot" /tmp/foot.png
```

Tessera starts with mock services, launches `tessera-testclient` (a real
Wayland client using wl_shm buffers) on its own socket, configures it to the
app area, and writes `docs/screens/nested-compositing.png`. The client draws
its configured size ("393 x 807"), proving the configure round trip.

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
