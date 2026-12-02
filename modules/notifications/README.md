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
`ActivationToken`). The name is requested with REPLACE_EXISTING and without DO_NOT_QUEUE: an
activatable daemon (mako, dunst, xfce4-notifyd) that got there first is replaced when it allows it,
otherwise Tessera waits in the queue and `backend` flips from "local" to "dbus" the moment the name
is ours (and back if it is lost). If the bus is missing it logs a warning and keeps working
in-process (QML and tests still work, only outside apps cannot reach it). In mock mode nothing
touches the bus. `CloseNotification` of an unknown id returns a D-Bus error, as the spec asks.
`ActivationToken` is a placeholder (random UUID) until the compositor implements xdg_activation_v1
(see docs/core-requests/notifications.md).

- Non-transient notifications persist to `$XDG_STATE_HOME/tessera/notifications.json`
  (default `~/.local/state/tessera/`), also the muted apps. Not written when ephemeral or mock.
- Transient notifications are banner-only: not listed, not persisted, removed after 8 s.
- `expire_timeout > 0` removes the notification after that time (reason 1). Critical
  notifications never expire. The default (-1) keeps it in the list until the user clears it.
- Bodies are plain text (no "body-markup" capability): `<3`, `x > y` and `&amp;` stay as typed. The old
  markup subset (`<b> <i> <u> <a> <img>`) is still stripped when a client sends it, and only then are
  its entities decoded. The summary is never touched. `desktop-entry` becomes `appId`.
- Pictures: `image-data` / `image_data` / `icon_data` (raw `(iiibiiay)` pixels) are decoded, scaled to at
  most 192 px and written to `$XDG_RUNTIME_DIR/tessera/notif-<id>-<n>.png` (removed with the
  notification); `image-path` and `file://` URIs (also in `app_icon`) become plain paths. The picture is
  drawn as a rounded thumbnail on the right of the card, never as the app icon. Theme icon names and
  picture files in `app_icon` are drawn in full colour on a tile (letter tile when they do not resolve);
  only `*-symbolic` names get the white glyph.
- Interruption levels: `passive` (urgency 0 or hint `x-tessera-interruption=passive`: listed, never a banner),
  `active` (default), `time-sensitive` (hint; passes Do Not Disturb unless `focus.allowTimeSensitive` is false),
  `critical` (urgency 2 or hint; passes everything, 3x dwell, `notification(Warning)` haptic). Do Not Disturb
  (`ShellState.doNotDisturb`) and muted apps keep the notification in the list (flag `silenced`) but emit no
  `banner`.
- Seen / history: a notification is *recent* until it was seen (lock screen unlocked, its banner shown, the center
  closed after being open), then it moves to the history section (`markSeen`, `markAllSeen`). A replaced notification
  with new text is recent again. Seen state and mutes persist.
- Mutes are per app (`appKey` = appId, else app name) and may be timed (`setMuted(app, untilMs)`, store clock).
- Other Tessera hints: `x-tessera-thread` (own group inside the app, key `appKey/thread`), `x-tessera-hidden-body`
  (text instead of "Notification" when previews are hidden), `x-tessera-action-destructive` /
  `x-tessera-action-auth` (lists of action keys: red / needs the unlock first).
- The list is capped at 200 entries; the oldest is closed with reason 4.

## Performance

- The Notification Center blurs its backdrop once: a core `MaterialBackdrop` captures
  `Backdrops.underlay` and blurs it (blur 1, plus the lighter ultraThin blur while a pill is
  visible); the veil, the cards, the stack peeks, the swipe buttons, the pills and the options
  menu are Materials with `backdrop` set to it, which sample it at their own position with the
  kind's saturation, shape mask and tint, the same arithmetic as a Material blurring on its own. Sliding the
  sheet then costs no offscreen pass; before, every Material re-captured and re-blurred
  (~6 passes each) on every frame. Measured with 6 groups (llvmpipe, 2.75x): opening the
  center went from 24 to 1.9 offscreen passes per frame (31 to 1.8 with stacks, history and
  pills), 52 to 29 ms per frame. Pixels match the Material version (screenshot diff: 0 pixels
  off by more than 5 %).
