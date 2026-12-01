# Browser

Web browser for the Tessera phone shell, built on QtWebEngine with the Tessera.Kit UI. A separate
Wayland client (`tessera-app-browser`, desktop id `org.tessera.Browser`). Behaviour follows
`docs/specs/apps-system.md` §5 (tasks B1-B10).

## What it does

* **Address bar, three layouts** (page menu > Layout; saved as `browser.layout`):
  * **Compact** (default): a floating 48 pt capsule between a back plate and a "..." plate. The
    "..." plate opens the page menu with forward, tabs, new / new private tab, bookmarks and history.
  * **Bottom**: capsule over a toolbar (back, forward, share, library, tabs).
  * **Top**: capsule at the top, toolbar at the bottom.
  Tap the capsule to type. Suggestions come from bookmarks and history (favorites and recent pages
  when the field is empty), nearest the field first, growing up from a bottom bar. Free text becomes
  a search. Long press the capsule: copy link, share, bookmark. A progress bar runs along the
  capsule's bottom edge.
* **Minimise rules** (spec 5.3): scrolling down minimises the bar 1:1 over 56 pt. It springs back
  after 24 pt of upward travel, at the top or end of the page, and on short pages. On release it
  settles by speed and fraction. Tap the slim strip to restore it.
* **Tabs**: swipe the capsule sideways to switch (past the last one opens a new tab). Swipe up on
  the bar for the overview. Links that open new tabs land next to their opener.
* **Tab overview**: a two-column grid of window-shaped thumbnails (live on GL, a coloured plate on
  software) with the current tab outlined. Tabs zoom in and out of their cards (GL; a cross-fade on
  software and with Reduce Motion). Swipe a card or tap its x to close. Long press a card: copy link,
  close other tabs, arrange by title / website, close. The "N Tabs" button switches to Private. Long
  press Done for "Close All N Tabs" (with a confirmation).
* **Tab persistence**: open (non-private) tabs and the current one are saved and restored at start.
  Only the current tab loads; the others load when first shown.
* **Private mode**: an off-the-record WebEngine profile. Private tabs never touch history, suggestions,
  saved tabs or remembered permissions, and get dark chrome and a "Private Browsing" start page.
* **Library** (Bookmarks / Reading List / History segments): history keeps one entry per page per
  day, is pruned to 5000 entries and 90 days, and is grouped by day with times. Clear offers last
  hour / today / today and yesterday / all; clearing all also empties the website cache. Long press a
  row: open in new tab / private tab, copy link, delete. A Downloads row lists saved files.
* **Find on page** (page menu): a bar above the keyboard with "N of M", previous / next and Done.
* **Text size** (A- / 100 % / A+, 50-300 %) and **Request Desktop Website** are remembered per host
  (`browser.zoom.<host>`, `browser.desktop.<host>`).
* **Back / forward list**: long press back (the plate or the toolbar button) or forward for up to ten
  entries, nearest first ("title · host"). Picking one jumps several steps.
* **Reader**: pages are checked after every load by `ReaderExtractor`, a tolerant HTML parser that
  never runs scripts. When a page is readable the capsule shows "Reader Available" and a reader
  button. The reader view has twelve text sizes, Sans / Serif and Light / Sepia / Grey / Dark themes.
* **Certificate errors** show an interstitial (Go Back / Show Details / Visit this website when the
  error can be overridden). **Site permissions** (location, camera, microphone, notifications) ask
  with Don't Allow / Allow and are remembered per host (not in private tabs).
* **URL launches**: the .desktop file takes `%u` and handles http / https / HTML. A second launch hands
  its URL to the running browser over the session bus (`org.tessera.Browser`, `Open`) and exits; the
  running one opens a new tab. tel:, mailto:, tessera-settings: and other schemes go to `xdg-open`.
* Share sheet, pull to refresh, downloads to `~/Downloads` without overwriting (`name (1).ext`),
  start page with favorites and the unread reading list.

### Trying the URL hand-off by hand

Mock mode skips the session bus unless `TESSERA_BROWSER_DBUS=1`:

