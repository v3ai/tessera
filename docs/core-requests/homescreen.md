# homescreen core requests

## Notification badge counts without a sibling DEPENDS edge
- Status: open
- Need: homescreen draws `NotificationStore.badges` ({appId: n}) on icons. A direct `DEPENDS Tessera.Notifications`
  is a sibling edge in the middle row of the module DAG (AGENTS.md), so it needs approval.
- Why: typed access and no reliance on the registry name; today the badge source is looked up lazily.
- Proposed API: either allow `homescreen -> notifications` in the DAG, or move the read-only `badges`/`badgeCount(appId)`
  surface to `Tessera.Services` (e.g. a `Badges` facade that the notification store fills).
- Workaround meanwhile: `HomeScreen.notificationStore` is `Registry.object("NotificationStore")` (the store registers
  itself there), re-resolved on `Registry.objectRegistered`. Any object with a `badges` map works, so tests inject a
  fake; with no store there are simply no badges.

## Widget catalog from the widgets module
- Status: open
- Need: a list of the widgets the widgets module offers, with the sizes each supports.
- Why: the edit-mode picker sheet (`WidgetPicker.qml`) and the Today page hard-code `ClockWidget`, `BatteryWidget`,
  `WeatherWidget`, `CalendarWidget` and the sizes `small|medium|large`.
- Proposed API: `WidgetCatalog` singleton in Tessera.Widgets: `entries: [{type: "ClockWidget", title, sizes: ["small", ...]}]`.
- Workaround meanwhile: static list in `WidgetPicker.qml`; `WidgetHost` creates widgets with
  `Qt.createComponent("Tessera.Widgets", type)` and shows an empty material tile when a type is missing.

## Home gesture returns to the first page
- Status: open
- Need: `ShellState.goHome()` while the home screen is already showing should send the pager to page 0 (and close a
  folder / leave edit mode, which it already does through `editMode`/`folderOpen`).
- Why: pressing home on a later page jumps to the first page.
- Proposed API: homescreen would react to a `ShellState.homeRequested()` signal (emitted by `goHome()` when no app
  is visible); alternatively `goHome()` writes `homePage = 0` itself (homescreen then follows `homePage`, which it already does).
- Workaround meanwhile: none (the user swipes back).

## App actions in the long-press menu
- Status: open
- Need: `AppModel` role `actions` ([{id, name, icon, exec}]) from the `[Desktop Action ...]` groups of the .desktop file,
  and `AppModel.launchAction(appId, actionId)`.
- Why: iOS-style quick actions in the long-press menu next to "Edit Home Screen" / "Remove App".
- Workaround meanwhile: the menu offers only the two shell actions.

## Folder / edit state for the wallpaper and status bar (informational)
- Status: open
- Need: nothing now. The wallpaper already dims for `folderOpen`/`appLibraryOpen`. If a blur of the *home screen itself*
  (not only the wallpaper) behind a folder should be shared with other modules, `Backdrops` would need a `homeContent`
  item that homescreen can name; today homescreen blurs its own page layer with a `MultiEffect` when GL is available.
