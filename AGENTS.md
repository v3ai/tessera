# Rules for agents working on Tessera

Many agents build Tessera in parallel, one module each. These rules keep
everyone conflict-free. Read ARCHITECTURE.md first, then your module's README.

## Workflow

1. Work in your own git worktree branched from `trunk` (the one your
   orchestrator created, or `git worktree add <dir> -b <module>/<topic> trunk`).
   Branch names: `<module>/<topic>`, e.g. `homescreen/paging`. Each worktree
   has its own `build/`; never share build directories between worktrees.
2. Touch only:
   - `modules/<module>/**` - your QML, C++, assets, tests, screenshots, README
   - `docs/core-requests/<module>.md` - what you need from core/shell/others
   Nothing else: not `modules/core`, not `shell/`, not `cmake/`, not other
   modules, not the root CMakeLists.txt. If you need a change there, write it
   in your core-request file (what, why, proposed API) and work around it
   meanwhile (local helper in your module).
3. Before every commit:
   ```sh
   scripts/build.sh                     # no new warnings
   scripts/test.sh                      # ALL tests green, not just yours
   ```
4. Screenshots of your work go in `modules/<module>/screens/` (PNG, made with
   `build/bin/tessera-shot`, scale 2). Look at them before committing; they are
   how reviewers see your work. Name them as listed in your README.
5. Rebase on `trunk` before handing in; resolve nothing outside your module.

## Commit style

- Imperative subject, max ~72 chars, prefixed with the module:
  `homescreen: add page dots and spring paging`
- Body: what and why, plus how it was verified (tests, screenshot names).
- Plain descriptive messages written as the human author would. No tool or
  assistant attribution, no `Co-Authored-By` trailers, no "generated" notes.

## Legal: inspired by, never copied

- Never put the names `iOS`, `iPhone`, `iPad`, `Apple`, `SpringBoard`, `Siri`,
  `San Francisco`/`SF Pro`, `Dynamic Island`, `Springboard` or other Apple
  product/trademark names in code, identifiers, QML strings or UI text.
  (Docs may say "iOS-inspired" when describing reference behavior.)
- Never use Apple icons, SF Symbols, fonts, sounds, wallpapers, emoji images
  or screenshots as assets, not even as placeholders.
- Fonts: Inter (Theme.fontFamily). Icons: freedesktop icon themes through
  `image://tessera/icon/<name>` / `Icon { name }`, or SVGs you draw yourself
  in `modules/<module>/assets/` (state "original work" in the commit body).
- ctest `legal.names` (`scripts/check-names.sh`) fails if such a name appears
  anywhere outside Markdown files.
- Feature names: our own words. Control Center, Notification Center, App
  Library, Home Screen, Lock Screen, Widgets are generic and fine.

## Code rules

- C++20 + Qt 6. Warnings are errors in review (`-Wall -Wextra` clean).
- QML: `import QtQuick`, `import Tessera.Core`, `import Tessera.Services`
  (+ the modules your CMake `DEPENDS` lists). No `import Tessera.Shell`.
- No hard-coded colors, fonts, sizes, durations: use `Theme.*` and `Motion.*`.
  Missing a token? Add a local one in your module and file a core-request.
- Animations: springs (`SpringValue`, `SpringBehavior`, Motion presets), not
  linear/eased durations, for anything that moves. Interactive gestures follow
  the finger 1:1 and hand their release velocity to the spring.
- Respect `ShellState.reduceMotion` (Motion durations already do).
- Write only the ShellState properties your README lists.
- Only public components (named in your README) are API. Keep their names,
  properties and the `objectName`s tests use stable.
- Every visual element that tests or tools must find gets an `objectName`.
- Haptics: `Haptics.selection()` for detents/toggles, `impact()` for snaps,
  `notification()` for success/failure.
- Mock mode must keep working: `TESSERA_MOCK=1` everything renders with
  no system services, no network, no real apps.

## Tests

- Each module has `tests/tst_*.qml` (Qt Quick Test) and optionally
  `tests/tst_*.cpp` (QtTest). They are registered automatically; run yours
  with `scripts/test.sh -L <module>`.
- Tests must exercise behavior (simulate touches/keys, assert state), not just
  instantiate components.
- A test fails on any QML warning, binding loop, TypeError/ReferenceError.
- Call `ShellState.reset()` in `init()`; close windows you open
  (`AppWindowModel.closeAll()`); restore singletons you change.
- Tests run on the software renderer: Material shows its fallback tint, no
  blur. Use `tessera-shot` (Xvfb, real GL) to see the blur.
- Drag in tests with `mousePress` + several `mouseMove` + `mouseRelease` on the
  test root; edge gestures start inside the edge strip (bottom 24 pt, top
  `Theme.statusBarHeight`).

## Screenshots: tessera-shot

```sh
build/bin/tessera-shot --out /tmp/shell.png                       # whole shell
build/bin/tessera-shot --component Tessera.ControlCenter/ControlCenter \
    --state '{"ccOpen":true}' --dark --out modules/controlcenter/screens/cc-dark.png
build/bin/tessera-shot --windows notes --script \
  '[{"drag":{"from":[196,848],"to":[196,600],"ms":300,"release":false}},{"shot":"/tmp/mid.png"}]'
build/bin/tessera-shot --help                                    # everything else
```

## Known pitfalls (read these)

- **Enum names that shadow Item enums.** In an `Item`-derived QML type, enum
  values named `Top`, `Bottom`, `Left`, `Right`, `Center` resolve to
  `Item.TransformOrigin` values. That is why `EdgeSwipeArea.Edge` uses
  `TopEdge`, `BottomEdge`, `LeftEdge`, `RightEdge`. Never name your enum
  values like Item properties/enums.
- **Material recursion.** A `Material` samples `Backdrops.underlay`. Inside the
  underlay (wallpaper, home screen, app windows) use
  `Material { source: Backdrops.wallpaper }`, never the underlay itself.
- `slots`, `signals`, `emit` are Qt keywords in C++: not usable as identifiers.
- C++ singletons are process wide (`instance()`); QML tests in one file share
  them. Reset what you change.
- QML singletons in your module need `SINGLETONS File.qml` in CMake and
  `pragma Singleton` in the file.
- Do not add `QtQuick.Controls` styles that load platform themes; tests run
  with `QT_QUICK_CONTROLS_STYLE=Basic`.
- Time-dependent UI: use `Clock` (frozen in tests), never `new Date()` directly
  for displayed time.

## Reviews

Opus reviewers look at: build/test status, screenshots, ownership violations,
legal rules, ShellState writes, motion quality. A branch that edits files
outside its module is sent back.
