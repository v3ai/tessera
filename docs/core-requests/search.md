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