- Banners do the same with their own `MaterialBackdrop` (active while a banner or its outgoing
  ghost is on screen): a dropping, growing or swiped banner samples it instead of re-blurring
  every frame it moves. Banner drop-in: 4.0 -> 1.85 offscreen passes per frame; resting
  banners match the old pixels exactly.
- Without a ready backdrop (software renderer, Reduce Transparency, lists outside the center
  and the banners, such as the lock screen) such a Material blurs on its own.
  `test_centerMaterialsShareOneBlur` and `test_bannerSharesOneBlur` guard the wiring.

## Public QML API (`import Tessera.Notifications`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **NotificationStore (singleton)**
  - `model` rows {id, appId, appName, appKey, summary, body, iconName, imagePath, category, group, thread, time (Date),
    urgency (0..2), level, actions [{key,label,destructive,auth}], transient, resident, silent, seen, silenced,
    hiddenBody}; `model.get(i)`; `model.count`
  - `lockModel`: the list of the lock screen and the center: recent (unseen) groups first, newest group first, then
    the history groups (role `history`, key `<group>#history`). Transient left out.
    Roles key, groupKey, history, appId, appName, appKey, iconName, count, latestTime, latestSummary, latestBody,
    urgency, items. `groups` (every group), `recentModel`, `historyModel` have the same roles.
  - `recentCount`, `historyCount`, `silencedCount`, `markSeen(id)`, `markAllSeen()`, `clearIds(ids)`
  - `previewsMode` ("always" | "whenUnlocked" | "never"), `previewsHidden` (mode + `ShellState.locked` +
    `lockAuthenticated`)
  - `lockAuthenticated` (writable): the person at the locked phone was recognised (face match), so "When Unlocked"
    previews show on the lock screen (docs/specs/biometrics.md 7.4). The lock screen sets it; it follows
    `ShellState.lockAuthenticated` instead once core has that property (core-request CO-1) and resets on every lock
    change. Revealing cross-fades the text and springs the card to its full height; hiding is instant.
  - `count`, `badges` ({appId: n}), `totalBadge`, `badgeCount(appId)`, `backend` ("dbus"|"local"),
    `doNotDisturb` (read-only mirror of `ShellState.doNotDisturb`), `mutedApps` (list, notifies)
  - `notify(appName, summary, body, iconName, appId) -> id`
  - `post({appName, appId, summary, body, iconName, imagePath, category, urgency, actions, transient,
    resident, silent, expireTimeout, replacesId}) -> id`
  - `dismiss(id)`, `close(id, reason)`, `clear()`, `clearGroup(key)`, `get(id)`
  - `invokeAction(id, key)` (ActivationToken + ActionInvoked, then close unless resident), `activate(id)` (tap)
  - `isMuted(appKey)`, `setMuted(appKey, true | false | untilMs)`, `mutedUntil(appKey)` (0 forever, -1 not muted),
    `nowMs()` (store clock)
  - unlock and continue: `requestUnlock(id, key = "")` (remembers the tap / action, emits `unlockRequested(id)`),
    `runPending()` (the lock screen calls it after a successful unlock: `activate(id)` or `invokeAction(id, key)`),
    `dropPending()` (unlock cancelled), `pendingId`, `pendingAction`
  - signals `posted(id)` (always), `updated(id)` (replaces_id), `banner(id)` (after DND/mute), `closed(id, reason)`,
    `actionInvoked(id, key)`, `activationToken(id, token)`
- **NotificationCenter**
  - `shown: real` (readonly, 0..1, spring driven); child objectName: `ncGesture` (open), `ncCloseGesture` (swipe up
    from the bottom edge), `ncSheet`, `ncClearAll`, `ncEmpty`, `ncHandle`
