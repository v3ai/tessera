# Tessera architecture

Tessera is a phone shell for Ubuntu on phones: one process that is both the Wayland
compositor and the whole system UI (home screen, lock screen, status bar,
control center, notifications, keyboard, ...). Look and feel are inspired by
the big commercial phone UIs; every pixel, icon, sound and line of code here is
our own (see "Legal" in AGENTS.md).

Target devices: Linux phones (mainline kernel). The design canvas is 393x851 logical points
(the `reference` profile: 1080x2340 at 2.75x, the Fairphone 4's panel); other phones get their own profile
or an auto-derived one, see "Devices" below.

## Layers

```
 ┌──────────────────────────────────────────────────────────────────────┐
 │ shell/            tessera executable, Compositor.qml, Main.qml        │  composition only
 ├──────────────────────────────────────────────────────────────────────┤
 │ modules/<name>/   Tessera.<Name> QML modules (UI features)            │  one owner each
 │                   homescreen lockscreen statusbar controlcenter ...   │
 ├──────────────────────────────────────────────────────────────────────┤
 │ modules/services/ Tessera.Services: Battery Network Audio ... facades │  mock | real backend
 ├──────────────────────────────────────────────────────────────────────┤
 │ modules/core/     Tessera.Core: Theme Motion ShellState AppModel       │  owned by the architect
 │                   AppWindowModel Haptics HardwareKeys EdgeSwipeArea   │
 │                   Material SpringValue ShellSlot Registry ...         │
 ├──────────────────────────────────────────────────────────────────────┤
 │ Qt 6 (Quick, WaylandCompositor, VirtualKeyboard, DBus), freedesktop   │
 └──────────────────────────────────────────────────────────────────────┘
```

Dependencies point downwards only. A module may import `Tessera.Core` and
`Tessera.Services`; importing another feature module is allowed only where the
module's CMake lists it in `DEPENDS` (today: homescreen -> applibrary, widgets;
lockscreen -> wallpaper, notifications). A `DEPENDS Tessera.X` also links X's
C++ library. The allowed DAG is in AGENTS.md ("Module dependencies"). Never
import `Tessera.Shell`.

## Process model

```
 tessera (one process, one GUI thread + Qt render thread)
   ├─ QWaylandCompositor  socket: wayland-N (device) / tessera-N (nested)
   │    xdg-shell, xdg-decoration (server side, we draw none), text-input v2/v3,
   │    qt-text-input-method, idle-inhibit, viewporter, wl_shm + EGL buffers
   ├─ Main.qml            all shell UI, in z-ordered slots
   ├─ Qt Virtual Keyboard  in-process; serves shell fields and clients via text-input
   └─ D-Bus clients       UPower, NetworkManager, BlueZ, MPRIS, feedbackd, logind ...
 apps: separate processes launched by AppModel.launch() with
       WAYLAND_DISPLAY=<our socket>, QT_QPA_PLATFORM=wayland, GDK_BACKEND=wayland, ...
 tessera-apphost: one idle, prewarmed process that becomes the next first-party app
```

### App lifecycle

- **Start.** `AppModel` execs the `.desktop` Exec line, or, for a first-party Kit app, hands
  the launch to the idle `tessera-apphost` (`AppPrewarmer`): a process that has Qt, the Kit, the
  fonts and the GL driver loaded already and becomes the app in place (same pid; own
  process, environment and identity as after an exec; exec is the fallback for everything
  that does not fit). See `apps/kit/runner/README.md`.
- **While starting** the app switcher zooms a splash out of the icon: the picture of the app's
  first screen from its last cold start (`LaunchSnapshots`), or the window colour and icon; the
  first real frame fades in over it.
- **In the background** an app keeps its process as long as it has a card in the switcher, so
  going back is a window activation. Hidden windows get no frame callbacks (`FrameThrottle`);
  apps that opted in are stopped after 30 s out of sight and continued when needed
  (`AppSuspender`).
- **End.** Swiping the card away closes the window and `ProcessReaper` ends a process without
  windows. When memory is short `AppSuspender` closes the least recently used background app
  and gives up the idle host.

Platform plugins:

