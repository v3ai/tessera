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

**Status (feature/live-settings):** items 1-9 are done (see `docs/SETTINGS-KEYS.md`); item 3 (call filtering), the sound keys
in item 4 (no sound playback in the shell) and the clock part of item 7 (`datetime.automatic`) are the only parts left.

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
8. **BLOCKING - live reload of `shell.conf`**: Settings writes `appearanceMode`, `darkMode`, `doNotDisturb`, `lowPowerMode`,
   `reduceMotion` to `shell.conf`. `ShellState` loads it at startup only, and `ShellState::persist()` rewrites every
   persisted key from memory on any change, so a Control Center toggle silently reverts what Settings wrote (and Kit apps,
   which do watch the file, can go dark while the shell stays light). `ShellState` must watch `shell.conf` and re-read it
   (merging, not rewriting stale values), or these keys must move into `SettingsStore`, which the shell already watches.
   Until then the Settings rows say the change applies after a shell restart.
9. **Wallpaper selection in the shared store**: `WallpaperStore` reads `wallpaper.ini`; Settings writes that file and mirrors
   `wallpaper.home` / `wallpaper.lock` in `settings.json`. `WallpaperStore` should watch the INI (or move to the store).
10. **Desktop entry URL handlers**: `tessera_add_app` has no `MIME_TYPES` / `%u` option; Settings patches its generated
    `.desktop` files from its own CMakeLists. A first-class option (`MIMETYPES x-scheme-handler/...`, `URL_ARG`) would remove that.
11. **Pairing agent**: Bluetooth pairing that needs a passkey/confirmation needs a BlueZ agent owned by the shell; Settings only
    calls `Device1.Pair()`.
12. **Wi-Fi/Bluetooth/Modem polkit**: toggling radios, changing the SIM PIN and writing the backlight through logind need the
    user's session to be allowed (postmarketOS default policy does for the active session; unverified on the device).
13. **Shared passcode back-off**: Settings keeps the failed-attempt count and lock deadline in `settings.json` under
    `passcodeBackoff` (`{failed, until}`, wall-clock ms). Core's lock screen and the Passcode service should share the same
    record so guessing in one place counts in the other.
14. **System volume and brightness polling**: Settings polls `wpctl`/`pactl` and the backlight while its pages are open. A
    `Audio`/`Display` service in the shell with change signals over D-Bus would remove the polling.
15. **Early deep-link hook**: `tessera_add_app` main has no pre-engine hook; Settings forwards a second instance's link from a
    `Q_COREAPP_STARTUP_FUNCTION`. A supported single-instance option in `runApp` would replace that.
16. **Discoverable Bluetooth**: done in the app: the Bluetooth page sets `Adapter1.Discoverable` (with
    `DiscoverableTimeout = 0`) while it is open and clears it when it closes. If the shell later owns the adapter policy it
    should keep honouring that request.
17. **Date & time**: Settings now writes the clock and the zone through systemd-timedated (`SetTime`, `SetTimezone`,
    `SetNTP`, polkit-interactive). On postmarketOS/OpenRC `timedated` may not be running; the shell (or packaging) should
    make sure `org.freedesktop.timedate1` is available (a packaged timedated, or a small shell-side implementation of the
    same three methods and two properties). Without it "Set Automatically" is disabled and the clock cannot be changed.

## Kit (2)

7. **Text-size table (foundations F-3)**: Settings now writes `display.textSize` 0..11 (7..11 only while
   `accessibility.largerText` is on, turning it off clamps to 6) and previews Body at each step from a local copy of the
   table (`apps/settings/qml/TextSteps.js`). `KitSettings` still clamps to 0..6; once the Kit has the 12-step table the
   preview should read it from `KitTheme` and the local copy goes away.
8. **New accessibility keys** written by Settings (Accessibility > Display & Text Size): `accessibility.increaseContrast`,
   `accessibility.buttonShapes`, `accessibility.onOffLabels`, `accessibility.differentiateWithoutColor`. Consumers:
   `KitSettings`/`LiveSettings` (F-8, F-9, F-10) and `Toggle` (on/off glyphs), `NavButton`/`KitButton` (button shapes).
   They need lines in `docs/SETTINGS-KEYS.md` (architect-owned).
9. **Picker controls**: Settings has a local month grid (`CalendarGrid.qml`) and wheel column (`WheelColumn.qml`, snapping
   ListView with selection ticks). A Kit `DatePicker`/`TimePicker` (inline, spring-snapped wheels) would serve Calendar,
   Clock and Reminders too.
