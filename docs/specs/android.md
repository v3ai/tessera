# Android apps (Waydroid): functional spec

Status: design spec for `modules/android` (`Tessera.Android`), written from Waydroid's public
documentation and command line, the postmarketOS kernel configuration of the Fairphone 4 and the
Tessera code. Facts about the device are marked **Fact**; engineering choices that need checking on
the phone are marked **(est.)** or **(device-verify)**. Sizes are logical points on the FP4 profile.

Scope: running Android apps next to native apps through Waydroid, each Android app as its own shell
window (multi-window mode); first-time setup; starting and stopping the Android session without the
user thinking about it; listing, installing and removing Android apps; the D-Bus contract
`org.tessera.Android1` for other processes (Settings, Files); failure states. Notification bridging is
P2 (section 10).

Out of scope: running a full Android desktop, phone calls/SMS inside Android, Android camera access
(the FP4 camera stack is already fragile on the host, see the device diagnostics), Google account
certification beyond pointing the user at it.

Contents

1. Platform facts (FP4)
2. Architecture
3. States and the session lifecycle
4. The D-Bus interface org.tessera.Android1
5. Setup flow and the privileged helper
6. Apps: list, launch, install, remove
7. Windows, input and the on-screen keyboard
8. Resource limits
9. Failure states and messages
10. Notification bridging (P2)
11. Mock mode, tests, screenshots
12. Shell integration (core requests)
13. Device verification checklist
14. Implementation tasks

---

## 1. Platform facts (FP4)

- **Fact:** the pmOS kernel for `qcom-sm6350` is built with `CONFIG_ANDROID_BINDER_IPC=y` and
  `CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`, without binderfs. The three device nodes
  `/dev/binder`, `/dev/hwbinder`, `/dev/vndbinder` exist from boot; nothing has to be mounted. Waydroid
  probes them first and only falls back to mounting binderfs when they are missing, so its default
  configuration works unchanged (`binder = binder`, `vndbinder = vndbinder`, `hwbinder = hwbinder`
  in `waydroid.cfg`).
- **Fact:** Alpine edge packages `waydroid` 1.6.3 and `lxc` 7. The package installs the
  `waydroid-container` system service (runs `waydroid -w container start` as root) and the `waydroid`
  CLI. Container networking is `waydroid-net.sh` (a `waydroid0` bridge, dnsmasq, NAT through nftables).
- **Fact:** the FP4 is arm64 (SM7225, Adreno 619); Waydroid's arm64 LineageOS images apply. GPU access
  inside the container goes through `/dev/dri/renderD128` (freedreno via Mesa in the image, minigbm
  gralloc). The host's Mesa (26.3.1) is independent of the image's.
- **Fact:** the device has 7.4 GB RAM usable, swap unused (diagnostics 2026-11-30). Free space on the
  root filesystem decides whether images fit (vanilla images about 0.9 GB, GApps about 1.1 GB, plus a
  growing `~/.local/share/waydroid/data`) **(est.)**.
- **Fact:** host audio is pipewire 1.6 with pipewire-pulse; Waydroid's audio HAL talks to the pulse
  socket under `$XDG_RUNTIME_DIR/pulse`. The diagnostics show the default pulse *source* missing
  (`pulsesrc ... No such entity`), so microphone input inside Android is expected to fail until that is
  fixed on the host.

Waydroid concepts used below:

| Thing | Where |
|-------|-------|
| configuration | `/var/lib/waydroid/waydroid.cfg` (`[waydroid]`: `images_path`, `system_ota`, `vendor_ota`, binder names, `suspend_action`; `[properties]`: Android props applied at boot) |
| images | `images_path` (normally `/var/lib/waydroid/images`): `system.img`, `vendor.img` |
| container | system D-Bus `id.waydro.Container`, object `/ContainerManager`, interface `id.waydro.ContainerManager` (`Start`, `Stop`, `Freeze`, `Unfreeze`, `GetSession`) |
| session | user D-Bus `id.waydro.Session`, object `/SessionManager`; run by `waydroid session start` (a foreground process), ended by `waydroid session stop` |
| user data | `~/.local/share/waydroid/data` (Android `/data`), app icons in `.../data/icons/<package>.png` |
| app launchers | `~/.local/share/applications/waydroid.<package>.desktop`, `Exec=waydroid app launch <package>`, written by the session for every launchable app |
| app windows | multi-window mode: one xdg toplevel per Android task, `app_id` `waydroid.<package>` (device-verify); full UI mode: one window, `app_id` `Waydroid` |

