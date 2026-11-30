# Tessera.HomeScreen (homescreen)

Paged icon grid, dock, folders, jiggle/edit mode, launch-from-icon origin, widgets on pages.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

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
  - `function iconRect(appId): rect` - scene rect of the app's icon if it is on the current page or in the dock, else an empty rect (the app close zoom lands there; keep it correct after paging/editing)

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

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Icon grid 4 columns, dock 4 icons on a material platter
- [ ] Page dots / scrubber
- [ ] Folders: open zoom animation, blurred background
- [ ] Jiggle mode with remove badges
- [ ] Long-press quick actions menu
- [ ] Swipe right on page 1 -> widget page (Today view)
- [ ] Swipe left past last page -> App Library
- [ ] Pull down on grid -> Search
- [ ] Icon press scale feedback

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L homescreen --output-on-failure
build/bin/tessera-shot --out modules/homescreen/screens/home.png
build/bin/tessera-shot --state '{"homePage":1}' --out modules/homescreen/screens/home-page2.png
build/bin/tessera-shot --state '{"editMode":true}' --out modules/homescreen/screens/home-edit.png
build/bin/tessera-shot --state '{"folderOpen":true}' --out modules/homescreen/screens/home-folder.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
