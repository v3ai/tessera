# Requests and notes from the Kit navigation / lists work (impl/kit-nav)

Spec: docs/specs/kit-nav.md. Everything below is outside apps/kit, or a heads-up for app owners.

## 1. Messages: swipe test assumes the old action order (app owner)
* **What**: `SwipeActions` now puts `actions[0]` at the trailing edge (spec 7.2, bug B5): the
  edge-most button is the one that expands on a full swipe. `apps/messages/tests/tst_messages.qml`
  `test_swipeRevealsActionsAndReadToggles` taps `393 - 30` expecting "Read" there; with
  `actions: [Delete, Read]` Delete is now at the edge and Read sits next to it.
* **Why**: Messages' own order (Delete first, Delete at the edge) now matches the reference; only
  the test's tap position is stale. `app.messages.tst_messages` fails until it is updated.
* **Fix**: tap `swipeAction_read` by objectName (or `393 - 74 - 30`). Same check for every app
  with two or more trailing actions: list them in edge-first order.

## 2. Gallery coverage (apps/kitgallery owner, spec K-P1-10)
* Kit screenshots for this work live in `apps/kit/screens/` and are made by
  `apps/kit/screens/make-screens.sh` from scene files (`apps/kit/screens/scenes/*.qml`) that the
  kitgallery binary loads in screenshot mode through `TESSERA_APP_SHOT_QML` (apps/kit/runner).
* Please add gallery pages for: tab view (`TabView`/`Tab`), toolbar (`Page.toolbar`), leading +
  destructive swipe rows, empty-state kinds; and give the gallery's navigation demo page
  `objectName: "navigationPage"`.

## 3. Apps: switch local copies to Kit (spec A-P1-1..9, app owners)
* `TabView` replaces hand-made tab containers (clock's four stacks, phone's `PhoneTabBar`, photos'
  tab slide workaround -> `hidesTabBar`, music's `MusicTabBar`). `TabBar` keeps its old strip
  look by default; `floating: true` gives the new capsule.
* `SwipeActions` now has `leadingActions`, icons, `style: "destructive"`, `confirm` and safe
  teardown: local `SwipeRow`/`PhoneSwipe`/`RowSwipe`/`LibrarySwipe` copies and the Messages
  `Component.onDestruction` workaround (kit-messages.md 2, 3) can go.
* `EmptyState` titles are now secondary 17 pt text (spec 8); check app screenshots.

## 4. Shell (spec S-P2-1..3)
* **S-P2-1 status-bar tap scrolls to top**: the shell forwards a status-bar tap to the focused
  app; `AppWindow` would expose `scrollToTopRequested()` and the Kit routes it to
  `currentPage.scrollToTop(true)` (already animated).
* **S-P2-2 reduce transparency**: a `reduceTransparency` key in `shell.conf` read by
  `KitSettings`; floating surfaces would then use opaque fills.
* **S-P2-3 keyboard inset**: expose the keyboard height to apps. The toolbar currently rides the
  keyboard through `Qt.inputMethod.visible` (window shrink) only.

## 5. Token notes
* `KitTheme.tabBarHeight` stays 49 (classic strip used by apps); the floating capsule uses the new
  `tabCapsuleHeight` (62).
* The spec's `onAccent` colour token is `labelOnAccent`: QML treats `on<Upper>` property names as
  signal handlers.
* New tokens (`barButtonSize`, `floatingInset`, `bottomBarHeight`, `touchSlop`, `surfaceFill`,
  `barFill`, ...) are Kit-only and not part of the block shared with Tessera.Core.
* Card radius: kit-nav says 26, apps-system K6 says 20; not changed here (K-P1-3 visual refresh
  not done), needs a decision.
* `Page.scrollToTop()` stays instant by default for existing callers; `scrollToTop(true)` animates.
