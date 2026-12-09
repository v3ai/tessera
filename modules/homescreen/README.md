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
  - `function addWidget(widget, size)` - place a widget by catalog id (`"clock"`, `"weather"`, `"calendar"`, `"battery"`,
    `"stack"`; legacy `"ClockWidget"` names still work) / `"small"|"medium"|"large"` = 2x2, 4x2, 4x4, at the top of the current page
  - `function beginExternalDrag(kind, payload, scenePoint)`, `moveExternalDrag(scenePoint)`, `endExternalDrag()` - an app
    dragged in from another surface (`kind` "app", `payload` app id): pages to the last home page, enters edit mode and continues
    as a normal pick-up under the finger (for the App Library's drag-out)
  - `function goToPage(p, instant)` (`instant`: no animation), `settlePage(p, instant, velocity)` (the same, the settle
    starting at `velocity` pages/s), `readonly pagePosition` (fractional; -1 Today, 0..n-1 pages, n App Library), `readonly pageVelocity` (pages/s), `currentPage`
  - `property notificationStore` - object with a `badges` map; defaults to `Registry.object("NotificationStore")`
  - `readonly layoutModel` - the `HomeLayoutModel` (layout JSON, mutators, persistence; `layout.today` holds the Today widgets,
    `addTodayWidget/removeToday/moveToday`, `resizeWidget`, `folderNameFor`)
  - read-only state for tests/tools: `launchZoom` (0 rest .. 1 zoomed out behind an app), `unlockProgress`, `peekProgress`,
    `dotsFace` (page control shows the dots), `liftKey`, `dragKey`, `mergeTarget`
  - objectNames: `homeContent` (zooms on launch/unlock), `homeStage` (`blurRadius`, `focusProgress`), `dock`, `pageControl`
    (faces `pageDots`, `searchPill`), `editBar`, `doneButton`, `addWidgetButton`, `contextMenu` (`contextMenuPanel`,
    `menuAction_<id>`, `menuSize_<size>`), `removeConfirm`, `folderView` (`folderPanel`, `homeFolderTitle`, `folderDots`,
    `folderMinus`), `widgetPicker`, `todayPage` (`todaySearch`, `todayContent`, `todayWidget`, `todayMinus`, `todayAdd`,
    `todayEdit`), `todayVeil`, `appLibraryPage`, `pageLayer`, `dockLayer`, `liftLayer`, `liftDockLayer`, per item
    `homeItemContent`, `homeIcon`, `homeLabel`, `widgetHost` (`widgetLoader`), `mergePlatter`, `minusBadge`, `appBadge`

## Settings (live)

`LiveSettings.homeLabels` hides the icon labels, `homeBadges` the badges, `newAppsToHome` = false sends apps installed later to the App
Library only (`HomeLayoutModel.reconcile`), all from Settings > Home Screen without a restart.

## ShellState

Reads: locked, appVisible, foregroundAppId, editMode, homePage, folderOpen, appLibraryOpen, searchProgress, reduceMotion

Writes: launchOrigin, launchingAppId (before AppModel.launch); editMode, homePage, folderOpen; appLibraryOpen (swipe past last page), appLibraryShown (how much of the App Library the pager shows, 0..1); searchOpen/searchProgress (pull down on the grid); never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`: write your own ShellState properties and the wallpaper reacts

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Tap icon -> AppModel.launch(appId) with launchOrigin = icon rect in scene coordinates (test exists)
- Horizontal paging with spring settle and page dots; dock stays fixed; layout persisted in Session.configDir (not in ephemeral sessions)
- Long press -> context menu / edit mode with jiggle; drag icons between pages and into folders
- Screens: `home.png`, `home-paging.png`, `home-page2.png`, `home-edit.png`, `home-folder.png`, `home-folder-page2.png`,
  `home-menu.png`, `home-menu-low.png`, `home-widget-menu.png`, `home-widgets.png`, `home-today.png`, `home-today-edit.png`,
  `home-launch-mid.png`, `home-drag-merge.png` (`-dark` variants for home, page2, edit, folder, menu, widgets, today)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L homescreen` passes with no QML warnings
- Existing tests in `modules/homescreen/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/homescreen/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## Behavior

- **Geometry** (393 x 851 reference; local tokens until core grid tokens land, docs/core-requests/homescreen.md): 60 pt icons
  on 90 pt columns and 98 pt rows, icon left edges at 31.5 + 90 c, first row at y 72; labels up to 80 pt wide with a soft
  drop. Widgets span whole cells, 8 pt wider than the icons they cover and icon-top to icon-bottom tall: small 158 x 158,
  medium 338 x 158, large 338 x 354. Dock platter 12 pt from the sides and the bottom, 92 pt tall, radius
  max(26, display corner - 12); four icons sit on the grid columns, fewer spread evenly. Page control at y 700..730.
- **Layout**: items flow first-fit; widgets span 2x2, 4x2, 4x4 and icons flow around them; overflow spills to the next page.
  Layout JSON (`HomeLayout.js`) is persisted to `Session.configDir/homescreen.json` (not in ephemeral sessions); new apps are
  appended, uninstalled apps dropped, apps removed by the user stay hidden (App Library only).
- **Performance**: all grid items live in one page layer that scrolls with the pager; items on pages that are not on screen
  are culled; the dock is its own layer.
- **Pager**: one spring over Today (-1), pages, App Library (n), moved like one sheet. 1:1 finger tracking from where the
  finger crossed the 10 pt slop (no jump at the start), rubber band at the ends. A touch on a moving strip catches it
  (`stage.strokeStart`, from whichever handler sees the press, so the App Library side too): it stops on that frame
  where it is, follows the finger from the first move (no slop, and no vertical gesture can claim the stroke), and a
  lift without a swipe is a stop tap that opens nothing (`AppLibrary.stopTap` on the library) and settles through the
  release rule. A strip caught past an end continues along the rubber-band curve. The finger position is resampled
  to the frame (`TouchResampler`, `Theme.edge.resample`, as the edge gestures). The arithmetic is C++ (`PagerRules`,
  tests `tst_pagerrules`). The release rule is the same mirrored for both directions: a flick of 250 pt/s or more that
  moved 10 pt its way goes one page that way; slower strokes go where the projection rests (half a page either way); at
  most one page per swipe. The finger velocity is sampled from the press on (touch moves arrive once per frame, so a quick
  flick may cross the drag threshold only on its last frame) and handed to the settle spring; it is read from the pager's
  DragHandler, which sees every stroke on the stage (the tap handler misses those that start on the App Library, whose
  icons and lists accept the press). Any stroke that no vertical gesture claims pages, also one that starts steeply
  upwards (a thumb's arc). On the App Library the pager locks to the dominant axis: only sideways travel counts towards
  its threshold, a vertical stroke scrolls the library, and once a stroke is more sideways than vertical the library's
  lists let go (`AppLibrary.scrollLocked`) so they cannot keep a drag the pager took. Dock and page control fade and
  slide away towards Today and the App Library. The wallpaper's App Library dim and blur follow the strip
  (`ShellState.appLibraryShown`) instead of springing in on `appLibraryOpen` after the release.
  The App Library is hidden until the pager reaches it, but nothing is left to build on the first frame of a swipe
  towards it: its glass stays ready (`AppLibrary.keepReady`) and the page is drawn once ahead of time, one page width
  off screen (the Today page with it), whenever the home screen rests with cards that were not drawn yet (`libraryWarmed`; reset by `AppLibrary.cardSetChanged`, not by a reorder after a launch; never while a finger
  is down or a spring runs). On the phone that first frame used to outlast a light flick, which was then released with
  no velocity and sprang back: the swipe into the library was the hard one.
- **Page control**: one capsule with two faces. "Search" when idle (tap opens search); dots while the pager moves, while a
  finger scrubs them and for 1.5 s after; dots in a material capsule in edit mode; never dots for a single page. Scrubbing
  jumps between pages with a `selection` haptic per page; a tap left/right of the current dot pages back/forward.
- **Search**: a downward drag on a page (also on a plain widget) writes `searchProgress` (260 pt = 1) and, on release,
  `searchOpen`. Not on Today or the App Library.
- **Widgets**: render the type stored in the layout. A tap opens the widget's app (`WidgetCatalog.appFor`) with the frame
  as launch origin; a vertical drag that starts on a stack pages the stack (the home screen's touch layer drives it), any
  other vertical drag pulls search. A stack only rotates while it is not visible.
- **Long press** (0.5 s): from 0.15 s the item peeks (home content blurs up to 6 pt and dims, the item shrinks slightly);
  at 0.5 s the menu commits (`impact(medium)`), home blur 24 pt, dim 0.25, the item stays sharp above the blur (lift layer,
  shadow). Menu below the item when it is in the upper half, above otherwise, rows nearest-first (destructive last), anchored
  left for columns 0-1, right for 2-3, centred for full-width widgets; a finger can slide across rows (`selection` per row)
  and the row fires on lift. Rows: apps "Edit Home Screen", "Remove App"; folders "Rename", "Edit Home Screen", "Remove
  Folder"; widgets a size row, "Edit Home Screen", "Remove Widget"; stacks "Edit Home Screen", "Remove Stack". A tap on the
  lifted item closes the menu and activates it; a tap elsewhere only closes. Holding 1.0 s more after the commit, or
  dragging, enters edit mode with the item picked up. A long press on empty wallpaper of a home page enters edit mode
  (`impact(light)`); not on Today or the App Library.
- **Edit mode** (`ShellState.editMode`): icons jiggle +-1.8 deg (widgets +-0.7 deg) with a small bob, random period and phase,
  ramping in over 150 ms (reduce motion: no rotation, items lift 2 pt); minus badges (22 pt, 44 pt targets); "+" and Done
  capsules at y 50..82. Dragging lifts the item to 1.15x with a shadow and hides its label; the candidate follows the
  dragged item's centre: insertion after 0.1 s (neighbours spring aside), merge after 0.45 s on the centre 60 % of an app or
  folder (a platter grows behind the target, `selection`; the drop makes or fills a folder named after the shared category,
  `notification(success)`), dock insertion when the dock is not full (a full dock does not move), page flip after 0.55 s at
  the screen edge (then every 0.7 s; a new page past the last one). Lock, screen off or an app coming to front during a drag
  put the item back and end edit mode. Empty pages go when editing ends.
- **Removing**: confirmation sheets - app "Remove "<App>"?" / "It stays in the App Library." / "Remove from Home Screen";
  folder "Remove folder "<Name>"?" (its apps go to the App Library); widget "Remove widget?".
- **Folders**: fixed 312 x 312 panel at 45 % height (radius 38, title above), 3 x 3 apps per page, up to 15 pages with dots
  and horizontal paging; the panel zooms out of the tile over the blurred, slightly shrunk home screen. Edit mode inside:
  rename the title, reorder, hold at the panel edge to flip folder pages, drag 24 pt past the panel to move the app back onto
  the grid. The tile shows a 3 x 3 mini grid of the first page; its badge sums its apps.
- **Launch / close / unlock**: on launch the home content zooms to 1.12 about the icon and fades (app-launch spring); the
  launched icon is hidden while its window is out; closing zooms back about the icon (`iconRect`). On unlock the content
  flies in from 1.25 with the unlock progress. Reduce motion: plain 200 ms crossfades.
- **Today page**: search field, then the widgets of `layout.today` on the home grid edges, scrollable with a rubber band;
  Edit shows minus badges and a "+" that opens the gallery for Today; the wallpaper blurs/dims behind it (local veil).
- **Badges**: red count on icons from the notifications store (hidden in edit mode); folders show the sum.
- **Accessibility**: items are buttons with name and badge description; the page control is a button (search) or a
  slider-like control with page increment/decrement; edit buttons and minus badges are named.

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Icon grid 4 columns, dock on a material platter, reference metrics
- [x] Page control with search and dots faces, scrubbing
- [x] Folders: fixed panel, multi-page, open zoom, blurred background
- [x] Jiggle mode with remove badges, drag polish (lift, merge platter, edge flip)
- [x] Long-press peek and menu with the item lifted sharp above the blur
- [x] Swipe right on page 1 -> editable Today page
- [x] Swipe left past last page -> App Library
- [x] Pull down on grid -> Search
- [x] Interactive widgets (tap opens the app, stacks page vertically)
- [x] Home content zoom on launch / close / unlock
- [ ] App quick actions in the menu (needs AppModel desktop actions, CORE-2)
- [ ] Page editor, stacks made by dropping widgets, flip-to-configure widgets (P2)

## Known gaps

- The long-press menu has no per-app quick actions (needs AppModel desktop actions, CORE-2 / HS-10).
- Grid, dock and folder metrics are local tokens until core has the grid tokens (CORE-1).
- The Today wallpaper veil is local; it moves to the wallpaper once the pager position is in ShellState (CORE-4).
- A drag does not claim `ShellState.activeGesture` (CORE-3), so edge gestures are not blocked while an icon is held.
- The minus badges of the top-row corner icons sit partly under the "+" / Done capsules (spec geometry): a touch on the
  drawn badge removes, a touch on the rest of the capsule hits the button.
- Folders cannot live in the dock; no page editor; widgets cannot be stacked by dropping; no widget configuration.
- Apps that disappear for a moment during an AppModel reload lose their slot immediately (no grace period yet).

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L homescreen --output-on-failure
build/bin/tessera-shot --out modules/homescreen/screens/home.png              # add --dark for the -dark variants
build/bin/tessera-shot --state '{"editMode":true}' --after-ms 700 --out modules/homescreen/screens/home-edit.png
H="Registry.object('homescreen')"
build/bin/tessera-shot --script "[{\"js\":\"$H.addWidget('calendar','large')\"},{\"wait\":600},{\"drag\":{\"from\":[330,400],\"to\":[200,400],\"ms\":250,\"release\":false}},{\"wait\":60}]" --out modules/homescreen/screens/home-paging.png
build/bin/tessera-shot --script "[{\"js\":\"$H.addWidget('calendar','medium'); $H.addWidget('weather','small')\"},{\"wait\":800},{\"js\":\"$H.addWidget('battery','large')\"},{\"wait\":500},{\"state\":{\"homePage\":1}},{\"wait\":900}]" --out modules/homescreen/screens/home-page2.png
build/bin/tessera-shot --script "[{\"js\":\"$H.addWidget('calendar','medium'); $H.addWidget('weather','small')\"},{\"wait\":800}]" --out modules/homescreen/screens/home-widgets.png
build/bin/tessera-shot --script "[{\"js\":\"var m=$H.layoutModel; m.createFolder('app:org.tessera.mock.settings','app:org.tessera.mock.photos'); m.addToFolder(m.layout.pages[0][0].id,'app:org.tessera.mock.maps')\"},{\"wait\":500},{\"js\":\"$H.openFolder($H.layoutModel.layout.pages[0][0].id)\"},{\"wait\":900}]" --out modules/homescreen/screens/home-folder.png
build/bin/tessera-shot --script '[{"press":[61,102]},{"wait":900}]' --out modules/homescreen/screens/home-menu.png        # long press, row 1
build/bin/tessera-shot --script '[{"press":[61,494]},{"wait":900}]' --out modules/homescreen/screens/home-menu-low.png    # row 5: menu above
build/bin/tessera-shot --script "[{\"js\":\"$H.addWidget('calendar','medium')\"},{\"wait\":700},{\"press\":[196,150]},{\"wait\":900}]" --out modules/homescreen/screens/home-widget-menu.png
build/bin/tessera-shot --script '[{"drag":{"from":[80,400],"to":[340,400],"ms":300}},{"wait":900}]' --out modules/homescreen/screens/home-today.png
build/bin/tessera-shot --script '[{"drag":{"from":[80,400],"to":[340,400],"ms":300}},{"wait":900},{"tap":[196,698]},{"wait":700}]' --out modules/homescreen/screens/home-today-edit.png
build/bin/tessera-shot --script '[{"tap":[61,102]},{"wait":120}]' --out modules/homescreen/screens/home-launch-mid.png
build/bin/tessera-shot --state '{"editMode":true}' --script '[{"drag":{"from":[61,102],"to":[151,104],"ms":40,"steps":2,"release":false}},{"wait":700}]' --out modules/homescreen/screens/home-drag-merge.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