## 2. Architecture

```
 tessera (shell process)
   Tessera.Android
     AndroidService  (QML singleton "Android", C++)  -- owns org.tessera.Android1 on the session bus
       ├─ backend: WaydroidBackend   real: waydroid CLI + D-Bus names, pkexec helper
       │           MockAndroidBackend  TESSERA_MOCK=1: fake state machine + fake apps
       ├─ idle stop: counts Android windows in AppWindowModel
       ├─ launch: pending launch + splash while the session boots
       └─ operation queue: InstallApk/RemoveApp wait for a running session
     AndroidAdaptor  (QDBusAbstractAdaptor, org.tessera.Android1)
     AndroidClient   (QML element) for processes that only see the bus
     AndroidLaunchSplash (QML, shell slot)  AndroidStatusCard (QML, setup/status UI)

 waydroid session start   child of tessera, environment = AppModel::childEnvironment()
                          (WAYLAND_DISPLAY = our socket), so Android windows map on our compositor
 waydroid-container.service (root)    lxc container "waydroid"
 /usr/libexec/tessera/tessera-android-setup <vanilla|gapps>   via pkexec, packaging group
```

Rules:

- The shell never runs anything as root itself. Everything privileged is the helper (section 5).
- The service is the only thing that starts or stops the session in a Tessera session. A session that
  was started outside (terminal, a desktop file run by hand) is adopted: it counts as running and is
  stopped by the idle rule like our own.
- Android app launchers stay ordinary desktop files; AppModel lists them with all other apps (App
  Library, search, home screen). The service only adds what desktop files cannot do: starting the
  session first, a splash while it boots, and stopping it later.

## 3. States and the session lifecycle

`State` is one of:

| State | Meaning | Left by |
|-------|---------|---------|
| `unsupported` | no `waydroid` executable or no binder device (desktop builds, other kernels) | never (re-probed at shell start) |
| `not-installed` | Waydroid present, no images / not initialised | `Setup()` -> `installing` |
| `installing` | the setup helper runs (downloads, `waydroid init`) | success -> `stopped`; failure -> `error` |
| `stopped` | initialised, no session | `StartSession()` or an Android app launch -> `starting` |
| `starting` | `waydroid session start` runs, Android boots | ready -> `running`; failure/timeout -> `error` |
| `running` | Android has booted; apps can be launched/installed | `StopSession()`, idle stop, session died -> `stopped` |
| `error` | the last setup or start failed; `errorMessage` says why | `Setup()` / `StartSession()` retry; a re-probe |

```
 unsupported            not-installed --Setup--> installing --ok--> stopped <--------------+
                                ^                    |                 |   ^               |
                                +------fail----------+-> error <-------+   | Stop/idle     |
                                                           ^  |  start     |               |
                                                           |  +-------> starting --ready--> running
                                                           +------fail/timeout--+
```

Lifecycle rules:

1. **Start on demand.** The session is started by the first Android app launch (AppModel emits
   `launched("waydroid.<package>")`, or `Android.launchApp(package)`), by `StartSession()`, or by an
   operation that needs it (`InstallApk`, `RemoveApp`). Nothing starts it at boot: an idle Android costs
   1-1.5 GB RAM and CPU wakeups **(est.)**.
2. **Ready detection.** `running` is entered when the session prints its ready line
   (`Android with user 0 is ready`), or, as a fallback polled every 2 s, when `waydroid status` reports
   `Session: RUNNING` and `waydroid app list` succeeds (the platform service only answers after boot).
   Start timeout: 180 s **(est.)**, then `error` "Android did not finish starting".
