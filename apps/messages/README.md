# Messages

SMS app for Tessera: conversation list, bubble thread view, compose with contact lookup,
local history, desktop notifications for incoming messages. Original icon and copy.

## Screens

* **Conversation list** (`ConversationListPage`): large title that collapses on scroll, search field
  in the list header, pinned section, unread dot, two line snippet, time label (clock, "Yesterday",
  weekday, date). Swipe left: Delete (long swipe) and Read / Unread. Long press: context menu
  (Pin, Mark as Read / Unread, Delete). Pencil button: compose.
* **Thread** (`ThreadPage`): sent bubbles right in the accent colour, received left in gray, bubbles
  from the same sender within 3 minutes are grouped (tail on the last one), centred time headers
  (after a gap of an hour or a new day), delivery status under the newest sent message (Sending,
  Sent, Delivered) and "Not delivered. Tap to retry" under failed ones. Long press a bubble: Copy /
  Delete. The input bar grows with the text up to five lines; the send button lights up when there is
  text. The ellipsis button opens pin / mark unread / delete conversation.
* **Compose** (`ComposeSheet`, large sheet): the To field resolves contacts by name or number as you
  type; a typed number is offered as "Send to this number". Choosing a recipient opens the thread.

## Structure

```
qml/Main.qml                 AppWindow, MessagesService, NavigationStack
qml/ConversationListPage.qml list, search, swipe actions, context menu, compose sheet
qml/ConversationRow.qml      one list row
qml/ThreadPage.qml           bubbles + InputBar + menus
qml/MessageBubble.qml        one message (header, bubble, status)
qml/InputBar.qml             growing text field + send button
qml/ComposeSheet.qml         recipient picker
src/messagestore.*           MessageStore: JSON history, number normalisation, dedupe (plain C++)
src/contactbook.*            ContactBook: reads the Contacts app's vCard files (own small parser)
src/smsbackend.*             SmsBackend interface, MockSmsBackend, ModemSmsBackend (ModemManagerQt)
src/messagesservice.*        MessagesService (QML_ELEMENT), ConversationModel, ThreadModel (QML_ELEMENT)
```

## Data

* History: `QStandardPaths::AppDataLocation/messages.json` (`$XDG_DATA_HOME/tessera-app-messages/` or
  the app's data dir), `{version, messages:[{id,key,number,text,ts,smsc,out,status,read}], pinned:[key]}`.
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

* `ModemSmsBackend` (built when `KF6ModemManagerQt` is found, defines `TESSERA_HAVE_MODEMMANAGER`):
  receives `messageAdded` for incoming SMS (waits for multipart messages to complete), also
  imports messages that the modem already holds on start, sends through `createMessage` + `Sms::send`
  with a delivery report request and reports `deliveryStateChanged`, deletes the modem copy of every
  received message once it is saved locally (and of sent ones once their delivery report is final), so SIM /
  modem storage never fills; the user's delete also removes the copy. Paths are only trusted for the current
  ModemManager session. Multipart messages are read one event-loop turn after `stateChanged`; status reports are
  dropped, binary-only SMS are labelled. The backend rescans when the Messaging interface appears (modem
  enabled after SIM unlock). ModemManager has no "read" flag, so read state is local.
  Without ModemManager (or with no modem) sending fails at once and the list shows "Not delivered".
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
* `tst_messagesservice` (C++): seeded ordering, send status walk, failed send + retry, notification
  only when not focused, open conversation receives as read, filter / pin / delete in the model,
  thread headers and run grouping, insert without reset, restart persistence, contact names, time formats.
* `tst_messages` (QML): list order and unread state, opening a thread, sending (typed and via the
  button), empty and whitespace messages, input bar growth, incoming into an open thread, unread
  dot, long swipe delete, swipe reveal + Read, search, bubble context menu delete, delete conversation
  via the thread menu.
* `tst_compose` (QML): contact resolution, raw number, opening the new thread.

## Notes for maintainers

* The conversation list sets `currentIndex: -1`; a current delegate would take the keyboard focus away
  from the search field after every filter change.
* `SwipeActions` logs a TypeError when its rows are destroyed; rows empty their `actions` first.
  The compose results use a `Flickable` + `Repeater` because a `ListView` inside the sheet triggers
  a Qt "animation driver is not running" warning in tests (see `docs/core-requests/kit-messages.md`).

## TODO

* Group conversations / MMS / attachments (SMS text only).
* Leading swipe action (pin); `SwipeActions` only reveals trailing actions.
* Notifications: tapping one while the app runs opens the thread (ActionInvoked); with the app closed nothing is
  received or shown yet (core requests 8 and 10).
* Contact photos from vCard `PHOTO`.
* Keyboard-aware inset in Kit; today the compositor shrinks the window and the list re-sticks to the end.
