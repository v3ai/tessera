## App install time in AppModel
- Status: open
- Need: an `addedAt` role (qint64 ms since epoch, 0 if unknown) on AppModel, e.g. the .desktop file's birth/modification time.
- Why: "Recently Added" should show the newest installed apps. Without it the library uses reverse model order.
- Proposed API: `AppModel.AddedAtRole` / role name `addedAt` (also in `get()`/`app()` maps).
- Workaround meanwhile: `Library.js` sorts by `addedAt` when present and falls back to reverse model order.

## Launch history for Suggestions
- Status: open
- Need: persistent per-app launch counts/last-launch time (e.g. `AppModel.recentApps(limit)` or a role `lastLaunched`), fed by `AppModel.launch`.
- Why: Suggestions should survive restarts and reflect real usage, including launches from the dock and search.
- Proposed API: `Q_INVOKABLE QStringList AppModel::recentApps(int limit)`.
- Workaround meanwhile: AppLibrary keeps an in-session list of apps launched from the library and pads with the first model entries.

## Core status (core/requests wave)

- App install time in AppModel: **done.** `AppModel` role `addedAt` (ms since epoch, the .desktop file's birth time, else mtime; 0 for mock apps) is in `get()`/`app()` too. The library can drop its fallback once it sorts on the role.
- Launch history for Suggestions: **done.** `AppModel.launchCount(appId)`, `lastLaunched(appId)`, `recentApps(limit)`, roles `lastLaunched` / `launchCount`, signal `launchCountChanged(appId)`. Every `AppModel.launch()` (dock, library, search, notifications) is counted and persisted in `SettingsStore` key `usage` (stored whole under one key because app ids contain dots; written deferred, 2 s debounce, flushed on exit). `AppModel.clearUsage()` resets. Modules adopt in their own code.

## SettingsStore.setValue with a JS object from QML stores null
- Status: open
- What: `SettingsStore.setValue("applibrary.t", {"a": [1, 2]})` from QML stores `null` (the QVariant holds a QJSValue,
  which `QJsonValue::fromVariant` does not convert). Proposed: unwrap `QJSValue` (`toVariant()`) in `setValue`/`setValueAt`.
- Workaround meanwhile: the App Library keeps its launch history as a JSON string under `applibrary.launches`.

## Card grid tokens (AL-2)
- Status: open
- Need: `Theme.library.{cardSize: 158, cardInset: 27.5, columnGap: 22, rowGap: 12, slotPadding: 14, slotGap: 10,
  clusterIcon: 26, clusterGap: 8, categoryPanelWidth: 352}` (the card is the small widget size, CORE-1).
- Workaround meanwhile: local readonly properties in AppLibrary.qml, CategoryCard.qml and CategoryFolder.qml.
