# Tessera.Android (android)

Android apps through Waydroid: first-time setup, starting Android when an Android app is launched,
stopping it when no Android window is left, installing/removing APKs, and the D-Bus service
`org.tessera.Android1` for other processes. Design: `docs/specs/android.md`.

Status: P0 implemented (service, real Waydroid backend, mock backend, D-Bus adaptor, client, launch
splash, status card). Needs the shell wiring in `docs/core-requests/android.md` to run in the shell.

## Owner scope

The agent owning this module may edit only:

- `modules/android/**` (QML in `qml/`, C++ in `src/`, tests in `tests/`, screenshots in `screens/`)
- `docs/specs/android.md`, `docs/core-requests/android.md`

Shell slot: `android` (z 21, inside the underlay, above `appwindows`) - requested, see core-requests.

## Public QML API (`import Tessera.Android`)

Keep these names stable; adding API is fine.

- **Android** (C++ singleton, `AndroidService`)
  - `state: string` "unsupported" | "not-installed" | "installing" | "stopped" | "starting" | "running" | "error"
  - `variant: string` "vanilla" | "gapps" | ""; `errorMessage`, `statusText` (one human line, "Android apps unavailable" when unsupported)
  - `available` (state != unsupported), `installed`, `running`, `busy` (installing or starting)
  - `setupPercent`, `setupMessage`; signal `setupProgress(percent, message)` (one bar for the whole setup, never backwards)
  - `storeState` "" | "installing" | "installed" | "failed", `installStore()`: the bundled app store (F-Droid). After a
    setup the service starts Android and installs the APK the helper fetched (`operationFinished("store", ...)`), once;
    a failed attempt is repeated with the next two session starts, a store the user removed stays removed.
    `storePackage()`, `iconOverride(package)`: the store's entry shows `assets/store.svg` (original artwork), through
    `AppModel::setAndroidIconOverride`
  - `apps: [{packageName, label, desktopId, appId, icon, iconSource}]`, `appCount`, `app(packageName)`
  - `windowCount` (Android windows in AppWindowModel), `pendingLaunch` (package), `pendingLabel`, `launchPending`
  - `idleStopMs` (default 300000, 0 = never; env `TESSERA_ANDROID_IDLE_STOP_MS`), `idleTimerActive`, `queuedOperations`, `onBus`
  - `setup(variant) -> bool`, `startSession()`, `stopSession()`, `launchApp(packageName)`, `cancelPendingLaunch()`,
    `installApk(path)`, `removeApp(packageName)` (results: `operationFinished(operation, argument, ok, message)`), `refresh()`
  - signals `launchFailed(packageName, message)`, `idleStopped()`
  - mock only: `mock`, `mockStepMs`, `mockBootMs`, `mockFailNext`, `mockReset(state)`
  - Registry name: `Android`
- **AndroidLaunchSplash** - the launch splash (slot item). `packageName`, `failed`, `failureText`, `failureHoldMs` (2500),
  `shown`, `clearFailure()`. objectNames `androidLaunchSplashLayer`, `androidLaunchSplash` (card), `androidSplashIcon`,
  `androidSplashLabel`, `androidSplashStatus`, `androidSplashDetail`, `androidSplashProgress`, `androidSplashAppear`
- **AndroidStatusCard** - status / setup / start-stop card. `fillBackground`. objectNames `androidStatusCard`,
  `androidStatusText`, `androidStatusDetail`, `androidSetupProgress`, `androidSetupProgressFill`, `androidSetupVanilla`,
  `androidSetupGapps`, `androidRetry`, `androidSessionButton`
- **AndroidClient** (C++) - `org.tessera.Android1` from the client side: `available`, `state`, `variant`, `statusText`,
  `setupPercent`, `setupMessage`, `apps`, `setup()`, `startSession()`, `stopSession()`, `installApk()`, `removeApp()`,
  `operationFinished(...)`. "Android apps unavailable" while nobody owns the name.

`AndroidButton` is private.

## D-Bus

`org.tessera.Android1` at `/org/tessera/Android1` on the session bus (real sessions only), exactly as in
spec section 4: properties `State`, `Variant`; methods `Setup(s)`, `InstallApk(s) -> (b, s)`,
`RemoveApp(s) -> (b, s)`, `StartSession()`, `StopSession()`, `ListApps() -> a(sss)`; signals
`SetupProgress(i, s)`, `StateChanged(s)`, `AppsChanged()`; `PropertiesChanged` for State/Variant/Error.
Property `Error` (s): why the state is "error", a sentence for the user (Settings shows it when a setup fails).

## ShellState

Reads: locked (splash hides while locked); `homeRequested` (cancels a pending launch)

Writes: - (ShellState: none)

Rules: write only the properties listed here; anything else -> core-request.

## Backends

