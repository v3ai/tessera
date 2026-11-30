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
9. **Launch with a number.** Phone has no entry point to open the keypad with a number (`tel:` URLs from Contacts /
   Messages). Proposed: `.desktop` `MimeType=x-scheme-handler/tel` and an argument `tel:<number>` that fills the
   keypad (Phone would then handle it in `PhoneRoot`).
10. **Audio routing.** Mute and speaker call callaudiod directly (`MuteMic`, `EnableSpeaker`); the shell already
    owns `SelectMode`. If the shell prefers to be the single caller, expose these two as settings-store keys.
11. **Call screen vs. the shell's call overlay (blocker for the device).** The shell's `CallOverlay` (slot z 55) shows
    `InCallScreen` whenever `Telephony.callState` is not idle, which includes outgoing and held calls the app placed
    itself. App windows sit at z 20, so on a real phone Phone's own call screen is hidden under the shell's and there are
    two in-call UIs with independent mute / speaker / hold state. Proposed: while `org.tessera.Phone` is focused and owns
    the call, the shell shows only its pill (or hands the in-call UI to the app), or the app drops its call screen on a
    device and keeps it for mock mode. Until then Phone keeps its screen for mock mode and as a fallback; mute and speaker
    follow callaudiod's `MicState` / `SpeakerState`, so both UIs show the same state.
12. **Call waiting.** Phone shows only the call in progress (active > held > dialing); a waiting or second incoming call
    never replaces it and is left to the shell, which implements hold-and-accept / hang-up-and-accept. Phone does not log a
    waiting call that is rejected without ever becoming current.
13. **SwipeActions: action row at rest.** The action buttons are drawn under the row face even when it is not swiped, which
    leaves a coloured fringe on rounded section corners. Phone's `PhoneSwipe` hides the row while `revealed < 0.5`; the Kit
    version should do the same.
14. **Service codes (`*#06#`, `*100#`).** Phone refuses them ("Service codes are not supported") instead of placing a voice
    call; routing them to ModemManager's `Modem3gpp.Ussd` needs a small UI for the session (reply / cancel).
