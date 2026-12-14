# Settings

The system preferences app: a device card (-> About), search with recents, then Airplane Mode, Wi-Fi,
Bluetooth, Mobile Data, Battery; General (About with rename, Software Update, Storage, Date & Time, Keyboard,
Language & Region, Transfer or Reset, Shut Down), Accessibility, Display & Brightness, Home Screen & App Library,
Wallpaper; Notifications, Sounds & Haptics, Focus, Vera (voice assistant: Hey Vera, press and hold power, voice replies, when locked); Face Unlock & Passcode; Downloaded Apps (installed AppImages). Built with Tessera.Kit;
Wayland client `org.tessera.Settings`.

## Deep links

`tessera-settings://<panel>` (also `tessera-settings:<panel>`). The `.desktop` file lists
`MimeType=x-scheme-handler/tessera-settings;x-scheme-handler/lpa;` and `Exec=... %u` (appended by `CMakeLists.txt`, because
`tessera_add_app` has no option for it). A second process forwards the URL to the running one over the
session bus (`org.tessera.Settings`, method `Open`) and exits; that happens in a `Q_COREAPP_STARTUP_FUNCTION`
before any QML is loaded, so the second instance never builds a window. `DeepLink` (C++) parses the URL;
`RootPage.open()` pushes the page (pages below General open with General in the back stack).

Panels: `wifi bluetooth mobile esim addesim notifications sound focus general about update storage datetime keyboard language
reset display displaytext wallpaper home accessibility passcode battery airplane appimages vera voicereplies developer`; aliases `voice`, `assistant`, `privacy`, `faceunlock`, `face` (passcode),
`sounds`, `dnd`, `cellular`, `brightness`, `appearance`. The shell's own list (`SettingsLinks.panels`) is covered.

