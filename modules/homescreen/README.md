# Tessera.HomeScreen (homescreen)

Paged icon grid, dock, folders, jiggle/edit mode, launch-from-icon origin, widgets on pages.

Status: **implemented** - 4x6 paged grid, dock, long-press menu, jiggle edit mode with live reorder, folders,
widget slots, Today page, App Library page, badges, persistence. Known gaps are listed at the end.

## Owner scope

The agent owning this module may edit only:

- `modules/homescreen/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/homescreen.md` (requests for changes in core, the shell or other modules)

Shell slot: `homescreen` (z 10, inside the underlay).

## Public QML API (`import Tessera.HomeScreen`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **HomeScreen**
  - signal `launchRequested(string appId)`
  - registers itself as `Registry.object("homescreen")`
  - `function iconRect(appId): rect` - scene rect of the app's icon if it is on the current page or in the dock, else an empty rect (the app close zoom lands there; keep it correct after paging/editing). An app inside a folder reports the open folder's icon, or the folder tile when it is closed.
  - `function addApp(appId, page)` - put an app the user removed from the Home Screen (or that was never placed) back on `page`
    (default: the current page); `false` if it is not installed. `layoutModel.unhide(appId, page)` is the same on the model.
    Meant for the App Library's "Add to Home Screen" (see docs/core-requests/homescreen.md).
  - `function addWidget(widget, size)` - place a widget (`"ClockWidget"`, ... / `"small"|"medium"|"large"` = 2x2, 4x2, 4x4) at the top of the current page
  - `function goToPage(p)`, `readonly pagePosition` (fractional; -1 Today, 0..n-1 pages, n App Library), `currentPage`
  - `property notificationStore` - object with a `badges` map; defaults to `Registry.object("NotificationStore")`
  - `readonly layoutModel` - the `HomeLayoutModel` (layout JSON, mutators, persistence)
  - objectNames: `dock`, `pageDots`, `searchPill`, `editBar`, `doneButton`, `addWidgetButton`, `contextMenu`
    (`menuAction_edit`, `menuAction_remove`), `removeConfirm`, `folderView` (`homeFolderTitle`), `widgetPicker`, `todayPage`,
    `appLibraryPage`, `homeIcon`, `minusBadge`, `appBadge`

## Settings (live)

`LiveSettings.homeLabels` hides the icon labels, `homeBadges` the badges, `newAppsToHome` = false sends apps installed later to the App
Library only (`HomeLayoutModel.reconcile`), all from Settings > Home Screen without a restart.

## ShellState

Reads: locked, appVisible, foregroundAppId, editMode, homePage, folderOpen, appLibraryOpen, searchProgress, reduceMotion

