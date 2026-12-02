## Settings URI scheme for deep links
- Status: open
- Need: a registered handler for the `tessera-settings:<panel>` URI scheme (xdg `x-scheme-handler/tessera-settings`), implemented by the Settings app or the shell, opening the named panel.
- Why: search lists settings panels ("Bluetooth", "Display & Brightness", ...) and opens them directly.
- Proposed API: `tessera-settings:<panel>` with panels `wifi bluetooth mobile display wallpaper sound notifications battery privacy storage language datetime about`. Search calls `QDesktopServices::openUrl(QUrl("tessera-settings:bluetooth"))`; if no handler is installed it signals failure with an error haptic and stays open.
- Workaround meanwhile: the URL is passed to QDesktopServices; in mock mode the action is only recorded (`SearchEngine.lastAction`).

## Contacts service
- Status: open
- Need: a contacts provider in Tessera.Services (e.g. `Contacts { model; search(query) }`, backed by Evolution Data Server or a vCard store).
- Why: search shows contacts and dials them (`tel:` URL).
- Proposed API: `Contacts.search(query, limit) -> [{name, number}]`, `Contacts.available`.
- Workaround meanwhile: `SearchEngine` has a small provider of its own: mock list under TESSERA_MOCK, otherwise `*.vcf` files in `<dataDir>/contacts` and `~/.local/share/contacts` (FN and first TEL). No contacts means no section.

## Launch counts / usage store
- Status: open
- Need: `AppModel.launchCount(appId)` / `lastLaunched(appId)` maintained by `AppModel.launch()`, so the home screen, app library and search share usage data.
- Why: ranking and suggested apps use how often an app is launched, regardless of which surface launched it.
- Proposed API: `Q_INVOKABLE int launchCount(const QString &appId)` plus a `launchCountChanged` signal.
- Workaround meanwhile: search keeps its own counts (`<configDir>/search.ini`, not persisted when ephemeral) for launches that go through search.

## Pull-down hand-off contract (homescreen)
- Status: open
- Need: confirmation that the home screen drives `ShellState.searchProgress` 1:1 with the finger during the pull and, on release, resets it to 0 and sets `searchOpen` (in either order).
- Why: search renders from `searchProgress` while pulled and springs from that value on release (no snap).
- Proposed API: none (documented contract).
- Workaround meanwhile: search defers settling one event-loop turn so either order works.

## Search workarounds added (review fixes)
- Contacts: search re-reads the vCard directories each time it opens (mtime/size check); switch to `Contacts.search()` once it exists.
- Settings rows (and the idle "Settings" shortcuts) are hidden when `xdg-mime query default x-scheme-handler/tessera-settings` reports no handler, so they never fail on a real device. Landing the handler (above) makes them appear.
- Suggested apps: launched apps first, then a dock-like default order (phone, messages, browser, camera). `AppModel.launchCount` would make this cover home-screen launches too.

## Core status (core/requests wave)

- Settings URI scheme: **done (API); handler registration still packaging.** New `SettingsLinks` singleton: `panels`, `url(panel)`, `panelOf(url)`, `open(panelOrUrl)`, signal `panelRequested(panel)`, `lastPanel`. Panels: wifi bluetooth mobile display wallpaper sound notifications battery privacy storage language datetime about. `open()` always emits `panelRequested` and updates `lastPanel` (own `lastPanelChanged` signal, so observing it does not change routing). An in-process Settings UI calls `SettingsLinks.registerHandler()`; otherwise the app whose .desktop lists `MimeType=x-scheme-handler/tessera-settings` is started through `AppModel.launchWithUrl` (%u = the URL, compositor session environment, tracked launch). With no handler `open()` returns false and `SettingsLinks.available` is false so search can hide the rows; the mock app list only records and returns true. Installing a Settings app and its `x-scheme-handler/tessera-settings` .desktop entry is outside core.
- Contacts service: **declined for core** (services).
- Launch counts / usage store: **done.** `AppModel.launchCount/lastLaunched/recentApps` (see applibrary.md). Search can drop its own counts.
- Pull-down hand-off contract: **confirmed as documented**; core did not change `searchProgress` semantics.

## Virtual keyboard input context in the test/dev environment (SR-1)
- Status: open (harness / packaging, not code)
- Finding: with `QT_IM_MODULE=qtvirtualkeyboard` the shell loads the `QtQuick.VirtualKeyboard` QML module and registers
  the InputPanel, but the **platform input context plugin** `platforminputcontexts/libqtvirtualkeyboardplugin.so` is not
  installed on the dev host (Debian splits it into `qt6-virtualkeyboard-plugin`). Qt then falls back to the compose
  context, `Qt.inputMethod.show()` is a no-op and `ShellState.keyboardVisible` can never become true, in the shell
  as well as in tessera-shot. Search focus is correct: `searchInput` has active focus synchronously when
  `searchOpen` turns true, and search now also calls `Qt.inputMethod.show()` (a programmatic focus change alone
  does not raise the panel on every platform).
- Need: `qt6-virtualkeyboard-plugin` added to the documented dev/CI dependencies (README / docs/TESTING.md / CI image)
  and to the device image's package list (postmarketOS: `qt6-qtvirtualkeyboard` ships it); optionally tessera-shot
  printing a warning when `QT_IM_MODULE=qtvirtualkeyboard` but no such input context could be created.
- Meanwhile: `modules/search/tests/search-keyboard.json` (tap the Search pill, expect `searchOpen` and
  `keyboardVisible`, then Cancel and expect both false) is registered as ctest `search.e2e_keyboard` only when CMake
  finds the plugin, so it runs wherever it can pass. `tst_search` covers the focus path.

## Settings shortcuts removed from the zero-query state (SR-2)
- Status: info
- The overlays spec 9.4 says the empty field shows suggestions and recent searches only. The idle
  "Settings" shortcuts and their test (`test_quickSettingsOpenDeepLink`) were removed; settings stay
  reachable as search results (`settingsDeepLink` in tst_searchengine still covers the deep link).
  `SearchEngine.quickSettings()` is kept for callers outside search.
- Launch history: suggestions also count `AppModel.lastLaunched()` so launches from the home screen
  help; a full per-launch history from core (timestamps of every launch) would make the ranking exact.

## Opening search re-blurs every frame (performance)
- Status: open (owners: wallpaper, homescreen, core)
- Need: while search opens, the wallpaper zooms and dims (it derives that from ShellState), so the
  underlay changes on every frame: the home screen's own materials (dock, widgets, folders sample
  `Backdrops.wallpaper`) and the search veil all re-capture and re-blur. Measured on xvfb/llvmpipe at
  2.75x: 19 offscreen passes on every other frame of the opening animation, of which the veil is ~7.
- Proposed: (1) the wallpaper keeps one blurred copy of its image and applies zoom and dim in the
  sampling shader, so materials over the wallpaper need no new blur while it zooms (blur and zoom
  commute closely enough at these blur radii); (2) a core Material mode that samples a shared blurred
  backdrop (see core.md "Shared material backdrops"), which the veil would use.
- Workaround meanwhile: none in search; the veil's dimmer is folded into its tint to save one
  full-screen blend per frame.
