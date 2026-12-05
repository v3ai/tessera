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
  - `scrollLocked` (bool, set by the home pager while it holds a sideways swipe out of the library): the cards
    (`cardsFlick`, vertical only) and the list stop scrolling and drop a drag they began
  - `cardSetChanged()` signal: the cards, a title or the apps of a category card changed (not a reorder, not Suggestions /
    Recently Added changing apps): the home screen then draws the library once more ahead of time (`libraryWarmed`)
  - Launches never rebuild the library: the cards are a C++ `LibraryCardModel` (`cardModel`, src/) that `setCards()` diffs by
    card id (moves, inserts, `dataChanged`, no reset), `CategoryCard` tiles are index-bound (tile i shows `apps[i]`), so
    delegates and tiles keep their identity. A launch only records history in memory; the cards are updated when the
    library is about to be shown (`ShellState.appLibraryOpen`) or the shell is idle (no launch animation, no app in front,
    no gesture, cards not scrolling; at most 10 s), and the alphabetical list only when the installed apps change.
    `applibrary.launches` is written `historyWriteDelay` (5 s) after the last launch, when the screen turns off, on
    `flushHistory()` or when the library is destroyed
  - `keepReady` (bool, default false; the home screen sets it): the glass stays built while the library is hidden,
    so showing it costs nothing (see below)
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
  - read-only `sharedBackdrop`: the one blur of the wallpaper all its glass samples (see Performance)
- Private parts: `CategoryCard`, `CategoryFolder`, `AlphaList`, `SectionScrubber`, `AppTile`, `HoldArea`, `LibraryMenu`, `Library.js` (category mapping, card building, A-Z index; pure functions)

Cards (spec 10.2): 158 pt cards in two columns at x 27.5 / 207.5 (rows 158 + 36 label + 12), 14 pt padding and 60 pt slots; search field at y 52..88. Suggestions: 4 large icons ranked by launches in the last 14 days (launches near the current time of day count double), padded with recent launches and then the first apps. Recently Added: newest first by the optional `addedAt` app field, else reverse model order; 3 large + cluster. Then the categories (Social, Productivity, Utilities, Entertainment, Creativity, Information & Reading, Other, from the .desktop `Categories`; specific categories such as Telephony or Photography win over main ones; empty cards are hidden), ordered by their launches in the window, ties by title, Other last; apps inside by launches, ties by name. Up to 4 apps fill all four slots, more show 3 large + a 2 x 2 cluster of 26 pt icons that opens the category view (352 pt panel, 4 columns, up to 70 % tall). Launch history: `history` ({appId: [ms]}, fed by `AppModel.launched` from every surface, pruned to 14 days, SettingsStore `applibrary.launches`, memory only in ephemeral sessions); `clearHistory()`. Pulling the cards down 60 pt and letting go enters list mode.

## Performance

Every glass of the library (category cards, search bar, search layer, folder panel, long-press menu) is a
Material sampling one core `MaterialBackdrop` of `Backdrops.wallpaper` (`Material.backdrop`; blurred once at the cards' `thin` amount,
and at 1.0 while the search layer, folder or menu is visible), with the kind's saturation, shape mask and tint: the
same arithmetic as the core Material, so the pixels match (screenshot diff against the Material version: 0 pixels
off). Before, each card was its own Material that re-captured and re-blurred the wallpaper (~6 offscreen passes) on
every frame it moved, so paging to the library and scrolling it cost 55-81 passes per frame; now 1 while the
wallpaper is still, 8-14 while it dims in (one blur for all). Scripted page swipe + scroll on xvfb/llvmpipe at 2.75x:
23.2 -> 4.9 passes per frame on average, 48 -> 37 ms per frame. The blur only runs while the library is visible
or `keepReady` is set. Without `keepReady` every show re-created the wallpaper capture, the blur and one glass patch
with its mask layer per card, on the first frame of the swipe towards the library (xvfb/llvmpipe at 2.75x: 5 ms in
the move handler and a 29-51 ms frame, against 5-7 ms for the frames around it; with `keepReady` 7-14 ms and nothing
in the handler). The blurred copy is one texture at 1 px per point and re-blurs only when the wallpaper changes.
Software renderer / Reduce Transparency: the Materials blur on their own. Guard: `test_glassSharesOneBlur`.

## ShellState

Reads: appLibraryOpen

Writes: launchOrigin, launchingAppId before launch

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Categories from AppModel `categories` role (freedesktop main categories) mapped to a small set of folders
- Search field filters via AppModel.search(); list view grouped A-Z with section index
- Scroll hint: `scrollHint` (bottom shade over the cards, strength = hidden height / `scrollHintHeight`; absent when everything fits or at the end of the list). Screen: `applibrary-short.png` (360x640 profile `samsung-a3`).
- Screens: `applibrary-short.png`, `applibrary.png`, `applibrary-search.png` (+ `-dark`, `applibrary-folder[-dark].png`, `applibrary-scrub.png`, `applibrary-menu[-dark].png`)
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
$C --device samsung-a3 --out modules/applibrary/screens/applibrary-short.png   # 360x640: scroll hint
$C --script '[{"tap":[196,70]},{"wait":900}]' --out modules/applibrary/screens/applibrary-search.png   # tap the search field
$C --script '[{"drag":{"from":[196,760],"to":[196,460],"ms":1200}},{"wait":1200},{"tap":[321,725]},{"wait":1000}]' --out modules/applibrary/screens/applibrary-folder.png   # scroll, Utilities cluster
H="Registry.object('homescreen')"   # menu with "Add to Home Screen": remove Messages from home, page to the library, hold it
build/bin/tessera-shot --script "[{\"js\":\"$H.layoutModel.remove('app:org.tessera.mock.messages'); $H.goToPage($H.layoutModel.pageCount)\"},{\"wait\":1200},{\"press\":[142,148]},{\"wait\":1000}]" --out modules/applibrary/screens/applibrary-menu.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
