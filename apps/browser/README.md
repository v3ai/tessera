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

## Fast launch: the engine stays alive

QtWebEngine needs seconds of CPU before it can show a page on a phone (dynamic linking, Qt, the
QML scene, Chromium's start, the first frame, then the page), and no Chromium switch removes
that. So the app is two programs and a launch is normally a window map:

* **`tessera-app-browser`**, the launcher (`launcher/launcher.cpp`, plain libc, a few
  milliseconds). The desktop entry runs it. It sends one message to
  `$XDG_RUNTIME_DIR/tessera-browser.sock` and exits: `show`, `open <address>` (one line per
  argument, then the window is shown), `ping` (a second `--background` start), `close`
  (`tessera-app-browser --close`: close the window as the shell would) or `quit`
  (`tessera-app-browser --quit`: end the engine). When nobody answers "ok" within 3 s it
  `execv`s the engine with the same arguments. Before waiting it sends SIGCONT to the socket's
  owner, in case something stopped it.
* **`tessera-app-browser-engine`**, the app itself. It listens on that socket and outlives its
  window:
  * `--background` builds everything (Chromium included) and maps nothing. The shell starts it
    this way 8 s after boot (desktop key `X-Tessera-Prewarm=true`, `AppModel.startBackgroundApps`;
    `TESSERA_APP_PREWARM=0` turns that off) and does not end the process when its window closes.
    Nothing is loaded from the network meanwhile: a restored tab starts loading when the window
    first shows.
  * Closing the window (swiping the card away) hides it: `BrowserRoot.enterBackground()` saves a
    picture of the page, closes the private tabs, saves the tab list, freezes the current page
    (`WebEngineView.LifecycleState.Frozen`: no timers, no sound, no CPU) and discards the
    others. The next launch shows the window with the page as it was.
  * Memory: every 15 s without a window the engine reads `/proc/meminfo`. Below the shell's own
    limit for closing background apps (`TESSERA_APP_LOWMEM_KB`, default 12 % of the memory, at
    least 256 MB) it ends itself: the next launch is a cold start with the saved tabs. After
    `TESSERA_BROWSER_PAGE_KEEP_S` (default 600) it also discards the frozen page and keeps only
    the engine. The shell's `AppSuspender` never stops the browser (it has no
    `X-Tessera-Suspend`, downloads and audio go on behind other apps); under memory pressure the
    shell closes the browser's window like any other, and the rule above frees the rest.
  * It leaves with its compositor (the Wayland connection breaks), and a hidden engine that
    cannot own the socket quits at once.
* **The last page's picture**: the page as it was on screen when the window closed
  (`$XDG_CACHE_HOME/tessera/browser/last-page.jpg` + `.json`, never a private tab, the start page
  or the reader). After a cold start, and when a discarded page comes back, it covers the page
  until that has loaded again (8 s at most).
* Mock mode, screenshots (`TESSERA_APP_SHOT`) and `TESSERA_BROWSER_KEEPALIVE=0` always run the
  engine as a process of their own, with no socket; `--background` does nothing there.
* The engine executable links the app library with `--no-as-needed`. With `--as-needed` (the
  default on Ubuntu) the library was dropped from the executable and loaded with the
  QML module, after `QGuiApplication` existed, so `QtWebEngineQuick::initialize()` and the
  Chromium switches came too late (Qt warned about it).

### Numbers

Development host (Ryzen, llvmpipe, QtWebEngine 6.10 unpacked privately), a heavy local page (160
cards, 40 images, a blurred sticky header, 4000 script functions). The host was busy with other
builds: ranges, not precise values. Nothing here was measured on the phone.

| Launch (nested shell under weston, ms after the launch) | first frame | page painted |
|---|---|---|
| cold: process start, as before | 491 (433-1001) | 667 (645-1292) |
| engine started in the background, first window | 171 (164-212) | 171 (144-248) |
| engine kept after closing the window | **16 (7-31)** | already there |

| Cold start alone, ms since exec | first frame | page painted |
|---|---|---|
| host | 449 | 586 |
| two cores at half speed (cgroup quota), fresh profile | 1860 | 2869 |
| two cores at half speed, warm profile | 912 | 1684 |

The launcher itself takes 17-22 ms including the engine's answer. The first window of a
background engine still pays for Qt Quick's window start, which cannot happen before the window
is exposed: `show()` 35-50 ms, 150-250 ms until the scene graph is ready (render thread, EGL
context), 150-180 ms for the first frame (shaders, glyphs, textures), measured on a loaded host;
loading the restored page adds 100-250 ms. Loading that page while hidden would save those, at
the price of network use nobody asked for; it is not done.

Memory (PSS of the engine and its children; llvmpipe inflates it): background engine without a
page 267 MB, heavy page open 401 MB, window closed with the page frozen 400 MB, page discarded
339 MB.

Touch scenario (`TESSERA_BROWSER_TRACE_SCENARIO=scroll`: three flings, a two second drag, a
pinch out and in; frame intervals of the window, software compositing, no vsync under Xvfb):

| Chromium switches | fling p50 / p95 / over 34 ms | drag p50 / p95 | pinch p50 / p95 |
|---|---|---|---|
| ours (below) | 15.9 / 28.1 ms / 4.1 % | 10.9 / 20.7 ms | 10.8 / 22.9 ms |
| + `--num-raster-threads=4` | 16.2 / 31.8 / 3.2 % | 11.9 / 22.0 | 12.3 / 22.4 |
| + `--num-raster-threads=1` | 15.5 / 27.8 / 1.8 % | 10.6 / 19.7 | 10.6 / 21.1 |
| + `--ignore-gpu-blocklist --enable-gpu-rasterization` | 21.4 / 38.5 / 12.7 % | 10.1 / 24.8 | 11.3 / 24.6 |