- **NotificationBanners**
  - `dwell` (ms, default 5000), `active`, `current`, `expanded`, `restY`, `persistent`, `longLookItem`; child
    objectNames `banner`, `bannerGhost`
- **LockScreenNotifications** (ListView, `style: "material" | "dark"`); long press a card (500 ms) to open
  its long look (`expandedOpen`, `expandedNotification`, `expandedCardItem`, `expandedScrimItem`, `longLookItem`,
  `showExpanded(n, origin)`, `hideExpanded()`, `backdropSource`: the item blurred behind it, the lock screen
  passes its wallpaper)
- **NotificationLongLook** (spec 8): `show(notification, originItem)`, `hide()`, `isOpen`, `progress`, `actions`
  (max 4), `backdropSource`, `closeOffTop`; signals `actionTriggered(id, key)`, `bodyTapped(n, iconItem)`,
  `dismissed()`. objectNames `longLook`/`expandedModal`, `longLookBackdrop`, `expandedCard` (card + menu),
  `longLookCard`, `longLookApp`, `longLookClose`, `longLookTitle`, `longLookBody`, `longLookPicture`,
  `longLookScroll`, `longLookMenu` with rows `action.<key>`
- Building blocks: `NotificationCard` (platter: 14 pt padding, 38 pt tile and picture, up to 4 body lines,
  "Urgent" / "Time-sensitive" tag `cardTag`, muted bell `cardMuted`, `visibleLines`), `NotificationRow` (swipe left:
  Options / Clear on the material, full swipe stretches Clear (`fullSwipe`), swipe right: Open, press sinks to 0.97,
  hold 500 ms: long look; objectNames `optionsButton`, `clearButton`, `openHint`), `NotificationGroup` (stack with
  blank platters peeking out, tap to expand; header `groupTitle`, `showLess`, two-step `clearGroup` circle ->
  "Clear" capsule for 3 s), `NotificationOptionsMenu` (`optionMuteHour`, `optionMuteToday`, `optionUnmute`,
  `optionTurnOff` -> `optionTurnOffConfirm`, `optionSettings`; `LockScreenNotifications.optionsMenu`),
  `NotificationIcon`, `NotificationActions` (singleton:
  `open(notification, originItem)`, `relativeTime(date)`, `weighted(font, weight)`)

## Settings (live)

`notifications.apps` (per app Allow / Banners / Sounds) is read at post time through `LiveSettings.notificationPrefs(appId)`: Allow off drops
the notification (critical ones always pass), Banners off lists it without a banner, Sounds off marks it `silent`.
`notifications.previews` is `"always"`, `"whenUnlocked"` (default when missing) or `"never"` (old bools: true = always,
false = never). Hidden, a card shows the app name as title, "Notification" (or `x-tessera-hidden-body`) as body and no
picture (`NotificationCard.shownTitle` / `shownBody`). `focus.allowTimeSensitive` (default true) lets time-sensitive
notifications through Do Not Disturb.

## ShellState

Reads: locked, ncOpen, ncProgress, doNotDisturb, foregroundAppId, setupComplete

Writes: ncOpen, ncProgress; launchOrigin, launchingAppId right before AppModel.launch when a tapped notification opens its app; pendingLaunchAppId when a notification is tapped while locked (the lock screen launches it after the unlock)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Behavior

