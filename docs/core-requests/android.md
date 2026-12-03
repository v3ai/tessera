# Core requests: android (Tessera.Android)

Spec: `docs/specs/android.md`. Module README: `modules/android/README.md`.

## Shell: load Tessera.Android, own org.tessera.Android1 from start, add the "android" slot
- Status: done (shell wiring, ARCHITECTURE z-order table)
- Need (exact change, shell owner):
  1. `shell/CMakeLists.txt`: add `Tessera.Android` to the `DEPENDS` list of `tessera_module(shell ...)`.
  2. `shell/Main.qml`: `import Tessera.Android` next to the other module imports.
  3. `shell/Main.qml`: add `Android` to the eager singleton list so the D-Bus name exists from start
     (the singleton's `create()` registers `org.tessera.Android1` on the session bus, not in mock mode):
     ```qml
     readonly property var services: [Battery, Network, Bluetooth, Audio, Display, Rotation, Media, Telephony, Flashlight, Android]
     ```
  4. `shell/Main.qml`, inside `Item { id: underlay }`, right after the `appwindows` slot:
     ```qml
     ShellSlot { name: "android"; z: 21; sourceComponent: Component { AndroidLaunchSplash {} } }
     ```
     (Above app windows so the launch splash covers the app area, still inside the underlay so status
     bar, home indicator/home gesture, banners and Control Center stay above it. The splash never uses
     a Material, so there is no underlay recursion.)
  5. ARCHITECTURE.md z-order table: `21 android  Tessera.Android (AndroidLaunchSplash)` under the underlay.
- Why: a QML plugin only loads when imported; without this nothing in the shell process owns
  `org.tessera.Android1`, Android apps launched from the App Library get no session start and no splash,
  and the idle stop never runs.
- Workaround meanwhile: none possible from the module (no self-registration without the import). The
  module is complete and tested on its own (`ctest -L android`); `tessera-shot --component
  Tessera.Android/AndroidLaunchSplash` shows the splash.

## AppModel: launch hook for `waydroid.*` desktop ids (spec 6, task AN-6)
- Status: open
- Need: a way for a module to take over launching of certain app ids before AppModel runs the Exec line,
  e.g. `AppModel::setLaunchHandler(const QString &idPrefix, std::function<bool(const QString &appId)>)`
  (handler returns true when it handled the launch; AppModel still records usage and emits `launched`).
- Why: today AppModel runs `waydroid app launch <pkg>` at once. With no session running, Waydroid's CLI
  then starts its own session in the foreground and races ours (one of them fails with "already
  running"). The service copes (adopts the winner, re-launches the app 2 s after the session is ready
  if no window appeared), but with the hook the service would start the session first and launch once.
- Workaround meanwhile: `AndroidService` listens to `AppModel::launched`, starts the session, keeps a
  pending launch, adopts a session started by the CLI (`id.waydro.Session` watcher) and re-launches after
  `kRelaunchGraceMs`.

## App switcher: let the launch splash wait for Android (spec 3.1)
- Status: open (appswitcher owner)
- Need: while `Registry.object("Android")?.launchPending` is true for the app being launched, the app
  switcher's own splash should not time out after `splashTimeoutMs` (5 s); or it should skip its splash
  for `waydroid.*` ids and leave the app area to `AndroidLaunchSplash`.
- Why: an Android cold start takes 15-40 s; the switcher splash shrinks back into the icon after 5 s
  while the Android splash still says "Starting Android…", which looks like a failed launch.
- Workaround meanwhile: `AndroidLaunchSplash` sits above the app windows and covers the app area for the
  whole boot, so the switcher splash collapsing underneath is hidden.

## Theme.onAccent evaluates to black for the blue accent
- Status: done (core: the "onAccent" initializer was taken for a signal handler and dropped; Theme now installs the binding in Component.onCompleted; tst_core test_onAccent). AndroidButton may go back to Theme.onAccent.
- Need: `Theme.onAccent` to be white for every accent except yellow in light mode, as its binding says.
- Evidence: with the default accent, `console.log(Theme.onAccent, Theme.accentName)` prints
  `#000000 blue` (tessera-shot, Qt 6.10.2, also with `QML_DISABLE_DISK_CACHE=1`), while the identical
  expression evaluated in a module file gives `#ffffff`. Likely the compiled singleton binding
  (`accentName === "yellow" && !dark ? ... : ...`) is mis-evaluated; splitting it into a function or
  `(accentName === "yellow" && !dark) ? ...` may avoid it.
- Workaround meanwhile: `AndroidButton.qml` computes the same rule locally from tokens
  (`Theme.label` / `Theme.veil.onAccent`).

## Settings key for the idle stop (spec 3, rule 3)
- Status: open (low priority)
- Need: a `shell.conf` key `android/idleStopMinutes` (default 5, 0 = never) documented in
  `docs/SETTINGS-KEYS.md` and exposed through LiveSettings, so the Settings app can offer it.
- Workaround meanwhile: `Android.idleStopMs` property and env `TESSERA_ANDROID_IDLE_STOP_MS`.

## AppModel: hide Android launchers while Android apps are turned off
- Status: open (core owner)
- Need: a way to hide the `waydroid.*` entries from the home screen, App Library and search while
  `Android.enabled` is false, e.g. `AppModel::setAndroidHidden(bool)` (entries stay in the model's data,
  `NoDisplay`-like), called by `AndroidService::setEnabled`.
- Why: Settings > Android Apps can be turned off (no session, no memory). The launchers are Waydroid's
  own files in `~/.local/share/applications`; the module must not delete or rewrite them.
- Workaround meanwhile: the icons stay; opening one shows the launch splash with "Android apps
  unavailable / Android apps are turned off in Settings".

## AppModel: the store's launcher before Android has run
- Status: informational
- `WaydroidBackend::ensureLauncher` writes `waydroid.org.fdroid.fdroid.desktop` (the file Waydroid itself
  writes once the app is installed: same name, same `Exec=waydroid app launch org.fdroid.fdroid`) so that
  F-Droid is on the home screen from the first boot. AppModel treats it like any Waydroid entry; its
  Exec does nothing while the app is not installed, and `AndroidService` installs the packaged APK and
  then launches. With the launch hook above the Exec would not run at all.