3. **Stop when unused.** While `running`, the service counts windows whose `appId` or `waylandAppId`
   starts with `waydroid.` (plus the full UI window `Waydroid`). When the count is 0 and no operation is
   queued, an idle timer of `idleStopMs` (default **5 min**, 0 = never; env `TESSERA_ANDROID_IDLE_STOP_MS`) starts; any Android window
   cancels it. On timeout: `waydroid session stop`. Waydroid's own freeze (`suspend_action = freeze`,
   container frozen while no Android window is visible) still applies inside that window of time.
4. **Stop is graceful.** `waydroid session stop`; if the session process has not exited after 15 s it
   gets SIGTERM, then SIGKILL after 5 s more. The state turns `stopped` when the `id.waydro.Session` name
   vanishes or our session process exits, whichever comes first.
5. **Adoption.** At start and whenever `id.waydro.Session` appears on the bus without us starting it,
   the state turns `starting` and the ready detection of rule 2 runs.
6. **Shell exit.** The session process is our child; the shell stops it (`waydroid session stop`,
   no wait) when it quits. A shell crash leaves an orphaned session, which the next shell adopts.
7. **Lock screen.** Locking does not stop the session (music, navigation apps keep running); the idle
   rule applies as usual since minimized windows still count as windows.

### 3.1 Launch splash

The app switcher's own splash gives up after 5 s, but a cold Android start takes 15-40 s **(est.)**.
While a launch is pending (`pendingLaunch` = package) and the state is `starting` (or the window has not
mapped yet), `AndroidLaunchSplash` covers the app area:

- app area card in `Theme.background`, the app's icon (from the desktop file or the AppModel icon
  provider) at `Theme.iconSize.app` (60 pt) centred, 8 pt above centre; the app name under it in the
  headline style; below that a status line "Starting Android…" in the secondary label colour and a thin
  indeterminate progress capsule (40% of the card width, 4 pt high, moving with a spring loop).
- appears with the `Motion.appLaunch` spring (scale 0.94 -> 1, opacity 0 -> 1), hides with
  `Motion.appClose`; Reduce Motion: opacity only.
