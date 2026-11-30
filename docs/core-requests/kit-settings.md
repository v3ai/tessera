# Requests from the Settings app

## Kit

1. **ListSection header/footer binding loop.** A `ListSection` that is created invisible (or whose `footer`/`header`
   text changes while shown, or that sits in a `Sheet` while the sheet is hidden) logs
   `QML KitText: Binding loop detected for property "height"` (ListSection.qml, footer `height: visible ? implicitHeight : 0`
   and the header's height). Tests fail on that warning. Settings works around it with a local `Hint` component for sections
   that come and go. Proposed: make the header/footer height bindings not read `visible` (use `text !== ""`).
2. **Icons.** The Kit icon set lacks bluetooth, signal bars, speaker, battery, wallpaper (image), grid, accessibility,
   download, headphones, backspace. Settings draws them locally (`apps/settings/qml/Glyphs.js`, 24 x 24 grid, stroke 2);
   please adopt the ones other apps need into `KitIcons.js`.
3. **ListRow with a custom glyph tile.** `ListRow.iconName` only accepts Kit names. Proposed `iconPath` (raw 24 x 24 path
   data) next to `iconName`; Settings' `SRow` currently draws its own tile over a reserved one.
4. **Text field row.** A `FieldRow` (label + TextInput laid out as a grouped-list row, with the section's separator
   handling) is generally useful; see `apps/settings/qml/FieldRow.qml`. Likewise `SliderRow` (slider with small and large marks).
5. **SwipeActions colour bleed.** The action colour behind the first/last row shows as a faint fringe on the rounded
   outer corner of an inset section. Clip the action strip to the row's rounded corners.
6. **Sheet detents and keyboard.** A sheet with a text field should rise above the on-screen keyboard (the compositor
   shrinks the window, so it works, but the medium detent becomes very small); a `detent: "fit"` would help.

## Shell / core

The keys below are written by Settings into the shell's `settings.json` (patching only its own keys) and need a
consumer. Until then they are stored and shown but have no effect.

1. **Screen timeout**: `display.autoLock` (seconds, 0 = never). `PowerController` should read it instead of its fixed 30 s.
2. **Notifications**: `notifications.apps` (`{desktopId: {allow, banners, sounds}}`) and `notifications.previews`; the
   notification service should honour allow (drop), banners (no banner, still in the list) and sounds.
3. **Do Not Disturb extras**: `focus.scheduled/fromHour/toHour` (schedule that sets `ShellState.doNotDisturb`),
   `focus.allowCalls`, `focus.repeatCalls` (call overlay).
4. **Sound / haptics**: `sound.volume`, `sound.ringtone`, `sound.keyboardClicks`, `sound.lockSound`, `sound.haptics`
   (`Haptics` should be silent when `sound.haptics` is false; Kit's `KitHaptics` likewise).
5. **Text size**: `display.textSize` (0..6, 3 = normal) should scale `Theme`/`KitTheme` fonts; `accessibility.boldText` and
   `accessibility.reduceTransparency` likewise (`Material`).
6. **Home screen**: `home.newApps`, `home.labels`, `home.badges`, `home.suggestions`.
7. **Clock format**: `datetime.use24h` should drive `Clock.use24h` (today it follows the locale only); `locale` is written
   as BCP-47 for `Session.restoreLocale()`.
8. **Live reload of `shell.conf`**: Settings writes `appearanceMode`, `darkMode`, `doNotDisturb`, `lowPowerMode`,
   `reduceMotion` to `shell.conf`. `ShellState` loads it at startup only; it should watch the file (Kit already does for
   `darkMode`/`reduceMotion`), or expose `SettingsStore` keys for these so apps need not touch the INI.
9. **Wallpaper selection in the shared store**: `WallpaperStore` reads `wallpaper.ini`; Settings writes that file and mirrors
   `wallpaper.home` / `wallpaper.lock` in `settings.json`. `WallpaperStore` should watch the INI (or move to the store).
10. **Desktop entry URL handlers**: `tessera_add_app` has no `MIME_TYPES` / `%u` option; Settings patches its generated
    `.desktop` files from its own CMakeLists. A first-class option (`MIMETYPES x-scheme-handler/...`, `URL_ARG`) would remove that.
11. **Pairing agent**: Bluetooth pairing that needs a passkey/confirmation needs a BlueZ agent owned by the shell; Settings only
    calls `Device1.Pair()`.
12. **Wi-Fi/Bluetooth/Modem polkit**: toggling radios, changing the SIM PIN and writing the backlight through logind need the
    user's session to be allowed (postmarketOS default policy does for the active session; unverified on the device).
