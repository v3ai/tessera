# Tessera apps

Apps are **separate Wayland client processes** (QML + optional C++) that the shell launches
from `.desktop` files. They are not shell modules: they never link the compositor core
(`Tessera.Core`), never import `Tessera.*` shell modules, and talk to the shell only through
Wayland, the freedesktop `.desktop` entry, and the shared settings file Kit reads
(light/dark, reduce motion).

```
apps/
  CMakeLists.txt        discovers apps/*/CMakeLists.txt (everything except kit/)
  cmake/                tessera_add_app(), the .desktop and main() templates
  kit/                  Tessera.Kit: the QML component toolkit + the app runner (README inside)
  _template/            copy me (apps/tools/new-app.sh does it for you)
  kitgallery/           every Kit component, live; screenshots in kitgallery/screens
  tools/                app-shot.sh, app-perf.sh (frame cost / startup, apps/kit/perf/README.md), new-app.sh, run-nested-app.sh,
                        launch-bench.py (launch latency in the nested shell: exec vs the prewarmed host)
  tests/                tst_discovery.cpp: built .desktop files show up in the shell's AppModel
  <name>/               one app each
```

Rules for agents building apps: **[APPS-AGENTS.md](APPS-AGENTS.md)** (binding).

## Quick start

```sh
apps/tools/new-app.sh notes "Notes" "Office;Utility;"   # creates apps/notes from the template
scripts/build.sh                                         # cmake re-globs apps/*/CMakeLists.txt
build/bin/tessera-app-notes                              # runs on your desktop (window 393x807)
apps/tools/app-shot.sh notes apps/notes/screens/home.png # headless screenshot, then Read the PNG
scripts/test.sh -L app.notes                             # your tests
```

## What an app looks like

```
apps/notes/
  CMakeLists.txt     one tessera_add_app(NAME notes TITLE ... DESKTOP_ID org.tessera.Notes ...) call
  assets/icon.svg    an icon you drew (required; "original work" in the commit body)
  qml/Main.qml       root: AppWindow { NavigationStack { ... } }  (required)
  qml/*.qml          pages and components (file name = type name; flat or nested folders)
  src/*.cpp *.h      optional C++ (QML_ELEMENT types) compiled into the app library
  tests/tst_*.qml    Qt Quick Test, ctest app.notes.tst_x
  tests/tst_*.cpp    QtTest, linked against the app library
  screens/*.png      screenshots made with app-shot.sh
  README.md          what the app does, its data, tests, TODOs
```

`tessera_add_app` (see the header of `cmake/TesseraApp.cmake` for every option) produces:

| Output | Where |
|--------|-------|
| QML module `TesseraApp.<Name>` (lib `tessera_app_<name>`) | `build/qml/TesseraApp/<Name>/`; tests `import TesseraApp.<Name>` |
| executable `tessera-app-<name>` | `build/bin/` |
| `<DESKTOP_ID>.desktop` with Categories, Keywords, StartupWMClass = app id | `build/share/applications/` (Exec = build binary) |
| installed `.desktop`, SVG icon, binary, libs | `share/applications`, `share/icons/hicolor/scalable/apps`, `bin`, `lib/tessera` |
| ctest `app.<name>.shot` | starts the real executable headless, renders a frame, fails on any QML warning |
| ctest `app.<name>.tst_*` | your QML / C++ tests |

The Wayland `app_id` is `DESKTOP_ID` (the runner calls `setDesktopFileName`), which is how
the shell maps a window back to its `.desktop` entry and icon.

## How the shell finds apps

`AppModel` (core) scans the XDG application directories for `.desktop` files, filters
`NoDisplay`/`Hidden`/`OnlyShowIn`, and launches the `Exec` line with `WAYLAND_DISPLAY` set to
the compositor socket. Installed apps are found through the normal XDG data dirs. During
development point it at the build tree:

```sh
TESSERA_APPLICATIONS_DIRS=$PWD/build/share/applications scripts/run-dev.sh   # real apps, no mock list
```

**Fast start.** Under the shell an app is normally not exec'd: the shell keeps one idle
`tessera-apphost` that has Qt and the Kit loaded and turns it into the app (about a third of
the time to the first frame). Your app needs nothing for that, but must not rely on code that
runs before `QGuiApplication` exists, and must take its own executable path from
`qApp->property("tesseraAppExecutable")` rather than `applicationFilePath()`. Details, the
`NO_PREWARM` opt-out and `SUSPEND_IN_BACKGROUND` (let the shell stop the app while it is out of
sight): [kit/runner/README.md](kit/runner/README.md) and the header of `cmake/TesseraApp.cmake`.

Setting `TESSERA_APPLICATIONS_DIRS` turns the mock app list off. ctest `apps.discovery` checks that
every built `.desktop` is listed by `AppModel`, has an executable `Exec`, an SVG icon and Categories.

## See your UI

* **Screenshot, headless** (software renderer, no display needed):
  `apps/tools/app-shot.sh <app> out.png [--dark] [--gl] [--script '[...]']`. `--gl` uses a private
  Xvfb with real OpenGL (blurred backdrops of ContextMenu). Scripts drive taps, drags, long presses,
  scrolling, typing and calls into QML (`call` on an `objectName`), and can `expect` properties
  (exit status 6 on mismatch). The PNG is 2x (786x1614 for the 393x807 phone app area).
* **Environment mode**: any app binary honours `TESSERA_APP_SHOT=out.png` (plus `_SCRIPT`,
  `_SIZE`, `_SCALE`, `_DELAY`, `TESSERA_KIT_DARK=1`); the script is a convenience wrapper.
* **Inside the compositor**: `apps/tools/run-nested-app.sh <app> [out.png]` runs tessera nested
  (offscreen QPA, no display) with the build tree's `.desktop` files, starts the app from its
  `Exec`, fails unless the window maps with the right `app_id`, and screenshots the whole shell.
  ctest `apps.nested_kitgallery` does this for the gallery.
* **On the desktop**: `build/bin/tessera-app-<name>` opens a normal window. Dark mode follows
  `~/.config/tessera/shell.conf` (`darkMode=true`); force it with `TESSERA_KIT_DARK=1`.

## Geometry the compositor gives apps

393 x 807 pt (FP4: 360 x 740 surface units at scale 3): the area **below the status bar**,
running **under the home indicator** (21 pt at the bottom). Keep tappable content out of the bottom
21 pt (`KitTheme.safeBottom`; scrolling lists, `TabBar` and `Sheet` already do). The on-screen
keyboard shrinks the window instead of covering it. See ARCHITECTURE.md ("App windows").

## Tests that run for apps

`scripts/test.sh -L app` runs all app tests, `-L kit` the toolkit, `-L apps` discovery and the
nested proof. Every app test fails on any QML warning (binding loop, TypeError, ...).
