# Messages

SMS app for Tessera: conversation list, bubble thread view, compose with contact lookup,
local history, desktop notifications for incoming messages. Original icon and copy.

## Screens

Reference shots in `screens/` (regenerate with `screens/make-screens.sh`, scale 2): `list`, `list-dark`,
`thread`, `thread-dark`, `thread-typing`, `thread-times`, `thread-failed`, `thread-menu`, `details`,
`details-dark`, `search`, `search-dark`, `swipe`, `swipe-leading`, `context-menu`, `compose`,
`compose-dark`, `compose-thread`.

* **Conversation list** (`ConversationListPage`, spec apps-comm 5.2): plain white list under a large
  title. The list header holds the search field and the pinned grid (`PinnedGrid`: up to 9 pinned
  conversations, 3 columns, 84 pt avatars, 72 pt from the fourth pin, unread dot on the avatar; new pins
  grow in with a spring). Rows (`ConversationRow`): unread dot, 44 pt avatar (neutral person
  gradient for unknown numbers), name, time + chevron in secondary gray, two line preview, red
  "Draft:" / "Not Delivered:" prefixes, crossed bell when alerts are hidden. Pressed highlight only
  after 80 ms (no flash while scrolling). Swipes (`SwipeRow`, local): leading Read / Unread, trailing
  Delete + Hide Alerts; a long swipe past 60 % of the width runs the outermost action (Delete asks
  first in an action sheet). Long press: context menu with a preview of the last messages and Pin /
  Hide Alerts / Mark as Read or Unread / Delete.
* **Search** (5.2/M-7): the filter matches names and numbers (pinned conversations included); a
  "Messages" section below lists messages containing the text with the match in bold. Tapping one
  opens the thread scrolled to that message and flashes it. "No Results" empty state.
* **Thread** (`ThreadPage`, 5.3): 88 pt header with the avatar and name (tap: Details), back button
  with the number of other unread conversations, call button (`tel:<n>?call=1`). Outgoing bubbles
  carrier green on the right, incoming gray on the left, at most 72 % wide; runs of the same sender
  within 3 minutes are joined, the tail is only on the last bubble of a run. Time headers ("Today 9:41")
  after 15 minutes or a new day. 1-3 emoji are shown large without a bubble. Status under the newest
  outgoing message ("Delivered", "Not Delivered" in red with a red exclamation button; tap it: Try Again /
  Delete Message). Dragging horizontally slides the bubbles left (1:1, rubber band after 64 pt) and
  shows each message's time; release springs back with the finger's velocity. A message that
  arrives while scrolled up shows a "New message" pill. Links, e-mail addresses and phone numbers are
  tappable (numbers: Call / Send Message / Copy / Add to Contacts). Long press a bubble: Copy / Delete.
* **Input bar** (`InputBar`): "Text Message" field that grows to 6 lines then scrolls; the send button
  sits inside the field and only appears when there is text; a tap anywhere in the bar focuses the
  field; Return is a newline, Ctrl+Return sends. Unsent text is kept as a draft per conversation.
* **Details** (`DetailsPage`, 5.5): avatar, name, call / message / info tiles (info opens the contact,
  or "new contact" with the number), Hide Alerts and Pin switches, Delete Conversation.
* **Compose** (`ComposeSheet`, 5.4): To field with recipient tokens. Typing suggests contacts (match in
  bold) or "Send to <number>"; Return, "," or ";" commit; Backspace on an empty field selects the last
  token, a second one removes it; "+" lists every contact. With one recipient the existing conversation
  is shown above the message field; Send dismisses the sheet into the thread. Several recipients show
  "Group messages are not supported yet" and cannot send.
* **Links in** (spec 2.6): `sms:<number>[,<number>]?body=<text>` / `smsto:` and
  `--conversation=<key>` (notification) as a command line argument or in `TESSERA_APP_ARGS` open the
  thread with the body prefilled (several numbers: the compose sheet). An already open thread with the
  same conversation is reused.

## Structure

