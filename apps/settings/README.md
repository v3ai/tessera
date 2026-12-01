# Settings

The system preferences app: root list with search, then Wi-Fi, Bluetooth, Mobile Data, Notifications,
Sounds & Haptics, Focus, General (About, Software Update, Date & Time, Language & Region), Display &
Brightness, Wallpaper, Home Screen, Accessibility, Passcode and Battery. Built with Tessera.Kit;
Wayland client `org.tessera.Settings`.

## Deep links

`tessera-settings://<panel>` (also `tessera-settings:<panel>`). The `.desktop` file lists
`MimeType=x-scheme-handler/tessera-settings;` and `Exec=... %u` (appended by `CMakeLists.txt`, because
`tessera_add_app` has no option for it). A second process forwards the URL to the running one over the
session bus (`org.tessera.Settings`, method `Open`) and exits; that happens in a `Q_COREAPP_STARTUP_FUNCTION`
before any QML is loaded, so the second instance never builds a window. `DeepLink` (C++) parses the URL;
`RootPage.open()` pushes the page (pages below General open with General in the back stack).

Panels: `wifi bluetooth mobile notifications sound focus general about update datetime language display
wallpaper home accessibility passcode battery`; aliases `privacy` (passcode), `storage` (about), `sounds`,
`dnd`, `cellular`, `brightness`, `appearance`. The shell's own list (`SettingsLinks.panels`) is covered.

## Where things are stored

Apps cannot link the shell core, so `PrefsStore` (C++) reads and writes the same files the shell does. Every
write re-reads the file and patches only the key it owns (the shell and the setup assistant watch them).

| What | File | Keys |
|------|------|------|
| Appearance, Do Not Disturb, Low Power Mode, Reduce Motion | `shell.conf` (INI of `ShellState`) | `appearanceMode` (light/dark/auto), `darkMode`, `doNotDisturb`, `lowPowerMode`, `reduceMotion` |
| Wallpaper | `wallpaper.ini` (what `WallpaperStore` loads) and `settings.json` | `home`, `lock`; mirrored as `wallpaper.home`, `wallpaper.lock` |
| Passcode | `settings.json` | `passcode` = `{algo: pbkdf2-sha256, iterations: 100000, salt, hash, length}` exactly as `Passcode` in core writes it |
| Per-app notifications | `settings.json` | `notifications.apps` = `{<desktop id>: {allow, banners, sounds}}` (one key: ids contain dots), `notifications.previews` |
| Sound | `settings.json` | `sound.volume`, `sound.ringtone`, `sound.keyboardClicks`, `sound.lockSound`, `sound.haptics` |
| Focus | `settings.json` | `focus.scheduled`, `focus.fromHour`, `focus.toHour`, `focus.allowCalls` (0 everyone, 1 favorites, 2 no one), `focus.repeatCalls` |
| Display | `settings.json` | `display.autoLock` (seconds, 0 = never), `display.textSize` (0..6, default 3) |
| Home Screen | `settings.json` | `home.newApps` (home/library), `home.labels`, `home.badges`, `home.suggestions`; "Reset Launch History" removes `usage` |
| Accessibility | `settings.json` | `accessibility.largerText`, `.boldText`, `.reduceTransparency` |
| Date & language | `settings.json` | `datetime.use24h`, `datetime.automatic`, `locale` (BCP-47, the key `Session.locale` restores) |

`PrefsStore` never overwrites a `settings.json` it cannot read or parse (the passcode record lives there): writes
return false and are skipped, as the core `SettingsStore` does. A missing file is an empty document.