Writes: launchOrigin, launchingAppId (before AppModel.launch); editMode, homePage, folderOpen; appLibraryOpen (swipe past last page); searchOpen/searchProgress (pull down on the grid); never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Tap icon -> AppModel.launch(appId) with launchOrigin = icon rect in scene coordinates (test exists)
- Horizontal paging with spring settle and page dots; dock stays fixed; layout persisted in Session.configDir (not in ephemeral sessions)
- Long press -> context menu / edit mode with jiggle; drag icons between pages and into folders
- Screens: `home.png`, `home-page2.png`, `home-edit.png`, `home-folder.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L homescreen` passes with no QML warnings
- Existing tests in `modules/homescreen/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/homescreen/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## Behavior

- **Layout**: 4 columns x 6 rows per page, 62 pt icons with the core continuous-corner tiles, 12 pt labels, dock of up to four
  apps (no labels) on a `dock` Material. Items flow first-fit; widgets span 2x2, 4x2, 4x4 and icons flow around them; overflow
  spills to the next page. Layout JSON (`HomeLayout.js`) is persisted to `Session.configDir/homescreen.json` (not in ephemeral
  sessions); new apps are appended, uninstalled apps dropped, apps removed by the user stay hidden (App Library only).
- **Performance**: all grid items live in one page layer that scrolls with the pager (one node moves while paging); items and
  their Materials/wiggle animations on pages that are not on screen are culled (`onScreen`); the dock is its own layer.
- **Widget frames** use square cells (`cellW`, shared with `Tessera.Widgets`' `WidgetFrame`), top-aligned in their row span; the
  Today page uses the same column grid, so all widget edges line up.
- **Pager**: one spring over Today (-1), pages, App Library (n). 1:1 finger tracking, rubber band at the ends, flick projection
  (max one page per swipe), a moving page is caught by a new touch. Dots glide with the finger and can be scrubbed; the dock and
  dots fade out towards the App Library.
- **Search**: a downward drag anywhere on the pages writes `searchProgress` (260 pt = 1) and, on release, `searchOpen`
  (>= 20 % pulled and the projection passes half). Only on the home pages: not on Today or the App Library. The pill above the dock opens search too.
- **Long press** (0.5 s): haptic, home blurs, icon stays lifted, menu "Edit Home Screen" / "Remove App" (confirm sheet).
  Continuing to drag from the held icon enters edit mode and picks it up.
- **Edit mode** (`ShellState.editMode`): +-1.5 deg wiggle, minus badges, Done / add-widget buttons. Dragging an icon reorders live
  (neighbours spring aside after a short hover), moves it to the dock, holds at the screen edge flip pages (a new page is created
  past the last one), and dwelling on another icon highlights it and drops into a new folder (or an existing one).
- **Folders**: 3x3 preview tile, the panel zooms out of the tile over a blurred home screen (`folderOpen`), up to 9 apps, tap the
  title to rename, drag to reorder, drag out of the panel to move the app back onto the grid (the icon keeps following the finger, flips pages
  at the screen edge and drops where it is released).
- **Badges**: red count on icons from the notifications store (hidden in edit mode).

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Icon grid 4 columns, dock 4 icons on a material platter
- [x] Page dots / scrubber
- [x] Folders: open zoom animation, blurred background
- [x] Jiggle mode with remove badges
- [x] Long-press quick actions menu
- [x] Swipe right on page 1 -> widget page (Today view)
- [x] Swipe left past last page -> App Library
- [x] Pull down on grid -> Search
- [x] Icon press feedback (the tile darkens, widgets dip slightly)

## Known gaps

- Folders hold one page (9 apps); no multi-page folders. Folders cannot live in the dock.
- The Today page shows a fixed set of widgets (the edit-mode picker is Tessera.Widgets' WidgetGallery, `widgetPicker`).
- The long-press menu has no per-app quick actions (needs AppModel desktop actions, core-request).
- Page dots count only the home pages (no Today dot); dock, dots and pill fade out towards Today and the App Library.
- Widgets are inert on the Home Screen (the touch layer owns all input); no widget interaction yet.
- Apps that disappear for a moment during an AppModel reload lose their slot immediately (no grace period yet).

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L homescreen --output-on-failure
build/bin/tessera-shot --out modules/homescreen/screens/home.png              # add --dark for the -dark variants
build/bin/tessera-shot --state '{"editMode":true}' --out modules/homescreen/screens/home-edit.png
# page 2 and the folder need content: place widgets / make a folder with a script (js step), then look
H="Registry.object('homescreen')"
build/bin/tessera-shot --script "[{\"js\":\"$H.addWidget('WeatherWidget','medium'); $H.addWidget('ClockWidget','small')\"},{\"wait\":500},{\"state\":{\"homePage\":1}},{\"wait\":900}]" --out modules/homescreen/screens/home-page2.png
build/bin/tessera-shot --script "[{\"js\":\"var m=$H.layoutModel; m.createFolder('app:org.tessera.mock.settings','app:org.tessera.mock.photos'); m.addToFolder(m.layout.pages[0][0].id,'app:org.tessera.mock.maps')\"},{\"wait\":500},{\"js\":\"$H.openFolder($H.layoutModel.layout.pages[0][0].id)\"},{\"wait\":900}]" --out modules/homescreen/screens/home-folder.png
build/bin/tessera-shot --script '[{"press":[64,107]},{"wait":800}]' --out modules/homescreen/screens/home-menu.png   # long press
build/bin/tessera-shot --script '[{"drag":{"from":[80,300],"to":[340,300],"ms":300}},{"wait":900}]' --out modules/homescreen/screens/home-today.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
