# Requests and notes from the Kit device-fix work (impl2/kit)

Everything below is outside apps/kit: heads-ups for app owners and core.

## 1. App types that redeclare a base member (all app owners)
- Status: open (one line per finding in `apps/kit/tests/member-overrides-allow.txt`)
- What: ctest `apps.no_member_overrides` (`build/bin/tessera-qml-overrides`) creates every type
  of every `TesseraApp.*` module and lists QML properties / functions that shadow a member of
  their base. On the phone (Qt 6.12) every one of them logs "Member X of the object Y overrides a
  member of the base object", and a redeclared `enabled` breaks `enabled: false` (taps still go
  through). The device logs showed these for GlyphButton, RoundButton, StartPage.palette and
  QQuickPinchArea (photos).
- Fix: drop the redeclaration and use the base member (`Item.enabled` for input and dimming,
  `opacity: enabled ? 1 : 0.4`); rename non-Item meanings (`palette` -> `colors`/`swatches`,
  `update()` -> `refresh()`); for a `Page` subclass set `bottomInset: ...` / `hidesTabBar: ...`
  instead of declaring them again; replace `PinchArea` with `PinchHandler` (or keep PinchArea
  and do not set `enabled` on it; Qt itself warns about its C++ `enabled`). Then delete the
  line from the allow file; the test prints "fixed (remove from the allow list)" for stale lines
  and fails on any new finding.
- Current list: browser (ReaderView/StartPage.palette), camera (PinchArea), clock
  (RoundButton.enabled), contacts (DetailPage.subtitle, QuickAction.enabled), files (BarButton
  .enabled, *Page.bottomInset / hidesTabBar), music (GlyphButton/PillButton/PlayShuffle.enabled,
  NowPlayingCard.palette), notes (GlyphButton.enabled), phone (ActionTile.enabled, ContactsPage's
  EmptyState.query), photos (PinchArea), settings (NotificationsPage.palette), weather
  (DetailChart's MouseArea `update()`).

## 2. Settings: the wait before tapping a search result can go (settings owner)
- Status: open
- What: `apps/settings/tests/tst_settings.qml` `test_searchRecentsGroupingAndTargetHighlight`
  waits 250 ms after typing before it taps the Brightness result. The cause was in the Kit:
  GroupedList / ListSection laid their rows out at the next frame, so under load the tap was
  matched against the old geometry (the row was still at y 874 in an 807 pt window). They lay out
  synchronously now (`KitLayout.immediate`). With the wait removed the test passed 24/24 and
  2 x 32 parallel runs; delete the `wait(250)` and its comment.

## 3. Core: `Theme._kitPrevious` can be deleted (core owner)
- Status: done (deleted in the integration)
- What: KitTheme's `@shared-tokens` block now copies the current Theme.qml lines (labels,
  backgrounds incl. `elevated` and `bg()`, fills, separators, palette, `accentNames` + `accent`,
  dimming layers, type helpers and font tokens, spacing) and KitMotion's the new presets.
  `kit.token_sync` passes with `_kitPrevious` removed from Theme.qml (checked against a copy of
  Theme.qml without it). Mark "Kit adopts the new shared token block" in core.md done.
