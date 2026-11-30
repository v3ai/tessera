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
