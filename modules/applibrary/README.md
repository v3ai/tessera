# Tessera.AppLibrary (applibrary)

Automatic category folders (pull down to dismiss) plus an alphabetical list with search.

Status: **implemented** - search field, automatic category cards with zoom-in folders, alphabetical list with A-Z scrubber.

## Owner scope

The agent owning this module may edit only:

- `modules/applibrary/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/applibrary.md` (requests for changes in core, the shell or other modules)

Shell slot: hosted by HomeScreen (DEPENDS Tessera.AppLibrary) as the page after the last home page.

## Public QML API (`import Tessera.AppLibrary`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **AppLibrary**
  - signal `launchRequested(string appId)`
  - read-only `cards`, `sortedApps`, `openFolderId`, `query`, `searchProgress`, `folderProgress`; `searching` (bool)
  - functions `launch(appId, iconItem)` (writes `ShellState.launchOrigin`/`launchingAppId`, emits `launchRequested`, calls `AppModel.launch`), `openFolder(cardId, fromItem)`, `closeFolder()`, `beginSearch()`, `endSearch()`
  - long-press menu (0.5 s on any app: card icon, folder icon, list row): `showMenu(appId, iconItem)`, `closeMenu()`,
    `addToHome(appId)`, `isOnHome(appId)`, read-only `menuOpen`, `menuAppId`. Rows "Open" and, only when the app has no
    place on the Home Screen, "Add to Home Screen" (`Registry.object("homescreen").addApp(appId, lastPage)`,
    `notification(success)`). objectNames `libraryMenu`, `libraryMenuPanel`, `libraryMenuIcon`, `libraryMenu_<id>`
  - drag out: hold an app, then move 10 pt - the menu closes and `Registry.object("homescreen").beginExternalDrag("app", appId, scenePoint)`
    takes it to the last home page under the finger (`moveExternalDrag` / `endExternalDrag` follow); read-only `draggingOut`.
    Closing the library during the drag defers its reset (search, folder) to the drop
- Accessibility: cards are groupings named by category, icons and list rows buttons named by app (badge count as
  description), the cluster a button "More <category> apps" (`clusterButton`), the search field an editable text
  "Search apps", the A-Z index a slider "Section index"
- **AppCategories** (singleton): `categoryOf(categories)`, `title(categoryId)`, `folderName(categoriesA, categoriesB)` - shared with the home screen
- Private parts: `CategoryCard`, `CategoryFolder`, `AlphaList`, `SectionScrubber`, `AppTile`, `HoldArea`, `LibraryMenu`, `Library.js` (category mapping, card building, A-Z index; pure functions)

Cards: Suggestions (recently launched here, padded with the first apps), Recently Added (newest first by the optional `addedAt` app field, else reverse model order), then Social, Productivity, Utilities, Entertainment, Creativity, Information & Reading, Other from the .desktop `Categories` (specific categories such as Telephony or Photography win over main ones; empty cards are hidden). Suggestions/Recently Added launch from their small icons; category mini 2x2 (or title) opens the folder.

## ShellState

Reads: appLibraryOpen

Writes: launchOrigin, launchingAppId before launch

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Categories from AppModel `categories` role (freedesktop main categories) mapped to a small set of folders
- Search field filters via AppModel.search(); list view grouped A-Z with section index
- Screens: `applibrary.png`, `applibrary-search.png` (+ `-dark`, `applibrary-folder[-dark].png`, `applibrary-scrub.png`, `applibrary-menu[-dark].png`)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L applibrary` passes with no QML warnings
- Existing tests in `modules/applibrary/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/applibrary/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Category tiles: 3 big icons + 4 small
- [x] Suggestions / recently added
- [x] Search field at top, alphabetical list on focus
- [x] Scrub section index on the right edge

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L applibrary --output-on-failure
C="build/bin/tessera-shot --component Tessera.AppLibrary/AppLibrary"
$C --out modules/applibrary/screens/applibrary.png
$C --script '[{"tap":[196,66]},{"wait":900}]' --out modules/applibrary/screens/applibrary-search.png   # tap the search field
$C --script '[{"tap":[142,652]},{"wait":1000}]' --out modules/applibrary/screens/applibrary-folder.png   # Utilities mini cluster
H="Registry.object('homescreen')"   # menu with "Add to Home Screen": remove Messages from home, page to the library, hold it
build/bin/tessera-shot --script "[{\"js\":\"$H.layoutModel.remove('app:org.tessera.mock.messages'); $H.goToPage($H.layoutModel.pageCount)\"},{\"wait\":1200},{\"press\":[62,359]},{\"wait\":1000}]" --out modules/applibrary/screens/applibrary-menu.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
