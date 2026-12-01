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

## 9. Packaging: modemmanager-qt-dev
* **What**: `packaging/pmos/tessera/APKBUILD` `makedepends` must list `modemmanager-qt-dev` (and the
  runtime `modemmanager-qt` follows from the soname). Without it Messages builds with no SMS backend:
  every send fails and nothing is ever received. The build now prints a CMake WARNING in that case.

## 10. Receiving SMS while the app is closed
* **What**: today incoming SMS only produce a notification while Messages runs. The modem keeps them
  (they are replayed and stored on the next start, and the modem copy is deleted once saved), but the user
  is not told in between, which is the main case on a phone.
* **Proposal**: either a `--background` autostart mode of the app (no window, notifications only) started by
  the session, or a shell-side SMS notifier that shows notifications and defers storing to the app's
  history file.

## 11. Token: on-accent label colour
* **What**: `KitTheme.onAccent` (white in both schemes) for text and icons on accent / red fills. Messages
  uses the literal `"white"` in a few places (bubbles, avatar placeholder, send arrow).
