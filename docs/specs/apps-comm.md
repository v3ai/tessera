# Spec: Phone, Contacts, Messages (apps-comm)

Clean-room functional specification for the three communication apps of Tessera:
`apps/phone`, `apps/contacts`, `apps/messages`. Written from study of the reference platform's
behaviour and design guidance; every word, metric choice and layout decision below is ours.
Implementers code from this document only.

Conventions used here:

* Sizes are logical points (pt) in the app window, 393 x 807 pt on the FP4 (`KitTheme.screenWidth`,
  app area below the status bar). `safeBottom` = 21 pt (home indicator band).
* Colours and fonts are `KitTheme.*` tokens; springs are `KitMotion.*` presets written as
  `(response s, dampingFraction)`: smooth (0.50, 1.00), standard (0.55, 0.825), snappy (0.35, 0.90),
  bouncy (0.50, 0.70), gentle (0.80, 1.00), interactive (0.15, 0.86).
* "(est.)" marks a number that is our engineering estimate, not a measured reference value.
* A value the Kit lacks is added as a **local token** in the app (`qml/<App>Tokens.qml` or a
  property block) and requested from the Kit owner (`docs/core-requests/kit-<app>.md`).
* "Reference platform" means the commercial phone OS whose behaviour inspired Tessera.

---

## 1. Overview and design intent

The three apps are one experience split into three processes. They share one address book
(vCard files owned by Contacts), one notion of "a person" (name + numbers + avatar) and the same
row, avatar and card visuals. A person seen in Messages is the same card seen in Phone; a number
tapped anywhere opens the right app at the right place.

Intent, in order of importance:

1. **It works on a real phone.** Calls placed, answered and logged; texts sent, received and
   notified even when the app is closed; tapping a number or "message" anywhere routes to the
   right app. Feel is worthless if the plumbing is not there.
2. **Instant, physical input.** Keypad keys light up on touch-down (not on release), lists scroll
   at 60 fps, every movement is a spring that can be interrupted, swipes follow the finger 1:1
   and keep their release velocity.
3. **Quiet, content-first layout.** Plain lists with large titles, a few clear actions per row,
   colour only for meaning (missed = red, outgoing text bubble = green, links = accent,
   destructive = red).
4. **One design for the in-call screen**, wherever it is drawn (shell overlay on the device, Phone
   app in mock / standalone mode).

Information architecture:

```
Phone      Tab bar: Favorites | Recents | Contacts | Keypad | Voicemail
           + Call screen (full window, above the tabs)  + Contact card (pushed)
Contacts   List (My Card, search, sections, index) -> Contact card (pushed) -> Edit (sheet)
Messages   Conversation list (pins, search) -> Thread (pushed) -> Details (pushed)
           Compose (sheet)  Attachments (sheet)
```

---

## 2. Shared foundations (all three apps)

### 2.1 The person model and the store

* Address book: `$XDG_DATA_HOME/tessera/contacts/<uid>.vcf`, one vCard 4.0 per file, format exactly
  as in `apps/contacts/README.md` ("Store format"). Contacts is the only writer. Phone and Messages
  read it with their own parsers and watch the directory.
* **Number matching** (used everywhere a number is looked up): strip everything but digits and a
  leading `+`; two numbers match when they are equal, or when both have >= 7 digits and their last
  9 digits (or all digits of the shorter one if it has 7-8) are equal. Ambiguous matches (two
  contacts share a tail) pick the contact whose stored number is digit-for-digit equal, else the
  first by sort order.
* **Display name**: given + family ("First Last") unless the card has only a company (then the
  company) or only a number (then the formatted number). Sorting key: family, then given, then
  company, case- and accent-insensitive; names starting with a non-letter go to section `#`, last.
* **Number display**: show numbers as stored on the card; numbers that come from the network
  (call log, SMS sender) are shown as received, with a space every group where a simple rule
  allows it (`+CC` then groups of 3-4) (est.). Never reformat what the user typed into a card.
* **Labels** are shown in lower case everywhere ("mobile", "home", "work", "other", "fax"):
  Phone and Messages rows, the contact card and the edit sheet's label buttons.
