# Contacts

The address book of Tessera and the **owner of the shared contact store**. Other apps (Phone,
Messages, ...) read the same files with their own small parser (see "Store format").

* **List** (spec apps-comm 4.2): plain full-width 44 pt rows, `First **Last**` at x = 16, 28 pt
  section headers (semibold gray letter) that stick under the bar while their section scrolls, an
  "N Contacts" footer. The **index** (16 pt column, A-Z and #, all letters accent, pitch at most 14 pt)
  overlays the rows' trailing edge (no gutter); drag along it: letter bubble, selection haptic per
  section, letters without contacts jump to the next one that has some. Hidden while searching and
  with fewer than 12 contacts. Live search (name, company, nickname, email, phone digits) with
  "No Results for “…”".
* **My Card** row above the list: 84 pt, 60 pt avatar, name in title3, "My Card" below; a separate
  file, never listed among the contacts.
* **Card** (4.3): 120 pt avatar, name (title1, two lines), subtitle (job title · company ·
  nickname), four tiles message / call / video (disabled) / mail; with several numbers a menu under
  the tile picks one. Lower-case labels ("mobile", "work"), numbers and emails in accent; tap a number
  calls (`tel:<n>?call=1`), an email writes, an address is copied ("Copied" toast); long press: Copy
  (+ Call / Send Message). Birthday "15 March 1988", Notes always shown (empty: tap to edit), then
  Send Message and Share Contact. The name fades in as the inline title once it scrolls under the bar.
  No Delete on the card.
* **New / edit sheet** (4.4, large detent): names, company, job title, phones, emails and addresses
  with a minus that turns and reveals a red Delete (tap elsewhere cancels), an 80 pt label button
  with a label picker, "add phone" inserting the next unused label and focusing it, birthday
  (month / day / optional year), notes, and in edit mode "Delete Contact" (asks, then the card pops).
  Done is disabled until there is something to save (edit: until something changed). Cancel or a
  drag down with unsaved changes asks "Discard Changes" / "Keep Editing". Return moves to the next
  field; a focused field is kept 16 pt above the keyboard. Field content types: names "name",
  phones "phone", emails "email", year "digits" (keyboard spec K20; predictions stay on).
* **Links** (4.1): `x-tessera-contact:<uid>` (card), `<uid>?edit=1` (card + edit sheet),
  `new?tel=<n>&name=<s>` (prefilled new contact), `add?tel=<n>` (pick a contact, then its edit sheet
  with the number added), from the command line or `TESSERA_APP_ARGS`. A new contact's card is shown
  after Done.
* List extras: swipe left for Delete (a full swipe asks first), long press for a context menu (Call,
  Message, Share, Delete Contact), "..." menu for Import and Export All.
* Import: lists `.vcf` files found in Downloads, Documents and the home folder; tap one to import
  (a card with an existing UID replaces that contact, so re-importing an export is idempotent).
  Export: one contact -> `~/Documents/<Name>.vcf`, everyone -> `~/Documents/Contacts.vcf`.
* Dark and light through `KitTheme`; everything that moves is a Kit spring.

Opening the number / mail links uses `QDesktopServices::openUrl` (`tel:`, `sms:`, `mailto:`), so it
works as soon as the Phone / Messages / Mail apps register a handler, and does nothing visible when
none is installed. With `TESSERA_MOCK=1` the URI is only recorded (`ContactStore.lastOpened`).

## Store format (shared, binding for other apps)

```
$XDG_DATA_HOME/tessera/contacts/<uid>.vcf      one vCard 4.0 file per contact
$XDG_DATA_HOME/tessera/contacts-me.vcf         the owner's card ("My Card"), same format, UID "me"
```

`XDG_DATA_HOME` defaults to `~/.local/share`. `<uid>` is the card's `UID` with every character
other than `[A-Za-z0-9._-]` replaced by `_` (new contacts get a random UUID). A foreign file whose
name differs from its UID is read and rewritten in place; a file without `UID` uses its base name.
Writers (only Contacts writes; readers must not) use an atomic replace, so a reader never sees a
half-written file. The directory is watched: add / change / remove a file and the open Contacts app
reloads. Readers should ignore anything that is not `*.vcf` and any card they cannot parse.

Contents written (UTF-8, CRLF line endings, lines folded at 75 octets with a CRLF + space
continuation, never inside a UTF-8 sequence):

```
BEGIN:VCARD
VERSION:4.0
PRODID:-//Tessera//Contacts 1.0//EN
UID:2f0c...                               text; "urn:uuid:" prefixes are stripped when read
FN:Ada Brandt                             always written (Prefix Given Middle Family Suffix, else org / phone)
N:Brandt;Ada;;;                           family;given;additional;prefix;suffix
NICKNAME:..., ORG:Company, TITLE:...      only when set
TEL;TYPE=cell:+1 555 0100                 any number of TEL, EMAIL, ADR; order is the display order
EMAIL;TYPE=home:ada@example.org
ADR;TYPE=work:;;14 Cobble Lane;Portland;OR;97201;United States
BDAY:19880315                             or --0315 when the year is unknown
NOTE:Line one\nLine two
REV:20260101T120000Z
END:VCARD
```

* **Types** (the `TYPE` parameter; only these are written): `cell` (shown as Mobile), `home`, `work`,
  `fax`, `other`. Readers may see more (`voice`, `pref`, `internet`, ...); Contacts maps
  `cell`/`mobile` -> Mobile, `home`, `work`, `fax`, everything else -> Other.
* **Escaping** in text values: `\\`, `\,`, `\;`, `\n` (`\N` accepted). Structured values (`N`, `ADR`,
  `ORG`) are split on unescaped `;` only.
* **Phone numbers** are stored as typed (spaces and punctuation kept); compare with
  `digits-only` normalisation. `tel:` URIs in `TEL` are accepted and the prefix dropped.
* **Dates** `BDAY` accepts `YYYYMMDD`, `YYYY-MM-DD`, `--MMDD`, `--MM-DD` and a trailing time part.
* Unknown properties (`PHOTO`, `URL`, `X-...`, other groups) are kept verbatim and written back, so
  editing a contact never drops data another tool added. Property groups (`item1.TEL`) are read.
* vCard 3.0 and 2.1-style input is read (bare `TEL;CELL;VOICE:` params, quoted `TYPE="a,b"`, BOM,
  bare LF line endings). Quoted-printable (2.1) bodies, including soft line breaks and
  `CHARSET=ISO-8859-x`, are decoded.
* **Edge cases of the contract** (each has a test in `tests/tst_store.cpp`):
  * *Several cards in one file*: on load the store splits the file into one `<uid>.vcf` per card
    (a card without UID gets `<basename>-<n>`) and renames the original to `<name>.vcf.orig`, which
    readers ignore. If the split cannot be written, those cards are shown read-only: editing or
    deleting them fails and the file is never truncated. So readers can rely on one card per file
    once Contacts has run, and must still tolerate several cards per file before.
  * *Empty `UID`*: the file's base name is the uid.
  * *Duplicate `UID` across files*: the first file by name wins; the later card is not shown, not
    editable and never removed or overwritten (a warning is logged). Other readers may see it.
  * *UID `me`* in the contacts directory is renamed to a random UUID when saved (it is reserved for
    `contacts-me.vcf`).

A minimal reader for another app needs: unfold lines (`\r?\n[ \t]` removed), split `name;params:value`
at the first `:` outside quotes, handle `FN`, `N`, `TEL` (strip `tel:`), and unescape. Match numbers
by comparing digits only (and the last 7-9 digits when country prefixes may differ).

## Structure

```
CMakeLists.txt         tessera_add_app(contacts ...)  (C++ lives in src/)
assets/icon.svg        original work
src/vcard.*            vcard::parse / serialize, Contact struct, QVariantMap conversion (Qt Core only)
src/contactstore.*     ContactStore: QML singleton + QAbstractListModel over the directory
qml/Main.qml           AppWindow + NavigationStack
qml/ListPage.qml       My Card, search, list, sticky header, index, menus, links, import / export
qml/ContactRow.qml     row delegate ("First <b>Last</b>", swipe Delete)
qml/DetailPage.qml     contact card (+ DetailRow, QuickAction, Toast)
qml/EditSheet.qml      new / edit sheet (+ FormField, AddRow, AddressForm, NoteField)
qml/ContactsTokens.qml app-local metrics (singleton), see core requests
qml/ImportSheet.qml    .vcf file chooser
qml/Scrubber.qml       alphabet index
qml/ContactList.qml    local copy of Kit GroupedListView (section header fix)
qml/SwipeRow.qml       local copy of Kit SwipeActions (null-parent fix)
qml/Util.js            labels, URIs, date helpers, local glyph paths
tests/                 tst_vcard.cpp, tst_store.cpp, tst_contacts.qml
screens/               light and dark screenshots; regenerate with screens/make-screens.sh
```

`ContactStore` model roles: `uid`, `name`, `lead`, `bold` (given part / family part), `section`
(A-Z or `#`), `subtitle`, `hasPhone`. The list is never reset: filtering, adding, deleting and
renaming emit row inserts / removals, so the search field keeps focus and the scroll position.

### Contact map (QML <-> C++)

`ContactStore.contact(uid)` / `.me` return and `.save(map)` / `.saveMe(map)` take a JS object:
`uid, name (read-only display name), prefix, given, middle, family, suffix, nickname, org, title,
phones [{type, value}], emails [{type, value}], addresses [{type, street, city, region, postcode,
country}], birthday ("YYYY-MM-DD" | "--MM-DD" | ""), note, rev, fn, extra [raw lines]`. `save`
returns the UID (empty if the contact is empty), keeps `uid`/`extra` of an existing contact and
sets `rev`.

## Mock mode

`TESSERA_MOCK=1` (also screenshot mode) loads the **shared mock address book** `assets/mock-contacts.vcf`
(44 fictional people with 555 numbers, several with 2-3 numbers, two company-only cards, one under `#`,
and the owner's card marked `X-TESSERA-MOCK:me`) into memory. Messages carries a byte-identical copy
(its test compares them) so every name in a mock thread is a contact here; the file is meant to move to
the Kit (`docs/core-requests/kit-contacts.md`, K-1).
Nothing is read from or written to the data directory, `openUri` / `copyText` only record
`lastOpened`, export and import use a per-process directory `$TMPDIR/tessera-contacts-mock-XXXXXX/` (a
"Sample contacts.vcf" is created there on demand; runs never share state). `TESSERA_CONTACTS_NOHANDLER=1`
makes `openUri` fail in mock mode, to exercise the "No app available" alert. On a real device a missing or unreadable data directory simply gives an
empty list; saving creates it.

## Tests

* `tst_vcard` (C++, 15): escaping, writer layout, round trip of every field, folding of long and
  multi-byte lines, folded / mixed line ending input, several TEL / EMAIL with mixed param styles,
  several cards per file, structured names with escaped separators, ADR, birthday forms, unknown
  properties kept, FN-only cards, malformed input, map conversion.
* `tst_store` (C++, 23): sorting and sections, create / reload from disk, edit keeps UID and file,
  empty contact rejected, delete, filter (name, company, phone, digits, email), `#` section, My Card
  separate from the contacts, foreign files, external changes picked up by the watcher (own saves
  do not reload), import / export round trip, import without UID, birthday text, recorded side
  effects, filtering and renaming never reset the model, multi-card files split (and read-only
  when unsplittable), empty / duplicate / `me` UIDs, missing URL handler, per-process mock dir,
  `x-tessera-contact:` parsing.
* `tst_contacts.qml` (24): list header and start position, plain list + overlay index + footer +
  sticky header, search typing / empty state / cancel, index press, drag and "next letter" jump, card
  content, tiles and `tel:?call=1`, disabled video tile, lower-case labels, number menu, inline title
  fade, address copy toast, create contact (card shown after Done), edit (label picker, minus +
  Delete, stepper, company, Done only after a change), minus reveal + cancel, discard changes on
  Cancel and on drag, Return focus chain and scroll into view, field content types, delete from the
  edit sheet, swipe delete with confirmation, My Card edit and empty My Card, import and export
  alerts, long-press menu, `x-tessera-contact:` new / edit / add links, empty store, the edit form
  drawn on the software renderer.
* `app.contacts.shot` renders the app and fails on any QML warning.

## Known gaps / TODO

* No photos (avatars are initials); `PHOTO` is preserved but not shown.
* No groups, no duplicate merging, no linked / favourite contacts.
* Charsets other than UTF-8 and ISO-8859-x (quoted-printable) are not decoded.
* Import is a list of files in the usual folders; a real file picker needs a Kit / shell
  component (see docs/core-requests/kit-contacts.md). Export has no "send to" integration yet.
* Birthday has no date picker (steppers + year field), see core request.
* The sheet's own drag to dismiss cannot be vetoed: with unsaved changes it slides down, comes back
  up and asks (core request 12). "Add Photo", URL / dates / extra fields are P2 (C-6).
* A link while the app runs starts a second instance (no single-instance forwarding yet).
* Call / Message / Mail go through `xdg-open` style URL handlers; the Phone and Messages apps
  must register `tel:` / `sms:` handlers (or the shell must route them) for the tiles to launch.
  Until then the tiles show a "No app available" alert with a warning haptic.
* Name order is "First Last" with sorting by last name; no per-user "sort by" / "display order" setting.