| Where             | QPA                 | Notes |
|-------------------|---------------------|-------|
| Device            | `eglfs` + `eglfs_kms`, libinput | `QT_SCALE_FACTOR` from the device profile (FP4: 2.75), cursor hidden |
| Desktop dev       | `wayland` or `xcb`  | `scripts/run-dev.sh`, F1-F4 emulate hardware keys |
| Headless proof    | `wayland` in `weston --backend=headless` or `offscreen` | `scripts/run-nested.sh` |
| Tests             | `offscreen` (software Quick renderer) | `tessera-qmltest`, no compositor |
| Screenshots       | private Xvfb + GLX (llvmpipe) or offscreen | `tessera-shot` |

Clients render at integer scale `ceil(dpr)` (FP4: 3) and are downscaled to 2.75.
QWaylandQuickItem draws one surface unit as `output.scaleFactor / dpr` points
(FP4: 3/2.75), so `AppWindowModel` configures clients in surface units:
`points / surfaceScale` (393x807 pt -> 360x740, full screen 393x851 pt -> 360x780).
Their 1080 px buffers then map 1:1 to panel pixels. `WaylandOutput.availableGeometry` is the app area in
output pixels, so Qt's built-in maximize answer matches our size.

### App windows

- **Geometry (decided):** every app window rests in a full-screen frame; what
  differs is where the client starts (foundations spec 2.3).
  - **Kit apps** (desktop entry `X-Tessera-App=true`, `AppModel.isEdgeToEdge`)
    are configured to the whole screen (393x851 pt) and draw edge to edge: the
    status bar and the home indicator float over them. They keep content out of
    those regions with the safe-area insets the shell hands them
    (`AppWindowModel.safeArea`): `TESSERA_SAFE_AREA="top,right,bottom,left"`
    (client units) in their launch environment, live updates as the D-Bus signal
    `org.tessera.Shell1.SafeAreaChanged` on `/org/tessera/Shell1`, and the method
    `SafeArea(appId)` for a Kit app the shell did not start (`shell/src/appbus.h`).
    Kit turns them into `KitSettings.safeArea` and the inherited `KitSafeArea`
    attached property its chrome reads.
  - **Every other client** (GTK/Qt desktop apps, AppImages, X11) has no way to
    learn a safe area over xdg-shell, so it keeps the app area below the status
    bar (`Theme.appArea`, 393x807 pt) and extends under the home indicator. The
    shell fills the strip above it with the colour of the client's top edge
    (`EdgeColorSampler`: per-channel median of the top 4 surface units, at most
    every 500 ms, after commits; `Theme.background` before the first sample), so
    its header bar continues under the clock instead of a black band.
  - A client that asks for **fullscreen** (video, games, browsers) gets the
    whole screen; the status bar and home indicator hide
    (`ShellState.appFullscreen`), the home gesture still works. Maximize requests
    keep the size above.
  - Switcher cards, the launch/close zoom and the home gesture scale that frame,
    so a card shows the strip (or the Kit app's own top) like the app at rest.
- **Status bar style:** over an app at rest the status bar takes
  `AppWindowModel.activeBarStyle`: Kit apps report theirs
  (`org.tessera.Shell1.SetStatusBarStyle("dark" | "light")`, by the caller's pid;
  `AppWindow.statusBarStyle`, automatic = follows the appearance), other clients
  get the luminance of their sampled top colour. Shell surfaces over the app
  (Notification Center, Control Center, search, switcher) sample as before.
- **Dialogs:** a toplevel with an xdg parent is a child window: drawn centred
  over its app with a dim, not a switcher card, focused while open; closing it
  returns to the parent. Closing an app window falls back to another window of
  the same app, then home.
- **Focus:** the focused window gets the seat keyboard focus and Qt/text-input
  focus (`ShellSurfaceItem.takeFocus()`, needed for the on-screen keyboard)
  only while unlocked and search is closed; locking, going home or opening
  search moves focus off app surfaces. A window that maps while locked is
  queued and shown on unlock.
- **Keyboard:** while the on-screen keyboard serves an app, the app is
  reconfigured `keyboardHeight` shorter (measured from the bottom of its frame:
  the screen bottom), so focused fields stay visible; Kit apps get a bottom
  inset of 0 meanwhile (the keyboard replaces the home indicator area).
- **Close:** `AppWindowModel.close()` sends xdg close; a client that still has
  the window after 3 s and shows no dialog gets SIGTERM, then SIGKILL.

## The module contract

A module is a directory `modules/<name>/` containing:

```
modules/<name>/
  CMakeLists.txt     tessera_module(<name> URI Tessera.<Name> [DEPENDS ...] [SINGLETONS ...])
                     tessera_register_tests(<name>)
  README.md          owner scope, public QML API, ShellState R/W, acceptance, TODO
  qml/*.qml qml/*.js public components (file name = type name) and private helpers
  src/*.cpp *.h      optional C++ (QML_ELEMENT types), compiled into libtessera_<name>
  assets/**          optional; bundled as qrc:/qt/qml/Tessera/<Name>/assets/...
  tests/tst_*.qml    Qt Quick Test cases  -> ctest "<name>.tst_x", label <name>
  tests/tst_*.cpp    QtTest executables   -> ctest "<name>.tst_x", label <name>
  screens/*.png      reference screenshots made with tessera-shot
```

The root `CMakeLists.txt` globs `modules/*/CMakeLists.txt`; adding a directory
is all it takes to add a module. `cmake/Tessera.cmake` does the rest: a shared
backing library, a QML plugin in `build/qml/Tessera/<Name>/`, install rules,
and test registration with the headless environment.

### How to add a module

1. `mkdir -p modules/foo/{qml,tests,screens}`
2. `modules/foo/CMakeLists.txt`:
   ```cmake
   tessera_module(foo URI Tessera.Foo)
   tessera_register_tests(foo)
   ```
3. `modules/foo/qml/Foo.qml`, a test `modules/foo/tests/tst_foo.qml`, a README.
4. Ask the architect (docs/core-requests/foo.md) to add a slot to
   `shell/Main.qml` and `Tessera.Foo` to the shell's `DEPENDS`.

## Core (Tessera.Core)

| Type | Kind | Purpose |
|------|------|---------|
| `Theme` | QML singleton | device geometry (screen, safeArea, cutout, appArea, corner radius), Inter font + text styles, light/dark colors, materials (blur/saturation/tint), radii, spacing, icon sizes, grid, edge sizes |
| `Motion` | QML singleton | spring presets {response, dampingFraction}, durations (reduceMotion aware), `project/rubberBand/clamp/mix/map/qtSpring` |
| `SpringValue` | C++ | real damped spring driven by the animation clock; `snapTo` while dragging, `animateTo(target, velocity)` on release |
| `SpringBehavior` | QML | `Behavior` animation with a spring preset |
| `ShellState` | C++ singleton | the shared UI state bus (see below) |
| `Session` | C++ singleton | mock/ephemeral flags, socket, device profile, disabled slots, fake time, config/data dirs |
| `DeviceCapabilities` | C++ singleton | GPU class, RAM, big cores, camera/modem/haptics/sensors/cutout, performance tier (docs/DEVICE.md) |
| `AppModel` | C++ singleton model | installed apps from .desktop files (XDG dirs, localized, filtered), icons, search, `launch(appId)`; 22 mock apps under TESSERA_MOCK |
| `AppWindowModel` | C++ singleton model | client toplevels in MRU order, active window, `activate/minimize/close`, configures clients to `windowSize` |
| `AppSurfaceView` | QML | draws one AppWindowModel row (real surface or mock placeholder) |
| `Haptics` | C++ singleton | `selection()`, `impact(style)`, `notification(type)` via feedbackd; records events in mock |
| `HardwareKeys` | C++ singleton | power short/long press, volume, home; F1-F4 dev keys |
| `EdgeSwipeArea` | QML | edge gesture recognizer with progress/velocity and arbitration |
| `Material` | QML | frosted-glass background (blur + saturation + tint of `Backdrops.underlay`), software fallback |
| `Backdrops` | QML singleton | `underlay` (wallpaper + home + apps) and `wallpaper` items for Materials |
| `ShellSlot` | QML | a z-ordered Loader in Main.qml, registered as `slot.<name>` |
| `Registry` | C++ singleton | name -> QObject lookup (slots, services) for loose coupling and tests |
| `Icon`, `AppIcon`, `ShellText`, `Placeholder`, `TouchVisualizer` | QML | building blocks |
| `Clock` | QML singleton | `now`, `time`, `longDate`, `shortDate`; frozen by TESSERA_FAKE_TIME |
| `image://tessera/icon/<name>?color=` | image provider | freedesktop icon lookup with symbolic recoloring |
| `image://tessera/appicon/<appId>?...` | image provider | rounded-square app tiles (continuous corners) from any icon |

Core is owned by the architect. Modules request changes in
`docs/core-requests/<module>.md`; never edit core from a module branch.

## Devices: profiles, capabilities, tiers

One codebase, many phones; differences are data and probes, never device checks in code
(docs/DEVICE.md has the details and the profile schema).

- **Profile** (`Session.device`): screen geometry and physical facts (scale, cutout, corners, volume
  keys). Chosen by `TESSERA_DEVICE`, `/etc/tessera/device`, a postmarketOS device codename (`deviceinfo`, when a phone has one), or the device-tree
  `compatible` strings; a profile may be partial (the rest is derived from the panel), and a phone without
  one runs on the derived "auto" profile. Tests and mock runs use `reference`.
- **Capabilities** (`DeviceCapabilities`): what the phone has, probed at startup (cheap sysfs/procfs reads
  synchronously; camera and sensors on a worker thread; ModemManager over D-Bus) and overridable by the
  profile and `TESSERA_FAKE_CAPS`. Features whose hardware is missing hide or explain themselves. Apps get
  the result as `TESSERA_TIER` / `TESSERA_CAPS` (Kit: `KitDevice`).
- **Tier** (`full | lite | minimal`, from GPU class and RAM, or the profile): sets the *defaults* of
  existing settings (blur/transparency, reduce motion, parallax, app prewarming, face engine prewarm, wake
  word) through `SettingsStore::setDefaults` / `ShellState::setTierDefaults`; a user's choice always wins.
  Table: `modules/core/assets/tiers.json`.
- **Guards**: ctest `legal.device_literals` (no phone/SoC/GPU names or panel numbers in logic) and
  `shell.profile_*` (the shell at other screen sizes, nothing off-screen, no QML warnings).

## ShellState

One C++ singleton, the only shared mutable UI state. Every property has a
fixed set of writer modules; everyone may read. The source of truth is the
`Writes:` line of each module README; this table and the `W:` comments in
`shellstate.h` mirror it, and ctest `legal.shellstate_writes` enforces it.

| Property | Writer | Meaning |
|----------|--------|---------|
| `locked`, `lockProgress` | lockscreen, power | lock state, unlock drag 0..1 |
| `screenOn` | power | display on |
| `powerMenuOpen` | power | power-off sheet |
| `ccOpen`, `ccProgress` | controlcenter | control center |
| `ncOpen`, `ncProgress` | notifications | notification center |
| `switcherOpen`, `switcherProgress` | appswitcher | app switcher |
| `searchOpen`, `searchProgress` | homescreen opens, search closes | search overlay |
| `editMode`, `homePage`, `folderOpen`, `appLibraryOpen` | homescreen | home screen state |
| `launchOrigin`, `launchingAppId` | homescreen, applibrary, search, notifications, controlcenter (whoever launches) | icon rect for the launch zoom |
| `foregroundAppId`, `appVisible`, `appFullscreen` | core (AppWindowModel), read only | the app on screen (`appVisible` = a window is active, even before it sets an app_id) |
| `keyboardVisible`, `keyboardHeight` | keyboard | OSK geometry |
| `darkMode` | controlcenter, setup (and the Settings app, through `shell.conf`, live) | preference |
| `doNotDisturb` | controlcenter, core (LiveSettings Focus schedule), Settings app (through `shell.conf`, live) | preference |
| `rotationLocked` | controlcenter | preference |
| `lowPowerMode` | controlcenter, power, Settings app (through `shell.conf`, live) | preference |
| `appearanceMode` | setup, Settings app (through `shell.conf`, live); ShellState keeps it at light/dark when `darkMode` is written directly | preference |
| `reduceMotion` | setup, Settings app (through `shell.conf`, live) | preference |
| `setupComplete` | setup | first-boot assistant done (persisted) |
| `orientation` | services (Rotation) | 0/90/180/270 |
| `activeGesture` | core (EdgeSwipeArea) | name of the gesture that owns the finger |

Methods: `dismissOverlays()`, `goHome()`, `lock()`, `apply(map)`, `reset()`.
Preferences persist to `~/.config/tessera/shell.conf` unless `TESSERA_EPHEMERAL=1`; the file is watched, so edits by the Settings
app apply live and each property writes only its own key. Other Settings keys: `docs/SETTINGS-KEYS.md`.

## Z-order (shell/Main.qml)

```
110 touches             TouchVisualizer (TESSERA_SHOW_TOUCHES / --show-touches)
100 keyboard            Tessera.Keyboard
 95 setup               Tessera.Setup
 90 power               Tessera.Power        power sheet, lock on short press
 80 osd                 Tessera.Osd          volume/brightness HUD
 70 controlcenter       Tessera.ControlCenter
 65 banners             Tessera.Notifications (NotificationBanners)
 60 statusbar           Tessera.StatusBar
 50 notificationcenter  Tessera.Notifications (NotificationCenter)
 40 lockscreen          Tessera.LockScreen
 30 appswitcher         Tessera.AppSwitcher  home indicator, home/switcher gestures
 25 search              Tessera.Search
  0 underlay            ── Backdrops.underlay: the source blurred by Materials ──
      20 appwindows     Tessera.AppSwitcher (AppWindowLayer)
      10 homescreen     Tessera.HomeScreen
       0 wallpaper      Tessera.Wallpaper    (Backdrops.wallpaper)
```

Materials blur `Backdrops.underlay`, which contains only the wallpaper, home
screen and app windows. That is why overlays (CC, NC, banners, dock, folders)
can be frosted glass without recursion: never put a Material inside the
underlay that samples the underlay (use `Backdrops.wallpaper` there, like
widgets and the dock do).

Slots are disabled per run with `TESSERA_DISABLE_SLOTS=lockscreen,setup` or
`Session.disabledSlots`, which isolates a module while debugging.

## Gesture arbitration

All edge gestures are `EdgeSwipeArea`s (a `DragHandler` with
`CanTakeOverFromAnything`) placed in their module's slot, so higher slots see
the finger first. Rules:

| Gesture | Edge / range | Owner | Enabled when |
|---------|--------------|-------|--------------|
| `controlcenter` | top, x 55-100% | controlcenter | setup done, CC closed (works while locked) |
| `notifications` | top, x 0-55% | notifications | setup done, unlocked, NC closed |
| `unlock` | bottom, 80 pt | lockscreen | locked (lock screen visible) |
| `home` | bottom, 24 pt | appswitcher | setup done, unlocked |
| `search` (TODO) | pull down on grid | homescreen | home visible |

1. A gesture starts after `Theme.edge.dragThreshold` (6 pt) of travel.
2. An exclusive area claims `ShellState.activeGesture = name` on start; other
   exclusive areas are disabled until it is released or canceled.
3. Areas report `progress` (distance / travel) while dragging; the owner
   writes its `*Progress` and decides open/closed on `released(velocity)`,
   normally with `Motion.project(distance, velocity) > travel / 2`.
4. `velocity` is measured by EdgeSwipeArea itself and is 0 if the finger
   rested >80 ms before lifting (no accidental flings).
5. Client windows only get touches that no shell gesture claimed.

## Mock backends and determinism

`TESSERA_MOCK=1` (or `--mock`): services report fixed plausible values
(82% battery, "Home" wifi, ...), AppModel serves 22 mock apps whose launch
creates a mock window (a colored placeholder) instead of a process, haptics are
recorded instead of played. `TESSERA_FAKE_TIME=2026-06-01T10:30:00` freezes the
clock. `TESSERA_EPHEMERAL=1` stops persistence. Tests and screenshots set all
three, so output is reproducible.

Real backends (TODO in modules/services): UPower, NetworkManager, BlueZ,
PipeWire, logind/sysfs backlight, iio-sensor-proxy, MPRIS, ModemManager,
sysfs LEDs, feedbackd (haptics, already real), org.freedesktop.Notifications.

## Testing and screenshots

- `scripts/test.sh` runs ctest headless. QML tests run in `tessera-qmltest`
  (offscreen QPA, software renderer, mock env). Any QML warning, binding loop
  or `.qml:<line>` message fails the test.
- `tessera-shot` renders the shell or one component to PNG, with a scripted
  touch sequence if needed. Default backend is a private Xvfb with real GL so
  blur is visible; `--backend software` for no-X environments.
- `scripts/run-nested.sh` proves the compositor path end to end with a real
  Wayland client (ctest `shell.nested_*` run the offscreen variant at 1x and
  2.75x, plus maximize/fullscreen/dialog clients).

See docs/TESTING.md.