```
qml/Main.qml                 AppWindow, MessagesService, NavigationStack, launch URI
qml/ConversationListPage.qml list, search (+ message hits), pinned grid, swipe, context menu, compose
qml/ConversationRow.qml      one list row
qml/PinnedGrid.qml           pinned conversations above the list
qml/SwipeRow.qml             leading / trailing swipe actions with full swipe (local, see core request)
qml/PersonAvatar.qml         Kit Avatar or the neutral unknown-number avatar
qml/ThreadPage.qml           header, bubbles, time reveal, pill, InputBar, menus and sheets
qml/MessageBubble.qml        one message (time header, bubble + tail, status, failed button)
qml/InputBar.qml             growing text field with the send button inside
qml/DetailsPage.qml          conversation details
qml/ComposeSheet.qml         recipient tokens + existing thread + message field
qml/MessagesTokens.qml       app-local metrics and colours (singleton)
qml/Glyphs.js                original 24x24 icon paths (bubble, crossed bell, phone, pin, ...)
assets/mock-contacts.vcf     shared fictional address book (mock mode; same file as Contacts)
src/messagestore.*           MessageStore: JSON history, pins (ordered), muted, drafts, normalisation
src/contactbook.*            ContactBook: reads the Contacts app's vCard files (own small parser)
src/smsbackend.*             SmsBackend interface, MockSmsBackend, ModemSmsBackend (ModemManager over QtDBus)
src/messagesservice.*        MessagesService (QML_ELEMENT), ConversationModel, ThreadModel (QML_ELEMENT)
```

## Data

