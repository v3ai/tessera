# Apps and shell: the integration seams

Every place where an app and the shell (or two apps) meet through a file, a D-Bus name or a naming
convention, what each side promises, and the test that holds it. All tests live in
`apps/tests/seams/` (ctest names `seam.*`, label `seam`; `scripts/test.sh -L seam`). They run the
real code of both sides, no mock mode (`NO_MOCK` in `seams.cmake`), over temporary directories, a
private `dbus-daemon` (started by the test, never the user's session) and, where a client makes
blocking D-Bus calls, helper processes (`tessera_seam_*` in `build/tests`).

| # | Seam | Contract | Test |
|---|------|----------|------|
| 1 | Contacts -> Phone, Messages | vCard 4.0, one file per contact in `$XDG_DATA_HOME/tessera/contacts/<uid>.vcf` | `seam.contacts` |
| 2 | Music -> shell Media (lock screen, Control Center) | MPRIS2 on the session bus | `services.tst_systembackends` (shell side only) |
| 3 | Messages, Reminders, Clock -> notification server | `org.freedesktop.Notifications`; `desktop-entry` = the `.desktop` id, action `default` | `seam.notifications` |
| 4 | Search -> Settings | `tessera-settings:<panel>` links; `MimeType=x-scheme-handler/tessera-settings`; D-Bus `org.tessera.Settings.Open` | `seam.settings` |
| 5 | Camera -> Photos | `<Pictures>/Camera/IMG_*.jpg` | `seam.photos` |
| 6 | Shell calls <-> Phone; in-call pill | ModemManager Voice objects; `Telephony.callScreenParked` | `seam.calls`, `services.tst_telephony`, `statusbar.tst_statusbar` |
| 7 | `.desktop` files -> App Library, default dock | freedesktop `Categories`, `Keywords`, `Name`, id | `seam.catalog`, `apps.discovery` |

## 1. Contacts -> Phone, Messages

* Contacts' `ContactStore` writes `<uid>.vcf` (CRLF, folded at 75 octets, `TEL;TYPE=cell|home|work:...`).
  Phone's `ContactStore` (Recents names, the Contacts tab) and Messages' `ContactBook` (thread titles,
  `known`, compose suggestions) each parse the files themselves and watch the directory, so a contact
  saved in Contacts shows up in running apps within ~250 ms and disappears when deleted.
* Numbers are matched by their last digits (`+44 20 7946 0958` = `020 7946 0958` = what the modem reports).
* The test creates and deletes contacts through the Contacts app's own backend in a separate process
  (`tessera_seam_contacts_writer`: Phone defines a `ContactStore` too, the two cannot share a process)
  and checks names, labels, long folded names and umlauts on both readers, live.
* Avatars are initials computed from the resolved name; no app reads `PHOTO` (see gaps).

## 2. Music -> shell Media

Since 0.7.6 Music is [v3ai/music](https://github.com/v3ai/music), a prebuilt AppImage
(`packaging/pmos/tessera-app-music`); it exports MPRIS2 itself (audio_service_mpris) from inside
the AppImage sandbox, which shares the session bus. There is no seam test any more: the app is not
built here. The shell side (`Media` against a fake MPRIS player) is in
`modules/services/tests/tst_systembackends.cpp`. What follows describes the former built-in app
(`apps/music`, removed), kept for the shell's side of the contract.

* `MprisService` exports title, artist, album, `mpris:artUrl` (a `file://` URL, percent-escaped),
  length, position, `CanGoNext/Previous` and `Identity` ("Music"). The shell's `Media` picks the player
  that plays, shows `Identity` as the player name and drives it with `PlayPause/Next/Previous/SetPosition`.
* Lock screen and Control Center show the cover through the image provider `image://tessera/file/art`;
  the lock screen card gained the cover (it only had the placeholder glyph).
* Test: real `MusicPlayer` (silent engine) + real `Media` on a private session bus: appearance, metadata,
  art URL, play/pause from the shell and the state flowing back, next/previous incl. a track without art,
  seek, the player quitting.

## 3. Notifications

* An app is identified by the `desktop-entry` hint (= `.desktop` file id, `org.tessera.<Name>`). It is
  what the home screen badges (`NotificationStore.badges[appId]`) and what tapping launches
  (`NotificationActions.open` -> `AppModel.launch(appId)`, then `activate()` -> `ActionInvoked("default")`).
* Messages, Reminders and Clock all send the hint and the `default` action. (Clock's alarm / timer
  notification had neither: no badge, nothing to open. Fixed in `alarmmanager.cpp`.)
* Test: the real `NotificationStore` runs as a helper process on the private bus (`tessera_seam_notifd`);
  an SMS (Messages), a due reminder (Reminders) and a timer (Clock) are posted through their real code;
  the test reads back app id, category, urgency, `default` action and badge, checks that each id is an
  installed app, and that a tap reaches Messages as `openRequested(key)`.
* Messages only notifies while the app is not active (`appActive` false); the QML binds it to
  `Qt.application.state`.

## 4. Search -> Settings

* Search rows carry `tessera-settings:<panel>`. `SettingsLinks` (shell) maps it to the app that claims
  `x-scheme-handler/tessera-settings` in its `.desktop` file (found through `AppModel`) and starts it with
  the URL in `%u`. A running Settings gets the link from the second process (`DeepLink`: an early
  `Q_COREAPP_STARTUP_FUNCTION` calls `org.tessera.Settings.Open` and exits), then `RootPage` opens the panel.
* Fixed: the search overlay hid all settings rows unless `xdg-mime query default` knew the handler, which
  needs `update-desktop-database` and a default association. It now asks `SettingsLinks.available()` first
  (the same lookup a tap uses) and only then `xdg-mime`.
* Test: every `SettingsLinks.panels()` entry and every search row resolves in Settings' `Catalog.js` (evaluated
  as shipped); the `.desktop` file claims the scheme and `%u` expands; a search tap with a *running* Settings
  (this process) starts the real `tessera-app-settings` through `AppModel`, which forwards `display`; the
  three URL forms (`tessera-settings://wifi`, `:bluetooth`, `://about/x?y=1`) are forwarded and the second
  process exits 0 without a window. The Exec line gets an `env QT_QPA_PLATFORM=offscreen` prefix in the test
  because the shell forces `wayland` for children and there is no compositor in this test.

## 5. Camera -> Photos

* Both resolve `QStandardPaths::PicturesLocation` + `/Camera` themselves; Photos scans Pictures, `~/Pictures`
  and `~/DCIM` recursively and flags files below the Camera folder as camera shots.
* Fixed: Photos watched only the roots and a Camera folder that existed at start, so on a fresh install (or for
  any sub folder) only the first photo appeared while Photos was open. `Library::syncWatches()` now watches
  the roots, the Camera folder and every folder a photo lives in, re-synced after each scan.
* Test: first and second photo taken through `MediaStore` while a `Library` runs on a fresh home; a Library
  started later; Camera's "latest" thumbnail equals Photos' newest.

## 6. Calls: the shell, Phone, the in-call pill

* Calls live in ModemManager. The shell's `Telephony` (`MmTelephony`) answers, hangs up and shows the
  full-screen `CallOverlay`; Phone's `CallEngine` (`ModemCallBackend`, ModemManagerQt) follows any call
  it finds on the modem. A ringing call is the shell's business (`present()` false); once answered, dialing
  or held, Phone shows its call screen.
* New: the in-call screen has a minimise button (`inCallMinimize`): `Telephony.parkCallScreen()` + go home.
  While parked the overlay is gone and the status bar pill is the only sign of the call. Tapping the pill
  calls `StatusBar.returnToCall()`: launch the first installed app of `callApps` (`org.tessera.Phone`), or
  un-park the shell's screen when there is none. The call ending or another call ringing un-parks
  automatically. (`shell/Main.qml` never connected `callPillTapped`; the bar now acts by itself.)
* Test `seam.calls`: a fake ModemManager in its own process (`tessera_seam_fakemm`, built on
  `modules/services/tests/fakemodemmanager.h`, which also speaks the dialect ModemManagerQt needs:
  introspection, `Properties.Get`, int32 call states, `Call.StateChanged`) plus a fake callaudiod. The shell
  rings -> answers -> hangs up, Phone follows with number, direction and a `callFinished` record
  (answered / missed); a call dialed in Phone is the shell's `dialing` -> `active` call.
  QML tests: `services.tst_telephony` (minimise, un-park on ring / hangup), `statusbar.tst_statusbar`
  (pill -> phone app, fallback).

## 7. `.desktop` files -> App Library and default dock

* Categories decide the App Library card (`modules/applibrary/qml/Library.js`: the first category with an
  entry in the table wins, specific before generic). The first-run dock (`HomeLayout.defaultLayout`) picks
  phone, messages, browser, camera by category, then known ids, then words in id/name, then keywords.
* Fixed: Camera was `AudioVideo;Video` (landed in Entertainment) -> `Graphics;Photography;Video;AudioVideo`;
  Contacts `ContactManagement;Office`  (Social, not Productivity); Weather `Science;Utility` (Information).
  The dock took the first app whose *keywords* mention "camera": Photos beat Camera whenever it came first.
  Own id/name now outrank keywords.
* Test `seam.catalog` runs the shipped JS over the generated `.desktop` files via `AppModel`: category of all
  15 apps, no app in "Other", dock == Phone, Messages, Browser, Camera for the real list in either order.
  `apps.discovery` keeps checking Exec / icon / StartupWMClass.

## Running

```sh
scripts/build.sh && scripts/test.sh -L seam
```

The tests need `dbus-daemon` (they skip, not fail, without it) and the offscreen Qt platform plugin.

## Open gaps

* **Camera "open in Photos"** uses `QDesktopServices::openUrl(file://...)`; Photos declares no `MimeType`
  and has no file argument, so on a device the picture opens in whatever handles `image/jpeg` (or nothing).
* **Videos**: Camera saves to `<Movies>/Camera`; Photos scans pictures only.
* **Avatars**: nothing reads or writes `PHOTO`; lists show initials.
* **Clock / Reminders taps** open the app, not the alarm, timer or reminder (they send `default` but do not
  listen for it).
* **Two call UIs**: until the shell screen is minimised, Phone's own call screen sits under the shell's
  (core-request kit-phone item 11). `callPillTapped` is still not connected in `shell/Main.qml`.
* **Real device / nested compositor**: the seam tests run on the offscreen platform; nothing here exercises
  a real Wayland client launched by the shell with `QT_QPA_PLATFORM=wayland` beyond `apps.nested_kitgallery`.
  A tap on a notification or search row was not driven through a nested shell with a real client.
* `tessera-settings:` second-instance hand-off needs the Wayland connection to succeed first (the startup
  hook runs after the platform plugin is created), so a second Settings started without a display exits
  with a platform error instead of forwarding.
