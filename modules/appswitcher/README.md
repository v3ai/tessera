# Tessera.AppSwitcher (appswitcher)

Hosts client surfaces, the home indicator and the swipe-up-to-home / swipe-and-hold switcher / horizontal app flick gestures, and the app open/close zoom.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/appswitcher/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/appswitcher.md` (requests for changes in core, the shell or other modules)

Shell slot: `appwindows` (z 20, AppWindowLayer) and `appswitcher` (z 30, AppSwitcher).

## Public QML API (`import Tessera.AppSwitcher`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **AppWindowLayer**
  - shows AppWindowModel windows (AppSurfaceView): app windows in Theme.appArea, `fullscreen` ones over the whole screen, dialogs (`parentWindowId >= 0`) centred over their app with a dim
  - sets `AppWindowModel.windowSize` / `fullscreenSize` (points; minus the keyboard while it serves an app)
  - routes focus: the `focused` window gets `takeFocus()` only while unlocked and search is closed; otherwise focus leaves app surfaces (keep this when animating)
- **AppSwitcher**
  - child objectNames: `homeIndicator`, `homeGesture` (tests rely on them)
  - cards: root windows only (`parentWindowId < 0`)

## ShellState

Reads: foregroundAppId, appVisible, appFullscreen, launchOrigin, launchingAppId, locked, searchOpen, keyboardVisible, keyboardHeight, reduceMotion

Writes: switcherOpen, switcherProgress; activeGesture via EdgeSwipeArea name "home"; calls ShellState.goHome(), AppWindowModel.activate/close; never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Swipe up from bottom edge in an app goes home and keeps the window alive (test exists)
- Swipe up and pause -> card switcher; flick cards up to close; tap card to activate
- Horizontal swipe on home indicator switches to previous/next app
- App launch zooms from ShellState.launchOrigin; going home zooms back to `Registry.object("homescreen").iconRect(appId)`, falling back to a centred shrink when that rect is empty (app launched from search, a notification or the switcher, or icon on another page)
- Home indicator hides while `appFullscreen` (the gesture still works)
- Screens: `switcher.png`, `app-open.png`, `home-gesture-mid.png` (use --script)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L appswitcher` passes with no QML warnings
- Existing tests in `modules/appswitcher/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/appswitcher/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Window follows finger (scale + translate) during home gesture, rubber-banded
- [ ] Pause detection -> switcher cards with spring layout
- [ ] Fling velocity decides home vs switcher (Motion.project)
- [ ] Indicator auto-dims over static content
- [ ] Quick app switching along the bottom edge

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L appswitcher --output-on-failure
build/bin/tessera-shot --windows browser,notes --state '{"switcherOpen":true}' --out modules/appswitcher/screens/switcher.png
build/bin/tessera-shot --windows notes --out modules/appswitcher/screens/app-open.png
build/bin/tessera-shot --windows notes --script '[{"drag":{"from":[196,848],"to":[196,600],"ms":300,"release":false}}]' --out modules/appswitcher/screens/home-gesture-mid.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
