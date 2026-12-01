# Core requests from the Kit foundations work (apps/kit)

The Kit implements the foundations spec (docs/specs/foundations.md) and the Kit side of the
motion spec (docs/specs/motion.md) ahead of core. Because KitTheme / KitMotion share a verbatim
block with `modules/core/qml/Theme.qml` / `Motion.qml` (ctest `kit.token_sync`), every token whose
value or form changed moved **out** of the shared block into a Kit-only section. When core lands the
same values, the lines can move back.

## Adopt the foundations type ramp, colour set and shape tokens in Theme (F-2, F-5, F-6, F-9, F-13)
- Status: done: core Theme has the colour set, the type-ramp helpers and the font tokens; KitTheme now copies them in its `@shared-tokens` block (130 lines with KitMotion), so `Theme._kitPrevious` can be deleted (docs/core-requests/core.md "Kit adopts the new shared token block").
- Need: core `Theme` with the same values the Kit now has (all from the spec, no Kit-specific numbers):
  - 12 x 11 text-size table (`LiveSettings.textStep` 0..11, `accessibility.largerText` unlocks 7..11),
    Inter tracking curve from the final size (half for the Display cut), one-step Bold Text,
    `Theme.weight()`, `Theme.leading.*`, `Theme.textStyle()`, `Theme.scaled()`, `Theme.isAccessibilitySize`.
  - Colour set of spec 4.2-4.7 with Increase Contrast (`accessibility.increaseContrast`) and elevated
    backgrounds (`bg(name, elevated)` in the Kit), palette hues incl. mint / cyan / brown and gray2..6.
  - `radius.groupedCard/alert/menu/capsule()/concentric()`, `hairline` = one physical pixel,
    bottom safe area 34.
- Why: shell and apps should render the same hues, the same text sizes at every step, and the same
  contrast variants; today the shell still uses the old single-multiplier scale (Caption 2 = 9 pt at
  the smallest step) and its own hues, so a Kit app next to Control Center shows a slightly different blue.
- Proposed API: as in foundations spec 3.9 / 4 / 6.3. Kit reference implementation:
  `apps/kit/qml/KitTheme.qml` (`textStyle`, `weight`, `tracking`, `bg`, `_bgTable`, palette) and the
  table in `apps/kit/src/kitsettings.cpp` (`KitSettings::tableSize/tableLeading`).
- Workaround meanwhile: the Kit block holds only the unchanged lines (label, background, accent,
  dimmer, font families, spacing, margin); `apps/kit/tests/check-tokens.sh` accepts a block of >= 16
  lines instead of > 40. Note: `QML reserves on* property names`, so the spec's `onAccent` is
  `accentForeground` / `foregroundOn(color)` in the Kit; core will hit the same.

## Motion presets push / page / bounceBack / momentum / fade (C5)
- Status: done: core Motion has them; they are in KitMotion's shared block.
- Need: the five presets of motion spec 2.3 in `Motion.qml` (inside the shared block).
- Why: the Kit uses them (`KitMotion.push` for navigation, `fade` for every reduce-motion
  replacement, `momentum` for flung sheet dismissals, `bounceBack` for scroll edges).
- Proposed API: `readonly property var push: ({ response: 0.42, dampingFraction: 1.00 })` etc.
- Workaround meanwhile: defined in `KitMotion.qml` below the shared block; move them in when core has them.

## settings.json keys read by apps (docs/SETTINGS-KEYS.md)
- Status: open
- Need: document the keys the Kit now reads live: `display.textSize` 0..11 (7..11 only with
  `accessibility.largerText`), `accessibility.reduceTransparency`, `accessibility.increaseContrast`,
  `accessibility.buttonShapes`, `accessibility.onOffLabels`, `accessibility.differentiateWithoutColor`.
  The Settings app (F-11) writes them.
- Why: SETTINGS-KEYS.md is the contract between Settings, the shell and apps.
- Workaround meanwhile: KitSettings reads them with defaults (all off, text size 3).

## Test switch for instant animations (C1)
- Status: open (Kit side done)
- Need: `Session.instantAnimations` / env `TESSERA_INSTANT_ANIMATIONS=1` in core as in motion spec 7.1.
- Why: tests used reduce motion as a speed-up; reduce motion is now a cross-fade, not a jump.
- Kit side: `KitSettings.instantAnimations` (env `TESSERA_INSTANT_ANIMATIONS=1`) makes `KitSpring`
  jump and `KitMotion` durations 0; reduce motion clamps damping to >= 1 and components cross-fade.
