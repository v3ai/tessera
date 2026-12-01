# Phone

The dialer: Favorites, Recents, Contacts, Keypad and a Voicemail placeholder, plus the call screen.
Original app for Tessera (`org.tessera.Phone`). Works with `TESSERA_MOCK=1` (deterministic mock
people, call log and a simulated network) and degrades on a device when a service is missing.

## What it does

| Tab | Behaviour |
|-----|-----------|
| Favorites | Large title, inset list with avatars, tap = call, info button = detail page, swipe / context menu to remove, `+` opens a sheet with all contacts (a contact with several numbers asks which one). |
| Recents | All / Missed segmented control in the bar, missed calls in red, outgoing arrow, relative time (time / Yesterday / weekday / date), swipe to delete, long press = context menu (Call, Favorite, Delete), Clear with an action sheet, info button = detail page. Tab badge = missed calls not seen yet. |
| Contacts | Reads the shared vCard store, sections by initial, search field in the list, long press menu, tap = detail page (numbers, history, favorite toggle). |
| Keypad | Round keys with letters, press feedback (instant highlight, slow fade), haptic tick and a DTMF tone hook per key, long press 0 turns the typed 0 into `+`, delete button with long-press repeat (accelerating), shows the matching contact name under the number, empty call button recalls the last dialled number. |
| Voicemail | Placeholder (needs carrier support). |
| Call screen | Slides up over everything while a call exists: name (contact lookup) or number, status (calling / ringing / timer / on hold / call ended), mute, keypad (DTMF), speaker, hold, end. Reflects a call that was placed or answered elsewhere (the shell shows incoming calls); a ring that was never answered is logged as missed. |

## Structure

```
CMakeLists.txt        tessera_add_app + optional KF6ModemManagerQt (PHONE_HAVE_MM)
assets/icon.svg       original icon
src/
  vcard.*             tiny vCard 3.0/4.0 reader (FN, N, UID, TEL; folding; TYPE=)
  contactstore.*      ContactStore: model over $XDG_DATA_HOME/tessera/contacts/*.vcf, watcher, filter, nameFor()
  maplistmodel.*      list model of QVariantMaps persisted as JSON (base of the two below)
  calllog.*           CallLog (recents.json) + CallLogFilter (All / Missed proxy)
  favorites.*         Favorites (favorites.json)
  callbackend.*       CallBackend interface + MockCallBackend (simulated dialing -> ringing -> active)
  modemcallbackend.*  ModemManagerQt Voice backend + callaudiod (MuteMic / EnableSpeaker)
  callengine.*        CallEngine: the one current call, timer, DTMF, tone hook, callFinished signal
  phonenumber.h       numbers compare by their tail digits
qml/
  Main.qml            AppWindow -> PhoneRoot
  PhoneRoot.qml       models, tabs (a NavigationStack each, Keypad plain), tab bar, call screen
  *Page.qml           Favorites, Recents, Contacts, Keypad, Voicemail, ContactDetail
  CallScreen.qml, CallControl.qml, DialKey.qml, PhoneRow.qml, PhoneTabBar.qml, PhoneSwipe.qml
  PhoneGlyphs.js      app-local icon paths, PhoneFormat.js text helpers
tests/                tst_phone.qml (behaviour), tst_stores.cpp (parser, stores, engine)
screens/              light + dark of every tab, detail, picker, call screen, in-call keypad, context menu
```

## Data

* Contacts: **read only**, `$XDG_DATA_HOME/tessera/contacts/<uid>.vcf` (vCard 4.0, written by the
  Contacts app). Own small parser, no dependency; unknown numbers just show the number.
* Recents / favorites: `QStandardPaths::AppDataLocation` (`recents.json`, `favorites.json`). In mock
  mode they live in memory only (nothing is written) and start with a fixed list.
* Settings: none yet (the app writes nothing to the shell's settings store).

## Telephony

`CallEngine` picks `ModemCallBackend` (ModemManagerQt `ModemVoice`: `createCall` + `Call.start`,
`Call.hangup`, `Call.sendDtmf`, state mapping DIALING / RINGING / ACTIVE / HELD / TERMINATED) when not in
mock mode, and `MockCallBackend` under `TESSERA_MOCK=1`. Calls found on the modem when the app starts, or
that appear later (the shell placed / answered them), are tracked the same way. Microphone mute and speaker
go through callaudiod on the session bus (`MuteMic`, `EnableSpeaker`), best effort; the shell owns the audio
mode switch. Without KF6ModemManagerQt at build time the backend reports "unavailable" and dialing is a no-op.

Mock helpers: `TESSERA_PHONE_MOCK_CALL=<number>` starts the app with a call in progress (screenshots);
`CallEngine.simulateRemoteCall / simulateIncomingRing / simulateRemoteHangup` drive tests.

## Tests

`scripts/test.sh -L app.phone`

* `app.phone.shot` smoke screenshot, fails on any QML warning.
* `app.phone.tst_phone` (25): keys type / delete (hold repeats) / long-press 0 gives +, tone hook and haptic, dial -> call
  screen -> duration -> end -> logged, empty call button recalls, mute / speaker / hold / in-call DTMF, call started
  elsewhere shown + logged (contact name resolved), unanswered incoming ring becomes missed and stays off the call screen,
  Missed filter, swipe delete (API and a real drag), tap recent calls back, info button -> detail -> back, clear all,
  missed badge clears, favorites tap / remove / add through the picker, contacts search + detail, unknown-number detail
  (favorite toggle, clear history), tab switching, dark restyle.
* `app.phone.tst_stores` (C++): vCard parsing, number matching, ContactStore directory + filter + reload, CallLog persistence
  + filter proxy + ids, mock seed, Favorites dedupe / persistence / move, CallEngine full mock call (states, DTMF, hold,
  duration, finished signal), hang up while dialing, call started elsewhere.

## TODO / gaps

* Voicemail is a placeholder.
* A call that ends while the app is not running is not in Recents (the shell would have to log it, see core request).
* Hold works on the mock only; ModemManager has no hold call for a single active call.
* DTMF tones are a hook (`CallEngine.toneRequested`), no audio is played yet.
* No Message action in the detail page (Messages app is separate).
* Missed badge counts only calls seen while the app runs on a device (it does not persist "seen").
* Favorites cannot be reordered in the UI (`Favorites.move` exists).
* Contacts have no alphabet index strip.

## Device behaviour (ModemManager backend)

* Calls are tracked per ModemManager call object; the current one is chosen by priority (active, held, dialing,
  ringing) and a waiting call never takes over. Each call is logged once, with its own start time.
* A new outgoing call (state UNKNOWN until `Start`) counts as dialing. A failed `CreateCall` / `Start` shows a short
  reason on the call screen ("No SIM", "No service", "Call failed") and is not logged; End before the modem answers
  deletes the call instead of starting it.
* Modems that disappear or reappear (reprobe, ModemManager restart) are followed; `CallEngine.available` tells the keypad
  to show "No cellular service".
* Numbers are normalised to `0-9 * #` and a leading `+` before dialling; service codes are refused.
* Mute / speaker go through callaudiod and the buttons follow its `MicState` / `SpeakerState`; without callaudiod they are
  disabled. The shell's own call overlay is not suppressed yet, see `docs/core-requests/kit-phone.md` (11).
* Recents keep at most 500 rows; an unreadable `recents.json` / `favorites.json` is moved to `*.bad` instead of overwritten.