* **Mock mode**: all three apps must load the **same** fictional address book under
  `TESSERA_MOCK=1` (see task K-1), so that every cross-app flow (a Messages thread with a person who
  is in Contacts and in Phone's Favorites) can be demonstrated and tested.

### 2.2 Avatar

| Property | Value |
|---|---|
| Shape | circle |
| Monogram | initials of given + family (1-2 letters, upper case); company name -> first letter; no name -> person silhouette glyph |
| Monogram font | `displayFontFamily`, weight 600, size = 0.40 x diameter (est.) |
| Fill | vertical gradient, neutral gray: light top `#A9AFBB` -> bottom `#858A96`; dark top `#6E7380` -> bottom `#555A66` (est.). Text white. |
| Unknown number | same gradient with a white person silhouette at 0.55 x diameter |
| Sizes used | 40 (rows), 44 (thread header), 60 (My Card row), 84 (pinned), 96 (call screen), 120 (card header) |

Tessera's current coloured avatars (stable hue per name) are an acceptable house style; the
neutral gradient is the reference look. Decision for this spec: **neutral gradient** (Kit request
K-2, `Avatar { tone: "neutral" }`); until the Kit has it, each app keeps the current Avatar.

### 2.3 Plain list row (Phone Recents/Favorites, Messages list, Contacts list)

Plain style (no inset cards), full-bleed rows on `KitTheme.background`, hairline separators
(`KitTheme.hairline`, `KitTheme.separator`) inset to the text start and running to the trailing edge.
The last row of a section has no separator. Row press: `KitTheme.pressedFill` on touch-down after
a 80 ms (est.) delay that is cancelled if the touch becomes a scroll (so flicks do not flash rows);
on release the highlight fades over `KitMotion.slow`.

### 2.4 Swipe actions (all lists)

| Rule | Value |
|---|---|
| Direction | trailing actions revealed by dragging left; leading actions by dragging right |
| Follow | row content follows the finger 1:1 horizontally after the drag passes 10 pt horizontally and the angle is within 30 deg of horizontal (est.); otherwise the list scrolls |
| Button width | max(74 pt, text width + 2 x 15 pt) (est.), full row height, labels `KitTheme.subheadline` weight 600 white, optional glyph 20 pt above the label |
| Rest open | release with offset > 50 % of total button width, or a flick > 300 pt/s toward open -> snap open (snappy spring, carrying release velocity) |
| Close | release with offset < 50 % or flick toward closed; tap anywhere else; start of a list scroll; opening another row |
| Full swipe | when the drag passes 60 % of the row width (est.) the first action expands to cover the whole revealed area (snappy spring), `KitHaptics.impact(Light)` on crossing in either direction; release while expanded = perform the first action |
| Resistance | beyond full-swipe threshold the content keeps following 1:1; beyond the row width it rubber-bands (factor 0.55) |
| Destructive full swipe | row slides off (smooth spring to -width) and the list closes the gap (standard spring on the rows below); if the action needs a confirmation, the row snaps back to rest open and the confirmation appears |
| At rest | action buttons are not drawn while the row offset is 0 (no coloured fringe on rounded corners) |

### 2.5 Context menu on rows and bubbles

Long press 0.5 s (est.) without moving > 10 pt: `KitHaptics.impact(Medium)`, the pressed item
lifts (scale 1.0 -> 1.03, snappy) above a blurred/dimmed backdrop and a menu appears next to it
(Kit `ContextMenu`). Destructive items last, in red. Releasing over an item triggers it
(drag-to-select); releasing elsewhere keeps the menu open; tap outside closes it (smooth spring
back to place).

### 2.6 Cross-app routing (URIs)

| URI | Handler | Effect |
|---|---|---|
| `tel:<number>` | Phone | opens Phone on the Keypad tab with the number filled in, **does not dial** (one tap on the call button dials). From Contacts / Messages call buttons use `tel:<number>?call=1` (Tessera extension) which dials immediately. |
| `sms:<number>[,<number>]` and `sms:<number>?body=<text>` | Messages | opens (or creates) the thread with those recipients, input field focused, optional body prefilled |
| `x-tessera-contact:<uid>` | Contacts | opens Contacts on that card |
| `mailto:` | (none yet) | Contacts shows the "No app available" alert, as today |

Requirements (tasks R-1..R-4): the apps declare `MimeType=x-scheme-handler/tel;` /
`x-scheme-handler/sms;` in their `.desktop` files; the app runner accepts a URI as the first
command-line argument and exposes it to QML; a second launch of a running app forwards the URI to
the running instance (single instance) and activates its window instead of starting a second
process.

### 2.7 Accessibility, text size, dark mode (all apps)

* Every interactive item has `Accessible.role`, `Accessible.name` (e.g. keypad "2, A B C";
  call button "Call"; delete "Delete digit"; conversation row "Maya Chen, unread, 4:08, They only had
  the big size ..."), and a hit area of at least 44 x 44 pt.
* Text follows `KitTheme.textScale`: list text, bubbles, card fields scale; keypad digits, call screen
  buttons and tab bar do not (fixed layout), but their labels may grow to 1.3x and then truncate.
* `KitTheme.boldText` raises regular weights by one step.
* Dark mode: every colour comes from `KitTheme`; specific dark values are given in the tables.
  Screenshots in both appearances are required for every screen listed in section 7.
* Reduce motion: springs collapse (Kit does it); cross-fades replace slides for the call screen.

---

## 3. Phone

### 3.1 Structure

| Item | Spec |
|---|---|
| Root | `AppWindow` > tabs container + `TabBar` (Kit, 5 tabs) + `CallScreen` overlay (z above tabs) |
| Tabs | Favorites (star glyph), Recents (clock glyph), Contacts (person glyph), Keypad (3x3 dot grid + 1 dot below), Voicemail (two circles joined by a line) |
| Per-tab navigation | each tab except Keypad owns a `NavigationStack`; switching tabs keeps each stack's depth and scroll position |
| Tab re-select | tap on the active tab: pop to root if depth > 1, else scroll to top (smooth spring) |
| Start tab | last used tab (persisted in app data, `ui.json`), default Keypad on first start (est.) |
| Badges | Recents: number of missed calls not yet seen (seen = Recents tab shown while the call is in the list); Voicemail: unheard voicemails (0 until voicemail exists) |
| Launch with `tel:` | switch to Keypad, set the number, keep any call in progress untouched |

### 3.2 Keypad tab

Layout, 393 pt wide, content height H = 807 - tabBar (49 + 21) = 737 pt:

| Element | Metric |
|---|---|
| Key | circle 78 pt; 3 columns, horizontal gap 24 pt (grid width 282 pt, centred); 4 rows, vertical gap 15 pt |
| Call row | below the 4th row with a 15 pt gap: call button 78 pt in the middle column; delete button in the right column |
| Vertical placement | bottom of the call button 28 pt (est.) above the tab bar; grid top = H - 28 - 450 = 259 pt |
| Number display | single line centred at y = 0.55 x grid top (est.); font `displayFontFamily` 40 pt, weight 300; shrinks to fit (min 24 pt) for long numbers; never wraps; if it still does not fit, elide at the **start** (keep the last digits visible) |
| Subline | 20 pt below the number baseline: (a) matched contact: name + label (`KitTheme.subheadline`, secondaryLabel) e.g. "Mira Okonkwo  mobile"; (b) unknown number with >= 3 digits: "Add Number" button (`KitTheme.body`, accent); (c) no modem: "No cellular service" (red, footnote) |
| Digit | `displayFontFamily` 36 pt, weight 400, centred 4 pt above the key centre |
| Letters | 10 pt, weight 700, letter spacing 2 pt, centred, baseline 14 pt below the digit baseline; "0" shows "+", "1" shows nothing (a voicemail glyph 12 pt when a voicemail number is set) |
| Key fill | light `#E5E5EA`, dark `#333335` (local tokens `keyFill`) |
| Key pressed | light `#BDBDC2`, dark `#737377` (local tokens `keyPressed`) |
| Key text | label colour |
| Call button | 78 pt circle `KitTheme.green`, white handset glyph 32 pt (filled) |
| Delete button | 78 x 78 hit area, glyph "left-pointing tag with an x" 26 pt, label colour; hidden (opacity 0, not hit-testable) while the number is empty, appears/disappears with an opacity spring (snappy) |

Behaviour:

| Action | Result |
|---|---|
| Touch down on a key | instant fill change to pressed (no animation in), DTMF tone of that key for 120 ms (est.) at the shell's keypad tone volume, `KitHaptics.selection()`, digit appended **on touch-down** |
| Release / cancel | fill returns to rest with a 400 ms (est.) ease-out colour fade (colour, not motion, so a duration is allowed) |
| Slide finger off the key | key stays highlighted until release; no second digit |
| Multi-touch | each touch on a different key types its digit; keys are independent |
| Long press "0" (0.5 s) | the "0" typed on touch-down is replaced by "+", `impact(Light)` |
| Long press "*" | replaced by "," (pause) shown as "," ; long press "#" -> ";" (wait) |
| Long press "1" (0.8 s, est.), number empty | dials the voicemail number if one is set; otherwise an alert "No voicemail number" with "Set Number" (opens Voicemail settings) and "Cancel" |
| Delete tap | removes the last character, `selection()` |
| Delete hold | after 0.5 s starts repeating every 100 ms; after 10 repeats switches to 50 ms (est.); stops when empty; each deletion `selection()` |
| Call with number | places the call (section 3.7); the number stays in the display until the call screen covers it, then clears |
| Call with empty number | fills the display with the most recent outgoing number (no dial); a second tap dials. No previous number: `notification(Warning)` and a short horizontal shake of the display (bouncy spring, 6 pt amplitude, est.) |
| Long press on the number display | edit menu "Copy" / "Paste"; Paste keeps only `0-9 * # + , ;` |
| Number formatting | display groups digits as the user types (country-agnostic rule: leading `+CC`, then 3-3-4 grouping for 10 digits, 3-4 for 7) (est.); the dialled string is the unformatted one |
| "Add Number" | action sheet: "Create New Contact" (opens Contacts' new-contact sheet with the number via `x-tessera-contact:new?tel=...`), "Add to Existing Contact" (contact picker, then Contacts edit sheet with the number appended), "Cancel" |
| Emergency numbers (112, 911, 999, 000, 110, 119, 118) | always dialable, even with no SIM / not unlocked |
| Service codes (`*#...#`, `*nnn#`) | not dialled as calls: shown in an alert "Service codes are not supported yet" (existing behaviour) until USSD exists |

### 3.3 Recents tab

| Element | Metric / content |
|---|---|
| Nav bar | leading "Edit" (NavButton); centre: segmented control "All" / "Missed" (width 180 pt (est.), height 32 pt); trailing: none |
| Large title | "Recents" (`KitTheme.largeTitle`), collapses into the bar on scroll; when collapsed the bar keeps the segmented control and shows no inline title |
| List | plain list (2.3), virtualised (`GroupedListView` without sections, or `ListView`) |
| Row height | 60 pt (est.) |
| Avatar | 40 pt, x = 16 |
| Title | x = 68, `KitTheme.body` weight 500 (est.); label colour, **red for missed**; with a count suffix " (3)" when calls are coalesced |
| Subtitle | `KitTheme.subheadline`, secondaryLabel: [direction glyph 12 pt] + number label ("mobile", "home", ...) or "unknown" or the formatted number if a name is shown but the label is unknown; outgoing glyph = arrow up-right; incoming answered / missed = no glyph (est.) |
| Time | trailing column, right edge at 393 - 16 - 44 = 333 pt, `KitTheme.subheadline`, secondaryLabel: same day -> time ("09:41" per locale), yesterday -> "Yesterday", within 6 days -> weekday, else short date |
| Info button | 44 x 44 hit area at the trailing edge, drawn as a 28 pt circle with `KitTheme.tertiaryFill` and an accent "i" glyph 16 pt |
| Empty | EmptyState: "No Recents" / "No Missed Calls" |

Coalescing: adjacent log entries (in time order) with the same matched number **and** the same
kind (missed vs not missed) on the same calendar day form one row; the row shows the newest time
and the count. Info on a coalesced row shows all its calls.

Behaviour:

| Action | Result |
|---|---|
| Tap row (not on info) | calls that number immediately (`impact(Medium)`), using the same number that was logged |
| Tap info | pushes the Contact card (3.6) for a known number, the Unknown-number card for an unknown one, with a "Recent calls" block at the top listing the calls of that row |
| Swipe left | "Delete" (red); full swipe deletes the row (all coalesced entries) without confirmation |
| Long press | context menu: "Call", "Send Message", "Add to Favorites" (known, not yet favourite), "Create New Contact" (unknown), "Copy Number", "Delete from Recents" (red) |
| Edit | rows slide right 40 pt (est., standard spring) revealing a red minus circle 22 pt at x = 16; info buttons hide; leading button becomes "Clear" (red) and trailing "Done" (bold). Minus -> row swipes open with "Delete". "Clear" -> action sheet "Clear All Recents" (red) / "Cancel" |
| Missed filter | segmented "Missed" shows only missed rows; switching animates rows in/out (opacity + height, standard spring) |
| Seen | opening the tab marks all current missed calls seen (badge clears); calls missed while the tab is visible are seen immediately |
| Live update | a call ending while the list is visible inserts its row at the top with a height-grow animation (standard spring) |

### 3.4 Favorites tab

| Element | Metric / content |
|---|---|
| Nav bar | leading "Edit", trailing "+" (accent plus glyph 22 pt) |
| Large title | "Favorites" |
| Row | 60 pt, avatar 40, name `KitTheme.body`, subtitle: small glyph for the favourite's action (handset for call, speech bubble for message) + number label, info button as in Recents |
| Tap row | performs the favourite's action: call (default) or open the Messages thread (`sms:`) |
| + | sheet "Add Favorite": contact list (2.3 rows, search field on top, index on the right); picking a contact with one number adds it at once; with several numbers -> a second step lists "Call" numbers and "Message" numbers (section headers), choose one |
| Edit | minus circles + drag handles (three lines glyph 22 pt at the trailing edge); drag a handle to reorder: the row lifts (scale 1.02, shadow), others move out of the way with snappy springs, `selection()` each time the drop slot changes; "Done" saves the order |
| Swipe left | "Remove" (red) |
| Long press | context menu: "Call", "Message", "Remove from Favorites" (red) |
| Empty | EmptyState "No Favorites" with action "Add Favorite" |
| Data | `favorites.json`: `[{uid, number, action: "call"|"message"}]`; entries whose contact disappeared show the raw number |

### 3.5 Contacts tab (inside Phone)

Identical to the Contacts app list (section 4.2) - same rows, My Card, search, index scrubber -
except it has no "+ / ..." menu: a trailing "+" opens the new-contact flow via `x-tessera-contact:new`
(Contacts owns editing). Tapping a contact pushes the Phone contact card (3.6). Phone must not
present its own mock address book: it reads the shared store (and the shared mock book, K-1).

### 3.6 Contact card (Phone flavour) and Unknown-number card

The card follows section 4.3 exactly (header, action tiles, fields). Phone adds:

* When opened from Recents: a "Recent calls" group directly under the action tiles: header line
  with the date ("Today", "Yesterday", weekday, date), then one line per call: time (left), kind
  "Outgoing Call" / "Incoming Call" / "Missed Call" / "Canceled Call", duration right ("2 minutes",
  "34 seconds"); `KitTheme.subheadline`; missed in red.
* Tapping a phone number row calls it; long press -> "Copy", "Send Message", "Call".
* An "Edit" bar button opens Contacts' edit sheet for that uid (`x-tessera-contact:<uid>?edit=1`).
* Bottom group: "Add to Favorites" / "Remove from Favorites" (accent / red), "Send Message",
  "Share Contact", "Block this Caller" (red, P2; stores blocked numbers in `blocked.json`; blocked
  calls are rejected by the shell - task in modules/services).

Unknown-number card: header with the unknown avatar and the formatted number as the title (28 pt);
action tiles (message, call; video and mail disabled); "Recent calls" group; then group
"Create New Contact", "Add to Existing Contact"; then "Block this Caller" (red, P2).

### 3.7 Call screen

One design, drawn by the shell's `CallOverlay`/`InCallScreen` on the device and by the Phone app's
`CallScreen` when Phone runs without the shell's call UI (mock / standalone, see task S-1). Both
implementations must match this table and the same screenshot script.

Window: full app window (or full screen for the shell), background = vertical gradient
`Qt.darker(indigo, 2.2)` -> `Qt.darker(blue, 3.4)` (current) or, for a known contact, the avatar
gradient darkened 3x (est.). All text and glyphs white.

| Element | Metric |
|---|---|
| Collapse button | top-left, 44 pt circle white 18 % fill, chevron-down glyph 20 pt; minimises the call to the status-bar pill (shell) / returns to the tabs with a green "Touch to return to call" banner 36 pt high at the top of the app (Phone app) |
| Avatar | 96 pt, centred, top at 56 pt; only for known contacts; hidden while the in-call keypad is shown |
| Name | `KitTheme.title1` (28 pt bold), centred, max width 393 - 2 x 24, shrinks to 22 pt then elides at the end; unknown -> formatted number |
| Status | `KitTheme.body` white 70 %: "calling…" (dialing), "ringing…" (remote alerting), "mm:ss" timer (active, h:mm:ss after 1 h), "on hold", "Call Ended", failure reason ("Call Failed", "No SIM", "No Service", "Number Busy") |
| Button grid | 3 columns x 2 rows; button 76 pt circle; column centres at x = 196 - 106, 196, 196 + 106; with H = window height (807 pt for the app, full screen for the shell): row 2 centre at y = H - 21 - 92 (est., 694 pt in the app), row 1 centre 112 pt above row 2 (est.) |
| Row 1 | Speaker, Mute, Keypad |
| Row 2 | Hold, **End** (red 76 pt circle, handset rotated 135 deg), Message |
| Button style | rest: white 18 % fill, glyph 30 pt white; selected (speaker on, muted, held): white fill, glyph `#1C1C1E`; pressed: white 30 % (rest) / 85 % (selected) + scale 0.92 (snappy); disabled: 35 % opacity |
| Labels | 13 pt (`KitTheme.footnote`) white, 8 pt below the circle, lower case: "speaker", "mute", "keypad", "hold", "message"; no label under End |
| Hold unavailable (modem cannot hold a single call) | the Hold button is shown disabled |
| Message | opens `sms:<number>`; the call keeps running (status-bar pill shows it) |

In-call keypad: tapping "keypad" cross-fades (snappy, 0.2 s equivalent) the 5 non-End buttons and the
avatar into a 12-key pad with the same geometry as the dialer (78 pt keys, translucent white 18 %
fill, digits white); the name moves up to y = 40 (smooth spring) and typed DTMF digits replace the
status line (grow from the right, elide at the start). A "Hide" text button (body, white) sits to
the right of End. Each key press sends DTMF and plays the local tone; `selection()`.

States and transitions:

| From -> to | Visual |
|---|---|
| none -> dialing | screen slides up from the bottom (smooth spring); on the device the shell's overlay does this |
| dialing -> ringing -> active | status text changes in place (cross-fade 150 ms); timer starts at 0:00 on active; `KitHaptics.notification(Success)` once on connect (est.) |
| active -> held -> active | Hold toggles; status "on hold"; timer keeps running |
| any -> ended | status "Call Ended" (or failure reason) for 1.2 s (est.), all buttons disabled, then slides down (smooth); `impact(Light)` when End is tapped |
| ended | the call is logged once (Recents) with start time, duration, direction, number |
| remote hang-up while keypad open | keypad closes with the end animation |

Gestures: none on the screen itself besides buttons (no swipe-to-dismiss while a call is live).
Proximity: the shell blanks the display while the call is active and the proximity sensor is
covered (shell/services task, P1).

### 3.8 Incoming call (shell-owned, for consistency)

Not part of the Phone app; specified here so the shell matches: locked -> full-screen
incoming UI with slide-to-answer; unlocked -> a 76 pt (est.) banner at the top (avatar 44, name,
"mobile", red decline and green accept 44 pt circles); tapping the banner expands to the full-screen
UI with Decline / Accept 76 pt buttons and "Remind Me" / "Message" small actions above them (P2).
A ring not answered becomes a missed call in Recents (Phone merges the shell's call log, task S-2).

### 3.9 Voicemail tab

Visual voicemail needs carrier support Tessera does not have. Minimum that works everywhere:

| State | Content |
|---|---|
| No voicemail number set | EmptyState: voicemail glyph, title "Voicemail", message "Set your carrier's voicemail number to call it from here.", action "Set Number" |
| Number set | centred "Call Voicemail" filled button (KitButton, green, 50 pt high, width 240 pt (est.)), the number under it (footnote, secondaryLabel), bar button "Edit" trailing to change it |
| Set Number | sheet with a phone-pad field, Cancel / Save; stored in `voicemail.json` (`{number}`) |

Long press "1" on the keypad dials the same number (3.2). Visual voicemail (list of messages with
play/scrub/speaker/delete) is P2 and out of scope until a backend exists.

### 3.10 Phone haptics summary

| Event | Haptic |
|---|---|
| key touch-down, delete, segmented change, reorder slot change | selection |
| call placed | impact Medium |
| long-press 0 -> + | impact Light |
| call connected | notification Success (est.) |
| End tapped | impact Light |
| empty recall with no history, dial refused | notification Warning / Error |
| full-swipe threshold crossed | impact Light |
| context menu opens | impact Medium |

---

## 4. Contacts

### 4.1 Structure

```
NavigationStack
  ListPage            large title "Contacts", leading "Lists" (P2) or "...", trailing "+"
    -> CardPage       contact card, "Edit" -> EditSheet (large sheet)
  EditSheet           new / edit (also opened by URI from Phone / Messages)
  ImportSheet         .vcf chooser
```

Launch URIs: `x-tessera-contact:<uid>` (push the card), `x-tessera-contact:<uid>?edit=1` (card +
edit sheet), `x-tessera-contact:new?tel=<n>&name=<s>` (new-contact sheet prefilled),
`x-tessera-contact:add?tel=<n>` (pick a contact, then its edit sheet with the number appended).

### 4.2 List

| Element | Metric / content |
|---|---|
| Large title | "Contacts" |
| Search field | under the title, Kit `SearchField`, placeholder "Search"; scrolls with the list and tucks under the bar when the title collapses (est.) |
| My Card row | above the first section: avatar 60 pt, name `KitTheme.title3` (20 pt semibold), "My Card" footnote secondaryLabel below; row height 84 pt (est.); separator below full width; hidden while searching |
| Sections | A-Z then `#`; header: 28 pt (est.) high, letter `KitTheme.subheadline` weight 600, secondaryLabel, x = 16; background = list background (sticky at the top while its section scrolls, est.) |
| Row | 44 pt; text x = 16; "Given " regular + "Family" weight 700 (`KitTheme.body`); company-only cards show the company in weight 700; the separator starts at x = 16 |
| Footer | after the last section: "N Contacts" centred, footnote secondaryLabel, 24 pt above the bottom padding |
| Index | right edge, 16 pt wide column; letters A-Z and #, `KitTheme.caption2` weight 600, accent, all letters the same colour; spread evenly over the visible list height minus 8 pt top/bottom, line pitch capped at 14 pt (est.); hidden while searching and when there are fewer than 12 contacts (est.) |
| Index gesture | touch or drag along the column: the list jumps (no animation) to the section under the finger, or to the nearest following non-empty section; `selection()` on every section change; a letter bubble (56 pt rounded square, `KitTheme.title1`, chromeFill) appears at the left of the column while dragging (Tessera extra, keep) |
| Rows and the index | rows extend under the index column (the index overlays the trailing 16 pt; row text never reaches it because rows have no trailing accessories) |

Row behaviour: tap -> push card. Long press -> context menu "Call" (first number), "Message",
"Share", "Delete Contact" (red, confirmation). Swipe left -> "Delete" (red; full swipe asks first:
action sheet "Delete Contact" red / "Cancel"). (Call is NOT a swipe action: keep swipes to one
meaning.)

Search: filters live on each keystroke over given, family, company, nickname, email, phone digits
(digits-only comparison, so "5550" matches "+1 555 0100"); results keep the section headers of the
remaining rows; no results -> EmptyState "No Results for "<text>"". Cancel clears and restores the
scroll position. Keyboard "Search" key dismisses the keyboard only.

### 4.3 Contact card

| Element | Metric / content |
|---|---|
| Nav bar | back button ("Contacts" or the previous title), trailing "Edit"; no inline title until the name scrolls under the bar, then the name fades in as the inline title (opacity follows scroll 1:1 over 20 pt) |
| Avatar | 120 pt, centred, top 8 pt below the bar |
| Name | 14 pt below the avatar, `KitTheme.title1` (28 pt bold), centred, up to 2 lines then elide |
| Subtitle | company / job title / nickname line, `KitTheme.subheadline` secondaryLabel, 4 pt below |
| Action tiles | 20 pt below: 4 equal tiles "message", "call", "video", "mail"; side margins 16, gap 8, height 60, radius 12, fill `groupedRowBackground`; glyph 22 pt accent, label `KitTheme.caption1` (12 pt) accent, 6 pt gap. Disabled (no number / no email / video always for now): glyph + label `tertiaryLabel`, not tappable |
| Tile with several targets | message / call with more than one number: popup menu anchored under the tile listing "mobile  +1 555 0100" lines; picking one acts |
| Fields | inset grouped list below (margins 16); each value row: label line `KitTheme.subheadline` label colour (lower case type: "mobile", "home", "work", "other"), value `KitTheme.body`; phone and email values in **accent**, addresses and other values in label colour; row min height 64 pt (est.), padding 11 pt top/bottom |
| Order | phone numbers, emails, addresses (multi-line), birthday ("15 March 1988" / "15 March"), other dates, notes (own group, label "Notes", multi-line, shown even when empty with a tappable placeholder that opens edit), then action group |
| Action group | "Send Message", "Share Contact", "Add to Favorites" (see note), each a plain accent row 44 pt; then group "Block this Caller" (red, P2) |
| No "Delete Contact" on the card | delete lives in the edit sheet (4.4) |

Note: "Add to Favorites" must not write into Phone's data. It opens Phone with
`x-tessera-phone:favorite?uid=<uid>&number=<n>` (P2, Phone handles it); until then the row is
omitted in Contacts and exists only on Phone's card.

Value interactions: tap a phone number -> `tel:<n>?call=1`; tap an email -> `mailto:`; tap an
address -> copies it (no maps app yet) with a toast "Copied"; long press any value -> menu "Copy"
(+ "Send Message" / "Call" for numbers). Share Contact -> exports `<Name>.vcf` and shows the
system share/open alert (existing).

### 4.4 Edit sheet (new and edit)

Presented as a Kit `Sheet`, detent "large", drag to dismiss **only when there are no unsaved
changes**; with changes, a downward drag rubber-bands (factor 0.3) and on release shows an action
sheet "Discard Changes" (red) / "Keep Editing".

| Element | Metric / content |
|---|---|
| Header | leading "Cancel", title "New Contact" / "" for edit (est.), trailing "Done" (bold, disabled until something to save; for edit, enabled once anything changed) |
| Photo | avatar 120 pt centred + "Add Photo" / "Edit" text button (accent, body) below (P2: picks an image from `~/Pictures` and stores it in `PHOTO`; until then the button is hidden) |
| Name group | inset group: First name, Last name, Company (one field per row, 44 pt, placeholder in tertiaryLabel, separators inset 16) |
| Repeating groups | one inset group each for phone, email, URL (P2), address, birthday, date (P2), and an "add field" group (P2: nickname, job title, prefix, middle, suffix) |
| Existing item row | [red minus circle 22 pt at x 16] [label button 80 pt wide: "mobile" + small chevron, accent] [vertical hairline] [value field] |
| Minus tap | rotates the minus 90 deg (snappy) and slides in a red "Delete" button 74 pt at the trailing edge; tap Delete removes the row (height collapse, standard spring); tap elsewhere cancels |
| "add ..." row | green plus circle 22 pt + "add phone" (body, label colour); tap inserts a new row with the next unused label (mobile, home, work, other ...) and focuses its value field; phone fields use the phone-pad input hint, email fields the email hint |
| Label button | pushes (inside the sheet) a label list with checkmark on the current one; tap selects and pops |
| Birthday | "add birthday" inserts a row with a date wheel picker (month, day, optional year) inline below it (P1 Kit date picker; until then the existing steppers) |
| Notes | multi-line field, min 3 lines, grows |
| Delete Contact | edit mode only, last group, red centred row; action sheet "Delete Contact" (red) / "Cancel"; on delete the sheet dismisses and the card pops back to the list |
| Keyboard | Return in a single-line field moves to the next field; the sheet scrolls so the focused field sits >= 16 pt above the keyboard |

Done: writes the card (atomic), dismisses (smooth spring), and the card under it updates in place.
New contact: after Done the new card is pushed (or, when opened by URI from another app, the sheet
dismisses and the app window stays on the card).

### 4.5 Import / export

Keep the existing behaviour (list of `.vcf` files in Downloads, Documents, home; export to
Documents). Add: importing a file with several cards shows "Import N Contacts" confirmation; P2
real file picker (Kit).

---

## 5. Messages

### 5.1 Structure

```
NavigationStack
  ConversationListPage   large title "Messages", leading "Edit", trailing compose
    -> ThreadPage        header (avatar + name), bubbles, input bar
        -> DetailsPage   (P1) contact block, hide alerts, attachments grid
  ComposeSheet           New Message (recipients + input)
  AttachSheet            (P2) photos / camera
```

Launch URIs: `sms:<n>[,<n>...]` and `sms:<n>?body=<text>`; command line `--conversation=<key>`
(notification activation). Both push the thread over the list (no animation if the app was just
started).

### 5.2 Conversation list

| Element | Metric / content |
|---|---|
| Nav bar | leading "Edit" (P2: select mode with "Read All" / "Delete"), trailing compose button (square with a pencil glyph 22 pt, accent) |
| Large title | "Messages" |
| Search | `SearchField` under the title, placeholder "Search" |
| Pinned grid | between search and list when >= 1 pinned: 3 columns over 393 - 2 x 16 pt; cell 120 pt wide; avatar 84 pt (one row of <= 3 pins) or 72 pt (more rows) (est.); name below avatar 6 pt gap, `KitTheme.caption1` (12 pt) label colour, 1 line, elide end; row gap 16 pt; max 9 pins |
| Pinned unread | accent dot 14 pt with a 2 pt background-coloured ring at the avatar's top-left (45 deg on the circle) |
| Row | plain list (2.3): height 76 pt (est.) |
| Unread dot | 10 pt accent circle centred at x = 10 |
| Avatar | 44 pt at x = 20, vertically centred |
| Name | x = 76, top 10 pt, `KitTheme.headline` (17 pt semibold), label, elide end |
| Time + chevron | trailing: time `KitTheme.subheadline` secondaryLabel (**never accent**), then a 7 x 12 pt chevron in tertiaryLabel, 16 pt from the edge, baseline aligned with the name |
| Preview | below the name, `KitTheme.subheadline` secondaryLabel, max 2 lines, elide end; "Draft: ..." prefix (red "Draft:") when an unsent draft exists (P1); for an attachment "Image" / "Attachment" |
| Muted | a small crossed-bell glyph 12 pt tertiaryLabel left of the time |
| Separators | from x = 76 to the trailing edge |
| Order | pinned in the grid (pin order), then by last message time, newest first |
| Empty | EmptyState "No Messages" with "New Message" action |

Behaviour:

| Action | Result |
|---|---|
| Tap row | push thread; marks read when the thread becomes visible (unread dot fades over the push) |
| Tap pinned avatar | same; long press pinned -> menu "Unpin", "Hide Alerts", "Delete" (red) |
| Swipe right (leading) | "Unread" / "Read" (accent, glyph: filled speech bubble); full swipe toggles |
| Swipe left (trailing) | "Delete" (red, trash glyph) and "Alerts" (indigo, crossed-bell glyph; toggles hide alerts) |
| Delete | confirmation action sheet: "Delete" (red) / "Cancel", message "This conversation will be deleted from this phone." |
| Long press row | context menu with a **preview** of the last 4 bubbles of the thread (est.) above it: "Pin" / "Unpin", "Hide Alerts" / "Show Alerts", "Mark as Read" / "Mark as Unread", "Delete" (red) |
| Pin animation | the row collapses (standard spring) and the avatar flies (smooth spring) to its grid cell |
| Search typing | results replace the list: section "Conversations" (rows matching name/number), section "Messages" (one row per matching message: avatar, name, date, snippet with the match in weight 700), live per keystroke; tap a message result -> thread scrolled to that bubble, which flashes (`pressedFill` overlay fading over 800 ms) |
| Pull down at top | reveals the search field if hidden (est.) |

### 5.3 Thread

Header (custom bar content, height 88 pt (est.) instead of 44):

| Element | Metric |
|---|---|
| Back | back chevron, followed by the number of *other* unread conversations when > 0 ("3", accent, body) instead of the word "Messages" (est.) |
| Avatar | 44 pt centred, top 6 pt |
| Name | `KitTheme.caption1` (12 pt), label colour, 4 pt below the avatar, followed by a 6 x 10 pt chevron (tertiaryLabel); unknown -> formatted number |
| Trailing | call button (handset glyph 22 pt accent): `tel:<n>?call=1` |
| Tap avatar or name | push DetailsPage |
| Material | bar background `chromeFill` with a hairline below once content scrolls under it |

Bubbles:

| Element | Metric |
|---|---|
| Side margin | 12 pt from the screen edge to the bubble edge (tail included) |
| Max width | 72 % of the window width (283 pt at 393) |
| Padding | 12 pt left/right, 7 pt top/bottom (est.) |
| Text | `KitTheme.body` (17 pt); outgoing white, incoming label colour; links underlined in the same colour |
| Radius | 18 pt; a single-line bubble is a full capsule |
| Tail | drawn on the last bubble of a run only: a curved hook at the bottom outer corner, 6 pt wide, 10 pt high (est.), same fill, bubble bottom outer corner radius reduced to 4 pt where the tail joins |
| Outgoing fill | `KitTheme.green` (all messages are carrier SMS/MMS). Accent blue is reserved for a future internet messaging backend. |
| Incoming fill | light `#E9E9EB`, dark `#262628` (local tokens) |
| Run | consecutive messages from the same side, each within 3 min of the previous one (est., current Tessera value), with no time header between them |
| Spacing | 2 pt between bubbles of a run, 10 pt between runs (est.) |
| Time header | inserted before a message when it is > 15 min after the previous one or on a new day (est.): centred, `KitTheme.caption1`, secondaryLabel; day part weight 600 + time regular: "Today 09:41", "Yesterday 21:03", "Tuesday 08:15", "12 Nov 2026 at 18:00"; 16 pt above, 8 pt below |
| Delivery | under the **newest** outgoing bubble only: "Delivered" / "Sent" / "Sending…", `KitTheme.caption2` weight 600 secondaryLabel, right-aligned to the bubble, 3 pt below |
| Failed | red exclamation circle 22 pt to the left of the failed bubble (vertically centred) + "Not Delivered" (red, caption2) under it; tap either -> action sheet "Try Again" / "Delete Message" (red) / "Cancel" |
| Emoji-only messages | 1-3 emoji with no other text: no bubble, 48 pt glyph size (est.) |
| Images (MMS, P2) | bubble = the image itself, radius 18, max width 240 pt, max height 320 pt, aspect kept; tap -> full-screen viewer (swipe down to close: follows the finger, dismiss beyond 120 pt or 600 pt/s, else spring back smooth) |
| Detected data | numbers, emails, URLs underlined; tap number -> menu "Call", "Send Message", "Copy", "Add to Contacts"; tap URL -> open browser; tap email -> mailto |

Thread behaviours:

| Action | Result |
|---|---|
| Open | list starts at the newest message (bottom), no visible scroll animation |
| Reveal times | horizontal drag to the left anywhere on the thread: all bubbles move left 1:1 up to 64 pt, then rubber-band (0.55); each message's time ("09:41") fades in at the trailing side (opacity = offset / 64); release -> everything springs back (snappy, with release velocity). Vertical scroll wins when the first 10 pt of movement are more vertical. |
| Long press bubble | 2.5 context: bubble lifts, menu "Copy", "Delete…" (red, confirmation), "More…" (P2: select mode with checkboxes and a trash button); reactions are not offered (SMS cannot carry them) |
| New incoming while at bottom | bubble inserts with a height-grow + fade (standard spring), list stays pinned to the bottom |
| New incoming while scrolled up | list does not move; a floating pill "New message ↓" (accent, caption, 32 pt high) appears 8 pt above the input bar; tap scrolls to bottom (smooth) |
| Scroll to top | loads older messages in pages of 100 (est.) keeping the visual position |
| Keyboard | when the field gains focus the list keeps its bottom anchored (the window shrinks); a downward drag on the list of > 24 pt while the keyboard is visible hides the keyboard (est.) |
| Unknown / alphanumeric sender | input bar replaced by a note "You can't reply to this sender." (existing) |

Input bar:

| Element | Metric |
|---|---|
| Container | `chromeFill` with a top hairline; padding 6 pt top, 6 pt bottom + `safeBottom` when no keyboard |
| Attach button | 34 pt circle, `KitTheme.tertiaryFill`, plus glyph 18 pt secondaryLabel, x = 12, bottom-aligned with the field; opens AttachSheet (P2; hidden until MMS works) |
| Field | from x = 54 (12 when no attach button) to 393 - 12; min height 36 pt; radius 18 pt; 1 pt border `KitTheme.separator`; text `KitTheme.body`; padding 12 pt left, 40 pt right (room for send) |
| Placeholder | "Text Message" in tertiaryLabel |
| Growth | grows with content up to 6 lines, then scrolls inside; height change is a snappy spring; the list stays bottom-anchored while it grows |
| Send button | inside the field, 28 pt circle, 4 pt from the field's trailing and bottom edges, fill `KitTheme.green`, white up-arrow 16 pt; **hidden when the field is empty or whitespace**; appears with scale 0.5 -> 1 + opacity (snappy) |
| Segments | when text needs > 1 SMS part: "2/3" style counter (parts used / est. remaining in this part, caption2 secondaryLabel) right-aligned above the send button (est.); existing hint line may stay instead |
| Hit area | the whole bar band around the field focuses the field (no dead 2-6 pt strips) |
| Return key | inserts a newline (multi-line); Ctrl+Return sends (hardware keyboard) |
| Send | text is trimmed; the new bubble appears at the field position and moves into place (translate from the field's y to its list slot with a smooth spring, est. 0.35 s); field clears; status "Sending…" then "Delivered"; `selection()` |
| Draft | leaving the thread with text keeps it as a draft (`drafts` in messages.json) restored on return (P1) |

### 5.4 Compose

Sheet "New Message", detent large, leading "Cancel".

| Element | Metric |
|---|---|
| To row | 44 pt, "To:" (body, secondaryLabel) at x = 16, then recipient tokens and the text cursor, trailing "+" (accent, 22 pt, 44 pt hit) that opens a contact picker (Contacts list rows, multi-number step as in 3.4) |
| Token | capsule 28 pt high, `KitTheme.subheadline`, accent text on accent 12 % fill (est.); a number without a contact shows the formatted number; an invalid entry (no digits, not alphanumeric) shows red text |
| Typing | live suggestions below the To row: rows with avatar 40, name (match in weight 700), "mobile  +1 555 0100" subline; a typed number offers "Send to <number>" as the first row |
| Commit token | tap a suggestion, Return, or "," / ";" turns the typed text into a token; Backspace on an empty input selects the last token (accent fill), a second Backspace removes it |
| Body | once >= 1 token: the area below shows the existing thread with exactly those recipients (if any) and the input bar at the bottom; focus moves to the message field |
| Send | creates/opens the thread: the sheet dismisses (smooth) and the thread is pushed underneath without animation so the user lands in it |
| Multiple recipients | group MMS is P2; until then more than one token disables Send and shows "Group messages are not supported yet" under the To row |

### 5.5 Details page (P1)

Pushed from the thread header. Avatar 84 pt + name (title2) + tiles "call", "message" (disabled,
current), "info" (opens Contacts card via `x-tessera-contact:<uid>` or, unknown, "Create New Contact");
group: "Hide Alerts" toggle; group: "Pin" toggle; P2 group "Photos" grid of received images
(3 columns, 1 pt gaps); group "Delete Conversation" (red, confirmation).

### 5.6 Notifications and background receive

* Received SMS must produce a notification **even when Messages is not running** (task S-3):
  title = display name, body = text (or "Image"), `desktop-entry=org.tessera.Messages`,
  `x-tessera-conversation=<key>`, category `im.received`; one notification per conversation,
  replaced by newer ones (existing app behaviour).
* Tap -> Messages opens on that thread (`--conversation=<key>`), launched if needed.
* Not posted when the thread is open and the app is focused; a muted conversation never notifies.
* P2: inline reply action ("Reply") with a text field in the notification (shell support needed).

### 5.7 Messages haptics

| Event | Haptic |
|---|---|
| send | selection |
| incoming message in the open thread | none (est.); with the app in background the notification's own feedback |
| long press menu | impact Medium |
| full swipe threshold | impact Light |
| failed send | notification Error |

---

## 6. Current Tessera vs this spec

Observed with the prebuilt trunk binaries (`fcadad9`), `apps/tools/app-shot.sh` (software renderer
unless noted), screenshots in `/tmp/spec-apps-comm/`, and `ctest -R app.(phone|messages|contacts)`
(all 12 tests pass). Code read from `apps/{phone,contacts,messages}`, `apps/kit`,
`modules/services/qml/{CallOverlay,InCallScreen}.qml`, the core requests.

### 6.1 Broken (does not work as a user would expect)

| # | Where | Observed | Expected |
|---|---|---|---|
| B1 | `apps/contacts/qml/EditSheet.qml` (InsetGroupedList with `layer.enabled: true`) | New Contact and Edit Contact sheets show only the header; the whole form area is **solid black** with the software renderer (`contacts-new2.png`, `contacts-edit.png`; `--gl` renders correctly, `contacts-new-gl.png`). The committed `screens/new.png` predates the regression. Affects any software-rendered run (`TESSERA_APP_SOFTWARE=1`, nested offscreen) and makes screenshots/tests of editing meaningless. | Form visible in both renderers. Clip the KitIcon overflow another way (clip on a wrapping Item, or the Kit fix for curve-rendered shapes) instead of a layer. |
| B2 | Phone / Messages `.desktop` + `apps/kit/runner` | No app registers `x-scheme-handler/tel` or `sms`, and the runner ignores command-line URIs. Contacts' call / message tiles and Messages' tappable numbers open nothing on a device (Contacts falls back to a "No app available" alert); Phone has no "Send Message". | 2.6 routing: tiles open Phone / Messages at the right place. |
| B3 | `modules/services` `CallOverlay` (shell slot z 55) vs `apps/phone/qml/CallScreen.qml` | Two independent in-call UIs on the device with **different layouts** (shell: 2 x 2 grid + collapse chevron, `telephony-incall-light.png`; app: 3 + 1 grid with "hold" alone on a second row, `phone-call2.png`) and independent hold state; the app's screen is hidden under the shell's. (kit-phone.md #11, still open.) | One design (3.7); the shell draws it on the device, the app only in standalone/mock. |
| B4 | Mock data in all three apps | Three different fictional address books: Phone (Mira Okonkwo, Amir Haddad ...), Contacts (37 people: Zoe Abernathy ...), Messages (Maya Chen, Grandma Rose ...). Nobody in a Messages thread exists in Contacts or Phone, so every cross-app demo / screenshot looks broken (`phone-contacts.png` vs `contacts-home.png` vs `messages-home.png`). | One shared mock book (K-1). |
| B5 | Messages, SMS while closed | Incoming SMS produce no notification while Messages is not running (kit-messages.md #10); the shell's `Telephony.messageReceived` is not used by any UI. On a phone this means texts are silently missed until the app is opened. | 5.6. |
| B6 | Phone Voicemail tab | Placeholder only: no way to call voicemail, long press 1 does nothing. | 3.9 minimum. |
| B7 | Phone Recents | No "Recents" title at all (`title: ""`, `largeTitle: false`): the list starts directly under a bar holding only the segmented control and "Clear" (`phone-recents.png`). No Edit mode, no avatars, no coalescing, info button is a bare outline glyph. | 3.3. |
| B8 | Phone Contacts tab | Separate implementation with its own (mock) data, no My Card, no index, regular-weight names in single-row inset cards (`phone-contacts.png`), and a different contact card (big green "Call" bar, `phone-detail.png`) from the Contacts app's card (`contacts-detail.png`). | 3.5 / 3.6: same list and card as Contacts. |
| B9 | Messages input bar | Tapping the bar 1-3 pt outside the 36 pt field (e.g. y = 775 in a 807 pt window) does not focus the field (first typing attempt in `msg-typing.png` produced nothing; the same text at y = 760 worked). | Whole bar band focuses the field (5.3). |

### 6.2 Exists and roughly matches

* Phone: keypad geometry (78 pt keys, 24 / 15 gaps), touch-down typing, tones hook, long-press 0,
  delete repeat with acceleration, recall of last number, call engine with ModemManager backend,
  DTMF, mute / speaker via callaudiod, Recents All/Missed filter, missed in red, swipe delete,
  context menus, clear-all, missed badge, favorites add/remove with number chooser.
* Contacts: vCard store (excellent, keep), sorting and sections, bold family name, My Card, index
  scrubber with haptics and letter bubble, search incl. digits, card with tiles and fields, edit
  sheet with add/remove rows and label picker, import/export, swipe + context menu, deletion with
  confirmation.
* Messages: store, ModemManager backend with multipart and delivery reports, conversation list with
  pins, unread dot, two-line preview, swipe and context menu, bubbles with runs and time headers,
  delivery status, failed + retry, growing input, compose with contact resolution, notifications
  while running, alphanumeric senders.

### 6.3 Wrong or missing (by sub-area)

Phone

* Keypad: number display uses 38 pt light and no "Add Number" / contact subline with label;
  no long-press `*` / `#` / `1`; no paste; no live formatting; call-button recall is fine.
* Key highlight fade uses default; pressed colours come from `KitTheme.pressedFill` over the key
  fill instead of the two-token scheme (light `#E5E5EA`/`#BDBDC2`, dark `#333335`/`#737377`).
* Recents: B7; tapping a row calls (matches); time column fine; context menu lacks "Send Message",
  "Create New Contact", "Copy Number".
* Favorites: rows sit in an inset card (spec: plain list); no reorder UI (`Favorites.move` exists);
  no "message" favourites; info button style.
* Call screen: B3; status strings fine; missing "message" button, collapse/return banner, connect
  haptic, "Call Ended" 1.2 s hold; avatar 112 pt (spec 96).
* Voicemail: B6.
* Launch with `tel:`: missing (B2).

Contacts

* B1. Card: "Delete Contact" is on the card (spec: in edit sheet); no "Send Message" / notes
  placeholder rows; labels shown title case ("Mobile", "Home") (spec: lower case); video tile
  missing (spec: present, disabled); no inline title fade when scrolling.
* List: inset cards and a 20 pt scrubber gutter that narrows the list (spec: plain rows, index overlays
  the trailing 16 pt); empty-section letters are dimmed (spec: all letters same colour); no footer
  count.
* Edit: no photo, no URL/dates/extra fields (P2), no discard-changes confirmation on drag/cancel,
  minus button deletes at once instead of revealing a Delete button (verify), Delete Contact missing
  from the sheet.
* URIs: no `x-tessera-contact:` handling.

Messages

* List: unread time label drawn in **accent** (spec: secondaryLabel always); pinned shown as a
  "PINNED" section of rows (spec: avatar grid); no leading swipe (Kit lacks it, kit-messages #3);
  no "Alerts"/mute; no Edit; context menu has no thread preview; search filters conversations only,
  no message-text results section.
* Thread: no avatar header, no call button, no details page; bubbles have no tail (corner only);
  outgoing bubbles are accent blue (spec: green for SMS); max width 76 % (spec 72 %); time headers
  after 1 h gap (spec 15 min) and without the weight split; no swipe-to-reveal times; no "new
  message" pill; failed bubble lacks the red exclamation button; long-press menu ok but "More…"
  missing.
* Input: send button always visible (gray when empty; spec hidden), sits outside the field (spec
  inside); placeholder "Message" (spec "Text Message"); no attach button (P2, MMS); B9; no drafts.
* Compose: picking a recipient jumps straight to the thread (spec: tokens + message field in the
  sheet); no "+" contact picker; numbers shown unformatted in suggestions ("+15550100").
* URIs and `--conversation` from a closed app: missing (B2, core request 8).

---

## 7. Implementation tasks

Ownership: one task = one directory. `apps/kit`, `apps/cmake`, `apps/tools` belong to the Kit owner;
`modules/services` to the services owner; `modules/core` and `shell/` to the architect. Every app
task ends with `scripts/build.sh && scripts/test.sh` green, screenshots (light + dark) in
`apps/<app>/screens/` made with `apps/tools/app-shot.sh` and looked at, README updated.

Notation for acceptance scripts: `app-shot.sh <app> out.png --script '[...]'` steps
(`tap`, `drag`, `type`, `wait`, `expect`, `shot`); `expect` exits 6 on mismatch.

### P0 - broken or core to the feel

**C-1 (apps/contacts, S) Edit sheet renders black on the software renderer (B1).**
Remove `layer.enabled` from the form; solve the KitIcon-over-header problem with a clipping
wrapper Item or by hiding icons that leave the viewport. Acceptance: `screens/new.png`,
`screens/edit.png` regenerated with the default (software) app-shot and show the form;
test `tst_contacts.qml::test_editSheetRenders` grabs the sheet (`grabImage`) and asserts that the
pixel at the first field is not black; script
`[{"tap":[366,22]},{"wait":900},{"expect":{"objectName":"fieldGiven","property":"visible","value":true}}]`.

**K-1 (apps/kit, M) Shared mock address book (B4).** Add one fictional vCard fixture to the Kit
(`apps/kit/assets/mock-contacts.vcf`, ~40 people incl. every name the current Phone and Messages
mocks use, several with 2-3 numbers, one company-only, one `#` name, a My Card) and expose its path
(`KitMock.contactsPath`) or materialise it into a per-process temp dir in mock mode. Then follow-up
tasks per app (P-1, M-1, C-2) switch their mock loaders to it. Acceptance: kit test checks the
fixture parses (FN/N/TEL) and contains >= 40 cards; ctest stays green.

**P-1 (apps/phone, S) Use the shared mock book and the shared store only.** Drop Phone's own mock
people; mock call log and favourites reference people from K-1. Acceptance: mock Favorites, Recents
and Contacts tab show names that also appear in the Contacts app; `tst_stores.cpp` updated.

**M-1 (apps/messages, S) Use the shared mock book.** Mock conversations use K-1 people and numbers.
Acceptance: `messages-home.png` names all resolvable in Contacts mock; `tst_messagesservice` updated.

**C-2 (apps/contacts, S) Use the shared mock book** (replace the 37 built-in people with K-1).

**R-1 (apps/cmake, S) MimeType support in `tessera_add_app`.** New argument `MIME_TYPES
"x-scheme-handler/tel;"` written into both build-tree and installed `.desktop` files; `Exec` gets
`%u`. Acceptance: generated desktop files contain the line; a cmake/ctest check.

**R-2 (apps/kit, M) App runner: URI argument + single instance.** `tessera::runApp` parses the first
non-option argument (and `--conversation=`) and exposes `KitApp.launchUri` / signal
`uriRequested(uri)`; a second process for the same app id forwards its URI over D-Bus
(`org.tessera.App.<Id>.Open(s)`) or a `QLocalServer` in `$XDG_RUNTIME_DIR` and exits, the first
raises its window (xdg-activation token if available). Acceptance: kit C++ test starts two runners
in mock mode and asserts the first receives the URI; `tst_kitnavigation` unaffected.

**P-2 (apps/phone, S) Handle `tel:` (B2).** Declare `x-scheme-handler/tel`, react to
`uriRequested`: Keypad tab + number; `?call=1` dials. Acceptance: QML test calls the handler with
`tel:+15550100?call=1` and asserts the call screen (mock) shows; screenshot
`screens/keypad-from-uri.png` via `TESSERA_APP_ARGS` or a `call` step.

**M-2 (apps/messages, S) Handle `sms:` and `--conversation` (B2).** Open/create the thread,
prefill `body`. Acceptance: QML test invokes the handler with `sms:+15550100?body=Hi` and asserts
`threadPage` key and `messageInput.text === "Hi"`.

**S-1 (modules/services + apps/phone note, M) One in-call design (B3).** Re-layout
`InCallScreen.qml` to 3.7 (3 x 2 grid with End in the grid, Message button, labels, states, 1.2 s
"Call Ended"). Owner: modules/services. Acceptance: `telephony-incall-{light,dark}.png` regenerated;
`tst_telephony.qml` asserts button objectNames `callSpeaker`, `callMute`, `callKeypad`, `callHold`,
`callEnd`, `callMessage` exist with the documented positions (row/column) and that End leaves
"Call Ended" visible for >= 1 s.

**S-1b (modules/core, S) Tell apps the shell owns the call UI.** `AppModel.launch` exports
`TESSERA_SHELL_CALL_UI=1` to apps (and the shell's D-Bus name is the runtime check). Needed by P-3.

**P-3 (apps/phone, M) Call screen to spec, and only when the shell does not draw one.** Rebuild
`CallScreen.qml` to 3.7 (same objectNames as S-1); when `TESSERA_SHELL_CALL_UI=1`, do not present
it - placing a call only dials, and the tabs show the green "return to call" banner that
activates the shell's call UI (fallback: no banner). Acceptance: `tst_phone.qml` dial -> grid
layout positions, Hold disabled when `!engine.canHold`, Message opens `sms:` (recorded URI),
ended state 1.2 s; `screens/call-{light,dark}.png`, `screens/call-keypad-{light,dark}.png`.

**S-3 (shell, M) Notify incoming SMS while Messages is not running (B5).** On
`Telephony.messageReceived`, if no `org.tessera.Messages` process/window exists, post a
notification with the 5.6 fields; tapping launches `org.tessera.Messages --conversation=<key>`.
The shell never deletes modem SMS (Messages imports and deletes them on start). Acceptance: shell
QML test with the mock Telephony `simulateSms` asserts one notification with the hints; no
notification when a Messages window is in `AppWindowModel`.

**P-4 (apps/phone, M) Recents to spec (B7).** Large title, Edit mode (minus, Clear, Done), avatars,
coalescing with counts, info button style, context menu additions, live insert. Acceptance:
`tst_phone.qml`: three consecutive missed calls from one number make one row titled "Name (3)";
Edit -> minus -> Delete removes the coalesced row; script
`[{"tap":[117,770]},{"wait":500},{"expect":{"objectName":"recentsPage","property":"title","value":"Recents"}}]`;
screens `recents-{light,dark}.png`, `recents-edit-light.png`.

**P-5 (apps/phone, M) Keypad polish.** Two-token key colours, 400 ms fade, subline (contact name +
label / Add Number / no service), long-press `*` `#` `1`, paste, live formatting, start-elide,
display shake on empty recall. Acceptance: tests for each long press, paste filtering, formatting of
"5550100" -> "555 0100" and of "+15550100"; `keypad-typed-{light,dark}.png`,
`keypad-addnumber-light.png`.

**C-3 (apps/contacts, M) Card to spec.** Lower-case labels, video tile (disabled), action group
(Send Message, Share Contact), notes placeholder, inline-title fade, Delete moved to the edit sheet,
`x-tessera-contact:` URIs (uses R-2). Acceptance: `tst_contacts.qml`: card has no `deleteContact`
row, edit sheet has it; URI `x-tessera-contact:new?tel=5550100` opens the sheet with the number;
`detail-{light,dark}.png`.

**M-3 (apps/messages, M) Thread look.** Green outgoing bubbles, tails on run ends, 72 % width,
15-min time headers with weight split, header with avatar + name + chevron + call button, failed
bubble exclamation button and action sheet. Acceptance: `tst_messages.qml` asserts outgoing bubble
colour equals `KitTheme.green`, tail visible only on the last bubble of a run, header objectNames
`threadAvatar`, `threadCallButton`; `thread-{light,dark}.png`, `thread-failed-light.png`.

**M-4 (apps/messages, S) Input bar to spec (B9).** Send button inside the field and hidden when
empty, "Text Message" placeholder, whole-band focus, bottom anchoring while growing. Acceptance:
test: `sendButton.visible === false` initially, true after typing; mouse click at the bar's bottom
padding focuses `messageInput`; `thread-typing-light.png`.

### P1 - important for parity

**P-6 (apps/phone, M) Contacts tab = Contacts list; card = Contacts card (B8).** Reuse the same row
layout (bold family name, My Card, index, footer); the Phone card follows 4.3 + 3.6 (Recent calls
group, Favorites row). Copy the Contacts QML locally (no cross-app imports) and keep them in sync by
a test that compares row metrics (height 44, text x 16). Acceptance: `contacts-tab-light.png`,
`card-from-recents-light.png`; test: info on a Recents row shows `recentCallsGroup` with the
coalesced calls.

**P-7 (apps/phone, S) Voicemail minimum (B6).** Set Number sheet, Call Voicemail button,
long-press 1. Acceptance: test sets the number, taps `callVoicemailButton`, asserts the mock engine
dialled it; `voicemail-{empty,set}-light.png`.

**P-8 (apps/phone, M) Favorites to spec.** Plain list, Edit with reorder handles (`Favorites.move`),
message favourites (`action`), contact-picker sheet with search. Acceptance: drag test reorders
two rows and asserts persisted order; tap on a message favourite records `sms:` URI.

**C-4 (apps/contacts, M) List restyle.** Plain rows, index overlay (no gutter), uniform letter
colour, footer count, sticky section headers. Acceptance: test asserts list width equals window
width with the index visible; `list-{light,dark}.png`, `scrub-light.png`.

**C-5 (apps/contacts, M) Edit sheet behaviours.** Minus -> reveal Delete, discard-changes action
sheet on Cancel / drag with changes, focus chain on Return, Delete Contact group, keyboard-aware
scroll. Acceptance: tests for each; `edit-delete-reveal-light.png`.

**M-5 (apps/messages, M) Conversation list to spec.** Time never accent, pinned avatar grid with
fly animation, trailing Delete + Alerts (mute) actions, mute stored per conversation and honoured by
notifications, context menu with thread preview, Edit select mode (P2 part optional).
Acceptance: `list-{light,dark}.png` shows the pin grid; test pins a row and asserts
`pinnedGrid.count` increments; muted conversation produces no `lastNotification`.

**M-6 (apps/messages, M) Swipe-to-reveal times + new-message pill + drafts.** Acceptance: drag test
moves a bubble by <= 64 pt + rubber band and asserts `timeLabel0.opacity > 0.9` at 64 pt and
spring-back to 0 offset; incoming while scrolled up shows `newMessagePill`; draft restored after
pop/push.

**M-7 (apps/messages, M) Compose with tokens.** Tokens, Backspace selection/removal, "+" contact
picker, message field in the sheet, formatted numbers in suggestions, group guard text. Acceptance:
`tst_compose.qml`: type "Maya", Return -> one token; Backspace twice removes it; send from the sheet
lands in the thread; `compose-tokens-light.png`.

**M-8 (apps/messages, S) Search results with message hits.** Acceptance: typing a word that only
appears in a message body shows a `messageResult0` row; tapping scrolls the thread to it.

**K-2 (apps/kit, S) Kit additions used above.** `Avatar { tone: "neutral" }` gradient monograms;
leading swipe actions in `SwipeActions` (kit-messages #3); `SwipeActions` hides buttons at rest
(kit-phone #13); `Page.titleContent` slot (kit-phone #7). Acceptance: kitgallery screenshots +
`tst_kitcontrols` cases (leading full swipe triggers the first leading action).

**K-3 (apps/kit, M) Date wheel picker** (month/day/optional year) for Contacts birthday
(kit-contacts #7). Acceptance: kit test scrolls the wheel and asserts the value; gallery shot.

**S-2 (modules/services, M) Shared call log.** The shell appends every finished call (including
missed calls while Phone is closed) to `$XDG_DATA_HOME/tessera/calls.json`; Phone merges it
(kit-phone #8). Acceptance: services test with mock calls writes entries; Phone test merges a
fixture file without duplicates (follow-up in apps/phone, S).

**S-4 (modules/services, S) Proximity blanking during calls** via iio-sensor-proxy
`ClaimProximity`. Acceptance: mock proximity toggles `Display.blankedByProximity` only while a call
is active.

### P2 - later

* **M-9 (apps/messages, L)** MMS via mmsd-tng (D-Bus): attach sheet (photo grid from `~/Pictures`,
  camera), image bubbles, full-screen viewer, group MMS, details page photos grid.
* **M-10 (apps/messages, M)** Details page (5.5) and Edit select mode with Read All / Delete.
* **P-9 (apps/phone, M)** Block list (`blocked.json`) + shell rejection (services follow-up),
  "Block this Caller" rows.
* **P-10 (apps/phone, L)** Visual voicemail when a backend exists (list, playback, scrubber).
* **C-6 (apps/contacts, M)** Photos (`PHOTO`), URL/dates/extra fields, "Add Photo".
* **S-5 (shell, M)** Notification inline reply for Messages; incoming-call banner per 3.8 with
  "Message" / "Remind Me".
* **K-4 (apps/kit, M)** Real file picker for import (kit-contacts #8).

### Task summary

| ID | Module | Pri | Size | Section |
|---|---|---|---|---|
| C-1 | apps/contacts | P0 | S | 4.4, 6.1 B1 |
| K-1 | apps/kit | P0 | M | 2.1, 6.1 B4 |
| P-1 | apps/phone | P0 | S | 2.1 |
| M-1 | apps/messages | P0 | S | 2.1 |
| C-2 | apps/contacts | P0 | S | 2.1 |
| R-1 | apps/cmake | P0 | S | 2.6 |
| R-2 | apps/kit | P0 | M | 2.6 |
| P-2 | apps/phone | P0 | S | 2.6, 3.1 |
| M-2 | apps/messages | P0 | S | 2.6, 5.1 |
| S-1 | modules/services | P0 | M | 3.7 |
| S-1b | modules/core | P0 | S | 3.7 |
| P-3 | apps/phone | P0 | M | 3.7 |
| S-3 | shell | P0 | M | 5.6 |
| P-4 | apps/phone | P0 | M | 3.3 |
| P-5 | apps/phone | P0 | M | 3.2 |
| C-3 | apps/contacts | P0 | M | 4.3 |
| M-3 | apps/messages | P0 | M | 5.3 |
| M-4 | apps/messages | P0 | S | 5.3 |
| P-6 | apps/phone | P1 | M | 3.5, 3.6 |
| P-7 | apps/phone | P1 | S | 3.9 |
| P-8 | apps/phone | P1 | M | 3.4 |
| C-4 | apps/contacts | P1 | M | 4.2 |
| C-5 | apps/contacts | P1 | M | 4.4 |
| M-5 | apps/messages | P1 | M | 5.2 |
| M-6 | apps/messages | P1 | M | 5.3 |
| M-7 | apps/messages | P1 | M | 5.4 |
| M-8 | apps/messages | P1 | S | 5.2 |
| K-2 | apps/kit | P1 | S | 2.2, 2.4 |
| K-3 | apps/kit | P1 | M | 4.4 |
| S-2 | modules/services | P1 | M | 3.3, 3.8 |
| S-4 | modules/services | P1 | S | 3.7 |
| M-9 | apps/messages | P2 | L | 5.3, 5.5 |
| M-10 | apps/messages | P2 | M | 5.5 |
| P-9 | apps/phone | P2 | M | 3.6 |
| P-10 | apps/phone | P2 | L | 3.9 |
| C-6 | apps/contacts | P2 | M | 4.4 |
| S-5 | shell | P2 | M | 3.8, 5.6 |
| K-4 | apps/kit | P2 | M | 4.5 |

Suggested order: C-1 and K-1 first (they unblock screenshots and every cross-app check), then
R-1/R-2 with P-2/M-2 (routing), then S-1/S-1b/P-3 and S-3 (device correctness), then the look
tasks (P-4, P-5, C-3, M-3, M-4), then P1.