* History: `QStandardPaths::AppDataLocation/messages.json` (`$XDG_DATA_HOME/tessera-app-messages/` or
  the app's data dir), `{version, messages:[{id,key,number,text,ts,smsc,out,status,read}], pinned:[key], muted:[key], drafts:{key:text}}`
  (pins in pin order).
  Written atomically (`QSaveFile`) after every change. The modem may delete messages; the history is
  ours. Modem D-Bus paths are NOT stored (ModemManager renumbers its SMS objects on every start); replays
  are de-duplicated by sender, text and network timestamp. A corrupt history file is moved to
  `messages.json.corrupt-<ts>` (never overwritten), an unreadable one blocks saving, and save failures show a
  banner (`historyProblem`). State changes (read, pin, delivery) are saved after 400 ms, messages at once.
  Received messages are ordered by arrival (network time clamped to now). A send that was interrupted by closing the app is marked failed on the next start.
  Conversations are keyed by the normalised number; numbers sharing their last 9 digits are one
  conversation ("+49 170 555" and "0170 555"). Alphanumeric sender ids are kept verbatim.
* Contacts (read only): `$XDG_DATA_HOME/tessera/contacts/*.vcf` (vCard 4.0, owned by the Contacts app).
  FN (or N), TEL with TYPE, UID are used; the folder is watched. Unknown numbers show as the number
  with a gray person avatar.
* Settings: none yet (the app does not write the shell settings store).

## SMS and notifications

* `ModemSmsBackend` talks to `org.freedesktop.ModemManager1` on the system bus with plain QtDBus
  (no ModemManagerQt; `$TESSERA_MM_BUS` or a constructor address points it at another bus, which the
  tests use). It finds modems with `Modem.Messaging` through the ObjectManager (and
  `InterfacesAdded` / `InterfacesRemoved`: the interface appears once the modem is enabled after SIM
  unlock), receives `Messaging.Added` for incoming SMS (multipart messages are read again when
  `PropertiesChanged` reports State RECEIVED), imports messages the modem already holds on start, sends
  through `Messaging.Create` + `Sms.Send` with a delivery report request and follows `DeliveryState`.
  It deletes the modem copy of every received message once it is saved locally (and of sent ones once
  their delivery report is final), so SIM / modem storage never fills; the user's delete also removes
  the copy. Paths are only trusted for the current ModemManager session (a service restart starts a new
  one). Status reports are dropped, binary-only SMS are labelled. ModemManager has no "read" flag, so
  read state is local. Without ModemManager (or with no modem) sending fails at once and the list
  shows "Not delivered".
  Every D-Bus subscription names a slot of the backend and is checked (`signalsConnected()`). The
  ModemManagerQt version it replaces logged `Could not connect "org.freedesktop.DBus.Properties" to
  onPropertiesChanged(QString, QVariantMap, QStringList)` on the phone: KF6 ModemManagerQt 6.32's
  `ModemMessaging` constructor connects `PropertiesChanged` with its public object (which has no such
  slot) as the receiver, so it never saw property changes.
* Incoming messages while the app is not active post `org.freedesktop.Notifications.Notify` with
  `desktop-entry = org.tessera.Messages`, `category = im.received` and an `x-tessera-conversation`
  hint, replacing the previous notification of the same conversation. Not posted when the thread is
  open and the app is active. In mock mode the notification is recorded in
  `MessagesService.lastNotification` / `notificationCount` instead of going to D-Bus.

## Mock mode

`TESSERA_MOCK=1` (also set in screenshot mode): in memory store seeded with eight conversations
(two pinned, three unread, one unknown sender, one undelivered), the shared mock address book (`assets/mock-contacts.vcf`, same file as Contacts; every thread except the parcel service is with one of its people), `MockSmsBackend`
(send is confirmed after 350 ms and delivered 700 ms later; a number ending in `0000` always fails).
`MessagesService.simulateIncoming(number, text)` injects an SMS.

## Tests

* `tst_messagestore` (C++): reused modem path after restart, corrupt/unreadable history, add() id; number normalisation and matching, grouping, modem replay dedupe, read /
  unread, delete, JSON persistence incl. interrupted sends, vCard parsing, contact search, directory load.
* `tst_messagesservice` (C++): pinned conversations in the grid model (not in the list), send status
  walk, failed send + retry ("Not Delivered"), notification only when not focused, muted conversations
  never notify, drafts, `sms:` parsing, open conversation receives as read, name filter vs. message
  search with bold match, pin order / delete, thread headers and run grouping, insert without reset,
  restart persistence, the shared mock address book, exact number beats tail match, time formats.
* `tst_messages` (QML): pinned grid and rows, opening from a row and a pinned cell, header (name,
  avatar, unread back count, call -> `tel:`), details (info -> contact, mute / pin switches, delete),
  sending (green bubble, send button hidden while empty, Ctrl+Return, whitespace), focus from the bar
  padding, growth to 6 lines, tails only on run ends, emoji-only messages, drag-to-reveal times,
  incoming into an open thread, the "new message" pill, drafts, `sms:` with body / reuse / several
  numbers, failed message + Try Again, full swipe delete with confirmation, leading Read and trailing
  Hide Alerts, context menu Pin, alphanumeric senders, links, search split, bubble menu delete.
* `tst_smsbackend` (C++, fake ModemManager on a private dbus-daemon): every subscription made (and no
  "could not connect" warning), modem discovery, service vanishing / appearing, Messaging appearing
  after unlock, stored messages at start (sent leftovers and status reports deleted), incoming with
  network time, duplicates ignored, only known paths deleted, multipart completion, binary payloads,
  send + delivery report + slot freed, temporary vs. permanent delivery errors, failed send cleanup,
  send without a modem, ModemManager timestamp formats.
* `tst_compose` (QML): contact tokens + existing thread + send from the sheet, raw numbers via Return,
  "," / ";" commits, Backspace select-then-remove, invalid tokens, group guard, "+" picker.

## Notes for maintainers

* The conversation list sets `currentIndex: -1`; a current delegate would take the keyboard focus away
  from the search field after every filter change.
* The list rows use the local `SwipeRow` (leading actions, full swipe, hidden buttons at rest) instead of
  Kit `SwipeActions`; see `docs/core-requests/kit-messages.md` 12.
* The compose results and the history in the compose sheet use a `Flickable` + `Repeater` because a
  `ListView` inside the sheet triggers a Qt "animation driver is not running" warning in tests (see
  `docs/core-requests/kit-messages.md` 7).
* `ListView.atYEnd` / `positionViewAtEnd()` ignore `bottomMargin`; the thread uses its own `endY` / `atEnd`.
* In mock mode `openLink` / `copyText` only record the request in `MessagesService.lastOpened`.

## TODO

* Group conversations / MMS / attachments (SMS text only).
* Pin by dragging a row into the grid; reorder pins by drag (pin order is kept already).
* Notifications: tapping one while the app runs opens the thread (ActionInvoked); with the app closed nothing is
  received or shown yet (core requests 8 and 10).
* A second `sms:` link while the app runs starts a second instance (no single-instance forwarding in
  the runner yet, core request 13).
* Contact photos from vCard `PHOTO`.
* Keyboard-aware inset in Kit; today the compositor shrinks the window and the list re-sticks to the end.