- goes away when a window of the app maps, when the launch fails (error text for 2.5 s: "Android apps
  unavailable" + reason, then hides), on the home gesture (`ShellState.homeRequested`) or on lock. Going
  home cancels the pending launch but not the boot: a later launch is instant.
- the home indicator and status bar stay above it (slot inside the underlay, above app windows).

## 4. The D-Bus interface org.tessera.Android1

Session bus, well-known name `org.tessera.Android1`, object `/org/tessera/Android1`, provided by
`modules/android` inside the shell process (not in mock mode: in-process only).

```
interface org.tessera.Android1
  property s State     (read)  "unsupported" | "not-installed" | "installing" | "stopped" |
                               "starting" | "running" | "error"
  property s Variant   (read)  "vanilla" | "gapps" | ""      ("" until set up)
  method Setup(s variant) -> ()            async; progress via SetupProgress; InvalidArgs for other variants,
                                           org.tessera.Android1.Error.Unsupported when unsupported,
                                           org.tessera.Android1.Error.Busy while installing
  method InstallApk(s path) -> (b ok, s message)   starts the session if needed; replies when done
  method RemoveApp(s package) -> (b ok, s message)
  method StartSession() -> ()
  method StopSession() -> ()
  method ListApps() -> (a(sss) apps)       package, label, desktop-file id ("waydroid.<package>")
  signal SetupProgress(i percent, s message)
  signal StateChanged(s state)
  signal AppsChanged()
```

- `org.freedesktop.DBus.Properties.PropertiesChanged` is emitted for `State` and `Variant` together with
  `StateChanged`.
- `InstallApk` path must be an existing, readable regular file ending in `.apk` (case-insensitive) on the
  host; message on failure is human readable (shown as is by clients). Success message:
  "Installed <label>". Calls are serialised; each waits at most 120 s for the session.
- `RemoveApp` takes a Java package name (`^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$`).
- Clients must work when the name has no owner: show "Android apps unavailable" and hide Android
  actions. `AndroidClient` (QML) implements this (`available`, `statusText`).

## 5. Setup flow and the privileged helper

UI (Settings > Android, or the App Library's "Android apps" row; the shell exposes
`AndroidStatusCard` for in-shell use):

1. `unsupported`: card says "Android apps unavailable" and the reason; no buttons.
2. `not-installed`: "Run Android apps next to your other apps." Two choices: **Android** (vanilla,
   open source only, about 0.9 GB) and **Android with Google services** (GApps, about 1.1 GB, needs a
   Google account and the device must be registered as uncertified hardware before the store works).
   A note: "Needs about 3 GB free space and a network connection."
3. `installing`: progress bar with `setupPercent` and `setupMessage`; no cancel in P0 (the helper
   cannot be interrupted safely while `waydroid init` writes images).
4. done -> `stopped`: "Android is ready." plus Start/Stop buttons and the app count.
5. `error`: the message and a "Try again" button (runs `Setup(variant)` again with the last variant).

Privileged helper, written by the packaging group:

- Path: `/usr/libexec/tessera/tessera-android-setup`, run as `pkexec /usr/libexec/tessera/tessera-android-setup <vanilla|gapps>`.
- Polkit action `org.tessera.android.setup` (annotation `org.freedesktop.policykit.exec.path` = the
  helper), defaults `allow_any=no`, `allow_inactive=no`, `allow_active=auth_admin_keep`.
- Steps: check free space (>= 3 GB on `/var/lib/waydroid`), `rc-service`/`systemctl enable --now
  waydroid-container`, `waydroid init -f -s VANILLA|GAPPS` (downloads from the Waydroid OTA channels),
  write `[properties]` `persist.waydroid.multi_windows = true` (and `persist.waydroid.suspend = true`)
  into `waydroid.cfg`, then `waydroid upgrade --offline` so `waydroid_base.prop` is regenerated.
- Output contract on stdout, one line each, parsed by the shell:
  - `PROGRESS <percent 0-100> <message>` (message is free text, shown as is)
  - `ERROR <message>` (the last one becomes `errorMessage`)
  - anything else is ignored (it goes to the shell log).
  - Integration: the packaged helper (packaging/android/tessera-android-setup, see
    docs/core-requests/packaging.md "Android setup") prints `tessera-android-setup: stage=init|container|done`
    and `tessera-android-setup: error=<code> <message>` (stderr) and passes waydroid's
    `[Downloading] <done> MB/<total> MB` lines through, `\r`-separated. The service reads stdout and stderr
    merged, splits on `\r` too and maps these to progress (2 %, download 2-90 %, 95 %, 100 %) and the error
    message. The helper's exit codes differ (1 usage, 2 not root, 3 waydroid missing, 4 init failed,
    5 container failed); the error line carries the reason either way.
- Exit status: 0 success; 2 bad arguments; 3 not enough space; 4 download failed; 5 init failed; other
  non-zero: generic failure. pkexec's own 126 (dismissed) and 127 (not authorised) map to
  "Authorisation was cancelled" / "Not authorised to set up Android".
- Overrides for tests: `TESSERA_ANDROID_SETUP_HELPER` (helper path), `TESSERA_ANDROID_PKEXEC`
  (privilege wrapper; empty runs the helper directly).

The service also checks `persist.waydroid.multi_windows` after each boot (`waydroid prop get`); if it is
not `true` it sets it (`waydroid prop set ... true`) and logs that it applies from the next session.

## 6. Apps: list, launch, install, remove

