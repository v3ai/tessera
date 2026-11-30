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

## 8. Notification activation
* **What (shell)**: when a notification with `desktop-entry=org.tessera.Messages` and
  `x-tessera-conversation=<key>` is tapped, launch/raise the app and pass the key (command line
  `--conversation=<key>` or an `ActivationToken`/D-Bus `ActionInvoked` back to the app). Messages
  can then open that thread.
