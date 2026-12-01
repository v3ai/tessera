# Kit requests from Messages

## 1. Multi-line text input with a growing height (`KitTextArea`)
* **What**: styled multi-line editor that grows with its content up to `maxLines` and then scrolls,
  with a placeholder and cursor-follow.
* **Why**: Messages has a local `InputBar` (Flickable + TextEdit); Notes and Mail need the same.
* **API**: `KitTextArea { text; placeholder; maxLines: 5; readonly contentHeight; onAccepted }`.

## 2. Kit `SwipeActions`: TypeError when destroyed
* **What**: `SwipeActions.qml:74` (`height: parent.height` of the action buttons in the `Repeater`)
  logs "Cannot read property 'height' of null" when a SwipeActions item is destroyed (row removed
  from a model). Every ctest fails on that text. Messages empties `actions` in `Component.onDestruction`
  as a workaround.
* **Fix**: `height: parent ? parent.height : 0`, or anchor the buttons to the Row.

## 3. Leading swipe actions
* **What**: `SwipeActions.leadingActions` (drag right), e.g. Pin / Mark unread.
* **Why**: the reference list pin gesture; Messages uses the long-press menu instead.

## 4. `GroupedListView`: keep keyboard focus
* **What**: with a text field in the list `header`, the first delegate created after a filter change
  becomes the view's current item and steals the active focus. Messages sets `currentIndex: -1`.
  A `GroupedListView.currentIndex: -1` default (or `keyNavigationEnabled: false`) would avoid it.
* Also: a `headerComponent`-style search slot that does not scroll away would be handy for pages that
  filter live.

## 5. Search field that collapses with the large title
* **What**: Page-level support for the search field in the large-title header (hide on scroll,
  reveal on pull), instead of putting it into the list header.

## 6. Keyboard-aware inset
* **What**: `KitTheme.keyboardHeight` / `AppWindow.keyboardVisible` so chat style pages can drop the
  home-indicator padding of the input bar while the keyboard is open (today `safeBottom` stays).

## 7. Qt "QUnifiedTimer::stopAnimationDriver: driver is not running" in tests
* **What**: a `ListView` + delegates inside a `Sheet` that is presented and dismissed repeatedly in
  one QML test process logs this warning (QWARN, fails the ctest regex). Reproduces without any
  app code but is hard to isolate; Messages avoids it by using a `Flickable` + `Repeater` in the sheet.
  The Kit overlay tests may want a check with a long list inside a Sheet.

## 8. Notification activation (app not running)
* **Done in the app**: while Messages runs it subscribes to the notification server's
  `ActionInvoked(id, "default")` and opens the thread, and closes the notification when the thread is read.
* **What (shell)**: when the app is NOT running, a tap on a notification with
  `desktop-entry=org.tessera.Messages` and `x-tessera-conversation=<key>` must launch the app and pass the key
  (command line `--conversation=<key>`); Messages will then open that thread.

## 9. Packaging: modemmanager-qt-dev (no longer needed by Messages)
* **Resolved in the app**: Messages now talks to ModemManager with plain QtDBus and does not link
  ModemManagerQt at all, so its SMS backend no longer depends on `modemmanager-qt-dev` being in
  `makedepends` (the Phone app still uses ModemManagerQt).
* **Why it changed**: the first phone run logged
  `qt.dbus.integration: Could not connect "org.freedesktop.DBus.Properties" to onPropertiesChanged(QString, QVariantMap, QStringList)`
  from `tessera-app-messages`. That comes from inside KF6 ModemManagerQt 6.32 (pmOS
  `modemmanager-qt 6.32.0-r0`): the `ModemManager::ModemMessaging` constructor connects
  `PropertiesChanged` with the public `ModemMessaging` object as the receiver (its d-pointer has the slot;
  confirmed by disassembling the phone's `libKF6ModemManagerQt.so.6.32.0`). Nothing an app can pass fixes
  that, so Messages stopped creating `ModemMessaging`.
* **Phone (owned by nobody this wave; not changed)**: the phone's device log shows no such warning, and
  its `ModemVoice` / `Call` objects connect to their private classes. If the phone app or the services
  module ever create `ModemManager::ModemMessaging` (or `ModemManager::ModemDevice::messagingInterface()`),
  they get the same dead connection; `modules/services` already uses plain QtDBus (`MmTelephony`). Worth
  reporting upstream to KDE (modemmanager-qt, `modemmessaging.cpp`).

## 10. Receiving SMS while the app is closed
* **What**: today incoming SMS only produce a notification while Messages runs. The modem keeps them
  (they are replayed and stored on the next start, and the modem copy is deleted once saved), but the user
  is not told in between, which is the main case on a phone.
* **Proposal**: either a `--background` autostart mode of the app (no window, notifications only) started by
  the session, or a shell-side SMS notifier that shows notifications and defers storing to the app's
  history file.

## 11. Token: on-accent label colour
* **What**: `KitTheme.onAccent` (white in both schemes) for text and icons on accent / red / green fills.
  Messages has a local `MessagesTokens.onAccent` meanwhile (bubbles, send arrow, pill, tokens).

## 12. SwipeActions: leading actions, hidden buttons, full swipe (spec kit K-2)
* **What**: `SwipeActions` only reveals trailing actions, draws its buttons at rest behind the row and
  has no full-swipe commit. The spec list needs a leading Read / Unread action, a trailing Delete +
  Hide Alerts pair, buttons that exist only while the row is open, a full swipe past 60 % of the width
  that runs the outermost action with a light haptic on crossing, a rubber band past the buttons and a
  300 pt/s flick to open.
* **Meanwhile**: `apps/messages/qml/SwipeRow.qml` does all of that locally (API: `leadingActions`,
  `actions` as `[{name, text, color, icon}]`, `triggered(name)`, `open(side)`, `close()`, `offset`).
  Proposed for the Kit with the same API; Contacts and Mail could use it too.

## 13. App runner: URI arguments, single instance, non-animated push (spec R-1 / R-2)
* **What**: (a) the `.desktop` file needs `MimeType=x-scheme-handler/sms;x-scheme-handler/smsto;` and
  `Exec=... %u`; (b) the runner should forward a URI to the already running instance (D-Bus activation
  or a local socket) and emit a signal in QML instead of starting a second process; (c)
  `NavigationStack.push(..., { animated: false })` so a link opens straight into the thread.
* **Meanwhile**: Messages reads `sms:` / `smsto:` / `--conversation=` from `QCoreApplication::arguments()`
  and `TESSERA_APP_ARGS` at start (`MessagesService.launchArgument()`), and pushes with the normal
  animation.

## 14. Shared mock address book (spec K-1)
* **What**: the fictional address book is now one vCard file, copied byte for byte into
  `apps/messages/assets/` and `apps/contacts/assets/`. It belongs in the Kit (for example
  `Tessera.Kit` resource `:/qt/qml/Tessera/Kit/mock/contacts.vcf`) so Phone and Mail can show the same
  people.

## 15. Neutral avatar for unknown numbers / plain list background
* **What**: `Avatar` could take `known: false` and draw the neutral gray gradient with a person glyph
  (Messages draws it in `PersonAvatar.qml`). `GroupedListView` always paints `groupedBackground` behind
  its rows and in the overscroll areas; a plain list (`inset: false`) should use `background`. Messages
  covers it with its own rectangle meanwhile.