- **List.** The source of truth is the desktop files `waydroid.<package>.desktop` in
  `$XDG_DATA_HOME/applications` (override `TESSERA_ANDROID_APPS_DIR`), watched for changes (debounced
  250 ms) -> `AppsChanged`. `NoDisplay=true` entries and `Waydroid.desktop` (full UI) are skipped. Label =
  `Name`, icon = `Icon`. The list is available even while the session is stopped (it is what the user
  installed last time).
- **Launch.** Normal path: the user taps the AppModel entry; AppModel runs `waydroid app launch <pkg>`
  and emits `launched`. The service sees the `waydroid.` id: when the session is not running it records
  `pendingLaunch`, starts the session and shows the splash. Waydroid's own launcher also tries to start
  a session when none is running; whichever starts first wins and the other is adopted (rule 3.5).
  When the state reaches `running` and no window of the pending app has mapped after 2 s, the service
  launches it once more itself (`waydroid app launch <pkg>`). A pending launch expires 20 s after
  `running`.
- **Install.** `InstallApk(path)` -> session started if needed (queued) -> `waydroid app install <path>`
  -> on exit 0 "Installed <name>", else the last line of output. The desktop file appears shortly after,
  which emits `AppsChanged`; the service also re-reads the directory 1 s after success.
- **Remove.** `waydroid app remove <package>`; same queueing and messages ("Removed <label>").
- Files app integration (P1, Files owner): "Open" on an `.apk` calls `InstallApk` through D-Bus.

## 7. Windows, input and the on-screen keyboard

- Multi-window mode (`persist.waydroid.multi_windows=true`): each Android task is an xdg toplevel; the
  shell treats it like any app window (switcher card, close = xdg close, which Waydroid maps to
  finishing the task). The app area size applies (393x807 pt); Android reads its density from
  `ro.sf.lcd_density` (Waydroid default fits a 2.75x panel badly; the helper sets
  `persist.waydroid.width`/`height` only for the full UI) **(device-verify)**.
- Text input: Waydroid does not implement `zwp_text_input_v3`; Android shows its own keyboard (LatinIME)
  inside the app surface. Tessera's on-screen keyboard therefore never appears for Android windows and
  must not be forced: AppWindowModel's text-input focus is simply not requested by these clients. A
  hardware keyboard works through `wl_keyboard`. If the Android keyboard turns out to open as a separate
  toplevel in multi-window mode, AppWindowModel must treat it as a child window **(device-verify)**.
- Back: Android's back action has no hardware key on the FP4; Android apps show their own navigation.
  P2: map the content-edge back swipe to `KEYCODE_BACK` via `waydroid shell input keyevent 4`
  (needs root; deferred).
- Clipboard: Waydroid syncs the clipboard through `wl_data_device`; Tessera currently offers v1 of
  `wl_data_device_manager` (diagnostics), so sync may not work until core raises it.

## 8. Resource limits

- Idle stop (section 3) is the main limit: no Android cost when no Android app is open.
- Waydroid freezes the container while no Android window is shown (`suspend_action = freeze`), so a
  backgrounded Android uses no CPU.
- Memory: the helper installs a drop-in for `waydroid-container.service` with `MemoryHigh=2.5G`,
  `MemoryMax=3.5G`, `CPUWeight=50`, `IOWeight=50` **(est.)**; the lxc payload cgroup must sit under the
  service cgroup for this to bite **(device-verify)**. Low-memory killing inside Android is Android's.
- Disk: setup refuses with less than 3 GB free.

## 9. Failure states and messages

| Situation | State | Message (errorMessage / statusText) |
|-----------|-------|-------------------------------------|
| no `waydroid` executable | unsupported | "Waydroid is not installed" |
| no binder device | unsupported | "This kernel has no binder support" |
| service absent (client side) | - | "Android apps unavailable" |
| not initialised | not-installed | "Android is not set up" |
| pkexec dismissed / denied | error | "Authorisation was cancelled" / "Not authorised to set up Android" |
| helper failure | error | last `ERROR` line, else "Setup failed (exit N)" |
| `id.waydro.Container` absent when starting | error | "The Android container service is not running" |
| session process exits before ready | error | last output line, else "Android session ended unexpectedly" |
| start timeout | error | "Android did not finish starting" |
| install: bad path | (unchanged) | "No such APK: <path>" |
| install/remove failure | (unchanged) | last output line of the CLI |
| queued op while setup missing | (unchanged) | "Android is not set up" |