```sh
TESSERA_MOCK=1 TESSERA_BROWSER_DBUS=1 build/bin/tessera-app-browser &
TESSERA_MOCK=1 TESSERA_BROWSER_DBUS=1 build/bin/tessera-app-browser https://harbor.example/tides
# the second process exits at once; the first opens harbor.example in a new tab
```

## Engine setup

| Situation | Engine | Notes |
|-----------|--------|-------|
| QtWebEngine found at configure time, not mock | `WebPane.qml` (`WebEngineView`) | real web |
| `TESSERA_MOCK=1` (tests, screenshots) | `PageView.qml` + `MockSite.js` | deterministic local "web", no network |
| built without QtWebEngine, not mock | `PageView.qml` placeholder | "Web engine unavailable" page |

CMake: `-DTESSERA_BROWSER_WEBENGINE=AUTO|ON|OFF` (default AUTO; ON fails when it is missing). Before
QtWebEngine starts, the phone switches (viewport, touch events, pinch, overlay scrollbars) are
appended to `QTWEBENGINE_CHROMIUM_FLAGS`, plus `--disable-dev-shm-usage` when `/dev/shm` is not
writable (build chroots and some containers; Chromium aborts there otherwise). Values the user set
win, and `--enable-features` lists are merged. Both profiles send a mobile user agent; Request Desktop Website switches to the
engine's desktop agent. Both engines implement the same contract, documented at the top of
`PageView.qml` (navigation, progress, scroll, find, zoom, desktop mode, history lists, reader HTML,
certificate / permission requests). Everything above them is exercised by the tests. The
development host has no QtWebEngine, so `WebPane.qml` / `WebProfiles.qml` are not compiled there;
`tst_webengine.cpp` exercises them wherever the app is built with QtWebEngine (the pmOS package
check), and they were checked against the phone's QtWebEngine 6.14 (aarch64, under qemu-user).

### Profiles and views (the 6.14 start-up crash)

The first phone run died at start with SIGSEGV in `QQuickWebEngineView::setProfile` (a tab's view,
made by the tab Repeater on `ListModel.append`). A `WebEngineView` declared with `settings.*`
group properties initialises the default profile while it is built; its
`profile: profiles ? ... : null` binding then handed it null. Now:

* `WebProfiles` makes each profile once, completely, before any tab sees it:
  `WebEngineProfilePrototype` (storage name set at construction) on QtWebEngine >= 6.9, else a
  `WebEngineProfile` with `storageName` before `offTheRecord`. Both are created at run time, so the
  file loads on every version. `ready` turns true when both exist.
* `WebPane` creates its `WebEngineView` only once its profile exists, with the profile as an
  initial property, never changes it, and sets the view settings after completion. A `load()`
  made before that is replayed.

## Structure

```
CMakeLists.txt        engine detection + tessera_add_app, .desktop %u / MimeType post-edit
assets/icon.svg       original icon (globe of tiles with a compass needle)
src/urlutil.*         UrlUtil         address text <-> URL, display host, normalisation
src/browserstore.*    BrowserStore    bookmarks, history (per day, pruning, range clear), reading list,
                                      downloads log, saved tabs, settings, permissions (JSON)
src/browserenv.*      BrowserEnv      mock flag, engine flags / user agent, D-Bus Open hand-off,
                                      downloads dir, unique file names, clipboard, xdg-open
src/readerextractor.* ReaderExtractor article extraction and allow-listed HTML
qml/Main.qml          AppWindow + BrowserRoot
qml/BrowserRoot.qml   tabs model and persistence, bar layouts and minimise logic, overview zoom,
                      menus, sheets, find, zoom / desktop per host, toast
qml/BrowserTab.qml    one tab: engine (WebPane | PageView), StartPage, ReaderView, lazy restore
qml/AddressBar.qml    capsule, plates, edit mode, tab swipe, swipe up, toolbar, progress
qml/TabOverview.qml   qml/TabCard.qml   qml/SuggestionList.qml   qml/FindBar.qml
qml/LibrarySheet.qml  qml/LibraryList.qml  qml/LibrarySwipe.qml (local SwipeActions fix)
qml/PageMenu.qml      qml/ReaderView.qml  qml/ReaderAppearance.qml  qml/CertificateWarning.qml
qml/Toast.qml  qml/StartPage.qml  qml/PillLabel.qml  qml/ToolButton.qml  qml/Glyphs.js (original)
qml/WebPane.qml, WebProfiles.qml   QtWebEngine only
qml/PageView.qml, MockSite.js      mock web / placeholder
```

