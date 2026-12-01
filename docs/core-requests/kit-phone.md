# Kit / shell requests from Phone

## Kit

1. **SwipeActions: TypeError while a row is destroyed.** `SwipeActions.qml` line 74 (`height: parent.height` in
   the action button delegate) logs `TypeError: Cannot read property 'height' of null` whenever a swiped
   row is removed from a model, which fails every test that deletes a row. Proposed: `height: parent ? parent.height : 0`.
   Phone ships a local copy (`qml/PhoneSwipe.qml`) with that one line changed; switch back when fixed.
2. **TabBar: app-local glyphs.** `TabBar` only takes icon names. Phone needs the keypad and voicemail glyphs and has a
   local `PhoneTabBar` that accepts `glyph` (SVG path). Proposed: let the model entry carry `path` next to `icon`.
3. **Icons.** Missing in `KitIcons.js`: `phone` (handset), `keypad` (3 x 3 dots + 1), `voicemail`, `mic-off`, `speaker`,
   `pause`, `backspace`, `arrow-up-right` (outgoing). Paths are in `apps/phone/qml/PhoneGlyphs.js`, take what you like.
   `ContextMenu` items also need a `phone` icon; Phone leaves the icon off its "Call" entries for now.
4. **GroupedListView: row `index` is passed once.** `rowDelegate.createObject(cell, { model, index })` hands the row a
   plain number, so after an incremental model change (rows removed above) a row keeps its old `index`
   (`objectName: "x" + index`, anything bound to it goes stale). Phone resets its filtered contact model instead.
   Proposed: bind `index` (e.g. `Binding` on the created row) or create rows through a real delegate.
5. **GroupedListView: `DelegateModel::cancel: index out range`** is logged once when a filtered model shrinks quickly
   (10 -> 1 rows) while delegates are still being created; harmless but it fails a QML test. It did not reproduce
   after the final test layout, noted for the Kit owner.
6. **Overlays / springs and test teardown.** Destroying a page while a `KitSpring` is still running prints
   `QUnifiedTimer::stopAnimationDriver: driver is not running` (a Qt warning attributed to the next test), which fails
   the test. Phone's tests wait for springs to come to rest in `cleanup()`. A `KitSpring` that stops itself when its
   owner is being destroyed would remove the need.
7. **Page: centred bar content.** Phone puts a `SegmentedControl` into the bar by parenting it to the `Page`
   (z 20, y centred in `navBarHeight`). A `titleContent` slot on `Page` would make this official.

## Shell / other apps

8. **Missed calls while the app is closed.** The shell shows incoming calls; Phone only logs a call when it runs. For a
   complete Recents the shell (or a small service) should append finished calls to a shared log, e.g.
   `$XDG_DATA_HOME/tessera/calls.json` (JSON array of `{number, direction, time, duration}`), which Phone would merge.
   Until then Recents only contains calls seen while the app was running.
9. **Launch with a number (spec R-1, R-2).** Phone handles `tel:<number>` (fills the keypad) and
   `tel:<number>?call=1` (dials) in `PhoneRoot.handleUri(uri)`. Missing: (a) `tessera_add_app(... MIME_TYPES
   "x-scheme-handler/tel;")` writing `MimeType=` and `Exec=... %u` into the generated `.desktop` files (R-1);
   (b) `KitApp.launchUri` + `uriRequested(uri)` from the app runner, with a second process forwarding its URI to the
   running one (R-2). Workaround: `PhoneLinks.launchUri` reads the first `tel:` command line argument at start; a
   running instance does not receive later URIs. When R-2 lands, connect `uriRequested` to `handleUri`.
10. **Audio routing.** Mute and speaker call callaudiod directly (`MuteMic`, `EnableSpeaker`); the shell already
    owns `SelectMode`. If the shell prefers to be the single caller, expose these two as settings-store keys.
11. **Call screen vs. the shell's call overlay (spec S-1b).** Phone now follows the spec: with
    `TESSERA_SHELL_CALL_UI=1` in its environment it never presents its own call screen (placing a call only dials).
    Needed from core: `AppModel.launch` exports `TESSERA_SHELL_CALL_UI=1` to apps (S-1b). Until then a device shows both
    UIs as before. Also needed: a way for an app to bring up the shell's call UI (e.g. D-Bus
    `org.tessera.Shell.ShowCall()` or a settings-store key) so the green "Touch to return to call" banner can work in
    that mode; until then the banner only exists when the app draws its own call screen.
12. **Call waiting.** Phone shows only the call in progress (active > held > dialing); a waiting or second incoming call
    never replaces it and is left to the shell, which implements hold-and-accept / hang-up-and-accept. Phone does not log a
    waiting call that is rejected without ever becoming current.
13. **SwipeActions: action row at rest.** The action buttons are drawn under the row face even when it is not swiped, which
    leaves a coloured fringe on rounded section corners. Phone's `PhoneSwipe` hides the row while `revealed < 0.5`; the Kit
    version should do the same.
14. **Service codes (`*#06#`, `*100#`).** Phone refuses them ("Service codes are not supported") instead of placing a voice
    call; routing them to ModemManager's `Modem3gpp.Ussd` needs a small UI for the session (reply / cancel).
15. **Shared mock address book (spec K-1).** Phone reads a local copy of the shared mock book,
    `apps/phone/assets/mock-contacts.vcf` (the same 37 people, uids `mock-01..37` and numbers as the Contacts app's
    mock, plus a My Card "Sam Rivera"). Proposed: the Kit ships `apps/kit/assets/mock-contacts.vcf` and exposes
    `KitMock.contactsPath`; Phone then deletes its copy and points `ContactStore` at it.

## Kit (new)

16. **Design tokens Phone keeps locally** (`apps/phone/qml/PhoneTokens.qml`): keypad key fills
    (`#E5E5EA` / `#BDBDC2` light, `#333335` / `#737377` dark), call screen gradient and button fills, the neutral avatar
    gradient, row metrics (60 pt phone rows, 40 pt avatar, 28 pt info disc), digit / letters / tab label fonts. Proposed:
    `KitTheme.keyFill` / `keyFillPressed`, `KitTheme.avatarGradient`, and font tokens for 10 pt tab labels and 40 pt light
    numerals; Phone switches over when they exist.
17. **Neutral Avatar (spec K-2).** Phone draws its own initials / silhouette avatar on the gray gradient
    (`PersonAvatar.qml`). Proposed: `Avatar { tone: "neutral"; given; family }` in the Kit, with a silhouette when there
    is no name.
18. **Page: hide the inline title.** Recents puts its segmented control in the bar (item 7) and hides the Page's inline
    title by finding the child named `inlineTitle`. A `titleContent` slot that replaces the inline title would remove both
    hacks.
19. **Sticky section headers in lists under a translucent bar.** Contacts section headers in Phone are not sticky: a
    `ListView` sticky header sits under the Page's bar. A Kit list that pins headers below `headerHeight` would fix this
    for Phone and Contacts.
20. **Share sheet.** "Share Contact" copies a vCard to the clipboard and shows a "Contact copied" toast. A Kit share sheet
    (targets: Messages, Mail, Nearby share, Copy) would replace that.
21. **Double click on rows.** Two quick taps on two different rows (QtTest clicks without a pause, or a fast user) reach the
    second `MouseArea` as a double click and its `clicked` is not emitted. Kit rows (`ListRow`) could handle
    `onDoubleClicked` as a second click; Phone's tests pause between such taps.