- Banner: 371 pt platter at x 11 (four body lines), drops in on `bannerIn` (0.42, 0.78: a slight overshoot,
  scale 0.96 -> 1 and fade over the first 30 %), leaves on `bannerOut` (0.30, 1.0), follows the finger 1:1, swipe
  up (or fling) dismisses, pull down opens the full text and action buttons, tap opens the app, auto-leaves after
  `dwell` (not while touched; an opened banner stays 2x, a critical one 3x; `notifications.apps.<app>.bannerStyle`
  = "persistent" keeps it until handled, `persistent`). A pulled-open banner dims the screen behind it: tap
  outside to send it away. A newer banner of the same app / thread (`group`) or a replaced notification updates
  the banner in place with a 1.02 bump; one of another group sends the old card off (`bannerGhost`) and drops in
  80 ms later. Not shown while locked, while the center is open or being
  pulled, or for the app that is already in front; banners that were queued meanwhile are dropped (they
  are in the lists). The arrival haptic plays unless `suppress-sound`, also while locked or with the
  center open (a screen wake needs power, see the core-requests).
- Lists: a notification of a new app lands below the existing groups (heights are known as soon as a
  group exists); rows are keyed by notification id so a new arrival never rebuilds them: a swipe in
  flight completes and a swiped-open row stays open. Long press opens the long look: the
  screen behind blurs (GL) / dims (software), the card springs (0.36, 0.82) from the row's frame to its target
  (kept on screen, never above the safe area + 8) with a header (app icon, app name, time, close button), the
  whole text (scrolls past 60 % of the screen) and the picture, and the actions in a separate `thick` menu
  platter 8 pt below (44 pt rows, destructive ones red, rows fade in one after the other). Tap the backdrop, the
  close button, swipe the card up (past 30 % or a flick) or pick an action to close it (0.30, 1.0). A banner
  pulled down 24 pt (or flicked) opens the same long look out of its frame and closes off the top with it.
  Actions are full-width rows, any number.
- Center: pull from the top-left, the sheet tracks the finger 1:1 (travel = screen height), release hands the
  finger velocity to a spring; open or close with a flick or past 25 %. Swipe up from the bottom edge closes it
  the same way. Disabled while locked.
- Lists group by app; the stack shows the edges of older cards, tap expands it with a spring.
  Swipe a card left to reveal Options / Clear; past 60 % of the width Clear stretches over the strip and letting go
  clears it (a flick clears once the card is past the buttons). Options opens the menu (timed mutes, turn off,
  settings). Swipe right opens the app. Swiping a collapsed stack clears the group. Starting a swipe on another row,
  scrolling, re-locking or closing the center closes swiped rows and collapses expanded stacks.
  Haptics follow docs/specs/motion.md 6.3: nothing on swipe away / clear / expand; `selection()` when a row settles
  open; `impact(Medium)` when a long look opens.

## Acceptance criteria

- [x] org.freedesktop.Notifications server on the session bus (C++ in modules/notifications/src, mock: in-process only)
- [x] `notify-send` shows a banner that auto-dismisses; swipe up dismisses; tap launches the app
- [x] Pull from top-left opens the center; disabled while locked (tests exist)
- [x] Grouping by app, clear all
- [x] Screens: `banner.png`, `nc.png`, `nc-dark.png`, `group-expanded.png`, `row-options.png`, `row-menu.png`,
  `row-full-swipe.png`, `lock-notifications.png` (+ `-dark`, `banner-pulled.png`, `banner-pulled-dark.png`, `nc-mid.png`, `lock-live-arrival.png`, `nc-live-arrival-dark.png`, `lock-expanded.png`, `long-look.png`, `long-look-dark.png`)
- [x] `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L notifications` passes with no QML warnings
- [x] Existing tests keep passing; new ones: private-bus D-Bus round trip (`tst_notifications_dbus.cpp`), gestures and lists (`tst_notifications.qml`)

## iOS behaviors

- [x] Banners slide down on a material, swipe-to-dismiss, pull down to expand
- [x] Center shows lock-screen style list with clock
- [x] Group by app with expand
- [x] Swipe left on a notification -> Options (timed mute, turn off, settings) / Clear; swipe right opens
- [x] DND suppresses banners (critical passes)
- [x] Unlock-and-open from the lock screen (`ShellState.pendingLaunchAppId` + `NotificationStore.requestUnlock`)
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