- Real (`WaydroidBackend`): `waydroid` CLI (`session start|stop`, `status`, `app install|remove|launch|list`,
  `prop get|set`), `id.waydro.Session` (session bus) watcher, `id.waydro.Container` (system bus) check,
  launchers `~/.local/share/applications/waydroid.*.desktop`, setup through
  `pkexec /usr/libexec/tessera/tessera-android-setup <vanilla|gapps>`. Its output (stage lines, waydroid's
  `[Downloading] a MB/b MB` progress separated by carriage returns, `retry=`, `store=`, `error=`; also the spec's
  `PROGRESS <n> <msg>` / `ERROR <msg>`) becomes one bar in `WaydroidBackend::SetupProgress`. A helper that prints
  nothing for 10 minutes (`TESSERA_ANDROID_SETUP_STALL_MS`) is given up on with a message.
  Overrides: see `src/waydroidbackend.h`.
- Why setup used to sit at 2 %: waydroid prints its download progress every 2 s with `print(end=" ")`, which Python
  block-buffers (8 KiB) when stdout is a pipe, so the first update arrived after about five minutes; and its
  `urlopen()` has no timeout, so a stalled mirror froze it for good. The helper now runs waydroid unbuffered through
  `tessera-waydroid-init` (socket timeout, resume with HTTP Range, six attempts per file).
- Mock (`TESSERA_MOCK=1`): `TESSERA_MOCK_ANDROID` = unsupported | not-installed | stopped (default) | running; fake
  apps F-Droid, Transit, Bank, Chat; launching opens a mock window `waydroid.<package>`.

## Acceptance criteria

- An Android app launch while Android is stopped starts the session, shows the splash ("Starting Android…"),
  and the app's window replaces it when ready (tests: `tst_android_service`, `tst_android_splash`)
- The home gesture cancels the pending launch, not the boot; a failed boot shows "Android apps unavailable" + reason
- No Android window for `idleStopMs` stops the session; an Android window cancels the countdown
- InstallApk/RemoveApp start Android when needed, run one at a time, reply when done (`tst_android_dbus`)
- Clients cope with the service missing (`AndroidClient`, `tst_android_dbus`)
- Real backend: helper progress/error contract, pkexec 126/127, boot timeout, session death, multi-window
  property, launcher scan (`tst_waydroid_backend`, fake `waydroid` + helper scripts)
- Setup progress moves while the helper runs (carriage-return progress, no line ends), a silent helper times out,
  failures say why, the store is installed after setup and only once (`tst_waydroid_backend`, `tst_android_service`;
  the helper and the download wrapper themselves: ctest `packaging.android_setup`, `packaging.android_download`)
- Screens: `android-splash.png`, `android-splash-dark.png`, `android-splash-failed.png`, `android-setup.png`,
  `android-setup-dark.png`, `android-installing.png`, `android-running.png`, `android-unavailable.png`

## Commands

```sh
S=modules/android/screens
build/bin/tessera-shot --component Tessera.Android/AndroidLaunchSplash --out /tmp/x.png --script \
  '[{"js":"Android.mockBootMs = 60000; Android.launchApp(\"org.fdroid.fdroid\")","imports":["Tessera.Android"]},{"wait":900},{"shot":"'$S'/android-splash.png"}]'
build/bin/tessera-shot --dark --component Tessera.Android/AndroidLaunchSplash --out /tmp/x.png --script \
  '[{"js":"Android.mockBootMs = 60000; Android.launchApp(\"org.fdroid.fdroid\")","imports":["Tessera.Android"]},{"wait":900},{"shot":"'$S'/android-splash-dark.png"}]'
build/bin/tessera-shot --component Tessera.Android/AndroidLaunchSplash --out /tmp/x.png --script \
  '[{"js":"Android.mockBootMs = 200; Android.mockFailNext = \"Android did not finish starting\"; Android.launchApp(\"com.example.bank\")","imports":["Tessera.Android"]},{"wait":900},{"shot":"'$S'/android-splash-failed.png"}]'
C='--component Tessera.Android/AndroidStatusCard --props {"fillBackground":true} --backdrop none'
TESSERA_MOCK_ANDROID=not-installed build/bin/tessera-shot $C --out $S/android-setup.png
TESSERA_MOCK_ANDROID=not-installed build/bin/tessera-shot $C --dark --out $S/android-setup-dark.png
TESSERA_MOCK_ANDROID=not-installed build/bin/tessera-shot $C --out /tmp/x.png --script \
  '[{"js":"Android.mockStepMs = 250; Android.setup(\"gapps\")","imports":["Tessera.Android"]},{"wait":1200},{"shot":"'$S'/android-installing.png"}]'
TESSERA_MOCK_ANDROID=running build/bin/tessera-shot $C --out $S/android-running.png
TESSERA_MOCK_ANDROID=unsupported build/bin/tessera-shot $C --out $S/android-unavailable.png
```

## TODO

- P1: Settings > Android page (settings app, through `org.tessera.Android1`), Files "Install" for `.apk`
- P1: AppModel launch hook (core-request) to remove the launch race
- P2: notification bridge (spec 10), back swipe -> KEYCODE_BACK