The state stays `error` until the user retries; `statusText` is shown by UI as is.

## 10. Notification bridging (P2)

Upstream Waydroid does not forward Android notifications. Plan: a small companion Android app (our own,
open source, installed by the helper into the image's data) with a `NotificationListenerService` that
posts each notification as JSON over a Unix socket bind-mounted into the container
(`$XDG_RUNTIME_DIR/tessera-android/notify.sock`); the shell side re-posts it through
`org.freedesktop.Notifications` with `desktop-entry = waydroid.<package>`, the icon from
`~/.local/share/waydroid/data/icons/<package>.png`, and maps a tap to `waydroid app launch <package>`.
Dismissal flows back (cancel by key). Not implemented in P0.

## 11. Mock mode, tests, screenshots

- `TESSERA_MOCK=1`: `MockAndroidBackend`. Initial state from `TESSERA_MOCK_ANDROID`
  (`unsupported`, `not-installed`, `stopped` (default), `running`); variant `vanilla` unless
  `not-installed`/`unsupported`. Setup advances 10% per `mockStepMs` (default 300 ms); boot takes
  `mockBootMs` (default 1500 ms); launching adds a mock window `waydroid.<package>` through
  `AppWindowModel.addMockWindow`. `mockFailNext` (string) makes the next setup/start fail with that
  message. Fake apps: F-Droid (`org.fdroid.fdroid`), Transit, Bank, Chat (`com.example.*`); installing
  `/x/Name.apk` adds `com.example.name`.
- Tests: C++ (state machine, idle stop, queue, D-Bus round trip on a private bus, client absent ->
  "Android apps unavailable", desktop-file/`waydroid status` parsers, setup helper output parser with a
  fake helper script), QML (splash shows while starting, hides when the window maps, home cancels;
  status card flows).
- Screens: `modules/android/screens/android-splash.png`, `android-splash-dark.png`,
  `android-splash-failed.png`, `android-setup.png`, `android-setup-dark.png`, `android-installing.png`,
  `android-running.png`, `android-unavailable.png`.

## 12. Shell integration (core requests)

The QML plugin only loads when something imports `Tessera.Android`, so the shell needs (see
`docs/core-requests/android.md`): `Tessera.Android` in the shell's `DEPENDS`, `Android` in Main.qml's
eager `services` list (so the D-Bus name exists from start), and a slot
`ShellSlot { name: "android"; z: 21; sourceComponent: Component { AndroidLaunchSplash {} } }` inside the
underlay. Optional: AppModel launch hook so the service can start the session *before* the desktop
file's Exec runs (removes the start race in 6), and an app-switcher splash timeout that defers to
`Android.launchPending`.

## 13. Device verification checklist

1. `ls -l /dev/binder /dev/hwbinder /dev/vndbinder` exist; `waydroid` installed; state `not-installed`.
2. Setup (vanilla) through pkexec: progress lines arrive, state `stopped`, `waydroid.cfg` has
   `persist.waydroid.multi_windows = true`.
3. Launch an Android app from the App Library: splash, then its own window with `app_id`
   `waydroid.<package>`; switcher card; close works.
4. Leave Android for 5 min: `waydroid status` shows the session stopped.
5. Install an APK from Files; the app appears in App Library; remove it.
6. Text field in an Android app: Android's keyboard shows, Tessera's does not.
7. RSS of the container after boot and after idle freeze; `MemoryHigh` applied.

## 14. Implementation tasks

| Id | Pri | Task | Owner |
|----|-----|------|-------|
| AN-1 | P0 | AndroidService + backends + D-Bus adaptor + client, mock | android |
| AN-2 | P0 | Launch splash + status card QML, screenshots | android |
| AN-3 | P0 | Shell DEPENDS, eager singleton, `android` slot | architect (core request) |
| AN-4 | P0 | `tessera-android-setup` helper, polkit action, container drop-in | packaging |
| AN-5 | P1 | Settings > Android page via `org.tessera.Android1` | settings app |
| AN-6 | P1 | AppModel launch hook for `waydroid.*` ids | architect |
| AN-7 | P1 | Files: "Install" on `.apk` | files app |
| AN-8 | P2 | Notification bridge (section 10) | android + packaging |
| AN-9 | P2 | Back swipe -> KEYCODE_BACK | android |

## 15. Out of the box: the bundled Android system

Sections 3 and 5 describe a setup the user starts and a download. With `tessera-android-images` installed (the
release image has it) neither is needed:

1. **First boot.** `tessera-android-init.service` runs `tessera-android-setup firstboot` before
   `waydroid-container.service`: `waydroid init` on the images in `/usr/share/waydroid-extra/images` (used in place),
   offline, a few seconds. The first session then finds `State = stopped`, `Variant = vanilla` (preinstalled images
   have no OTA channel; `images_path` under `waydroid-extra/images` means vanilla), `Bundled = true`.
2. **Fallback.** `State = not-installed` with `Bundled = true` at session start: the service calls the helper itself
   (`Setup("vanilla")` semantics, "Preparing Android", no download), once per session, and does not start Android
   afterwards. A failure is the ordinary `error` state; Settings offers the setup again.
3. **The store.** F-Droid's launcher (`waydroid.org.fdroid.fdroid.desktop`) is written ahead of the app, so it is on
   the home screen from the start. The APK (`/usr/share/tessera/android/store/F-Droid.apk`) is installed the first
   time Android runs: `waydroid app list` tells whether Android has it (the launcher list cannot), then
   `waydroid app install`. Opening F-Droid before that keeps the launch pending through boot and installation and
   launches it afterwards; a failed installation fails the launch with "F-Droid could not be installed: <reason>".
   Another app opened first is not held up; the store is installed behind it. A store the user removed stays removed
   (marker `android-store-installed` in the session data dir).
4. **Cost when unused.** Nothing starts by itself: no session at login, none after the first-run setup. The session
   starts with the first Android app and stops `idleStopMs` (5 min) after the last Android window closed, also when
   it was only started to install something. What stays is `waydroid-container.service` (a Python daemon, about
   30 MB resident, about 16 MB of it private, measured for the same imports on the build host **(device-verify)**)
   and `waydroid-sensors`. A running Android session costs on the order of 1 to 1.5 GB **(est., device-verify)**,
   capped by the drop-in of section 8. Starting the container service on demand too (it is D-Bus activatable,
   `id.waydro.Container`) would save those 30 MB; not done, it needs a way to stop it again without root.
5. **Off.** `Enabled` (property, `SetEnabled(b)`, remembered in the session data dir as `android-disabled`): off
   stops the session, cancels a pending launch, refuses launches and operations with "Android apps are turned off
   in Settings", and adopts-then-stops a session something else started. Nothing is uninstalled.
6. **Google Play.** `Setup("gapps")` downloads next to the bundled images (helper: `tessera-waydroid-init
   --download`); `Setup("vanilla")` goes back offline and deletes the download.
7. **Launch splash.** While `starting` the splash shows a bar from `startPercent` (0..95: an exponential approach
   over the duration of the last boot on this phone, remembered in `android-boot-ms`, 30 s before the first one;
   100 when Android answers) and `startMessage` ("Starting Android…", then "Loading Android…" once the container
   reports the session running). Installing the store and opening the app show "Installing F-Droid…" / "Opening
   <app>…" over a moving thumb.

Only the phone can show: that `waydroid init` works that early in the boot (binder nodes, LXC paths), the real boot
time and memory numbers, that `waydroid app install` of the bundled APK succeeds on the first session, and that the
launcher written ahead is replaced by Waydroid's own without a visible flicker.
