# Core requests: kit controls (apps/kit, docs/specs/kit-controls.md)

## Share control tokens and presets with the shell (spec task C-1)
- Status: presets done (core Motion has `press thumb lens popIn popOut`; they are in KitMotion's shared block). Open: the colour tokens `thumbColor`, `segmentThumb`, `thumbShadow` (core's `controlFill` has the same values as the Kit's `secondaryFill` alias but another form).
- Need: add to `modules/core/qml/Theme.qml` the control tokens `controlFill`, `thumbColor`,
  `segmentThumb`, `thumbShadow` (two layers: 0/3/8 rgba(0,0,0,0.15) + 0/3/1 rgba(0,0,0,0.06), dark
  alpha x1.6) and to `Motion.qml` the presets `press` {0.22, 0.75}, `thumb` {0.35, 0.72},
  `lens` {0.30, 0.65}, `popIn` {0.38, 0.80}.
- Why: Control Center toggles and the Kit switch / slider should look and move the same.
- Proposed API: the names above, same values as the Kit-only block in `apps/kit/qml/KitTheme.qml`
  / `KitMotion.qml` ("Controls, menus, overlays" section).
- Workaround meanwhile: the Kit defines them outside its `@shared-tokens` block. Once core has
  them, the Kit lines move into the shared block (`kit.token_sync` keeps them identical).

## Share targets: discovery and launch with a payload (spec task S-1)
- Status: open
- Need: `.desktop` key `X-Tessera-Share=text;url;image;file`, an `org.tessera.Share` D-Bus
  method `Share(targetAppId, mime, payload)` that launches or activates the target with the
  payload, and a list method the Kit share sheet can call outside mock mode.
- Why: a system-wide share sheet (spec section 15) instead of per-app copies.
- Workaround meanwhile: none yet (the share sheet is P2 and not built).

## apps/cmake: QML of apps is not recompiled when a Kit type changes
- Status: open
- Need: make the qmlcachegen (AOT) step of every app depend on the Kit module's type
  information (`build/qml/Tessera/Kit/*.qmltypes` / the Kit QML files).
- Why: after `Stepper.value` changed from `int` to `real`, an incremental build kept the
  contacts app's old compiled `EditSheet.qml`; `onValueModified: sheet.bdMonth = value` then read
  the wrong property and wrote 0 (test failure only on incremental builds, gone after touching
  the app's QML or a clean build).
- Proposed API: in `tessera_add_app`, add the Kit qmltypes/QML files as dependencies of the app's
  qmlcache targets (or `DEPENDENCIES Tessera.Kit` on `qt_add_qml_module` if that is enough).
- Workaround meanwhile: `touch apps/*/qml/*.qml` or `rm -rf build` after pulling Kit changes.

## Notes for app owners (no core change; please pick up in your apps)
- `Slider.jumpToTap`: the spec default is `false` (only the thumb starts a drag, drags are
  relative). The Kit keeps `true` for now because two app tests rely on tapping the track:
  `apps/music` (`volumeSlider`, a tap at 25 % must set the volume: set `jumpToTap: true`, it is a
  media control) and `apps/settings` (`test_volumeSliderFollowsTheFinger` presses at 10 % of the
  track: press on the thumb instead). When both are done the Kit flips the default to `false`.
- `ListRow` trailing controls now receive their own presses (spec B10). The weather app can drop
  its `selectable: false` workaround (kit-weather.md item 8).
- `Alert` no longer vibrates by default (spec 2.4); set `haptic: "warning"` where it matters.
  Actions may carry `role: "cancel" | "primary"`; `bold` still marks the primary action.
- `Stepper` values are `real` now (integer callers keep working) and change on touch-down with
  autorepeat; `editingFinished()` fires on release.
- `Sheet`: taps on empty parts of an open sheet's body still fall through to the page below
  (`KitDragFilter.takesEmptyPresses: false`), because `apps/calculator`
  `test_historyClearAndEmptyState` taps keypad keys underneath the open history sheet. Once that
  test closes the sheet first (or taps through `engine`), the Kit will make the whole sheet opaque
  to touches. Tests that run a sheet without an `AppWindow` (contacts, calendar) leave it under the
  page's nav bar; the sheet header keeps its old geometry (Done centre 44 pt from the top) so they
  keep passing, but wrapping the test stack in an `AppWindow` would be more faithful.
- The spec's `WheelPicker` ships as `KitWheelPicker`: `apps/clock` has its own
  `WheelPicker.qml`, and an explicitly imported `Tessera.Kit` type of the same name wins over the
  app's own file, which broke the clock. When the clock moves to the Kit drum (or renames its
  file), the Kit can add a `WheelPicker` alias.
- `ListRow.contextMenu` / `contextMenuItems` give a row the full context menu (0.15 s squeeze,
  0.5 s lift with a preview, same-finger scrubbing). Rows that keep calling
  `menu.popupFrom(row, x, y)` from `onLongPressed` get scrubbing too, but no preview; moving
  10 pt before the hold commits now cancels `longPressed`.
- `KitButton` now has `size` (mini 28 / small 34 / medium 40 / large 50), capsule shapes and
  the `gray`, `glass` and `prominentGlass` styles. The default size keeps the earlier look
  (large for filled / tinted, medium for plain, small with `compact: true`) instead of the
  spec's medium, so existing screens do not shrink; pass `size` explicitly in new code.
- `Sheet.detents` still defaults to `["medium", "large"]`, not the spec's `["large"]`: these
  callers pass no `detents` and would change behaviour (their tests present at medium or tap
  content that is only on screen at medium): kitgallery PresentationPage, reminders
  DetailsSheet, calculator CalculatorView, photos PhotoActions (two sheets) and PhotoViewer,
  files InfoSheet. Owners: pass `detents` explicitly (`["medium", "large"]` to keep today's
  behaviour); once all do, the default can flip to `["large"]` in the Kit.
- Sheets below large now float (8 pt inset, 32 pt corners, panel shadow) and the page behind a
  large sheet recedes (`AppWindow.recession`, scale (W - 24) / W, 6 pt down). Rounded top
  corners on the receded page are not drawn yet (would need a layer on `contentRoot`).
