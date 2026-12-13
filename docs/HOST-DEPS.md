# Host dependencies (development machine)

Tessera builds against the distribution's Qt 6 (developed with Qt 6.10.2 on
Ubuntu 26.04; minimum Qt 6.8). Nothing is vendored or downloaded at build time.

Vera itself runs on Ubuntu 26.04 and its packages are built there (`packaging/deb/`,
docs/OS-BASE.md), so the development machine and the target use the same packages. The
build dependencies of the package (`packaging/deb/tessera/debian/control`) and the packages
the CI job installs (`.github/workflows/ci.yml`) are this list plus the extras below; keep the
three in step when a module gains a Qt component or QML import.

## Required to build

| Package (Debian/Ubuntu) | Why |
|-------------------------|-----|
| `cmake`, `ninja-build`, `g++` (>= 13) | build |
| `qt6-base-dev`, `qt6-declarative-dev` | Core, Gui, Qml, Quick, QuickTest, DBus |
| `qt6-wayland-dev`, `qt6-wayland` | QtWaylandCompositor, wayland QPA for nested runs |
| `qt6-svg-dev`, `qt6-svg-plugins` | SVG icons (the plugin is the image format; without it every icon warns and tests fail) |
| `qt6-shadertools-dev` | ShaderTools (blur / material shaders) |
| `qt6-multimedia-dev`, `qml6-module-qtmultimedia` | camera, music, sounds |
| `qt6-sensors-dev`, `qml6-module-qtsensors` | rotation, parallax, light / proximity |
| `libqt6sql6-sqlite` | Qt SQL driver (messages, contacts) |
| `libwayland-dev`, `libxkbcommon-dev`, `wayland-protocols` | wayland-client / wayland-server for the compositor and keyboard client |
| `libpam0g-dev` | passcode via PAM (optional: without it the passcode reports "unavailable") |
| `dbus` | `dbus-daemon` for the D-Bus seam tests (they skip without it) |
| `locales` (en_US.UTF-8) | Qt warns under the C locale; the date picker tests expect en_US order |
| `libkf6modemmanagerqt-dev`, `libkf6networkmanagerqt-dev`, `libkf6bluezqt-dev` | optional: real modem, network and Bluetooth backends (without them those features report unavailable; `seam.calls` is only built with ModemManagerQt) |
| `libzxing-dev` | optional: the camera reads eSIM QR codes (without it `app.camera.tst_codescanner` skips those parts) |
| `python3` | device census / profile checks (ctest `devices.*`) |
| `qt6-virtualkeyboard-dev`, `qml6-module-qtquick-virtualkeyboard` | on-screen keyboard |
| `qml6-module-qtquick`, `-qtquick-window`, `-qtquick-layouts`, `-qtquick-templates`, `-qtquick-effects`, `-qtquick-shapes`, `-qtquick-controls`, `-qttest`, `-qtcore`, `-qtqml`, `-qtqml-models`, `-qtqml-workerscript`, `-qtwayland-compositor` (all `qml6-module-*`) | QML runtime modules used by the shell and tests |

## Needed only for the packages

| Package | Why |
|---------|-----|
| `qt6-webengine-dev`, `qml6-module-qtwebengine` | the Browser app (`TESSERA_BROWSER_WEBENGINE=ON`) |
| `libcamera-dev`, `libopencv-dev` | `tessera-faced`, the face unlock engine (built only when both are found) |
| `qt6-base-dev` private ABI | not needed: no Qt private headers are used |

## Required for the full experience / tests

| Package | Why | Status on the dev box |
|---------|-----|------------------------|
| `fonts-inter` | Theme font (Inter). Without it Qt falls back to the default sans and screenshots differ | **installed for this project** with `sudo apt-get install -y fonts-inter` |
| `xvfb` (`Xvfb`, `xvfb-run`) | `tessera-shot` default backend (real GL via llvmpipe -> blur visible); `scripts/run-nested.sh --mode xvfb` | was already present |
| `weston` | `scripts/run-nested.sh` default mode (`weston --backend=headless --renderer=gl`) | was already present |
| `libgl1-mesa-dri` | llvmpipe for Xvfb/weston GL | was already present |
| `adwaita-icon-theme` (breeze also supported) | freedesktop icons used by status bar and mock app tiles | was already present |
| `ccache` | `scripts/build.sh` uses it automatically (`CCACHE_BASEDIR`=worktree root, so all worktrees share one cache); `TESSERA_CCACHE=0` disables | was already present |

Tests themselves need none of the optional packages: they run on the
offscreen platform with the software renderer (`ctest` labels `shot` use
`--backend software`). Exception: `shot.shell_gl` / `shot.cc_gl` (label `gl`)
exercise the GL path through Xvfb and are only registered when `Xvfb` is found
at configure time. Without Inter the font-family test still passes (it
expects the fallback) but screenshots will not match the reference look.

## Notes

- `libxcb-cursor0` is needed only to run on the xcb platform plugin
  (`scripts/run-dev.sh` under X11).
- No Qt private headers are required (Qt6::GuiPrivate is not used).
- The `qml` runtime tool is not required; `tessera-qmltest` and `tessera-shot`
  replace it.