The raster thread counts are within the noise. Forcing the GPU path where Chromium had chosen
software (llvmpipe here) made flings clearly worse and the first paint several times slower, so
no switch that overrides Chromium's own GPU decisions is set. Whether the phone's GPU path is
on is a question for the phone: see "Measuring" below. The sandbox stays on.

### Measuring (also on the phone)

`TESSERA_BROWSER_TRACE=1` prints `browser-trace: <ms since exec> <event>` on stderr: `engine-init`,
`app`, `view-created`, `window-visible` / `window-hidden`, `activated` (the launcher asked for the
window), `scene-graph-ready`, `first-sync`, `first-frame`, `frame-after-activate`, `load-started`,
`load-finished`, `first-paint`, `first-contentful-paint` (read from the page), and after every
burst of frames `frames n= fps= p50= p95= max= over20= over34=` (intervals in ms).
`TESSERA_BROWSER_TRACE=2` also prints the text of each loaded page: with `chrome://gpu` as the
address that is Chromium's own report (GPU compositing, rasterization, the GL renderer), readable
over ssh. `TESSERA_BROWSER_TRACE_SCENARIO=scroll[,quit]` runs the touch scenario above once the
first page is painted. Example, on the phone, from a shell with the session's environment:

```sh
tessera-app-browser --quit
TESSERA_BROWSER_TRACE=2 TESSERA_BROWSER_TRACE_SCENARIO=scroll tessera-app-browser chrome://gpu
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
development host has no QtWebEngine, so `WebPane.qml` / `WebPage.qml` / `WebProfiles.qml` are not compiled there;
`tst_webengine.cpp` exercises them wherever the app is built with QtWebEngine (the package build's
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
CMakeLists.txt        engine detection + tessera_add_app, launcher + engine executables,
                      .desktop %u / MimeType / X-Tessera-Prewarm post-edit
launcher/launcher.cpp tessera-app-browser: wakes the living engine or becomes it (libc only)
assets/icon.svg       original icon (globe of tiles with a compass needle)
src/urlutil.*         UrlUtil         address text <-> URL, display host, normalisation
src/browserstore.*    BrowserStore    bookmarks, history (per day, pruning, range clear), reading list,
                                      downloads log, saved tabs, settings, permissions (JSON)
src/browserenv.*      BrowserEnv      mock flag, engine flags / user agent, D-Bus Open hand-off,
                                      downloads dir, unique file names, clipboard, xdg-open,
                                      control socket / staying alive, background memory rule,
                                      last page picture, trace and touch scenario
src/readerextractor.* ReaderExtractor article extraction and allow-listed HTML
qml/Main.qml          AppWindow + BrowserRoot; hidden start, close = background, show on request
qml/BrowserRoot.qml   tabs model and persistence, bar layouts and minimise logic, overview zoom,
                      menus, sheets, find, zoom / desktop per host, toast
qml/BrowserTab.qml    one tab: engine (WebPane | PageView), StartPage, ReaderView, lazy restore
qml/AddressBar.qml    capsule, plates, edit mode, tab swipe, swipe up, toolbar, progress
qml/TabOverview.qml   qml/TabCard.qml   qml/SuggestionList.qml   qml/FindBar.qml
qml/LibrarySheet.qml  qml/LibraryList.qml  qml/LibrarySwipe.qml (local SwipeActions fix)
qml/PageMenu.qml      qml/ReaderView.qml  qml/ReaderAppearance.qml  qml/CertificateWarning.qml
qml/Toast.qml  qml/StartPage.qml  qml/PillLabel.qml  qml/ToolButton.qml  qml/Glyphs.js (original)
qml/WebPane.qml, WebPage.qml, WebProfiles.qml   QtWebEngine only
qml/PageView.qml, MockSite.js      mock web / placeholder
```

## Data

`$XDG_DATA_HOME/tessera/browser/browser.json`: `version`, `bookmarks`, `history`, `reading`,
`downloads`, `tabs`, `currentTab`, `settings` and `permissions`. It is written atomically after
every change. Saved tabs are written 400 ms after a change and on exit. Mock mode keeps everything
in memory (downloads and the page picture in a temporary folder of the process) and seeds a fixed set (clock frozen at 2026-03-14 12:00 UTC so history sections are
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
  * staying alive: control messages, the engine's socket (open / show / ping / close, a second
    engine, a stale socket file), the real launcher (becomes the engine when none answers, wakes
    a living one, full paths for local files, mock / screenshot / keep-alive-off runs), the
    background memory rule, the page picture (saved, forgotten, read at the next start).
* `tst_browser.qml` also covers the background mode: pages rested and private browsing ended,
  other tabs discarded, a long rest dropping the page and showing its picture, nothing loading
  while started in the background, a restored tab under its picture until it has loaded.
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

* Fast launch is measured on the development host only. To check on the phone: the trace
  numbers for a cold, a background-started and a kept launch; `chrome://gpu` (hardware
  compositing and rasterization on the phone's GPU); touch scroll and pinch; memory of the idle
  engine; that audio stops when the window is closed.
* The first window of a background engine still takes a few hundred milliseconds (Qt Quick's
  window start, see "Numbers").
* Not checked: a download still running when the window is closed. The engine keeps running,
  so it should finish, but nothing shows it until the window is back.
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
