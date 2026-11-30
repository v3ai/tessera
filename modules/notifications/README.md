# Tessera.Notifications (notifications)

freedesktop notification server, banners, Notification Center (pull from top-left), lock-screen list.

Status: **implemented** - D-Bus server, persistence, DND gating, grouped lists, spring-driven banners and center.

## Owner scope

The agent owning this module may edit only:

- `modules/notifications/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/notifications.md` (requests for changes in core, the shell or other modules)

Shell slot: `notificationcenter` (z 50) and `banners` (z 65); LockScreenNotifications used by the lock screen.

## How it works

`NotificationStore` (C++, QML singleton) is the whole model. Outside mock mode it owns
`org.freedesktop.Notifications` on the session bus (spec 1.3: `Notify` with `replaces_id`, actions,
hints; `CloseNotification`; `GetCapabilities`; `GetServerInformation`; `NotificationClosed` with
reasons 1 expired / 2 dismissed / 3 closed by call / 4 history limit; `ActionInvoked`;
`ActivationToken`). If the bus is missing or another daemon owns the name it logs a warning and
keeps working in-process (QML and tests still work, only outside apps cannot reach it). In mock mode
nothing touches the bus.

- Non-transient notifications persist to `$XDG_STATE_HOME/tessera/notifications.json`
  (default `~/.local/state/tessera/`), also the muted apps. Not written when ephemeral or mock.
- Transient notifications are banner-only: not listed, not persisted, removed after 8 s.
- `expire_timeout > 0` removes the notification after that time (reason 1). Critical
  notifications never expire. The default (-1) keeps it in the list until the user clears it.
- Markup in `body` is stripped (we render plain text); `desktop-entry` becomes `appId`.
- Do Not Disturb (`ShellState.doNotDisturb`) and muted apps keep the notification in the list but
  emit no `banner`; critical urgency always passes; low urgency never bannerises.
- The list is capped at 200 entries; the oldest is closed with reason 4.

## Public QML API (`import Tessera.Notifications`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **NotificationStore (singleton)**
  - `model` rows {id, appId, appName, summary, body, iconName, imagePath, category, group, time (Date),
    urgency (0..2), actions [{key,label}], transient, resident, silent}; `model.get(i)`; `model.count`
  - `lockModel` (= `groups`): history grouped by app, newest group first, transient left out.
    Roles key, appId, appName, iconName, count, latestTime, latestSummary, latestBody, urgency, items
  - `count`, `badges` ({appId: n}), `totalBadge`, `badgeCount(appId)`, `doNotDisturb`, `backend` ("dbus"|"local")
  - `notify(appName, summary, body, iconName, appId) -> id`
  - `post({appName, appId, summary, body, iconName, imagePath, category, urgency, actions, transient,
    resident, silent, expireTimeout, replacesId}) -> id`
  - `dismiss(id)`, `close(id, reason)`, `clear()`, `clearGroup(key)`, `get(id)`
  - `invokeAction(id, key)` (ActivationToken + ActionInvoked, then close unless resident), `activate(id)` (tap)
  - `isMuted(appId)`, `setMuted(appId, bool)`
  - signals `posted(id)` (always), `updated(id)` (replaces_id), `banner(id)` (after DND/mute), `closed(id, reason)`,
    `actionInvoked(id, key)`, `activationToken(id, token)`
- **NotificationCenter**
  - `shown: real` (readonly, 0..1, spring driven); child objectName: `ncGesture` (open), `ncCloseGesture` (swipe up
    from the bottom edge), `ncSheet`, `ncClearAll`, `ncEmpty`, `ncHandle`
- **NotificationBanners**
  - `dwell` (ms, default 5000), `active`, `current`, `expanded`, `restY`; child objectName `banner`
- **LockScreenNotifications** (ListView, `style: "material" | "dark"`)
- Building blocks: `NotificationCard`, `NotificationRow` (swipe left: Mute / Clear), `NotificationGroup`
  (stack, tap to expand, Show Less / Clear All), `NotificationIcon`, `NotificationActions` (singleton:
  `open(notification, originItem)`, `relativeTime(date)`, `weighted(font, weight)`)

## ShellState

Reads: locked, ncOpen, ncProgress, doNotDisturb, foregroundAppId, setupComplete

Writes: ncOpen, ncProgress; launchOrigin, launchingAppId right before AppModel.launch when a tapped notification opens its app

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Behavior

- Banner: drops in on a material with a spring, follows the finger 1:1, swipe up (or fling) dismisses,
  pull down opens the full text and action buttons, tap opens the app, auto-leaves after `dwell`
  (not while touched/open, never when critical). A newer banner pushes the old one out; a replaced
  notification updates the banner in place. Not shown while locked, while the center is open or being
  pulled, or for the app that is already in front. A haptic tick plays unless `suppress-sound`.
- Center: pull from the top-left, the sheet tracks the finger 1:1 (travel = screen height), release hands the
  finger velocity to a spring; open or close with a flick or past 25 %. Swipe up from the bottom edge closes it
  the same way. Disabled while locked.
- Lists group by app; the stack shows the edges of older cards, tap expands it with a spring.
  Swipe a card left to reveal Mute / Clear, far or fast swipes clear it. Swiping a collapsed stack clears the group.

## Acceptance criteria

- [x] org.freedesktop.Notifications server on the session bus (C++ in modules/notifications/src, mock: in-process only)
- [x] `notify-send` shows a banner that auto-dismisses; swipe up dismisses; tap launches the app
- [x] Pull from top-left opens the center; disabled while locked (tests exist)
- [x] Grouping by app, clear all
- [x] Screens: `banner.png`, `nc.png`, `lock-notifications.png` (+ `-dark`, `banner-pulled.png`, `nc-mid.png`)
- [x] `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L notifications` passes with no QML warnings
- [x] Existing tests keep passing; new ones: private-bus D-Bus round trip (`tst_notifications_dbus.cpp`), gestures and lists (`tst_notifications.qml`)

## iOS behaviors

- [x] Banners slide down on a material, swipe-to-dismiss, pull down to expand
- [x] Center shows lock-screen style list with clock
- [x] Group by app with expand
- [x] Swipe left on a notification -> mute/clear
- [x] DND suppresses banners (critical passes)
- [ ] Unlock-and-open from the lock screen (needs a core-request, see docs/core-requests/notifications.md)
- [ ] Badge counts drawn on home screen icons (API ready: `badgeCount`, `badges`; homescreen owns the drawing)

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L notifications --output-on-failure
notify-send -a Chat -h string:desktop-entry:org.example.Chat "Alex" "See you at 8?"   # real session
build/bin/tessera-shot --script '[{"js":"NotificationStore.notify(\"Messages\",\"Alex\",\"See you at 8?\",\"mail-unread\",\"org.tessera.mock.messages\")","imports":["Tessera.Notifications"]},{"wait":1100}]' --out modules/notifications/screens/banner.png
build/bin/tessera-shot --state '{"ncOpen":true}' --out modules/notifications/screens/nc.png
build/bin/tessera-shot --state '{"locked":true}' --script '[{"js":"NotificationStore.notify(\"Messages\",\"Alex\",\"See you at 8?\",\"mail-unread\",\"\")","imports":["Tessera.Notifications"]},{"wait":900}]' --out modules/notifications/screens/lock-notifications.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