**Live.** Everything above takes effect in the running shell without a restart: the shell watches `shell.conf`
(`ShellState` merges external edits and writes back only the key that changed, so Control Center toggles and the
auto appearance flow back into Settings' rows) and `settings.json` (`LiveSettings` in core), and Kit apps follow dark
mode, reduce motion, text size, bold text and haptics through `KitSettings`. The per-key table (writer, consumers, test)
is `docs/SETTINGS-KEYS.md`; keys that still have no consumer (lock sound, ringtone, keyboard click sound, call filtering,
automatic date and time, the shared back-off) are listed there.

The passcode back-off (failed count and deadline) is kept in `settings.json` under `passcodeBackoff`, so relaunching
Settings does not reset it.

In mock mode (`TESSERA_MOCK=1`, screenshot runs) `PrefsStore` is memory-only: nothing is written.

## System services (each behind an interface with a mock)

| Service (QML singleton) | Real backend | Mock |
|--------------------------|--------------|------|
| `WifiService` | NetworkManager via NetworkManagerQt (compiled in when installed; otherwise "unavailable") | 6 fixed networks, join/forget/scan |
| `BluetoothService` | BlueZ over system D-Bus (`GetManagedObjects`, `Adapter1`, `Device1`); discovery starts once the adapter is powered, paired devices are trusted, RSSI-only updates do not refresh the lists | paired and nearby devices |
| `MobileService` | ModemManager over D-Bus (IMEI, operator, signal, SIM PIN lock/change with retries and PUK state). The data switch is the shell's cellular-data semantics: autoconnect of the Gsm connections plus deactivating the active one (NetworkManagerQt); the WWAN radio is never touched, it carries calls and SMS | one SIM, PIN 1234, 3 tries then PUK |
| `AudioService` | `wpctl` on `@DEFAULT_AUDIO_SINK@`, `pactl` as fallback; writes coalesced to 60 ms, polled every 2 s while the Sounds page is visible | 70 % |
| `DisplayService` | sysfs `/sys/class/backlight` for reading, logind `Session.SetBrightness` for writing (sysfs write if logind answers with an error); polled every 3 s while the Display page is visible | 60 % |
| `SystemInfo` | `/etc/os-release`, device tree / DMI model, `QStorageInfo`, `/sys/class/power_supply` | fixed device |
| `AppCatalog` | scans `.desktop` files (visible apps) | 7 fixed apps |

A missing service never breaks a page: Wi-Fi/Bluetooth/Mobile show their toggle disabled with an explanation.

## Structure

```
src/        prefsstore, passcodestore, wifiservice, bluetoothservice, mobileservice, displayservice, audioservice,
            systeminfo, appcatalog, deeplink (C++ QML singletons) + common.h (mock switch)
qml/        Main, RootPage (search, deep links), one *Page per panel, PasscodeSheet (numeric keypad flow),
            SRow (ListRow with a local glyph tile), SliderRow, FieldRow, Hint, AppearanceCard, WallpaperThumb,
            Catalog.js (panels + search index), Glyphs.js (local line icons), Wallpapers.js, Ringtones.js
tests/      tst_prefsstore.cpp, tst_passcode.cpp, tst_services.cpp (QtTest), tst_settings.qml (Qt Quick Test)
screens/    light and dark screenshots of every panel (apps/tools/app-shot.sh)
```

## Notes for the next person

* **Bindings to PrefsStore** pass `PrefsStore.revision` as the last argument
  (`PrefsStore.value("display.autoLock", 30, PrefsStore.revision)`). The `(PrefsStore.revision, ...)` comma idiom
  from the core README is optimised away by the QML compiler in module code.
* **Singletons with `create()`** must not have a public default constructor, or QML builds its own instance
  instead of calling `create()` (`PrefsStore`, `PasscodeStore`).
* **Sections that appear and disappear** (networks, paired devices, passcode on/off) use `Hint` instead of
  `ListSection.header/footer`: a section that starts invisible with a header/footer text trips a Kit binding loop.
* The passcode is verified (and derived, when set) on a worker thread; three wrong tries lock nothing, five lock entry
  for 30 s, then 60 s, then 5 min (persisted, wall clock).
* Sliders write on release (`SliderRow.released`), not on every move; brightness and volume go to the system through
  the coalescing services.

## Tests

* `tst_prefsstore`: dotted keys, 0600 file, patch-only-our-key against concurrent writers, external-edit
  detection, memory-only mode, `shell.conf` INI, wallpaper files.
* `tst_passcode`: record format equals the shell's (PBKDF2 vector), fresh salts, legacy record, validity, set/clear
  touch only `passcode`, async verify, back-off.
* `tst_services`: Wi-Fi join/forget/scan/toggle, Bluetooth pair/connect/unpair, SIM PIN, fake-sysfs brightness,
  os-release parsing, battery sysfs, mock system info, app scan, per-app notification prefs, deep link parsing.
* `tst_settings.qml`: touches through every page: root values and search ranking, swipe-back, deep links and
  aliases, Wi-Fi password sheet, wrong password alert, forget by swipe action, Bluetooth pairing alert, SIM PIN sheet,
  per-app notifications, volume slider drag, Focus, appearance cards, brightness/text size, auto-lock, wallpaper
  home/lock/both, home screen options, accessibility, battery, the full passcode on / change / off flow and the
  4-digit option, About values, update check, date and language.

## TODO / known gaps

* The phone is not made discoverable while Bluetooth is open (needs `Adapter1.Discoverable` with a timeout).
* Pairing uses BlueZ `Pair()` and relies on the default agent; no passkey confirmation UI (needs an agent in the shell).
* Ringtone picker stores the id only (no audio assets, no preview). Per-app battery usage is a placeholder chart.
* Software Update is a placeholder. Date & Time cannot set the zone or clock yet. Language needs translation catalogs.
* Keys without a shell consumer yet: see "Open gaps" in `docs/SETTINGS-KEYS.md`.
