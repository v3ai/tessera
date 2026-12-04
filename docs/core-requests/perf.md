# Core requests: perf (ahead-of-time QML typing)

## 1. Typed Theme groups (spacing, elevated, dim): needs the Kit token check to follow

What: `Theme.spacing`, `Theme.elevated` and `Theme.dim` are anonymous `QtObject`s, so
qmlcachegen sees them as plain `QObject` ("Cannot load property s from Theme::spacing with type
QObject"). Every binding that reads `Theme.spacing.m` (about 250 in modules/ and shell/, more in
apps) stays in the interpreter. The other groups (radius, safeArea, iconSize, grid, folder, badge,
veil, call, cc, keyboard, edge, glass, leading, fixed.leading, shadow, wallpaperTextShadow) are
already declared as inline components in `Theme.qml` (`component TRadius: QtObject {...}` +
`readonly property TRadius radius: TRadius {}`) and compile.

Why not done: `apps/kit/tests/check-tokens.sh` (ctest `kit.token_sync`) requires the shared block of
`KitTheme.qml` to match `Theme.qml` line by line inside `readonly property QtObject NAME: QtObject {`
groups, and the same for `_pick`, `_rgb`, `bg`, `weight`, `tracking`, `textSize` ... as plain
untyped functions. Converting those groups, or typing those functions, fails the test, and I may
not touch `apps/`.

Proposed: teach `check-tokens.sh` the typed form (`component TName: QtObject {` followed by
`readonly property TName name: TName {}` counts as the group `.name`), mirror the same inline
components in `KitTheme.qml`, then convert `spacing`, `elevated` and `dim` in `Theme.qml`
(mechanical, same as the other groups). Typed signatures for `_pick`, `_rgb` (`a: real`, callers
pass 3 or 4 arguments, so they need `NaN`/explicit alpha), `weight`, `tracking` and `textSize`
can follow in the same change. Expected gain: about 250 more compiled bindings in modules/.

## 2. Build options

No CMake option is needed: `.aotstats` are already emitted by the build. Optional: a
`QT_QML_GENERATE_AOTSTATS` summary target in `cmake/` would make the numbers easy to track in CI
(`scripts/` could ship the aotstats summariser).
