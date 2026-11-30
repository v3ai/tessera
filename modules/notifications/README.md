# Tessera.Notifications (notifications)

freedesktop notification server, banners, Notification Center (pull from top-left), lock-screen list.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/notifications/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/notifications.md` (requests for changes in core, the shell or other modules)

Shell slot: `notificationcenter` (z 50) and `banners` (z 65); LockScreenNotifications used by the lock screen.

## Public QML API (`import Tessera.Notifications`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **NotificationStore (singleton)**
  - `model: ListModel` rows {id, appName, appId, summary, body, iconName, time}
  - `count: int`
  - `notify(appName, summary, body, iconName, appId) -> id`
  - `dismiss(id)`, `clear()`
  - signal `posted(int id)`
- **NotificationCenter**
  - `shown: real` (readonly)
  - child objectName: `ncGesture`
- **NotificationBanners**
- **LockScreenNotifications**

## ShellState

Reads: locked, ncOpen, ncProgress, doNotDisturb, foregroundAppId

Writes: ncOpen, ncProgress; launchOrigin, launchingAppId right before AppModel.launch when a tapped notification opens its app

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- org.freedesktop.Notifications server on the session bus (C++ in modules/notifications/src, mock: in-process only)
- `notify-send` shows a banner that auto-dismisses; swipe up dismisses; tap launches the app
- Pull from top-left opens the center; disabled while locked (tests exist)
- Grouping by app, clear all
- Screens: `banner.png`, `nc.png`, `lock-notifications.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L notifications` passes with no QML warnings
- Existing tests in `modules/notifications/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/notifications/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Banners slide down on a material, stack, swipe-to-dismiss
- [ ] Center shows lock-screen style list with clock
- [ ] Group by app with expand
- [ ] Swipe left on a notification -> options/clear
- [ ] DND suppresses banners

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L notifications --output-on-failure
build/bin/tessera-shot --script '[{"js":"NotificationStore.notify(\"Messages\",\"Alex\",\"See you at 8?\",\"mail-unread\",\"\")","imports":["Tessera.Notifications"]},{"wait":500}]' --out modules/notifications/screens/banner.png
build/bin/tessera-shot --state '{"ncOpen":true}' --out modules/notifications/screens/nc.png
build/bin/tessera-shot --state '{"locked":true}' --script '[{"js":"NotificationStore.notify(\"Messages\",\"Alex\",\"See you at 8?\",\"mail-unread\",\"\")","imports":["Tessera.Notifications"]},{"wait":500}]' --out modules/notifications/screens/lock-notifications.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