## Data

`$XDG_DATA_HOME/tessera/browser/browser.json`: `version`, `bookmarks`, `history`, `reading`,
`downloads`, `tabs`, `currentTab`, `settings` and `permissions`. It is written atomically after
every change. Saved tabs are written 400 ms after a change and on exit. Mock mode keeps everything
in memory and seeds a fixed set (clock frozen at 2026-03-14 12:00 UTC so history sections are
stable) and does not restore tabs. Downloads land in `QStandardPaths::DownloadLocation`; mock mode
uses a temp folder. WebEngine keeps cookies and cache under its own storage name `tessera-browser`.

## Tests (`scripts/test.sh -L app.browser`)

* `tst_browsercore.cpp` (QtTest):
  * address resolution, host display, bookmarks;
  * history: one entry per day, pruning, range clear;
  * reading list, suggestion ranking, JSON round trip, corrupt file tolerance, mock seed;
  * download names, saved tabs without private ones;
  * engine flag merging, mobile user agent, URL argument parser, foreign schemes, Open signal;
  * permissions and settings persistence;
  * reader extraction: article fixture, allow-list, rejects, broken markup.
* `tst_browser.qml` (touch driven, 48 cases):
  * typing, search, suggestions;
  * bar layouts: compact default, more menu, layout switch to bottom / top;
  * minimise rules and release settling;
  * tab swipe, swipe up to the overview;
  * overview: select, close, card menu (close others, arrange), Done long press (close all);
  * private tabs and the group menu;
  * lazy tab restore, link tabs next to the opener;
  * library sections, clear today, history menu into a private tab, downloads;
  * find on page, text size and desktop site per host, back list several steps back;
  * reader: available hint, themes, persistence, links;
  * certificate page, permission alert, foreign schemes, forwarded launch;
  * downloads, share sheet, pull to refresh.
* `tst_webengine.cpp` (QtTest, QtWebEngine builds only; skipped elsewhere): three tabs (one
  private) appended through `BrowserTab` the way `BrowserRoot` does, each on the right profile,
  pages loaded, then a tab added and one closed (`tests/engine/tabs.qml`).
* `app.browser.shot`: starts the executable headless and fails on any QML warning.

## Screenshots

`screens/` (`apps/tools/app-shot.sh browser ...`, scale 2):
* Bar layouts: `main` (compact), `main-dark`, `main-bottom`, `main-top`, `collapsed`, `more-menu`,
  `page-menu`.
* Typing and start pages: `typing`, `typing-dark`, `start`, `start-dark`, `page-dark`,
  `private-start`.
* Overview: `overview`, `overview-dark`, `private-overview`, `overview-gl` (live thumbnails),
  `overview-zoom-gl` (mid zoom).
* Library: `library`, `library-history`, `library-history-dark`, `library-clear`.
* Page tools: `find`, `reader`, `reader-dark`, `reader-sepia`, `share`.

## Known gaps / TODO

* The QtWebEngine path is not compiled on the dev host (only by the package build and its
  `tst_webengine`). A phone run is still needed for: downloads, pull
  to refresh over `WebEngineView`, scroll-driven minimising, find, zoom, history lists, the
  certificate and permission signals, and reader HTML.
* The desktop user agent is set on the whole profile before each load, so the last loaded tab's
  choice wins for background requests from other tabs.
* Clearing history empties the HTTP cache but not cookies: the QML profile has no cookie API (core
  request 8).
* The bottom layout keeps the plain bar background (not restyled as floating material).
* P2 not done: bookmark folders and editing, the reading list's lead image column (B11).
* The history row time uses the body size, not the spec's 13 pt.
* No screenshot of the back / forward list menu (covered by `test_backListGoesSeveralStepsBack`).
* "Send to Device" is a placeholder (core request 5); no download progress UI (core request 6), no
  content blockers or password manager.
* Thumbnails only with the GL renderer.