`LPA:1$<server>$<code>` links (eSIM activation codes, the text of a carrier's QR code) open Mobile Data > eSIM >
Add eSIM with the fields filled in (`DeepLink.takeActivationCode()`, once). Nothing starts until the user taps Add and
confirms the carrier's name, so a link from a web page cannot install anything.

## Where things are stored

Apps cannot link the shell core, so `PrefsStore` (C++) reads and writes the same files the shell does. Every
write re-reads the file and patches only the key it owns (the shell and the setup assistant watch them).

| What | File | Keys |
|------|------|------|
| Appearance, Do Not Disturb, Low Power Mode, Reduce Motion, Airplane Mode | `shell.conf` (INI of `ShellState`) | `appearanceMode` (light/dark/auto), `darkMode`, `doNotDisturb`, `lowPowerMode`, `reduceMotion`, `airplaneMode` |
| Radios to restore after Airplane Mode | `settings.json` | `airplane.restore` (comma list: `wifi`, `bluetooth`, `modem`) |
| Wi-Fi | `settings.json` | `wifi.askToJoin` (`ask` / `notify` / `off`, default notify); networks themselves live in NetworkManager |
| Keyboard | `settings.json` | `keyboard.autoCapitalization`, `.autoCorrection`, `.checkSpelling`, `.capsLock`, `.predictive`, `.smartPunctuation`, `.characterPreview`, `.periodShortcut` (default true), `keyboard.haptics` (default false) |
| Wallpaper | `wallpaper.ini` (what `WallpaperStore` loads) and `settings.json` | `home`, `lock`; mirrored as `wallpaper.home`, `wallpaper.lock` |
| Passcode | the shell (`org.tessera.Auth1`) | the code is the account password (PAM, changed by the shell's helper); Settings stores nothing. Only while the shell has no Auth1 does the old record `passcode` = `{algo: pbkdf2-sha256, iterations: 100000, salt, hash, length}` (as `Passcode` in core writes it) stay in use |
| Require passcode after | `settings.json` | `lock.requirePasscodeAfter` (seconds: 0, 60, 300, 900, 3600; shown while face unlock is off). Not `passcode.*`: that would nest under the legacy record |
| Per-app notifications | `settings.json` | `notifications.apps` = `{<desktop id>: {allow, banners, sounds}}` (one key: ids contain dots), `notifications.previews` = `always` / `unlocked` / `never` (an old bool is read as always / never) |
| Sound | `settings.json` | `sound.volume`, `sound.ringtone`, `sound.keyboardClicks`, `sound.lockSound`, `sound.haptics` |
| Focus | `settings.json` | `focus.scheduled`, `focus.fromHour`, `focus.toHour`, `focus.allowCalls` (0 everyone, 1 favorites, 2 no one), `focus.repeatCalls` |
| Vera | `settings.json` | `voice.enabled` (bool, default false; row `assistantRow`, the rows below are dimmed while it is off), `voice.wakeWord` (bool, default true; row `wakeWordRow`), `voice.pressPower` (bool, default true; `pressPowerRow`), `voice.speakReplies` (`always` / `silent` default / `never`; `voiceRepliesRow` opens `VoiceRepliesPage`, rows `voicereplies-<key>`), `voice.whenLocked` (bool, default true; `whenLockedRow`); page `VeraPage`, glyph `vera` is original work (a voice waveform); see modules/voice |
| Developer | `settings.json` | `developer.showTouches` (bool, default false; Developer > Show Touches, row `showTouchesRow`; draws a ring under each touch, `TouchVisualizer`), `developer.perfOverlay` (bool, default false; Developer > Performance Overlay, `DeveloperPage`, row `perfOverlayRow`; shows the frame-time / GPU pill, see modules/osd) |
| Display | `settings.json` | `display.autoLock` (seconds, 0 = never, default 120), `display.textSize` (0..6, default 3), `display.blurQuality` (`efficient` default, `full`; Display & Brightness > Blur Quality, `BlurQualityPage`, rows `blur-efficient` / `blur-full`) |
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
| `WifiService` | NetworkManager via NetworkManagerQt (compiled in when installed; otherwise "unavailable"); Network page values from the device's `Ip4Config`, Auto-Join is the profile's autoconnect, "Other..." adds a hidden profile. Joining stores the secret with the profile (no secret agent runs in the session); the outcome comes from the device state reason (wrong WPA key = `NoSecrets` / supplicant disconnect -> "Incorrect password", the page asks again) or the active connection, a failed new profile is deleted again; WPA2/WPA3 personal, open and enhanced-open (OWE) networks and WEP; enterprise (802.1X) networks are refused with a reason. A scan ends when NetworkManager bumps `LastScan` | 6 fixed networks, join/forget/scan, fixed addresses, hidden "Studio Hidden" / `hidden-pass` |
| `BluetoothService` | BlueZ over system D-Bus (`GetManagedObjects`, `Adapter1`, `Device1`); discovery starts once the adapter is powered, paired devices are trusted, RSSI-only updates do not refresh the lists | paired and nearby devices |
| `MobileService` | ModemManager over D-Bus (IMEI, operator, signal, SIM PIN lock/change with retries and PUK state). The data switch is the shell's cellular-data semantics: autoconnect of the Gsm connections plus deactivating the active one (NetworkManagerQt); the WWAN radio is never touched, it carries calls and SMS | one SIM, PIN 1234, 3 tries then PUK |
| `EsimService` | `lpac`, see "eSIM" below; SIM slots through `MobileService` (ModemManager `SimSlots`, `PrimarySimSlot`, `SetPrimarySimSlot`) | one eSIM, off; codes `USED` (refused), `CONFIRM` (wants the confirmation code 1234), anything else adds "Harbor Mobile" |
| `AudioService` | `wpctl` on `@DEFAULT_AUDIO_SINK@`, `pactl` as fallback; writes coalesced to 60 ms, polled every 2 s while the Sounds page is visible | 70 % |
| `DisplayService` | sysfs `/sys/class/backlight` for reading, logind `Session.SetBrightness` for writing (sysfs write if logind answers with an error); polled every 3 s while the Display page is visible | 60 % |
| `SystemInfo` | `/etc/os-release`, device tree / DMI model, `QStorageInfo`, `/sys/class/power_supply`; name from hostnamed `PrettyHostname`, rename via `SetPrettyHostname` + `SetStaticHostname`; Shut Down via logind `PowerOff` | fixed device, rename in memory, power-off only recorded |
| `AppCatalog` | scans `.desktop` files (visible apps), icons resolved from hicolor / pixmaps (`AppCatalog.icon(id)`) | 7 apps Tessera ships (names and icons from the built `.desktop` files) |
| `StorageService` | `QStorageInfo` + folder sizes on a worker thread: Apps (per-app data folders), Photos, Media, Documents, System, Other | fixed 128 GB split |
| `TimeService` | systemd-timedated | Europe/Amsterdam, records calls |
| `AppImageService` | the AppImages installed with `tessera-appimage` (their `meta.json` under `$XDG_DATA_HOME/tessera/appimages`, watched live); delete runs `tessera-appimage remove <id>` (tools/appimage/README.md) | two apps; a delete takes 300 ms |
| `IconPackService` | icon packs (docs/ICON-PACKS.md): downloads the pictures of a GitHub project over HTTPS into `$XDG_DATA_HOME/tessera/icon-packs`, sets `homescreen.iconPack` | one pack; adding takes 300 ms, `owner/missing` fails |
| `AuthClient` | `org.tessera.Auth1` on the session bus (docs/specs/biometrics.md 3.3): `GetState`/`StateChanged(a{sv})`, `VerifyPasscode -> (b, s token, i retryAfter)`, `ChangePasscode(old, new, kind) -> (b, s error)`, `SetPasscodeEnabled`, `SetFaceOptions`, `ResetFace` (token), `EnrolBegin/NextScan/Cancel/Commit` with the unicast `EnrolProgress` / `EnrolPreview` / `EnrolFinished`. All calls asynchronous; the page token lives 290 s and is forgotten when the page closes; preview JPEGs go to `image://face/preview/<serial>` (memory only). While nothing owns Auth1 it falls back to the pbkdf2 record through `PasscodeStore` (no face unlock, no account password) | code `123456`, 6 digits, face available; scripted enrolment (2 s per scan, a generated gradient preview). `TESSERA_MOCK_PASSCODE=1` passcode on, `TESSERA_MOCK_FACE=1` enrolled and on, `TESSERA_MOCK_LEGACY_PASSCODE=1` the "Update Passcode" banner; `AuthClient.mockReset({...})` in tests |
| `SearchHistory` | the last 6 opened search results in the app's data folder (`search.json`) | memory only |

A missing service never breaks a page: Wi-Fi/Bluetooth/Mobile show their toggle disabled with an explanation.

## eSIM

Mobile Data > eSIM (`EsimPage`, `EsimProfilePage`, `AddEsimPage`; logic in `EsimForm`, `EsimLine` and the row model `EsimModel`) on `EsimService`, which runs
[lpac](https://github.com/estkme-group/lpac) (Vera's `lpac` package, `packaging/deb/lpac`, `$TESSERA_LPAC` overrides the path), one process per
operation and one at a time, and reads its JSON lines.

* **Finding the chip.** `lpac chip info` with the `qmi_qrtr` driver on the slot the modem calls an eSIM, then slots 1 and 2; the
  first that answers with an EID is used. QRTR sockets need no privileges, so there is no helper and no polkit rule.
  lpac's `qmi` and `mbim` drivers are not probed: they switch the modem to the slot they are asked about, which cuts off the
  SIM in use, and their device nodes belong to root. `$LPAC_APDU` in the environment replaces the driver (card readers).
  No chip, or no lpac: the page says so.
* **Adding.** `profile download -p`: lpac stops after the carrier sent the name and plan, the page asks, and only "Add"
  continues. Until the chip is written it can be cancelled (SIGINT: lpac closes the session). A missing confirmation code
  is asked for and the download starts over with it. The IMEI is sent, as some carriers check it.
* **Switching.** `profile enable <iccid> 1`: the flag makes the modem re-read the card (lpac's default is 0, whatever its
  documentation says); a chip that rejects it is asked again with 0. Then the modem is moved to the eSIM's slot, and back to the
  physical SIM when the eSIM is turned off or deleted. One SIM at a time.
* **Telling the carrier.** Every install, switch and delete leaves a notification on the chip that has to reach the carrier (else a
  deleted eSIM may not be handed out again): sent after each change, and on the next look when the phone was offline.
* Test and provisioning profiles on the chip are not listed. Activation and confirmation codes are never logged
  (category `tessera.esim`).
* Not yet: two SIMs at once, importing a QR code from a picture, the carrier push (SM-DS discovery).

## Structure

```
src/        prefsstore, passcodestore, authclient, wifiservice, appimageservice, bluetoothservice, mobileservice, esimservice, displayservice, audioservice,
            systeminfo, appcatalog, deeplink, timeservice, storageservice, searchhistory (C++ QML singletons)
            + common.h (mock switch)
qml/        Main, RootPage (search, deep links), one *Page per panel, PasscodeSheet (numeric keypad flows),
            FaceEnrolSheet + FaceRing (face unlock enrolment, 72-mark ring),
            SRow (ListRow with a local glyph tile or app icon), SliderRow, FieldRow, MenuRow (value + context menu),
            ButtonRow, NetworkRow + WifiBars (Wi-Fi rows), ResultRow (search result with the match in semibold), RowHighlight (search target pulse),
            DeviceCard, CalendarGrid, WheelColumn, Hint, AppearanceCard, WallpaperThumb,
            Catalog.js (panels + search index), Glyphs.js (local line icons), Wallpapers.js, Ringtones.js
tests/      tst_prefsstore.cpp, tst_passcode.cpp, tst_services.cpp (QtTest), tst_settings.qml (Qt Quick Test),
            tst_wifinm.cpp (the NetworkManager backend against a fake NetworkManager on a private dbus-daemon),
            tst_auth.cpp (code rules, mock, legacy fallback, the Auth1 client against a fake Auth1),
            tst_faceunlock.qml (split from tst_settings.qml for the ctest timeout)
screens/    light and dark screenshots of every panel (apps/tools/app-shot.sh)
```

## Notes for the next person

* **Bindings to PrefsStore** pass `PrefsStore.revision` as the last argument
  (`PrefsStore.value("display.autoLock", 120, PrefsStore.revision)`). The `(PrefsStore.revision, ...)` comma idiom
  from the core README is optimised away by the QML compiler in module code.
* **Singletons with `create()`** must not have a public default constructor, or QML builds its own instance
  instead of calling `create()` (`PrefsStore`, `PasscodeStore`).
* **Sections that appear and disappear** (networks, paired devices, passcode on/off) use `Hint` instead of
  `ListSection.header/footer`: a section that starts invisible with a header/footer text trips a Kit binding loop.
* **Device signals and `Qt::UniqueConnection`.** Qt refuses a unique connection to a lambda ("unique connections
  require a pointer to member function") and makes no connection at all. The Wi-Fi backend connects the device once
  when it is found and disconnects it when it goes; never add `Qt::UniqueConnection` to a functor connect.
  `tst_wifinm` fails on that warning.
* **Face Unlock & Passcode** (docs/specs/biometrics.md 8): with a passcode set the page asks for it first (Cancel pops
  the page) and keeps the Auth1 token while open; actions that lower security (turning the passcode off, Require
  Blink off, Open on Match on, Reset, enrolment, a longer Require Passcode) reuse the token or ask again. Turning
  face unlock off and Require Blink on need none. The sheet's modes: `unlock`, `change`, `set` (account password ->
  new -> verify -> `ChangePasscode`, then `VerifyPasscode` + `SetPasscodeEnabled`), `update` (legacy record), `off`.
  Delays and failure counts come from Auth1 (1 min after 5 wrong codes, up to an hour).
  Passcode Options in the change flow offers 4 digits, 6 digits or a custom numeric code. The section footer
  (`passcodeFooter`) says that the passcode is also the account password (text console login, sudo, SSH) and,
  for 4 digits, suggests SSH keys. Search finds Change Passcode by "4 digit", "pin code", "password", "ssh".
  Screens: `settings-passcode-options.png`, `settings-passcode-4digit.png` (`TESSERA_MOCK_PASSCODE=1
  apps/tools/app-shot.sh settings <png> --script @steps.json`: `rootPage.open("passcode", "")`, unlock with
  123456, `passcodeSheet.begin("change")`, old code, then `passcodeOptionsSheet.present(null)` or
  `passcodeSheet.chooseFormat("digits", 4)` and a new code twice).
* Without Auth1 the old record is verified (and derived, when set) on a worker thread; three wrong tries lock nothing,
  five lock entry for 30 s, then 60 s, then 5 min (persisted, wall clock).
* **Search targets**: a `Catalog.searchOnly` entry names the `objectName` of its row (`row`); `RootPage.open(panel,
  row)` pushes the page, scrolls the row into the upper third and pulses it (`RowHighlight`, objectName
  `highlightPulse`, `pulses` counts). Keep those objectNames stable when editing a page.
* **Wi-Fi**: the current network sits in the toggle card, saved networks in range under My Networks, the rest
  under Networks (spinner while scanning, every 10 s while the page is open) with "Other..." for hidden networks.
  (i) opens the Network page (`WifiNetworkPage`: Forget with confirmation, Disconnect, Auto-Join, IPv4 and DNS
  values, long-press to copy); Edit lists every saved network (`KnownNetworksPage`, swipe to forget).
* Rows below the root list carry no icon tiles (plain `ListRow`); only the root, search results and app lists do.
* Sliders write on release (`SliderRow.released`), not on every move; brightness and volume go to the system through
  the coalescing services.

## Tests

* `tst_prefsstore`: dotted keys, 0600 file, patch-only-our-key against concurrent writers, external-edit
  detection, memory-only mode, `shell.conf` INI, wallpaper files.
* `tst_passcode`: record format equals the shell's (PBKDF2 vector), fresh salts, legacy record, validity, set/clear
  touch only `passcode`, async verify, back-off.
* `tst_services`: Wi-Fi join/forget/scan/toggle, Bluetooth pair/connect/unpair, SIM PIN, fake-sysfs brightness,
  os-release parsing, battery sysfs, mock system info, app scan, icon resolution and shipped-only mock ids, per-app
  notification prefs, deep link parsing, time service, modem radio, storage categories and worker, search history,
  device name.
* `tst_settings.qml`: touches through every page: device card, rename, Airplane Mode off/restore, search recents,
  grouping, semibold match and target-row pulse, previews menu, General without tiles, Storage, Keyboard, Reset All
  Settings and Shut Down, root values and search ranking, swipe-back, deep links and
  aliases, Wi-Fi sections, signal buckets, scan spinner, Ask to Join, Network page values / Auto-Join / Forget,
  hidden network sheet, Wi-Fi password sheet, wrong password alert, forget by swipe action, Bluetooth pairing alert, SIM PIN sheet,
  per-app notifications, volume slider drag, Focus, appearance cards, brightness/text size, auto-lock, wallpaper
  home/lock/both, home screen options, accessibility, battery, About values, update check, date and language.
* `tst_faceunlock.qml` (spec 10.2): the page asks for the passcode first, turning it on with the account password and
  off with or without the token, lockout text, change flow (wrong old, weak-code alert, mismatch, rejected, Passcode
  Options -> 4 digits, custom with OK), a 4-digit code: 4 dots, no OK key, unlock on the 4th digit, wrong code
  shakes, the account-password footer; search by "4 digit"), Update Passcode, face rows absent without face support, enrolment to Done
  turns Phone Unlock on, enrolment errors and cancel, Reset, Require Blink off and Open on Match on need the token,
  Require Passcode stored, deep link.
* Downloaded Apps (in `tst_settings.qml`): the root row's count, both mock apps listed, swiping one deletes it
  ("Deleting…" while it runs) and the count follows. Screens `appimages.png`, `appimages-dark.png`.
* `tst_esimservice`: activation codes, error texts, slot choice, LPA: links, and the lpac backend against a fake `lpac` script with
  lpac 2.3.0's output: probing, download with question / decline / confirmation code / refusal, slot switching, delete, the
  refresh flag fallback, late notifications. `tst_esim.qml`: the pages on the mock chip.
* `tst_iconpacks`: what was typed, which picture goes to which app, the download from a local HTTP server, a newer version,
  deleting, cancelling, every error. `tst_settings.qml`: the page and the icon style rows on the mock.
* `tst_auth`: weak-code list and format rules, mock lockout table and enrolment script, the legacy fallback, and the
  Auth1 client against a fake Auth1 on a private bus (state, verify, change, token errors, unicast enrolment signals
  with another session's ignored, engine errors, cancel, the service leaving).

## TODO / known gaps

* Pairing uses BlueZ `Pair()` and relies on the default agent; no passkey confirmation UI (needs an agent in the shell).
* Ringtone picker stores the id only (no audio assets, no preview). Per-app battery usage is a placeholder chart.
* Software Update is a placeholder. Language needs translation catalogs.
* Search is the inline field below the large title (the bottom field waits for Kit keyboard tracking).
* Airplane Mode is done by Settings itself until the shell owns the radios (core request 18).
* Not yet: Personal Hotspot, Control Center page, Search page, Privacy & Security, Apps (P2).
* Keys without a shell consumer yet: see "Open gaps" in `docs/SETTINGS-KEYS.md`.
