# Browser

Web browser for the Tessera phone shell, built on QtWebEngine with the Tessera.Kit UI. A separate
Wayland client (`tessera-app-browser`, desktop id `org.tessera.Browser`).

## What it does

* **Bottom address bar** (compact pill with a lock and the domain). Tap to type: suggestions from
  bookmarks and history (favorites and recent pages when the field is empty); free text becomes a
  search. Long press: copy link, share, bookmark. Left/right ends of the pill: reader view, reload/stop.
* **Collapses while scrolling down, returns on scroll up** (1:1 with the page scroll, spring-smoothed);
  tap the slim strip to bring it back. The page itself is never resized by the bar.
* **Swipe the address bar sideways to switch tabs** (neighbour peeks in; swiping past the last tab opens a
  new one; rubber-bands on the first).
* **Tab overview**: grid with live thumbnails (GL renderer; an initial-on-colour plate with the software
  renderer), swipe a card sideways or tap its x to close, `+` new tab, **Tabs / Private** switch.
* **Private mode**: private tabs use an off-the-record WebEngine profile, are never written to history or
  suggestions, and get a dark chrome and a "Private Browsing" start page.
* **Library sheet**: bookmarks, reading list, history (grouped by day, search, clear) and downloads, with
  large titles that collapse, inset lists, swipe actions and a context menu (open in new tab, copy link,
  delete).
* **Share sheet** (page menu): copy link, send to device (placeholder), open in new tab, bookmark,
  reading list, reader view (placeholder sheet).
* **Pull to refresh**, **progress bar** along the top of the bar, **downloads** go to `~/Downloads`
  without overwriting existing files (`name (1).ext`) and are logged in the library.
* Start page: favorites grid (bookmarks) and unread reading list.

## Engine selection

| Situation | Engine | Notes |
|-----------|--------|-------|
| QtWebEngine found at configure time, not mock | `WebPane.qml` (`WebEngineView`) | real web |
| `TESSERA_MOCK=1` (tests, screenshots) | `PageView.qml` + `MockSite.js` | deterministic local "web", no network |
| built without QtWebEngine, not mock | `PageView.qml` placeholder | "Web engine unavailable" page |

CMake: `-DTESSERA_BROWSER_WEBENGINE=AUTO|ON|OFF` (default AUTO; ON fails when it is missing). The host
packages are listed in `docs/core-requests/kit-browser.md` (the development host had no QtWebEngine, so
`WebPane.qml` / `WebProfiles.qml` / the initialiser are written against the Qt 6 API but **not yet compiled
or run**). Both engines implement the same contract (documented at the top of `PageView.qml`), so
everything above them (`BrowserTab`, `BrowserRoot`) is exercised by the tests.

## Structure

```
CMakeLists.txt        engine detection + tessera_add_app
assets/icon.svg       original icon (globe of tiles with a compass needle)
src/urlutil.*         UrlUtil       address text <-> URL, display host, normalisation
src/browserstore.*    BrowserStore  bookmarks, history, reading list, downloads log (JSON), suggestions
src/browserenv.*      BrowserEnv    mock flag, engine availability, downloads dir, unique file names, clipboard
qml/Main.qml          AppWindow + BrowserRoot
qml/BrowserRoot.qml   tabs model, bar collapse logic, overview, sheets, toast, downloads/history wiring
qml/BrowserTab.qml    one tab: engine (WebPane | PageView) + StartPage
qml/AddressBar.qml    pill, edit mode, tab swipe, toolbar, progress     (PillLabel, ToolButton)
qml/SuggestionList.qml  qml/TabOverview.qml  qml/TabCard.qml
qml/LibrarySheet.qml  qml/LibraryList.qml  qml/LibrarySwipe.qml (local SwipeActions fix)
qml/PageMenu.qml      qml/ReaderSheet.qml  qml/Toast.qml  qml/StartPage.qml
qml/WebPane.qml, WebProfiles.qml   QtWebEngine only
qml/PageView.qml, MockSite.js      mock web / placeholder
```

## Data

`$XDG_DATA_HOME/tessera/browser/browser.json` (`version`, `bookmarks`, `history` (500 newest),
`reading`, `downloads`), written atomically after every change. Mock mode keeps everything in memory and
seeds a fixed set (clock frozen at 2026-03-14 12:00 UTC so history sections are stable). Downloads land
in `QStandardPaths::DownloadLocation`; mock mode uses a temp folder. WebEngine keeps cookies and cache
under its own storage name `tessera-browser`; private tabs use an off-the-record profile.

## Tests (`scripts/test.sh -L app.browser`)

* `tst_browsercore.cpp` (QtTest): address resolution (domain, path, scheme, localhost, IP, search,
  empty), host display, bookmarks add/remove/toggle with URL normalisation, history de-duplication and
  limit, day sections, reading list, suggestion ranking (bookmarks first, no duplicates), JSON
  persistence round trip, corrupt file tolerance, mock seed, safe and unique download names.
* `tst_browser.qml` (touch driven): tabs and domain display, typing an address with Return, search
  fallback, cancel, suggestions, back/forward, progress bar, link tap, pull to refresh, bar collapses on
  scroll down / returns on scroll up / tap on the strip / stays full at the top, address bar swipe between
  tabs and past the last tab, tab overview select and close (x and swipe, short swipe springs back), last
  tab replaced, private tabs leave no history or suggestions, share sheet bookmark + reading list, library
  swipe-to-delete, search and clear history, open a bookmark, downloads to the Downloads folder, reader
  placeholder, start page favorites.
* `app.browser.shot`: starts the executable headless and fails on any QML warning.

## Screenshots

`screens/` (made with `apps/tools/app-shot.sh browser ...`): `main`, `page-dark`, `collapsed`,
`typing`, `typing-dark`, `start`, `start-dark`, `overview`, `overview-dark`, `overview-gl` (live
thumbnails), `private-start`, `private-overview`, `library`, `share`.

## Known gaps / TODO

* The QtWebEngine path is untested (no QtWebEngine on the dev host): profile download hand-off, the
  passive pull-to-refresh handler over `WebEngineView`, `scrollPosition` driving the bar collapse,
  certificate and permission handling (currently: reject certificate errors, deny feature permissions).
  Needs a run on the phone.
* Reader view is a placeholder sheet (no article extraction); "Send to Device" is a placeholder.
* No URL launch handling yet (`Exec ... %u`, `x-scheme-handler`): see core request 3.
* Tabs are not restored after a restart; no tab groups, find in page, desktop-site toggle, content blockers,
  password or permission manager, per-site settings, download progress UI.
* Thumbnails only with the GL renderer; hidden tabs are shown behind the overview while it is open so
  they can be captured.
* The bottom inset of the page is the collapsed bar; a fully expanded bar covers the last ~60 pt of a page.
