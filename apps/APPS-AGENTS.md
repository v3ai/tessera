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
8. Layout for an edge-to-edge window (393 x 851 pt, the shell's status bar over the top and
   the home indicator over the bottom): Kit chrome (Page bars, Sheet, TabBar, toolbars, menus)
   already keeps out of the safe area; anything an app places itself near the top uses
   `KitTheme.safeTop` / `page.barBottom` (not `KitTheme.navBarHeight` alone), and near the bottom
   `KitTheme.safeBottom`. A dark top (camera, a photo viewer, a sky) sets
   `AppWindow.statusBarStyle: "light"`. Check with `apps/tools/app-shot.sh <app> out.png --phone`.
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
    body. Glyphs inside the UI come from `KitIcon`; for one the Kit lacks use
    `KitIcon { path: "M ..." }` (24 x 24 grid SVG path data) in **your app**, or request it in
    `docs/core-requests`.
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
* Overlays (`Sheet`, `ActionSheet`, `Alert`, `ContextMenu`) are declared inside the Page that uses
  them, with `anchors.fill: parent`. While presented they move into `AppWindow.overlay` (above the
  pages and the nav bar) and fill the window; ids of the declaring file keep working and they die
  with the page. Do not thread an "app object" through `push()` just to reach them. A
  `ContextMenu` blurs the window content by itself; an explicit `backdropSource` must be a sibling
  item, never an ancestor. Sheet header buttons: `leading:` / `trailing:` (e.g. Cancel / Done).
* Long or model-backed lists (hundreds of rows) use `GroupedListView` (virtualized, sections, inset
  cards); `InsetGroupedList` + `ListSection` is for short static screens. Never put a `Repeater`
  of hundreds of rows into a `Column`.
* Imports: only `Tessera.Kit` and your own `TesseraApp.<Name>`. ctest `apps.imports` fails on
  `Tessera.Core`, `Tessera.Services` and other shell modules (they would drag the compositor into
  your process).
* Springs: `KitSpring` and `KitSpringBehavior` honour reduce motion by themselves. For 0..1 values set
  `epsilon: 0.0005` or the last frame jumps by 1% of the range.
* Tests and screenshots are hermetic: they never read your real `shell.conf`
  (`TESSERA_KIT_FOLLOW_SHELL=1` makes a screenshot follow the shell again).
* `Toggle`/`ListRow { showSwitch }` set `checked` themselves; keep your own state in `onToggled`.
* Fast double taps arrive as a double-click event: use Kit buttons, or handle `onDoubleClicked`
  in your own `MouseArea`s the same as `onClicked`.
* `font: KitTheme.body` and `font.weight: ...` cannot be combined on one item; set
  `font.family/pixelSize/weight` explicitly instead.
* The shell does not forward `QT_QUICK_BACKEND`; `TESSERA_APP_SOFTWARE=1` forces the software
  renderer for hosts without EGL (the offscreen nested compositor).
* The shell sizes your window; do not set fixed sizes in `Main.qml` beyond `AppWindow`'s defaults.
