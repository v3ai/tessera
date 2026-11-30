# Rules for agents building Tessera apps

You build ONE app in `apps/<name>/`, in parallel with other agents. Read AGENTS.md (legal,
commit style, pitfalls), `apps/README.md` and `apps/kit/README.md` first. These rules are binding.

## Ownership

1. You own **only `apps/<name>/`**. Do not edit `apps/kit`, `apps/cmake`, `apps/tools`,
   `apps/CMakeLists.txt`, another app, `modules/`, `shell/`, `cmake/`, `tools/` or the root
   `CMakeLists.txt`. Nothing outside your directory should change in your commits.
2. Need a Kit component, a Kit fix or a token? Build a **local** version in your app
   (`apps/<name>/qml/`), and write the request in `docs/core-requests/kit-<name>.md` (what, why,
   proposed API). The Kit owner merges it; you switch over later.
3. Need a shell/compositor change (launch behaviour, permissions)? Same file, same rule.
4. Branch `apps/<name>`; stage by path: `git add apps/<name> docs/core-requests/kit-<name>.md`;
   never `git add -A`. Commit style as in AGENTS.md: `notes: add folder list and search`.

## Building

5. Start from the template: `apps/tools/new-app.sh <name> "<Title>" "<Categories>"`.
6. The UI is **Tessera.Kit** (`import Tessera.Kit`): `AppWindow` root, `NavigationStack` +
   `Page` (large title), `InsetGroupedList` / `ListSection` / `ListRow`, `Toggle`, `Sheet`, ...
   Use them instead of hand-rolled equivalents, and `KitTheme.*` / `KitMotion.*` instead of
   literals. No hard-coded colours, fonts, sizes, durations; no `Qt Quick Controls` styles.
   Everything that moves is a spring (`KitSpring`, `KitSpringBehavior`), gestures follow the
   finger 1:1. Haptics through `KitHaptics.selection()/impact()/notification()` only.
7. Light and dark must both look right (`app-shot.sh ... --dark`). Never read the colour scheme
   yourself; `KitTheme` follows the shell.
8. Layout for 393 x 807 pt; keep content out of the bottom 21 pt (`KitTheme.safeBottom`).
   Large touch targets (>= 44 pt). Every element a test or script must find gets an `objectName`.
9. App logic that is not UI (storage, parsing, services) goes in C++ under `src/` (QML_ELEMENT
   types, `QStandardPaths::AppDataLocation` for data) or in plain JS; it needs unit tests.
   No network, no real system services in tests: apps must run with `TESSERA_MOCK=1`.
10. Keep dependencies small: Qt 6 modules that are already in the root find_package, or a
    `QT <Component>` / `LIBS` argument in your own `tessera_add_app(...)` call.

## Legal (ctest `legal.names` enforces the names part)

11. No Apple product or trademark names anywhere outside Markdown files: no iOS, iPhone, iPad,
    Apple, SF Symbols/San Francisco, Siri, AirDrop, FaceTime, iCloud, App Store, macOS, ... in code,
    identifiers, strings or file names. Use our own words ("Software", "Sync", "Share", "Nearby").
    App names are generic and original ("Notes", "Clock", "Files", "Calculator").
12. No Apple icons/assets/screenshots, not even as placeholders. The app icon is an SVG you drew
    (`assets/icon.svg`, full-bleed square, the shell rounds it); state "original work" in the commit
    body. Glyphs inside the UI come from `KitIcon` (add a missing one to **your app** as a Shape
    path, or request it in `docs/core-requests`).
13. Behaviour may be inspired by the reference platform; implementation, art and copy are ours.

## Tests and screenshots

14. Real tests, not smoke only: `tests/tst_*.qml` (Qt Quick Test) simulate touches
    (`mouseClick`, press/move/release drags with delays) and assert state; `tests/tst_*.cpp`
    covers C++ logic. Wait one polish pass (`wait(200)`) after creating the UI before clicking.
    Slow drags (>= 80 ms per move) when you do not mean a flick.
15. `ctest app.<name>.shot` (generated) must pass: it starts the executable and fails on any
    QML warning. Run `scripts/build.sh && scripts/test.sh` (all tests green except failures listed
    as pre-existing by your orchestrator) before every commit.
16. Screenshots in `apps/<name>/screens/` (PNG from `apps/tools/app-shot.sh`, light and dark of
    the main screens plus the states you care about). **Look at them** (Read the PNG) before
    committing: clipped text, wrong colours, missing padding, bad dark mode are bugs.
17. Commit a README in `apps/<name>/README.md`: purpose, structure, data, test list, TODO.

## Pitfalls (learned the hard way)

* Create a `Page`'s flickable as a direct child (`InsetGroupedList { anchors.fill: parent }`):
  Page finds it, sets its `topMargin`, drives the large-title collapse.
* Overlays (`Sheet`, `ActionSheet`, `Alert`, `ContextMenu`) are siblings of your content, last in
  the window, `anchors.fill: parent`. `ContextMenu.backdropSource` must be a sibling item, never an
  ancestor (a blur source that contains the effect recurses).
* `Toggle`/`ListRow { showSwitch }` set `checked` themselves; keep your own state in `onToggled`.
* Fast double taps arrive as a double-click event: use Kit buttons, or handle `onDoubleClicked`
  in your own `MouseArea`s the same as `onClicked`.
* `font: KitTheme.body` and `font.weight: ...` cannot be combined on one item; set
  `font.family/pixelSize/weight` explicitly instead.
* The shell does not forward `QT_QUICK_BACKEND`; `TESSERA_APP_SOFTWARE=1` forces the software
  renderer for hosts without EGL (the offscreen nested compositor).
* The shell sizes your window; do not set fixed sizes in `Main.qml` beyond `AppWindow`'s defaults.
