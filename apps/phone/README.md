# Phone

The dialer: Favorites, Recents, Contacts, Keypad and Voicemail, plus the call screen. Original app for
Tessera (`org.tessera.Phone`), built to `docs/specs/apps-comm.md` section 3. Works with `TESSERA_MOCK=1`
(the shared mock address book, a mock call log and a simulated network) and degrades on a device when a
service is missing.

## What it does

| Tab | Behaviour |
|-----|-----------|
| Favorites | Plain list (avatar, name, call or message glyph + label, info button). Tap performs the favourite's action (call, or open Messages with `sms:`). Edit: minus buttons, drag handles that reorder with springs and a tick per slot (order saved on drop), Done. Swipe or context menu removes. `+` opens a contact picker sheet with search; a contact with several numbers gets a second step to pick a number, to call or to message. |
| Recents | Large title "Recents", All / Missed segmented control in the bar. Adjacent calls of one number, kind and day coalesce into one row titled "Name (n)"; missed in red, outgoing arrow, label or "unknown", relative time, info button. Edit: minus -> Delete, Clear (action sheet), Done. Swipe to delete (full swipe deletes), long press menu (Call, Send Message, Add to Favorites, Create New Contact, Copy Number, Delete from Recents). New calls grow into the list. Tab badge = unseen missed calls. |
| Contacts | Same list as the Contacts app: search, My Card, sections, rows of 44 pt with a bold family name, alphabet index overlay with a scrub bubble, "N Contacts" footer, "No Results" state. Tap opens the card. |
| Card | Avatar, name, company / title, Message / Call / Video (disabled) / Mail tiles, Recent calls group (from Recents), numbers, emails, addresses, birthday, notes, Send Message / Share Contact / Add to (Remove from) Favorites; unknown numbers get Create New Contact / Add to Existing Contact. Edit and the create links go to Contacts through `x-tessera-contact:` URIs. Inline title fades in with the scroll. |
| Keypad | 78 pt keys with letters, two colour tokens and a 400 ms fade, multi-touch, tone hook + haptic per key. Long press 0 -> `+`, `*` -> `,`, `#` -> `;`, 1 (empty) -> voicemail. Live grouping ("5550100" -> "555 0100"), shrink then elide at the start. Subline: contact name + label, Add Number (action sheet), or "No cellular service". Copy / Paste menu on the number (paste keeps dialable characters). Delete repeats after 0.5 s (100 ms, then 50 ms after ten). Empty call button recalls the last number, or shakes. Service codes get an alert. |
| Voicemail | Set Number sheet; Call Voicemail button; long press 1 calls the number. No visual voicemail. |
| Call screen | Slides up over everything while a call exists (fades with reduce motion): avatar, name, status (calling / ringing / timer / on hold / Call Ended / failure). 3 x 2 grid (speaker, mute, keypad / hold, end, message) at the spec positions; Hold disabled when the modem cannot hold; Message opens `sms:`; in-call keypad sends DTMF. "Call Ended" stays 1.2 s. Collapse button -> green "Touch to return to call" banner. With `TESSERA_SHELL_CALL_UI=1` the app never shows its own call screen; placing a call only dials. |

`tel:<number>` fills the keypad, `tel:<number>?call=1` dials (`PhoneRoot.handleUri`, first `tel:` command line
argument through `PhoneLinks.launchUri`).

## Structure

```
CMakeLists.txt        tessera_add_app + optional KF6ModemManagerQt (PHONE_HAVE_MM); PhoneTokens singleton
assets/icon.svg       original icon
assets/mock-contacts.vcf  shared mock address book (local copy until the Kit ships one, see core request)
src/
  vcard.*             vCard 3.0/4.0 reader (FN, N, ORG, TITLE, NICKNAME, TEL, EMAIL, ADR, BDAY, NOTE; folding, escapes)
  contactstore.*      ContactStore: shared store <dir>/*.vcf + contacts-me.vcf, watcher, filter, sections, contactFor()
  maplistmodel.*      list model of QVariantMaps persisted as JSON (base of the two below)
  calllog.*           CallLog (recents.json) + RecentsModel (coalesced rows, All / Missed, incremental updates)
  favorites.*         Favorites (favorites.json; call or message action, move)
  phonesettings.*     PhoneSettings: last tab, voicemail number
  phonelinks.*        PhoneLinks: tel: parsing, sms: / x-tessera-contact: URIs, open, clipboard (recorded in mock)
  callbackend.*       CallBackend interface + MockCallBackend (simulated dialing -> ringing -> active)
  modemcallbackend.*  ModemManagerQt Voice backend + callaudiod (MuteMic / EnableSpeaker)
  callengine.*        CallEngine: the one current call, timer, DTMF, tone hook, shellCallUi, callFinished
  phonenumber.h       numbers compare by their tail digits
qml/
  Main.qml            AppWindow -> PhoneRoot
  PhoneRoot.qml       shared objects, tabs, tab bar, return banner, call screen, call() / openCard() / handleUri()
  *Page.qml           Favorites, Recents, Contacts, Keypad, Voicemail, ContactCard
  ContactListView.qml contact list with My Card, index and footer (Contacts tab and the favourites picker)
  CallScreen.qml, CallControl.qml, DialKey.qml, PlainRow.qml, FieldRow.qml, ActionTile.qml, PersonAvatar.qml,
  PhoneSwipe.qml, PhoneTabBar.qml
  PhoneTokens.qml     local design tokens (keypad, call screen, rows, avatar); PhoneGlyphs.js icon paths;
  PhoneFormat.js      number grouping, paste filter, dates and durations
tests/                PhoneTestCase.qml (shared helpers), tst_phone.qml (shell + keypad), tst_call.qml (call screen),
                      tst_lists.qml (Recents, Favorites, Contacts, card, Voicemail), tst_stores.cpp (C++)
screens/              see below
```

## Data

* Contacts: **read only**, `$XDG_DATA_HOME/tessera/contacts/<uid>.vcf` plus My Card
  (`contacts-me.vcf` next to that directory), written by the Contacts app. In mock mode the shared mock
  book (`assets/mock-contacts.vcf`, the same 37 people as the Contacts app and a My Card).
* Recents / favorites / settings: `QStandardPaths::AppDataLocation` (`recents.json`, `favorites.json`,
  `ui.json`, `voicemail.json`). In mock mode they live in memory only and start with fixed lists that
  reference mock book people.

## Telephony

`CallEngine` picks `ModemCallBackend` (ModemManagerQt `ModemVoice`: `createCall` + `Call.start`,
`Call.hangup`, `Call.sendDtmf`, state mapping DIALING / RINGING / ACTIVE / HELD / TERMINATED) when not in
mock mode, and `MockCallBackend` under `TESSERA_MOCK=1`. Calls found on the modem when the app starts, or
that appear later (the shell placed / answered them), are tracked the same way. Microphone mute and speaker
go through callaudiod on the session bus (`MuteMic`, `EnableSpeaker`), best effort; the shell owns the audio
mode switch. Without KF6ModemManagerQt at build time the backend reports "unavailable" and dialing is a no-op.

Mock helpers: `TESSERA_PHONE_MOCK_CALL=<number>` starts the app with a call in progress (screenshots);
`CallEngine.simulateRemoteCall / simulateIncomingRing / simulateRemoteHangup / simulateHoldSupport` drive tests.

## Tests

`scripts/test.sh -L app.phone`

* `app.phone.shot` smoke screenshot, fails on any QML warning.
* `app.phone.tst_phone`: start tab, tab switching, `tel:` and `tel:?call=1`, keys and delete (hold repeat and
  acceleration), every long press, sliding off a key, voicemail long press (alert -> Set Number, then dialling),
  grouping, shrink + start elide, paste filter + copy, subline (name + label / Add Number -> contact URI), tone hook,
  dial -> call screen -> end -> logged, empty recall, shake without history, service code alert, dark key colours,
  tab re-select pops to root.
* `app.phone.tst_call`: grid positions (columns at width/2 +- 106, rows at H - 113 and 112 pt above), captions,
  mute / speaker / hold / in-call DTMF, Hold disabled without modem support, Message records `sms:`, Call Ended held
  for 1.2 s, collapse -> return banner -> back, shell-owned call UI suppresses the screen, calls started elsewhere,
  unanswered ring -> missed + badge, service code failure.
* `app.phone.tst_lists`: Recents title and Missed filter, three missed calls -> "Name (3)" and Edit -> minus ->
  Delete, labels / unknown / avatars, swipe delete (API, real drag, full swipe), tap calls back, info -> card with
  the coalesced calls, unknown card links, context menu, Clear, live insert grows in, badge; favourite actions,
  swipe remove, drag reorder persisted, picker one- and two-step; contacts row metrics (44 pt, text x 16), index
  scrub, search -> card, no results, card fields / number chooser / favourite toggle / Edit / Share, inline title;
  voicemail set and call.
* `app.phone.tst_stores` (C++): vCard parsing (whole card), sort and sections, the shared mock book, number
  matching, My Card, RecentsModel coalescing with incremental updates, Favorites actions / move / persistence,
  settings persistence, `tel:` parsing, CallEngine mock calls, ended hold, last outgoing.

## Screenshots

`screens/<name>-{light,dark}.png` (scale 2): `keypad`, `keypad-typed`, `keypad-addnumber`, `keypad-from-uri`,
`recents`, `recents-edit`, `recents-missed`, `recents-menu`, `recents-swipe`, `favorites`, `favorites-edit`,
`picker`, `contacts-tab`, `detail` (card from Contacts), `card-from-recents`, `card-unknown`, `call`,
`call-keypad`, `call-minimised`, `voicemail-empty`, `voicemail-set`.

## TODO / gaps

* Visual voicemail (P-10) and a block list (P-9) are not done.
* `tel:` only works as a command line argument at start; `.desktop` MimeType, a running instance receiving
  URIs and the shell's call UI activation wait on the Kit / shell (`docs/core-requests/kit-phone.md`).
* The return banner does nothing useful when the shell owns the call UI (no activation API yet), so it is hidden.
* Share Contact copies a vCard to the clipboard (no share sheet yet).
* Contacts section headers are not sticky (they would sit under the translucent bar).
* A call that ends while the app is not running is not in Recents (the shell would have to log it).
* Hold works on the mock only; ModemManager has no hold call for a single active call.
* DTMF tones are a hook (`CallEngine.toneRequested`); the keypad tab plays tones only and sends no DTMF.
* Missed badge counts only calls seen while the app runs on a device (it does not persist "seen").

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
  disabled. With `TESSERA_SHELL_CALL_UI=1` (exported by the shell, see core request) the app shows no call screen of its own.
* Recents keep at most 500 rows; an unreadable `recents.json` / `favorites.json` is moved to `*.bad` instead of overwritten.
