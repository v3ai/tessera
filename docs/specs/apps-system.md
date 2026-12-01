# Apps spec: Settings, Files, Browser, Weather

Clean-room functional specification for four Tessera apps: `apps/settings`, `apps/files`,
`apps/browser` and `apps/weather`. It describes behaviour, structure, metrics and intent in
Tessera's own words. Implementers do not read the reference corpus; this document is their only
source. Where it says "reference platform" it means the phone OS Tessera is inspired by.

Conventions

* All sizes are in points (pt) on the 393 x 807 pt app area (`KitTheme.screenWidth`, the FP4 app
  window). Fonts are Inter (`KitTheme.*` fonts). Colours are Kit tokens (`KitTheme.*`); a colour
  this spec names that the Kit lacks becomes a local token in the app plus a line in
  `docs/core-requests/kit-<app>.md`.
* Numbers without a marker come from the reference material or are already Tessera tokens.
  Numbers marked **(est.)** are engineering values chosen for this spec: use them as written
  unless a screenshot comparison shows a clear improvement, and keep them as named constants.
* Springs are Kit presets (`KitMotion.*`, response in seconds, damping fraction):
  `smooth` 0.50/1.00, `standard` 0.55/0.825, `snappy` 0.35/0.90, `bouncy` 0.50/0.70,
  `gentle` 0.80/1.00, `interactive` 0.15/0.86. Gestures follow the finger 1:1 and hand release
  velocity to `KitSpring.animateTo(target, velocity)`.
* Haptics: `KitHaptics.selection()` for toggles, detents and picks; `impact()` for snaps and
  commits; `notification(success|warning|error)` for outcomes.
* "Tap target" means the hit area, which is at least 44 x 44 pt even when the glyph is smaller
  (the reference minimum is 44 x 44 default, 28 x 28 absolute minimum).
* Every element named in `monospace` that a test or `app-shot` script must find gets that
  `objectName`. Existing names in the code stay; new ones are given here.

Contents

1. Overview and design intent
2. Shared foundations for the four apps
3. Settings
4. Files
5. Browser
6. Weather
7. Current Tessera vs spec (including what is broken today)
8. Implementation tasks

---

## 1. Overview and design intent

These four apps are the "system utilities" people open many times a day for a few seconds each.
The common intent:

* **Content first, chrome floats.** Bars are thin, translucent layers above content that scrolls
  under them; they shrink or step aside while the person reads (browser bar minimises, weather
  header condenses, large titles collapse). Hard divider lines are replaced by a soft fade of the
  content under the bar ("scroll edge treatment", section 2.2).
* **Shallow, predictable hierarchy.** Settings and Files are drill-down lists: tap pushes from the
  right, edge-swipe or the back button returns, the row you came from stays highlighted until the
  pop finishes. Nothing navigates without a visible origin.
* **Reachability.** Search fields and primary bars sit at the bottom where the thumb is (browser
  address bar, Settings search, Files tab bar). Fields animate up above the keyboard when focused.
* **Direct manipulation.** Swipe a row to act on it, swipe the address bar to change tabs, swipe up
  on it to see all tabs, swipe between weather places, pull down to refresh. Every one of these
  follows the finger and settles with a spring that inherits the release velocity.
* **Calm, informative states.** Loading, empty, offline and error states are designed screens with
  one sentence of explanation and at most one action, never a blank page.

---

## 2. Shared foundations

These rules apply to all four apps. Most are Kit behaviour (`apps/kit`); apps must not rebuild them
locally once the Kit has them.

### 2.1 Navigation bar and large title

| Element | Value |
|---|---|
| Bar height (inline) | 44 (`KitTheme.navBarHeight`) |
| Large title block | 52 tall, title 34 bold (`KitTheme.largeTitle`), x = 16, baseline 41 from the block top |
| Inline title | 17 semibold, centred, max width = bar width - 2 x 88 (est.), elided in the middle |
| Back button | chevron glyph 17 x 22 at x = 8, previous page's title 17 regular in accent, tap target >= 44 x 44; text elided to 12 chars (est.), replaced by the chevron alone if it would collide with the inline title |
| Bar buttons | text 17 regular in accent (Done/primary: 17 semibold), or a glyph 22 pt; 44 x 44 tap target; 8 pt between adjacent buttons |

Large title collapse: while the page's flickable scrolls from `contentY = 0` to `contentY = 52`,
the large title moves up with the content (1:1, no animation) and is clipped by the bar; the inline
title fades in over the last 12 pt of that range (`opacity = clamp((y - 40) / 12, 0, 1)`). Pulling
down past the top stretches the large title: scale = 1 + overscroll / 600 (est.), anchored left,
capped at 1.12. Releasing with a partially collapsed title (0 < y < 52) does not snap; content
stays where the flick decelerates (reference behaviour: no forced snap for list pages).

Back navigation: `NavigationStack` push slides the new page in from the right over 0.5 s
(`standard`), the old page moves left by 30 % and dims by up to 10 % black. Edge swipe from the
left 22 pt follows the finger; commit when released past 50 % of the width or with velocity
> 500 pt/s to the right (est.); cancel otherwise. This exists in the Kit already and is unchanged.

### 2.2 Bars over content: material and scroll edge treatment

Top and bottom bars (navigation bar, tab bar, bottom toolbars, the browser address bar, the weather
toolbar) float above content:

* At rest with content not underneath: the bar has no visible background; only its controls show.
* When content scrolls under a bar: a **scroll edge treatment** appears: the content is blurred
  and faded over a band the height of the bar plus 16 pt (est.), strongest at the screen edge,
  zero at the inner edge. No hairline divider. On the software renderer (tests) the treatment is a
  gradient of the page background colour from 0.92 alpha at the edge to 0 (est.).
* Controls inside bars (back button, bar buttons, the browser address field, tab bar) sit on a
  capsule or rounded "material" plate: translucent fill (`KitTheme.material` light: white 72 %,
  dark: `#1C1C1E` 72 % (est.)) plus background blur radius 24 (est.) with GL; a 0.5 pt inner
  highlight stroke white 30 % (light) / 12 % (dark) (est.). Corner radius is concentric: a
  control inside a plate uses `plate radius - inset`.
* Reduce Transparency (accessibility setting) replaces every material with its opaque solid colour.

Today the Kit draws a solid translucent nav bar with a hairline (see section 7); the target is the
behaviour above. This is a Kit task (section 8, K1).

### 2.3 Inset grouped lists

| Element | Value |
|---|---|
| Page background | `KitTheme.groupedBackground` (light `#F2F2F7`, dark `#000000`) |
| Card | x = 16 to width - 16, fill `KitTheme.secondaryGroupedBackground` (light white, dark `#1C1C1E`), corner radius 20 (est.; today 14) |
| Row minimum height | 44; rows grow with content: vertical padding 11 top and bottom |
| Row with subtitle | title 17 regular + subtitle 15 regular secondary, 2 pt gap; min height 58 (est.) |
| Leading icon tile | 29 x 29, radius 7, glyph 18 pt white, x = 16 inside the card |
| Text start | 16 without icon; 16 + 29 + 12 = 57 with icon |
| Separator | 0.5 pt `KitTheme.separator`, starts at the text start, runs to the card's right edge; none under the last row |
| Trailing value | 17 regular secondary, right aligned, 6 pt left of the chevron (or 16 from the card edge without chevron); elided in the middle |
| Chevron | 7 x 12 glyph, `KitTheme.tertiaryLabel`, 16 from the card's right edge |
| Section header | 13 regular, uppercase, secondary, x = 16 + 16 (aligned with row text when there is no icon), 7 pt above the card |
| Section footer | 13 regular, secondary, x = 32, 7 pt below the card, wraps, may contain one link in accent |
| Gap between cards | 35 when the next section has a header (header included), 24 without (est.) |
| List top inset | 16 below the large title block (est.) |
| List bottom inset | 32 + `KitTheme.safeBottom` + height of any bottom bar |

Row press feedback: the row background turns `KitTheme.fillPressed` (light `#D1D1D6`, dark
`#3A3A3C`) when a touch has rested 80 ms (est.) without moving more than 10 pt (so scrolling does
not flash rows). If the tap pushes a page, the row stays highlighted while the push runs, and the
highlight fades out over 0.25 s when the user returns (it fades with the pop progress during an
interactive back swipe). Rows that toggle state in place (checkmark rows, button rows) unhighlight
0.15 s after release.

Swipe actions on rows (Kit `SwipeActions`): drag left reveals actions at the trailing edge; the row
follows the finger 1:1; actions are 74 pt (est.) wide each; release past half of the revealed
width keeps them open; a long swipe past 60 % of the row width (est.) commits the first action with
`impact()`, the row slides out and the list closes the gap with `snappy`. The action background must
be clipped to the card's rounded shape and must be invisible while the row is closed (see bug B-K1
in section 7).

### 2.4 Row types (used by Settings and the list screens of Files, Browser, Weather)

| Type | Look | Interaction | Haptic |
|---|---|---|---|
| Navigation row | [icon tile] title, [value], chevron | tap pushes a page | none |
| Toggle row | [icon tile] title, [subtitle], switch at trailing edge (16 from edge) | tapping the row anywhere outside the switch does nothing (reference); tapping or dragging the switch flips it; the change applies immediately (no Save) | `selection()` on flip |
| Value row (read-only) | title, value text; no chevron | long press shows a "Copy" menu for the value | none |
| Choice row | title, checkmark (accent, 14 x 12 glyph) at trailing edge when selected | tap selects it and clears siblings immediately; the page does not pop | `selection()` |
| Button row | title in accent colour, leading aligned; destructive variant in `KitTheme.red`; centred when it is the only row of its card | tap runs the action; destructive actions confirm with an action sheet | `impact(light)` on commit; `notification(warning)` before a destructive confirm |
| Info-accessory row | title + trailing info button (circle "i" glyph 22 pt, accent, its own 44 x 44 target) | tapping the row does the primary action (e.g. join a network); tapping the info button pushes the detail page | none |
| Slider row | min glyph, slider, max glyph | drag; value applies live for local preview, persists on release | detent ticks when `stepSize > 0` |
| Text field row | title (fixed width 110 (est.)) + editable field, or full-width field with placeholder | tap focuses; Return commits; clear button when not empty | none |
| Stepper / segmented row | title + control at trailing edge | as the control | `selection()` |
| Inline picker row | title + value in accent; tapping expands an inline wheel or calendar below the row (height 216, `smooth` spring) | tap again collapses | detent ticks |
| Menu row | title + current value + small up/down chevron pair | tap opens a context menu anchored to the value listing the choices with a checkmark | `selection()` on pick |
| Progress row | title + value + full-width bar (6 pt, radius 3) below | read-only | none |
| Header card | large tile (avatar 60 pt or device glyph) + name 20 semibold + one-line subtitle, chevron | tap pushes | none |

Disabled rows: title and value at 35 % opacity (est.), no press feedback, toggles not draggable;
a footer explains why (for example "Wi-Fi hardware not found.").

### 2.5 Search fields

* Field: height 36, radius 10 (capsule when inside a bottom bar: radius 18), fill
  `KitTheme.fillTertiary`, magnifier glyph 17 at x = 8, placeholder 17 secondary, clear button
  (filled circle x, 17) when text is not empty, Cancel text button slides in from the right
  (`snappy`) while focused.
* Placement rules: if the screen has a bottom bar or room for one, search sits at the **bottom**;
  focusing it lifts the field above the keyboard with the keyboard's own animation. Inline search
  at the top of a list is used when it filters only that list (Files folder search, Weather places).
* Results update on every keystroke (debounce 120 ms (est.) only when the query is expensive, such
  as recursive file search).
* When focused with an empty query, show **recent searches** (max 6 (est.)) with a "Clear" button
  in their section header; each can be removed by swiping.
* Matching text in result titles is shown in semibold (rest regular).
* Escape hatches: Cancel clears the text, unfocuses, hides the keyboard and restores the previous
  scroll position; tapping a result keeps the query so Back returns to the same results.

### 2.6 Tab bars

Files uses a tab bar; the Browser library uses one inside its sheet.

* Floating capsule, inset 16 left/right (est.) and `KitTheme.safeBottom` + 4 (est.) from the bottom,
  height 62 (est.), material plate (2.2).
* Items: glyph 24 above label 10 semibold; selected item accent coloured and sits on a lighter inner
  capsule (`KitTheme.fillSecondary`) that slides between items with `snappy` when the selection
  changes; unselected `KitTheme.secondaryLabel`.
* A search tab may sit as a separate circular 62 pt plate at the trailing end (8 pt gap). Tapping it
  expands it into a search field (the other tabs collapse into one circular button showing the
  current tab glyph) with `snappy`; the keyboard rises.
* **The tab bar stays visible when pages are pushed inside a tab** (the reference requires the tab
  bar to remain visible while navigating; only full-screen modal views cover it).
* Optional minimise-on-scroll: scrolling down 40 pt (est.) shrinks the bar to a single circular
  plate holding the current tab glyph; scrolling up 20 pt (est.) expands it again (`snappy`).
* Tapping the selected tab pops that tab's stack to its root; tapping it again at the root scrolls to
  the top.

### 2.7 Accessibility, dark mode, motion (all four apps)

* Every interactive element has an accessible name (`Accessible.name`) and role; glyph-only buttons
  name their action ("Back", "Share", "Show all tabs", "Places").
* Text sizes follow `KitTheme.textScale` (Larger Text) and `boldText`. Rows grow; nothing clips;
  values move under the title when the row would otherwise truncate both (at text scale >= 1.35).
* Light and dark are full designs, not inversions. Accent colour is identical; secondary text and
  fills use the Kit's dark tokens. Screenshots of every main state in both appearances.
* Reduce Motion: springs become near-instant (Kit already does this), parallax, particle and
  zoom transitions become 0.2 s cross-fades, the weather sky stops moving (static frame).
* Reduce Transparency: materials become opaque.
* No information conveyed by colour alone (charts carry labels; destructive rows also say what they
  destroy).

---

## 3. Settings (`apps/settings`)

### 3.1 Hierarchy

The root is a single long inset grouped list. Groups and their rows, top to bottom (Tessera names;
rows marked (new) do not exist yet):

```
[Device header card]                           (new)  name, "Device, owner and sync" -> About
Search (bottom bar, see 3.3)

Airplane Mode  [toggle]                        (new)  orange tile
Wi-Fi                -> current SSID / Off / Not Connected
Bluetooth            -> On / Off
Mobile Data          -> carrier / Off / No SIM
Personal Hotspot     -> Off                    (new, only when a modem with data exists)
Battery              -> 78 %

General              -> (About, Software Update, Storage (new), Date & Time,
                         Language & Region, Keyboard (new), Fonts (P2), VPN (P2),
                         Transfer or Reset (new), Shut Down (new button row))
Accessibility
Control Center       (new)  include / order controls
Display & Brightness
Home Screen & App Library  (rename of "Home Screen")
Search               (new)  what system search shows
Wallpaper

Notifications
Sounds & Haptics
Focus

Passcode             -> On / Off
Privacy & Security   (new)  location, camera, microphone, per-app permissions

Apps                 (new)  -> list of installed apps -> per-app page
```

Group order rationale: connectivity first (most changed), then system look and behaviour, then
attention (notifications, sound, focus), then security, then apps.

Second-level pages are reached only by push. Third-level pages exist below General, Wi-Fi network
details, Bluetooth device details, Notifications per app, Apps per app, Privacy per permission.
Maximum depth 4.

### 3.2 Root page layout

| Element | Value |
|---|---|
| Large title | "Settings" |
| Device header card | first card, height 76 (est.); leading circle 60 pt with the device glyph (original SVG) on `KitTheme.fillSecondary`, x = 16; name 20 semibold (the device name from About), subtitle 13 regular secondary "Device, owner and sync" (est.); chevron |
| Groups | as 3.1, standard navigation rows with 29 pt icon tiles |
| Values | only where a glance helps: Wi-Fi network, Bluetooth on/off, Mobile carrier, Battery %, Passcode on/off, Focus "On" when active |
| Search | bottom bar, see 3.3 |

Icon tiles: one solid tint per row, white glyph, chosen from the Kit accent palette; the same
panel always has the same tint wherever it appears (search results, deep links). Glyphs are
original line drawings (`Glyphs.js`).

The root scrolls; the large title collapses (2.1). When the app is relaunched, it reopens at the root
(reference behaviour on a phone: Settings does not restore deep state after it was terminated; while
it is merely in the background the stack is kept).

### 3.3 Search

* Placement: a **bottom search field** in a floating bar, the only item of that bar: capsule
  height 48 (est.), material plate, x = 16 to width - 16 (est.), 8 pt above `safeBottom` (est.).
  Root page only; pushed pages do not show it. `objectName: "searchField"` (kept).
* Focus: the field rises above the keyboard (follow the window inset / `Qt.inputMethod.keyboardRectangle`
  with the Kit `smooth` spring), the list is replaced by the search view, a "Cancel" text button
  appears at the right of the field.
* Empty query: "Recent" section with the last 6 opened results (est.) and a "Clear" header button;
  below it a "Suggestions" section with 4 fixed common targets (Wi-Fi, Display & Brightness,
  Wallpaper, Battery) (est.).
* Typing: results ranked (existing `Catalog.search` ranking: title prefix, title substring, keyword)
  and grouped: exact panel matches first, then settings inside panels with the panel name as
  subtitle ("Display & Brightness"). Matching characters in titles in semibold. No result:
  centred empty state "No Results for "<query>"" + "Check the spelling or try a new search." (est.)
* Tapping a result: records it in recents, pushes the panel (with General in the back stack where it
  lives below General, as today) and **highlights the target row** inside the panel: the row's
  background pulses `KitTheme.fillPressed` -> normal twice over 1.2 s (est.) after the push settles,
  and the list scrolls so the row is in the upper third. Rows need a stable `objectName` per
  searchable target (`row-<id>`), and `Catalog.searchOnly` entries carry that id.
* Leaving search (Cancel or Back to root) restores the root list's scroll position.

Fallback allowed until the Kit supports bottom fields with keyboard tracking: the existing inline
field below the large title, with the recents, highlighting and grouping behaviour above.

### 3.4 Panels

Panels list rows in display order. Types refer to 2.4. Storage keys are those in
`apps/settings/README.md` unless marked (new); new keys go in `settings.json` under the dotted name
given and are added to `docs/SETTINGS-KEYS.md`.

#### Airplane Mode (root toggle row, new)

* Toggle row with an orange tile and a plane glyph. On: turns off Wi-Fi, Bluetooth and the modem
  radio (ModemManager `SetPowerState(low)`/rfkill; through the services), remembers which radios were
  on (`airplane.restore` (new)). Off: restores them. Wi-Fi and Bluetooth may be turned back on
  individually while Airplane Mode stays on (reference behaviour); Airplane Mode then stays on.
* Values of Wi-Fi/Bluetooth/Mobile rows reflect the new state within 300 ms (est.).
* Needs a shell-side owner for the radio state (the status bar shows the plane): core request; until
  then the Settings service performs it and writes `shell.conf` `airplaneMode` for the status bar.

#### Wi-Fi

```
[Wi-Fi toggle]
(current network row: checkmark, name, lock, signal, info button)   -- only when connected
MY NETWORKS     known networks in range: name, lock, signal, info button
NETWORKS  [spinner in header while scanning]
                other networks in range: name, lock, signal, info button
                "Other..." button row -> hidden network sheet
[card] Ask to Join Networks -> Ask / Notify / Off   (menu row; key wifi.askToJoin (new))
       Auto-Join Hotspot   -> Never / Ask / Automatic (only with a hotspot-capable phone; P2)
footer: one sentence describing Ask to Join
[nav bar trailing] "Edit" -> Known Networks page (list of all saved networks, swipe or minus to forget)
```

* Signal glyph: 3 arcs, filled count = strength bucket (>= 67 %: 3, >= 34 %: 2, else 1); lock glyph
  13 pt before it for secured networks.
* Tapping an open network joins immediately (row shows a spinner instead of the signal glyph, 20 pt
  (est.)). Tapping a secured network presents the password sheet: title "Enter the password for
  "<ssid>"", password field focused, "Cancel" leading, "Join" trailing (disabled until 8 chars for
  WPA/WPA2/WPA3; 5 for WEP), show/hide eye toggle in the field. Wrong password: alert "Incorrect
  password for "<ssid>"" with "OK", field cleared and refocused, `notification(error)`.
* Joined: the network moves to the current-network row at the top with a checkmark (accent),
  `notification(success)`.
* Info button -> **Network page**: large title = SSID; button row "Forget This Network" (accent;
  confirmation alert "Forget Wi-Fi Network "<ssid>"?" with Cancel / Forget (destructive));
  toggle "Auto-Join"; toggle "Low Data Mode" (P2, key per network); "IPV4 ADDRESS" section: Configure
  IP (Automatic) value row, IP Address, Subnet Mask, Router (value rows, long-press copy); "DNS"
  Configure DNS (Automatic); for the current network a "Disconnect" button row. Data from
  NetworkManager (`ActiveConnection`, `Ip4Config`); mock fills fixed values.
* Wi-Fi off: only the toggle card remains plus footer "Turn on Wi-Fi to join a network." (est.).
* Scans every 10 s while the page is visible (est.), and on pull-to-refresh (keep). The NETWORKS
  header shows a 13 pt spinner while a scan runs; rows reorder only when the scan finishes, sorted by
  signal then name; the list never reorders while a finger is down.

#### Bluetooth

```
[Bluetooth toggle]
footer: "This phone is discoverable as "<device name>" while Bluetooth settings are open."
MY DEVICES   paired: name, status value ("Connected" / "Not Connected"), info button
OTHER DEVICES [spinner] nearby unpaired devices: name (+ type glyph 22 pt for known classes)
```

* Tap a paired device: connect/disconnect toggle in place, status value shows "Connecting..." meanwhile.
* Tap an unpaired device: pair; if the agent needs a passkey, show the alert "Pairing request" with
  the 6-digit code in 22 semibold and Cancel / Pair (needs the shell agent; core request exists).
* Info button -> device page: "Disconnect" button row (when connected), "Forget This Device"
  destructive button row with confirmation, device type menu row (P2), battery level value row if
  the device reports one.
* Discoverable: set `Adapter1.Discoverable = true` with `DiscoverableTimeout = 0` while the page is
  visible and false when it is left (fixes the README gap).

#### Mobile Data

Keep the existing structure (data toggle, roaming, SIM PIN, carrier, IMEI). Add: "Data used this
period" value row (P2), per-app list is out of scope.

#### Notifications

```
[card] Show Previews -> Always / When Unlocked / Never   (menu row; key notifications.previews,
                                                          string instead of bool (migration: true -> "always"))
[card] Display As -> Count / Stack / List (P2)
NOTIFICATION STYLE  per app: app icon (the app's real icon, 29 pt, radius 7), name,
                    value "Banners, Sounds" / "Off" / "Banners" ... , chevron
```

Per-app page: large title = app name; "Allow Notifications" toggle; when on: "ALERTS" card with three
check-style tiles in one row (Lock Screen, Notification Center, Banners; each a 90 x 120 (est.) mini
illustration with a circle checkmark below; tap toggles; `selection()`), "Banner Style" menu row
(Temporary / Persistent), "Sounds" toggle, "Badges" toggle, "Show Previews" menu row (Default /
Always / When Unlocked / Never). Turning "Allow" off hides the other cards with `smooth` (height
animates, content fades 0.2 s).

The list of apps comes from `AppCatalog` and must show only installed visible apps (the mock list
must not contain apps Tessera does not ship, see 7.1).

#### Sounds & Haptics

Keep current content. Change: the ringtone row uses a navigation row without an icon tile (sound
rows in this panel have no tiles), and the ringtone page plays a 3 s preview of the tapped tone
(P2: needs assets). "System Haptics" footer stays.

#### Display & Brightness

Keep: appearance cards, Automatic toggle, brightness slider, text size, auto-lock. Order and details:

```
APPEARANCE  [two appearance cards with radio circles] + Automatic toggle + "Options" nav row
            (when Automatic is on: schedule page with "Sunset to Sunrise" / "Custom Schedule"
            choice rows and two inline time pickers for custom) (new)
TEXT        Text Size -> page (nav row), Bold Text toggle (moved here from Accessibility; both
            places show the same key)
BRIGHTNESS  slider (no glyph tiles), "Night Light" nav row (P2, needs a colour-temperature
            backend)
            Auto-Lock -> 30 Seconds / 1-5 Minutes / Never (choice page, existing)
            Raise to Wake toggle (P2, sensor)
```

Appearance cards: each 96 x 196 (est.) miniature phone (original drawing), label below (15
semibold), radio below the label (22 pt circle; selected = filled accent with white checkmark).
Tapping a card switches appearance immediately with a 0.3 s cross-fade of the whole app (the Kit
follows `shell.conf`). `selection()`.

#### General

```
[card] About, Software Update
[card] Storage (new)
[card] Date & Time, Keyboard (new), Language & Region
[card] Transfer or Reset (new)
[card] Shut Down (button row, accent)                      (new)
```

Rows below General have **no icon tiles** (reference: only the root list uses tiles). About,
Software Update, Date & Time and Language & Region exist.

* **About**: value rows Name (navigation row -> rename page with a text field and a clear button;
  writes the hostname/pretty name via `hostnamed` (new) and updates the header card), Software
  Version, Model Name, Model Number, Serial Number, then "Storage capacity / Available", then
  Wi-Fi Address, Bluetooth, Modem Firmware, IMEI, Phone Number (value rows). Long press any value:
  "Copy".
* **Storage (new)**: progress row with a stacked bar (12 pt (est.) tall, radius 4) split
  by category (Apps, Photos, Media, Documents, System, Other), legend dots 8 pt below in two
  columns; "N GB of M GB used" header text 15 semibold; then a list of apps sorted by size (icon,
  name, last-used date subtitle, size value), each pushing an app storage page with "Delete App"
  (destructive) and "Offload" (P2). Computing sizes runs on a worker thread; rows show a spinner
  value until done.
* **Date & Time**: "24-Hour Time" toggle, "Set Automatically" toggle; when automatic is **off** show
  an inline picker row "Date & Time" with the value in accent; tapping expands a calendar (month
  grid) and a time wheel (P1); "Time Zone" navigation row -> searchable list of zones (city names),
  disabled while automatic. Writing time/zone goes through `timedated` (`SetTime`, `SetTimezone`,
  `SetNTP`).
* **Keyboard (new)**: toggles Auto-Capitalisation, Auto-Correction, Check Spelling, Smart
  Punctuation, Character Preview, "." Shortcut; navigation rows Keyboards (list of layouts) and
  Text Replacement (P2). Keys `keyboard.*` consumed by the keyboard module (core request).
* **Transfer or Reset (new)**: button rows "Reset All Settings" (keeps data), "Erase All Content and
  Settings" (destructive, passcode required, two confirmations). P2 for erase.
* **Shut Down**: shows the shell's power-off confirmation (calls logind `PowerOff` through the shell;
  core request).

#### Accessibility

Keep. Add grouping headers: VISION (Display & Text Size page: Bold Text, Larger Text, Increase
Contrast (new), Reduce Transparency), MOTION (Reduce Motion, Auto-Play Animated Images (P2)),
PHYSICAL AND MOTOR (Vibration). Larger Text becomes a page with a slider of 7 detents plus 5
"accessibility sizes" behind a toggle (P2).

#### Passcode

Keep the existing flow (it works and is tested). Visual alignment with the shell's lock keypad
stays as is.

#### Privacy & Security (new)

```
Location Services -> On/Off  (page: master toggle + per-app rows: Never / Ask Next Time / While Using / Always)
Camera, Microphone, Contacts, Calendars, Photos, Files and Folders -> per-app lists with toggles
footer: one sentence per permission class
```

Backed by a permission store shared with the shell (key `privacy.<permission>.<appId>`); the shell
enforces it (core request). Until enforcement exists the page is hidden behind a feature flag so it
never shows switches that do nothing.

#### Apps (new)

* Root row "Apps" (grey tile, grid glyph) pushes an alphabetical list of installed apps with their
  real icons and an index-free list with a search field at the top (inline).
* Per-app page: "ALLOW <APP> TO ACCESS": Notifications (navigation, value), permissions that app
  declared (toggles), "Default App" rows for the browser ("Default Browser App" -> choice list) and
  for files (P2). The Browser and Weather pages hold their in-app settings (sections 5.11, 6.9):
  Settings reads/writes the same keys the apps read (`browser.*`, `weather.*` in each app's own
  storage via a small shared JSON in `$XDG_CONFIG_HOME/tessera/apps/<appId>.json` (new); apps
  watch the file).

#### Control Center (new, P2)

Two lists: INCLUDED CONTROLS (minus button + name + drag handle; drag reorders, `selection()` on
each slot passed) and MORE CONTROLS (plus button + name). Writes `controlcenter.controls` (array of
ids) which the Control Center module reads (core request).

### 3.5 Behaviour details and edge cases

* **Values are live.** Every value on a row is bound to its source and changes while visible (Wi-Fi
  joins, battery level, Focus toggled from Control Center). No refresh button anywhere.
* **Toggle latency.** A toggle flips visually at once. If the backend fails within 3 s (est.) the
  toggle springs back and a footer-style error line appears under the card for 4 s ("Couldn't turn
  on Bluetooth.") with `notification(error)`.
* **Disabled hardware.** Missing service: rows show no value, the page shows the toggle disabled
  plus a footer (existing behaviour, keep).
* **Deep links** (`tessera-settings://<panel>`) keep working for every new panel id: `airplane`,
  `hotspot`, `storage` (now its own page, alias moves from About), `keyboard`, `privacy`
  (now Privacy & Security; the current alias to passcode moves to `passcode`), `apps`,
  `apps/<desktop id>`, `controlcenter`.
* **Back stack on deep link**: page's natural parents are pushed below it (General for its
  children, Apps for app pages, Wi-Fi for network pages) so Back always leads to the natural
  parent.
* **Rotation / resize**: none on phone; the window size can change with the keyboard; lists keep
  the focused field visible.

### 3.6 Accessibility (Settings)

Toggle rows expose `Accessible.checkable` with the title as name and "On"/"Off" state; navigation
rows include the value in the description ("Wi-Fi, Fernweh 5G, button"). Icon tiles are decorative
(hidden from accessibility).

---

## 4. Files (`apps/files`)

### 4.1 Structure

```
Tab bar (floating, 2.6):  Recents | Shared (P2) | Browse   + search tab (trailing circle)
Recents tab:  NavigationStack -> RecentsPage -> (preview / folder)
Browse tab:   NavigationStack -> BrowsePage -> FolderPage -> FolderPage ... -> PreviewPage
Search tab:   SearchPage (global search over all locations)
```

The tab bar **remains visible** in pushed folders (change from today, where it slides away). It
hides only under the full-screen preview (4.8) and in selection mode, where the selection toolbar
replaces it (4.6). Each tab keeps its own stack; switching tabs never resets a stack; tapping the
current tab pops to its root (2.6).

App launch restores the last tab and, within 5 minutes (est.) of the last use, the last folder path
in Browse (`state.json`: `lastTab`, `lastPath`, `lastUsed`).

### 4.2 Browse root

Large title "Browse"; trailing nav button "more" (three dots in a circle glyph) with a menu:
"Edit" (reorder/hide Locations and Favorites), "Connect to Server" (P2), "New Folder" (disabled at
root). Inline search field below the title is removed here (search lives in the search tab).

Sections (inset grouped):

| Section | Rows |
|---|---|
| LOCATIONS | On This Phone (home folder), each removable volume (name, capacity subtitle, eject button as trailing info-style accessory), Trash ("Recently Deleted"), network servers when connected (P2) |
| FAVORITES | folders/files the user marked; long press to remove; drag handle in Edit mode to reorder |
| SHARED | network shares (P2) |
| TAGS | 7 colour tags (Red, Orange, Yellow, Green, Blue, Purple, Grey) each a coloured 12 pt dot + name, plus user tags; each opens a virtual folder of tagged items (P1: stored as `user.xdg.tags` extended attributes when supported, else in `state.json`) |

Section headers are tappable: tapping collapses/expands the section (chevron at the right of the
header rotates 90 degrees, `snappy`; collapsed state persisted per section). Rows: 29 pt tiles with
original glyphs, as today.

Edit mode: rows gain a leading minus (Favorites: remove) or a visibility toggle (Locations: hide
Trash or volumes from the list), trailing drag handles; "Done" ends it.

### 4.3 Folder page

Header: large title = folder name (display name, without path); back button = parent name; trailing
"more" button. A search field below the title searches this folder recursively (existing behaviour,
keep). Under the search field a **scope bar** while searching: "This Folder" / "All Locations"
(segmented, 32 tall (est.)).

Two view modes, chosen in the more menu and remembered per folder (`state.json` `views[path]`, with a
global default):

**Icons (default for new folders)**

| Element | Value |
|---|---|
| Columns | 3 at 393 pt width |
| Cell | width = (393 - 2 x 16 - 2 x 12) / 3 = 112.3 (est. gutters 12); height 160 (est.) |
| Thumbnail | 96 x 96 area (est.), the file thumbnail aspect-fit with radius 6 and a 0.5 pt border `separator`; folders use the folder glyph 96 x 76 in accent tint; generic files a document glyph with the extension label (11 semibold, uppercase) |
| Name | 13 regular, 2 lines max, centred, middle-truncated (keeps the extension visible when extensions are shown) |
| Subtitle | 12 regular secondary: date (folders: item count) |
| Row gap | 20 (est.) |

**List**

| Element | Value |
|---|---|
| Rows | plain list (not inset cards) with 0.5 pt separators from x = 68, row height 60 (est.) |
| Leading | thumbnail 40 x 40 (est.) at x = 16, radius 6 |
| Title | 17 regular, 1 line, middle truncation |
| Subtitle | 13 secondary: "date - size" for files, "N items" for folders |
| Trailing | chevron for folders only |

**Footer** (both modes): centred 13 secondary text below the last item: "N items, X GB available"
(available space of the volume holding the folder), 24 pt (est.) under the content.

**More menu** (anchored to the nav button, Kit context menu style), in this order:
1. Select
2. New Folder
3. separator; view choice: Icons / List (checkmark on the current)
4. separator; sort: Name / Kind / Date / Size / Tags (checkmark + small up/down arrow on the current
   key; choosing the current key again flips the direction)
5. Use Groups (toggle row in the menu, groups by the sort key: "Today/Yesterday/Previous 7 Days/..."
   for date, kinds for kind) (P2)
6. View Options: "Show All Extensions" toggle (default off: names display without the extension
   except for unknown types; global `state.json` key), "Show Hidden Files" toggle (existing)

**Pull down** at the top of a folder reveals the search field when it is scrolled away (search
field scrolls with content; pulling at the top past 30 pt (est.) keeps it visible).

**Empty folder**: centred empty state "Folder is empty" (title 22 semibold, est.) with the
folder glyph 64 pt; menu still works.

**Loading**: folders with more than 1000 entries list progressively (model fills in batches of 200
(est.) on a worker thread); a 20 pt spinner shows in place of the footer until complete.

### 4.4 Item interactions

| Gesture | Result |
|---|---|
| Tap folder | push FolderPage |
| Tap file | open preview (4.8) for previewable kinds; otherwise hand to `xdg-open` and show the toast "Opening in <app name>" (est.) for 2 s |
| Tap zip archive | **expand**: extract next to the archive into a folder named like the archive (unique name), show a 20 pt progress ring on the cell while it runs, then select the new folder briefly (accent outline 1.2 s) |
| Long press (500 ms) | context menu with a **lifted preview** of the item above the menu (thumbnail at 1.6x, or text excerpt card for text files 240 x 160 (est.)); background blurs; `impact(medium)` when it lifts |
| Swipe left on a list row | trailing actions: Delete (red), More (grey: opens the context menu) |
| Double tap name in Get Info | rename |

Context menu content (top to bottom, groups separated):

1. Open (folders: "Open"), Preview (files previewable)
2. Rename, Duplicate, Compress (files and folders -> `<name>.zip`; multiple -> `Archive.zip`)
3. Copy, Move (destination picker), Share (P2: share sheet; for now "Open With...")
4. Tags (submenu with the colour tags; checkmarks), Add to Favorites / Remove from Favorites
5. Get Info
6. Delete (destructive)

Rename: inline when possible: the name label turns into a text field in place with the base name
selected (extension not selected), Return commits, tapping outside commits, Escape/Cancel reverts.
Clash: the field shakes (3 oscillations, 0.3 s) and a small red caption "A file with this name
already exists." appears under it; `notification(error)`. Invalid characters (`/`, NUL): same with
"Names can't contain "/"."

New Folder: creates "untitled folder" (unique suffix " 2", " 3" ...) immediately and opens inline
rename on it (reference behaviour), instead of a name sheet first.

Delete: moves to Trash without confirmation for single items in normal folders, showing an "Undo"
toast for 4 s (est.) (undo restores the item); multiple items or items on a volume without trash ask
via action sheet ("Delete N Items" destructive / Cancel). Inside Trash, delete is permanent and always
confirms.

### 4.5 Recents tab

* Large title "Recents"; trailing "more" menu: Icons / List, sort Date (default) / Name / Kind / Size,
  "Clear Recents" (confirm action sheet).
* Default view: **Icons** grid as in 4.3, newest first, grouped by "Today", "Yesterday", "Previous 7
  Days", "Previous 30 Days", month names (section headers 20 semibold (est.), left aligned at 16,
  not uppercase).
* Content: files opened through the app **and** files modified in the user's standard folders in the
  last 30 days (Documents, Downloads, Pictures, Music, Videos, Desktop if present), deduplicated,
  max 200 (est.), by mtime / open time. Folders never appear in Recents.
* Long press: the 4.4 menu plus "Show in Enclosing Folder" and "Remove from Recents".
* Empty: empty state "No Recent Files" + "Files you open or create recently will appear here." (est.)

### 4.6 Selection mode

* Entered from the more menu "Select", from a context menu "Select", or by a two-finger tap (P2).
* Nav bar: leading "Select All" / "Deselect All", centred title "N Items Selected" (or "Select
  Items" when none), trailing "Done".
* Cells show a 22 pt circle at their bottom-right (icons) or leading edge (list; rows shift right by
  36 with `snappy`); selected = filled accent with white checkmark; tap toggles; `selection()`.
* **Drag-to-select**: in list mode, a vertical pan that starts on the circles' column selects/deselects
  every row it passes (state of the first row decides); auto-scrolls when near the top/bottom 60 pt
  (est.).
* The tab bar is replaced by a bottom toolbar (material, 50 + safeBottom): Share (P2), Duplicate,
  Move, Delete (red when enabled), More (menu: Copy, Compress, Tags). Disabled when nothing is
  selected.

### 4.7 Search tab

* Tapping the search tab focuses a field at the bottom (2.6) with placeholder "Search"; scope is
  every location.
* Empty query: "Recent Searches" (max 6) and "Suggested" kind chips (Documents, Images, PDFs,
  Audio, Videos, Archives) that insert a **token** into the field (rounded 6 pt chip inside the
  field, deletable with backspace).
* Results: list rows (4.3 list style) with the enclosing folder as subtitle ("Documents > Projects"),
  sorted by relevance (name prefix > substring > path), max 400 (existing cap); results stream in as
  found; a spinner in the section header until the walk finishes.

### 4.8 Preview

Full-screen viewer for images, text/markdown/source, PDF (when QtPdf is available), audio and video
(P2: through QtMultimedia, inline play/scrub bar).

* Opening: the thumbnail **zooms** from its cell into the full-screen position (`smooth`, 0.45 s
  (est.)), background fades from transparent to the page colour.
* Chrome: top bar (Done/back at left, file name 17 semibold centred with the file kind + size as a
  13 secondary subtitle, trailing "more" menu: Rename, Get Info, Open With..., Delete), bottom
  toolbar: Share/Open With (left), Info (centre), Delete (right) (est.).
* Tap on the content toggles chrome: bars fade out over 0.2 s and the background turns black for
  images/PDF (text keeps its page colour); tap again shows them.
* Horizontal swipe pages to the previous/next previewable file **of the same folder in the current
  sort order** (images first-class; text too). Follows the finger, commit at 50 % width or > 500 pt/s,
  `snappy`; rubber-band at the ends (factor 0.5 (est.)).
* Vertical swipe down on the content (when the image is not zoomed / text is at its top) shrinks the
  preview with the finger (scale down to 0.6 at 300 pt (est.), background alpha follows); release
  past 120 pt or > 800 pt/s down dismisses back into the cell; otherwise springs back (`snappy`).
* Images: pinch zoom 1x..5x (est.), double tap toggles 1x / 2.5x around the tap point (existing),
  pan when zoomed, rubber-band edges.
* Text: monospace off for prose (17 regular, line height 1.4), monospace on for source files (13 pt,
  no wrap with horizontal scroll); first 200 kB (existing) with a footer line "Preview shows the first
  200 KB." when truncated.
* PDF: vertical page scroll with page gaps 8, page number capsule "3 of 12" fading in while
  scrolling (bottom centre, 1 s after the last scroll it fades out).

### 4.9 Trash

* Shown as "Recently Deleted" with footer "Items are deleted permanently after 30 days." when the
  freedesktop trash has `DeletionDate` info; otherwise "Items stay until you delete them."
* Rows show "N days" remaining as subtitle (from `DeletionDate` + 30 days).
* Item actions: "Recover" (restore to the original path from the `.trashinfo`; if the folder no
  longer exists, recreate it; on name clash use a unique name) and "Delete Now" (confirm).
* Toolbar in selection mode: "Recover" / "Delete"; nav bar more menu: "Recover All", "Delete All"
  (confirm "Delete All Items? This can't be undone." (est.)).
* Purging items older than 30 days happens at app launch (worker thread), only for items Tessera can
  parse the date for.

### 4.10 Move / copy destination picker

Keep the sheet (large detent). Add: a "New Folder" button in the sheet's bottom toolbar (creates
"untitled folder" in the current picker folder and opens inline rename), the current folder shown
as the large title, and a breadcrumb-less back stack inside the sheet. The confirm button reads
"Move" / "Copy" and is disabled while the target is the source folder or inside a moved folder
(existing rule). Progress: operations over 0.5 s show a toast with a progress bar and "Cancel".

### 4.11 Edge cases

* Name clashes on copy/move: unique name "name 2.ext" (reference style; Tessera today uses
  `name (1).ext` in the browser downloads: the Files app uses the space-number form).
* Permissions: unreadable folders show the empty state "You don't have permission to view this
  folder." No crash, no infinite spinner.
* External change: the watcher updates the model; a deleted current folder pops back to the nearest
  existing ancestor with a toast "Folder no longer exists".
* Removable media removed while browsing it: pop to Browse root, toast "<name> was disconnected".
* Long names: middle truncation everywhere; full name in Get Info.
* Locale: sorting uses `QCollator` with numeric mode **and** an explicit locale fallback of
  `en_US` when the process locale is `C` (the packaged app runs with C.UTF-8 on the phone today;
  see the APKBUILD note), so "a2" sorts before "a10".

### 4.12 Accessibility

Cells: name, kind and date in the accessible description; selection state announced; preview
images expose the file name; toolbar glyph buttons named.

---

## 5. Browser (`apps/browser`)

### 5.1 Layouts

Three bar layouts, chosen in the browser settings (5.11), default **Compact**:

**Compact (default)** - one floating row at the bottom:

| Element | Value |
|---|---|
| Row | y = window height - safeBottom - 8 - 48 (est.); x margins 12 (est.) |
| Back button | circular material plate 48 x 48 (est.), chevron glyph 20 pt; long press shows the back list (menu of up to 10 previous entries, newest first, each title + host) |
| Address field | material capsule, height 48 (est.), fills the space between the two buttons with 8 pt gaps; content: leading page-format button (reader glyph when reader is available, else a "page" glyph), centred host text 15 semibold (est.) with a 11 pt lock glyph for HTTPS, trailing reload/stop button (glyph 17) |
| More button | circular plate 48 x 48 (est.), three-dots glyph; opens the page menu (5.9) which also contains Forward, Tabs, New Tab, Bookmarks, History, Share |
| Progress | 2.5 pt accent line along the bottom inner edge of the address capsule, clipped to it |

**Bottom (two rows)** - what Tessera has today: address capsule (44) above a toolbar row
(44: Back, Forward, Share, Bookmarks/Library, Tabs). Keep as an option; restyle as floating
material (2.2) instead of an opaque strip.

**Top** - address capsule at the top under the status bar, toolbar at the bottom (Back, Forward,
Share, Library, Tabs). Minimising hides the toolbar and shrinks the top field to host text.

All layouts share the behaviours below; the code keeps one `AddressBar` with a `layout` property.
`objectName`s: `addressBar`, `addressPill` (the capsule), `backButton`, `moreButton` (new),
`forwardButton`, `tabsButton`, `reloadIcon`, `readerButtonIcon`.

### 5.2 Address field states

| State | Look | Enter / leave |
|---|---|---|
| Idle | host only ("orchard.example"), no scheme, no "www.", lock glyph for HTTPS, "Not Secure" in red 13 semibold (est.) prefix for plain HTTP on pages with a form | - |
| Loading | as idle + progress line; reload glyph becomes stop (x) | - |
| Editing | capsule moves up above the keyboard and widens to the full width - 2 x 12; full URL selected; clear button at the right; "Cancel" text button appears to the right of the capsule (the capsule shrinks to make room, `snappy`); page dims 30 % (est.) behind the suggestions | tap capsule / Cancel, Return, picking a suggestion |
| Minimised | host only, 12 semibold (est.), no capsule fill, centred above the home indicator; bar height 28 (est.) + safeBottom | 5.3 |
| Start page | placeholder "Search or enter website" (secondary) centred | - |
| Private | the capsule and buttons use the dark material regardless of appearance; host text white | - |

Editing details:

* Suggestions panel replaces the page area above the field (not at the top of the screen as today):
  rows grow upward from the field so the best match is nearest the thumb (est. reference-like).
  Sections, nearest to the field first: **Top Hit** (best bookmark/history match, with favicon
  plate), **Search suggestions** (the typed text as "Search for "<text>"" plus up to 4 engine
  suggestions when online and enabled, P2), **Bookmarks and History** (up to 4), **On This Page**
  ("Find "<text>"" row starting find-in-page, P1).
* Empty field: Favorites grid (4 columns of 60 pt plates with 12 pt labels) and "Recently Closed"
  (P2).
* Typing autocompletes the host inline: the completion part is selected (highlighted) after the
  caret so Return accepts it and Backspace removes it (P1).
* Return: resolves with `UrlUtil.resolve` (existing): URL-like text loads, otherwise search.

### 5.3 Minimise on scroll

Let `c` in [0, 1] be the collapse amount (0 = full bar, 1 = minimised). Existing implementation keeps
a raw value driven by scroll deltas; refine to:

1. **Scrolling down** (content moving up): `c += dy / 56` (1:1 over 56 pt (est.; current value))
   while `scrollY > 0`. Bar parts interpolate with `c`: capsule fill alpha `1 - c`, buttons fade
   and scale to 0.8 by `c = 0.6`, height from full to 28, host text 15 -> 12.
2. **Scrolling up**: the bar does **not** expand 1:1. It expands (animated with `snappy` to `c = 0`)
   once the accumulated upward movement since the last downward movement exceeds 24 pt (est.), or
   immediately when the page reaches its top (`scrollY <= 0`), or when the page reaches its bottom
   (within 2 pt of `contentHeight - viewportHeight`) (reference: the full bar comes back at the end
   of a page).
3. **Finger lifted with 0 < c < 1**: settle to 1 if the last velocity was downward faster than
   300 pt/s (est.) or `c >= 0.5`, else to 0; `snappy` with the release velocity mapped to `c`
   units.
4. **Tap** on the minimised strip: expand (`snappy`), `selection()`.
5. Editing, tab switching, loading a new URL, a page shorter than the viewport + 56 pt, and
   pages at `scrollY <= 0` force `c = 0`.
6. The web content area **never resizes** with the bar (no relayout while scrolling): its bottom is
   fixed at the minimised bar's top; the expanded bar overlays the page bottom with its material.
   Pages get the expanded bar's height as bottom padding only when scrolled to the end (rule 2
   brings the bar back there, so the last content must stay readable: add the expanded-bar height
   as overscroll room at the bottom of every page: QtWebEngine `scrollPosition` max + bar delta,
   implemented as a spacer in the mock engine and by `runJavaScript` setting
   `document.documentElement.style.paddingBottom` only when the page is shorter than 1 viewport
   (P2) - otherwise rely on rule 2).

### 5.4 Switching tabs by swiping the bar

* Horizontal drag starting on the address capsule (`|dx| > |dy|` after 10 pt) moves the capsule
  **and the page** with the finger; the neighbour's capsule and a snapshot of its page slide in from
  the side with a 12 pt gap (est.).
* Commit when released past 40 % of the width or with |v| > 500 pt/s (est.) in the drag direction;
  `snappy` with the release velocity; `impact(light)` on commit.
* Past the last tab: the incoming content is a blank start page labelled "New Tab"; committing
  creates a tab (existing behaviour, keep). Before the first tab: rubber-band with factor 0.3
  (est.), no commit.
* Swipe **up** on the bar (vertical drag > 60 pt or velocity > 600 pt/s up (est.)) opens the tab
  overview with the page shrinking into its card while the finger moves (interactive: scale follows
  `1 - drag/600` down to 0.5 (est.); release commits or cancels by the same threshold).

### 5.5 Tab overview

| Element | Value |
|---|---|
| Background | `KitTheme.groupedBackground` (private: `#000000` with dark chrome) |
| Grid | 2 columns, margin 16, column gap 16, row gap 20 (est.); card width (393 - 48) / 2 = 172.5 |
| Card | thumbnail with the window's aspect ratio (172.5 x 300 (est.)), radius 16 (est.), title strip **below** the thumbnail: favicon 16 + title 13 semibold, 1 line, 8 pt top gap (est.) |
| Close button | 24 pt circle, top-right inside the thumbnail with 8 pt inset, glyph x 10 pt, material fill; 44 x 44 target |
| Current tab | 3 pt accent outline around the thumbnail (existing) |
| Bottom bar | floating material: "+" (new tab, left), centre button "N Tabs" + small down chevron (menu: Private (with count), separator, tab groups (P2), "New Empty Tab Group" (P2)), "Done" (right, semibold) |
| Empty private group | centred: private glyph 48 pt, "Private Browsing" 22 semibold, one sentence explaining that history and cookies are not kept |

Behaviour:

* **Open**: the current page scales and moves into its card's frame (`smooth`, 0.45 s (est.)), other
  cards fade/scale in from 0.92 (est.); the grid scrolls so the current card is visible.
* **Select a card**: the reverse zoom from that card into full screen; the address bar appears with
  it.
* **Close**: tap x or swipe the card left (follows finger horizontally only; release past 40 % of
  card width or > 600 pt/s (est.)): the card slides out and fades, remaining cards reflow into place
  with `snappy`; `impact(light)`. Short swipes spring back.
* **Long press a card**: context menu with a lifted card: Copy Link, Close Other Tabs, Arrange Tabs
  By > Title / Website, Close Tab (destructive).
* **Long press "Done" or the tabs button in the page**: menu "Close All N Tabs" (destructive,
  confirms), "New Tab", "New Private Tab".
* Closing the last tab leaves one new start-page tab (existing, keep).
* Thumbnails: captured with `grabToImage` (GL) when leaving a tab and when the overview opens
  (existing). Software renderer: an initial-letter plate (existing, keep).
* Tab order is the creation order; new tabs from links open next to their opener (`index + 1`) and
  are selected; new tabs from "+" go to the end.
* Tabs persist across restarts (new): `browser.json` gains `tabs: [{url, title, private:false}]`
  (private tabs are never persisted) and `currentTab`; restored lazily (a tab loads when first shown).

### 5.6 Start page

Sections in a scroll view (background `groupedBackground`), each with a 22 bold title (existing):
Favorites (grid of 4, existing), Frequently Visited (top 8 hosts by visit count in the last 30 days,
same plate style) (new), Reading List (unread, existing), Recently Closed Tabs (up to 5 rows) (new,
P2). A "Edit" text button at the end lets people show/hide sections (P2). Private tabs show the
private notice instead.

Favicon plates: 60 x 60 (est.), radius 14, the site's touch icon when available (WebEngine
`icon` property), otherwise the existing initial-on-colour plate.

### 5.7 Reader

**Detection** (after each finished load, never for the start page):

* Run an extraction script in the page (`WebEngineView.runJavaScript`, isolated world). Candidate =
  the element with the highest score where score sums the text length of direct `<p>` children
  longer than 80 characters, plus bonuses for `<article>`, `main`, `[role=main]`, and penalties
  for elements whose class/id contains nav, footer, comment, sidebar, share, promo. A page is
  readable when the best candidate has >= 3 such paragraphs and >= 600 characters (est.).
* Result: `{title, byline, siteName, published, lead image src, html}` where `html` is rebuilt from
  an allow-list of elements (`p h2 h3 h4 blockquote ul ol li pre code figure img figcaption a em
  strong b i br hr table thead tbody tr th td`) with only `href`, `src`, `alt` attributes kept and
  relative URLs resolved. No scripts, styles or iframes. The script is original Tessera code (or a
  permissively licensed extractor vendored with its licence file; record the choice in the README).
* Mock engine: `MockSite.js` pages declare their article parts; detection reads those.

**Availability indicator**: when a page is readable, the leading button of the address capsule shows
the reader glyph (lines of text on a page) and, for 2 s (est.), the host text is replaced by "Reader
Available" (13 semibold) with a cross-fade (0.25 s) before the host returns. Not readable: the
leading button shows the plain page glyph and opens the page menu's format section instead.
`objectName: "readerButtonIcon"` (exists).

**Presentation**: tapping the reader glyph swaps the tab's content to the reader view:

* Transition: the page fades down 20 pt while the reader slides up 20 pt and fades in (0.3 s,
  `smooth`) (est.). Reduce Motion: cross-fade.
* Layout: max text column 600 pt centred, side margins 24; title 28 bold (line height 1.2), byline
  15 secondary ("By <author> - <site> - <n> min read"), 24 gap; body 19 regular (default), line height
  1.55, paragraph spacing 0.8 em, links accent underlined, images full column width with radius 8 and
  captions 13 secondary, block quotes with a 3 pt left rule.
* The address bar remains (minimises on scroll as usual); its leading button shows the filled reader
  glyph; tapping it exits reader (reverse transition).
* **Reader appearance** (page menu "Aa" section while in reader): text size buttons A- / A+ (12
  steps: 14, 15, 16, 17, 19, 21, 23, 26, 29, 33, 37, 42 pt (est.)), font choice (Inter, a serif:
  Noto Serif or Source Serif if installed, fall back to the system serif), theme circles: Light
  (white bg, `#1C1C1E` text), Sepia (`#F8F1E3` bg, `#4F321C` text), Grey (`#4A4A4D` bg, `#E5E5EA`
  text), Dark (`#000000` bg, `#B8B8BD` text) (est. colours; define as local tokens). Choices persist
  (`browser.reader.{size,font,theme}`).
* Per-site "Use Reader Automatically" toggle in the same section (P2): opens reader directly after
  load for that host.
* Rendering (WebEngine path): load a generated local HTML document (template + theme CSS +
  extracted `html`) into the same view with `loadHtml(html, baseUrl = page url)`; links navigate
  normally (exit reader). Back from reader restores the original page without reloading (keep the
  original page's history entry; implement reader as an overlay WebEngineView per tab, created on
  demand, destroyed on exit).
* Reading List: "Add to Reading List" stores the extracted article (title, excerpt, html) so items
  open offline in reader (P2).

### 5.8 History, bookmarks, reading list (Library sheet)

Library sheet (large detent) with a segmented control at the top (Bookmarks / Reading List /
History) instead of a tab bar inside the sheet (est.; keeps the sheet's bottom free); Downloads moves
to the page menu and a "Downloads" row at the end of Bookmarks.

**History**

* Sections by day: "Today", "Yesterday", weekday names for the last 7 days, then dates
  ("Tuesday 3 March") (existing grouping, keep wording).
* Row: favicon plate 28, title 17 (1 line), host 13 secondary; trailing time 13 secondary (est.).
* Search field at the top filters title and URL (existing).
* "Clear" (bottom-left text button) -> action sheet: "Last Hour", "Today", "Today and Yesterday",
  "All History" (destructive) + Cancel; also clears matching cookies/cache in WebEngine for "All"
  (P1: `profile.clearHttpCache()`, cookie store `deleteAllCookies()` for All); `notification(success)`.
* Swipe a row left: Delete. Long press: Open in New Tab, Open in Private Tab (not added to history),
  Copy Link, Delete.
* Recording rules: one entry per (URL without fragment) per day, updated title and time on revisit
  (existing de-duplication); never for private tabs (existing); capped at 500 (existing) -> raise to
  5000 with day-based pruning after 90 days (est.).

**Bookmarks**: list with folder support (P2): "Favorites" folder shown first (drives the start page
grid); Edit mode with drag handles and delete; long press: Edit (name/URL/folder sheet), Copy, Open in
New Tab, Delete.

**Reading List**: rows with a 60 x 60 lead image (or plate), title 2 lines, excerpt 2 lines 13
secondary; Unread/All filter at the bottom (`segmented`, P2); swipe: Mark as Read/Unread, Delete.

### 5.9 Page menu

Opened by the More button (Compact) or Share (Bottom/Top layouts). A Kit sheet with a horizontal
row of large action plates at the top (Copy Link, Add Bookmark, Add to Reading List, Share/Send) and
a list below: Find on Page, Text Size (row with A- 100 % A+, steps 50-300 %, persisted per host),
Show Reader (when available) / Reader appearance, Request Desktop Website (toggle per host: swaps
the user agent and reloads), Downloads, Print to PDF (P2), Website Settings (per-host: camera,
microphone, location permissions, pop-ups) (P2). In Compact layout the menu also lists Forward, New
Tab, New Private Tab, Show All Tabs, Bookmarks, History.

**Find on Page**: a find bar replaces the address bar (field + "N of M" + up/down chevrons + Done);
uses `WebEngineView.findText`; matches highlighted by the engine.

### 5.10 Web engine integration (device behaviour, P0)

The phone build uses `WebPane.qml` (QtWebEngine). Required for pages to work on a 393 pt wide phone:

* **Mobile layout**: before `QtWebEngineQuick::initialize()`, append to `QTWEBENGINE_CHROMIUM_FLAGS`
  (without overriding user-set values): `--enable-viewport --enable-features=OverlayScrollbar
  --touch-events=enabled --enable-pinch` (est. flag set; verify on device). Without
  `--enable-viewport`, `<meta name=viewport>` is ignored and sites render a 980 px desktop layout.
* **User agent**: set `profile.httpUserAgent` to the engine's default UA with the platform token
  replaced by a mobile Linux token and "Mobile" appended (est.), so sites serve phone layouts.
  "Request Desktop Website" switches to the unmodified desktop UA per host.
* **Zoom**: `zoomFactor` from the per-host text size setting; pinch zoom via the engine.
* **Permissions**: route `WebEngineView` permission requests (Qt >= 6.8: `permissionRequested` with
  `WebEnginePermission`; older: `featurePermissionRequested`) to an alert "<host> would like to use
  your location / camera / microphone" with Don't Allow / Allow; remember per host (P1).
* **Certificates**: on a certificate error show an interstitial page ("This connection is not
  private" (est.), host, Go Back button, "Show Details" with a "Visit this website" link that
  accepts once) instead of silently rejecting.
* **New windows**: `target=_blank` and `window.open` from a user gesture open a new tab next to the
  current one (existing), with the new-tab slide-in animation.
* **Downloads**: progress shown as a ring around a downloads button that appears in the bar for the
  duration (P1), finished downloads in Library > Downloads and in Files > Downloads.
* **URL handling**: the app's `.desktop` declares `MimeType=x-scheme-handler/http;x-scheme-handler/https;text/html;`
  and `Exec=... %u`; a second launch with a URL forwards it to the running instance over the session
  bus (same pattern as Settings `DeepLink`) and opens it in a new tab.
* **Scroll signal**: `scrollPosition` drives 5.3; verify it updates during touch flings on device
  (QtWebEngine updates it per frame on GL); if it lags, throttle-free fallback: poll at 60 Hz while a
  touch is active.
* **Theme colour**: read `<meta name="theme-color">` (and the page background at the top edge as a
  fallback) after load; tint the status-bar area behind the page's top (the part of the window under
  the shell status bar) with it (P2).

### 5.11 Browser settings

In the app's page menu ("Browser Settings" at the end) and mirrored in Settings > Apps > Browser:
Search Engine (choice list: DuckDuckGo, Startpage, Wikipedia-only, custom URL with `%s`) (names of
search providers are allowed), Tabs layout (Compact / Bottom / Top with three miniature drawings),
Open Links (In New Tab / In Background), Block Pop-ups toggle, Clear History and Website Data button
row (destructive), Reader defaults. Keys `browser.*`.

### 5.12 Edge cases

* Offline: an error page in the content area: glyph 48, "You're offline" 22 semibold, one sentence,
  "Try Again" button; auto-reloads when the network returns (watch `QNetworkInformation`).
* Unknown scheme (`tel:`, `mailto:`, `tessera-settings:`): hand to `xdg-open`/the shell, toast
  "Opening <app>".
* Very long titles/hosts: middle truncation in the capsule (`orch...example`).
* Memory: at most 3 tabs keep live engines (est.); older background tabs are discarded to their URL
  + snapshot and reload when selected (spinner over the snapshot).
* Private tabs are never thumbnailed to disk and never restored after restart.

### 5.13 Accessibility

Capsule: name "Address", value = full URL, hint "Double tap to edit". Minimised bar exposes "Show
toolbar". Reader respects text scale (base size x `KitTheme.textScale`).

---

## 6. Weather (`apps/weather`)

### 6.1 Structure

```
HomeView: horizontal pager of LocationView pages (one per saved place, current location first when
          enabled) + floating bottom toolbar (map (P2), page indicator, list button)
LocationsPage: the place list (pushed / zoom transition), with search + add-preview sheet
DetailSheet (new): per-metric detail with charts, opened by tapping a card or tile
```

The app opens on the last viewed place (`locations.json` `lastIndex` (new)); first run with no places
shows the location list with the search field focused and the hint "Search for a city to add it"
(est.); with a location service (core request) the first page is "My Location".

### 6.2 Location page

**Hero (expanded)**, centred, white text with a soft shadow (0 1 2, black 25 % (est.)) so it stays
readable over bright skies and clouds:

| Element | Value |
|---|---|
| Top padding | 44 below the top of the window (est.; the shell status bar is outside the app area) |
| Label above name | only for the current-location page: "MY LOCATION" 13 semibold, 70 % white (est.) |
| Place name | 34 regular (est.; today 34 demibold), 1 line, elided |
| Temperature | 96 thin/light (est.; Inter weight 200), degree sign attached, horizontally centred on the digits (offset the degree sign so digits stay centred) |
| Condition | 20 medium |
| High / low | "H:21° L:14°" 20 medium, 16 pt between the two |
| Severe alert pill | (when present) red-tinted material capsule under H/L: warning glyph + event name 15 semibold; tap opens the alert detail sheet |
| Hero height | 300 (est.; includes padding) |

**Collapse while scrolling** (`y` = content scroll offset):

| Range of `y` | Effect |
|---|---|
| 0 .. 70 | temperature fades out (`opacity = 1 - y/70`) and moves up with the content |
| 40 .. 110 | condition and H/L fade out |
| 80 .. 140 | the single line "21° \| Sunny" (20 medium) fades in under the name |
| 0 .. 140 | name font 34 -> 28 (est.) and moves up to y = 16; the name and the line stay **pinned** after that |

The pinned header is **not an opaque rectangle**. Its height is 96 (est.). Content that scrolls under
it is **clipped** at the header's bottom edge (a mask with an 8 pt soft fade, est.), so the sky shows
through above the cards. Pull-down at `y < 0` stretches nothing and shows the refresh spinner
(existing).

**Card stacking** (the defining scroll behaviour): every card (hourly, daily, tiles) has a header row
(glyph + label). When a card's top edge reaches the pinned header's bottom, the card's **header row
sticks** there and the card body continues to slide up beneath it, clipped at the sticky header's
bottom edge; the card's visible background shrinks from the bottom up accordingly. When the body is
fully hidden, the card header scrolls away with the next card's top edge pushing it (no overlap).
Tile rows (two tiles side by side) stick and clip as one unit. Implementation hint: a
`Flickable` with each card drawing its own clip rectangle computed from `contentY`; no nested
flickables.

**Cards**

* Material: translucent fill derived from the sky: `Sky.card` = sky mid colour darkened 15 %
  (est.) at 35 % alpha + backdrop blur 20 (GL) (est.); software: the same fill without blur, alpha
  50 % so particles behind are subdued. Radius 16 (est.; today 20). Margins 16, gap 12.
* Card header: glyph 13 pt + label 13 semibold uppercase, white 60 %, height 34, x = 16; hairline
  separator (white 20 %) under the header only in the hourly card when a summary sentence is shown.
* Card glyphs must match meaning (original drawings): clock (hourly), calendar (daily), sun with
  rays (UV), sunset half-sun (sunset), wind lines (wind), droplet (precipitation), thermometer (feels
  like), droplets/percent (humidity), eye (visibility), gauge (pressure), lungs/leaf (air quality,
  P2), moon phase (moon, P2). Today several tiles use unrelated glyphs (7.4).

### 6.3 Hourly card

* Summary sentence (16 regular, est.; up to 2 lines) generated from the next 24 h: dominant
  condition, changes ("Rain expected around 16:00"), wind gusts above 40 km/h (existing generator in
  `Format.js`, keep and extend).
* Strip: 24 hours from now, horizontally scrollable, item width 58 (est.), first item "Now" in
  semibold; each item: hour (15 semibold, 24 h or "3 PM" per the 24-hour setting; reference shows
  "3PM" style in 12 h locales), condition glyph 26 (multicolour), precipitation probability under
  the glyph 12 semibold cyan (`#6ED5FF` est.) when >= 20 % (est.), temperature 20 medium.
* Sunrise/sunset insert an extra item at the exact time ("17:20" label, sun-horizon glyph, "Sunset"
  instead of a temperature) (existing, keep).
* Strip scrolls freely with standard deceleration; starts at "Now"; content clipped to the card's
  inner rect (bug 7.4: glyphs paint outside the card on the software renderer).
* Tap the card: detail sheet on the Conditions metric for today (6.6).

### 6.4 Ten-day card

* Up to 10 rows (what the provider returns), row height 54 (est.), separators white 20 % inset 16.
* Columns: day (20 medium, width 82; "Today" for the first row), glyph 26 centred in a 40 pt column
  with precipitation % (12 semibold cyan) under it when >= 20 %, low (20 medium, white 60 %, right
  aligned, width 44), range bar (flex, min 90, 4 pt tall, radius 2), high (20 medium, right aligned,
  width 44).
* **Range bar algorithm**: global min/max over all rows (`gMin`, `gMax`). Track = full width, white
  20 %. Segment from `x(low)` to `x(high)` with `x(t) = (t - gMin) / (gMax - gMin) * width`, minimum
  segment width 8. Segment fill = horizontal gradient sampling the temperature colour ramp at the
  segment's ends (ramp stops, Celsius: <= -10 deep blue `#3C6EEB`, 0 light blue `#5AC8FA`, 10 teal
  `#4CD9A8`, 18 yellow-green `#B5E550`, 24 yellow `#FFD23F`, 30 orange `#FF9F0A`, >= 36 red `#FF453A`
  (est.); Sky.js has a ramp: align values). Today's row draws the current temperature as a 7 pt
  white dot with a 2 pt ring in the track colour at `x(now)` (existing, keep).
* Tap a row: detail sheet on that day.

### 6.5 Detail tiles

Two columns of square tiles (width (393 - 32 - 12) / 2 = 174.5, height = width) in this order:
UV Index, Sunset (or Sunrise when the next event is sunrise), Wind (full width, 2 columns, est. as in
the reference where wind spans the row when gusts are shown), Precipitation, Feels Like, Humidity,
Visibility, Pressure, then P2: Air Quality (full width), Averages, Moon.

| Tile | Content |
|---|---|
| UV Index | value 34 medium, level word 20 medium (Low/Moderate/High/Very High/Extreme), 4 pt gradient bar green->violet with a white dot at the value, one sentence ("Use sun protection until 15:20") |
| Sunset/Sunrise | time 34 medium, a sine-like daylight curve with the sun dot at the current position, horizon line, "Sunrise: 07:25" 15 regular |
| Wind | compass dial 120 (est.) with cardinal letters, needle to the direction the wind comes **from**, centre text speed + unit; left side lists Wind / Gusts / Direction as rows (when full width) |
| Precipitation | amount in the last 24 h 34 medium ("0 mm"), "in last 24h" 15, sentence about the next expected precipitation |
| Feels Like | value 34 medium, sentence comparing to the actual temperature (wind/humidity reason) |
| Humidity | value 34 medium, "The dew point is 14° right now." |
| Visibility | value 34 medium + unit, sentence (clear / haze / fog) |
| Pressure | semicircular gauge 120 (est.) with ticks, arrow showing the 3 h trend (rising/falling/steady), value + unit in the centre |

Values use the unit system (6.8). All tiles open the detail sheet on their metric.

### 6.6 Detail sheet (new)

* Kit `Sheet` at the large detent, sky-tinted dark material background (est.), "Done" trailing.
* Top: a row of 10 day buttons (weekday letter 12 + date number 17 in a 36 pt circle; selected =
  white fill with dark text), scrolls horizontally, `selection()` on change.
* Metric menu button (glyph + name + chevron) choosing: Conditions, UV Index, Wind, Precipitation,
  Feels Like, Humidity, Visibility, Pressure.
* Chart: 24 h of the selected day, 240 tall (est.), x axis every 6 h labels (12 regular, 60 %
  white), y axis on the right with 3-4 gridlines at round values (0, 5, 10...), line chart for
  temperature-like metrics (2.5 pt line coloured by the temperature ramp, area fill 20 %), bar chart
  for precipitation (probability bars + amount), condition glyphs above the chart every 2 h. Current
  time marked with a vertical dashed line and dot. Dragging on the chart shows a scrubber (vertical
  line + value bubble at the top, `selection()` per hour crossed).
* Below the chart: headline summary ("Today's high is 21°, low 14°") and a short paragraph (same
  generator as 6.3) plus a "Daily summary" card.
* Accessibility: the chart exposes per-hour elements ("15:00, 21 degrees, sunny") and a summary as
  the chart's description.

### 6.7 Conditional backgrounds

**Classification**: provider condition codes map to kinds (existing `weathercodes`): clear,
mostlyClear, partlyCloudy, cloudy (overcast), fog, drizzle, rain, heavyRain, thunderstorm, snow,
heavySnow, sleet, hail (as sleet), windy (when gusts >= 50 km/h with otherwise clear/cloudy).
**Time of day** from sunrise/sunset of the place: night (before dawn / after dusk), dawn (sunrise
-40 min .. +40 min), day, dusk (sunset -40 min .. +40 min), interpolated continuously across the 80
minute windows (existing `daylight` value, keep).

**Layers** (back to front), all inside `SkyBackground`, all **behind** the scrolling content:

1. Gradient (top/bottom colours from the kind x daylight palette in `Sky.js`; cloudy and rain kinds
   desaturate the clear-sky palette by 40-70 % (est.); night uses deep navy to near-black).
2. Celestial: sun disc 72 (est.) with a soft glow (two radial rings, 12 % and 6 % alpha) for clear
   and partly cloudy days, positioned along an arc by daylight progress (rises from the right-hand
   horizon side, est.); moon with the correct phase for night; stars (60-120 points, 1-2.5 pt,
   twinkle with random 2-5 s cycles) for clear nights, fewer behind thin clouds.
3. Clouds: 2-3 layers of soft cloud shapes at different scales and opacities (back 25 %, mid 40 %,
   front 55 % (est.)) drifting right at 3 / 6 / 10 pt/s (est.), wrapping; coverage by kind
   (mostlyClear 2 clouds, partly 4-5, cloudy fills the top half with an extra overcast veil).
   Clouds must stay out of the hero text band or be dimmed to <= 30 % alpha there.
4. Precipitation (particles):
   * rain: streaks 1.2 x 16-26 pt (est.), white 35-55 %, speed 700-1000 pt/s, slanted by wind
     direction up to 12 degrees; counts light 50 / moderate 90 / heavy 140 (est.);
   * snow: flakes 2-6 pt circles, 45-95 pt/s with horizontal sine sway (amplitude 6-14 pt, period
     2-4 s), counts 40 / 70 / 110;
   * sleet: mix of half rain, half small flakes;
   * drizzle: rain with half length, half count.
5. Fog: 2-3 horizontal bands of blurred white (20-30 % alpha) drifting slowly (2-4 pt/s).
6. Lightning (thunderstorm): every 4-12 s (random), flash the whole sky by +35 % brightness for 80 ms,
   then 60 ms off and a second weaker flash (est.); optional jagged bolt shape (P2).

**Rules**

* Particles never draw over the cards' content: cards' material must attenuate the background to at
  most ~40 % of its contrast (6.2 card fill). Rain and snow streaks over card text are a bug (7.4).
* Scroll parallax: the gradient is fixed; celestial and cloud layers move up at 20 % of the content
  scroll speed (est.); as the hero collapses, the sky darkens by up to 10 % (est.) to help card
  contrast.
* Paging between places: each page owns its sky; during a horizontal swipe both skies are visible
  side by side, moving with their pages (existing). Animations run only for the current page and
  the neighbour that is visible during a drag.
* Performance budget (FP4, GL): <= 4 ms per frame for the sky (est.). Prefer one `ShaderEffect` or
  `ParticleSystem` per layer on GL; the item-based fallback (existing) remains for the software
  renderer and tests. Stop all timers when the window is not active or the page not current.
* Reduce Motion: a static frame (particles placed but not moving, no lightning flashes, no drift).
* Light/dark: the sky is the same in both appearances; only the places list and sheets follow the
  system appearance (existing `KitTheme.dark ? 0.8 : 1` dimming may stay for night comfort, est.).

### 6.8 Bottom toolbar and paging

* Floating bar at the bottom: height 50 + safeBottom; **material over the sky** (blur of the sky +
  a tint of the sky's bottom colour at 30 % (est.)), with a scroll edge fade above it (2.2). No dark
  fixed gradient (bug 7.4).
* Left: map button (P2; slot reserved, hidden until the map exists). Centre: page indicator: dots
  7 pt, spacing 9, current = white, others = white 40 %; for the current-location page the first
  dot is a small location-arrow glyph. Right: list button (bulleted list glyph 22, 44 target)
  `objectName: "placesButton"` (exists).
* Tapping a dot jumps to that page with a `snappy` horizontal spring (today it uses the ListView
  highlight animation: replace). Dragging horizontally along the dots scrubs between pages with a
  `selection()` per page crossed (P2).
* Page swipe: follows the finger, commits at 50 % width or > 500 pt/s (existing thresholds ok),
  `snappy` with release velocity; rubber-band at the ends (factor 0.3).

### 6.9 Places list

* Reached by the list button: the current page **zooms out** into its card in the list (shared
  element: the page's sky shrinks into the card rect, `smooth` 0.5 s (est.)); tapping a card zooms
  back into its page. Reduce Motion: cross-fade.
* Large title "Weather" (est.; today "Places") with a trailing "more" menu: Edit List, a unit choice
  "Celsius" / "Fahrenheit" (checkmark), "Units" (sheet with per-quantity units: wind km/h, m/s,
  mph, knots, Beaufort; precipitation mm/in; pressure hPa/inHg/mmHg; distance km/mi), "Notifications"
  (P2: severe weather alerts toggle).
* Search field inline under the title: "Search for a city or airport" (est.).
* Cards: x = 16 .. width - 16, height 116 (est.; today ~96), radius 20, gap 10 (est.), background =
  the place's current sky (gradient + a static cloud/celestial hint; no particles in the list).
  Contents: name 22 bold (top-left, 1 line), under it local time 15 medium 80 % (for "My Location":
  the city name instead), condition 15 medium bottom-left, temperature 52 light top-right, H/L 15
  medium bottom-right. Text white with shadow. Severe alert: a small warning glyph + event text in
  place of the condition.
* Swipe left on a card: red "Delete" action (trash glyph) with the card's rounded shape; long swipe
  deletes; `impact(light)`; the current-location card cannot be deleted.
* Edit List mode: cards shrink to 64 pt rows (`smooth`), each with a leading red minus and a trailing
  drag handle; drag reorders (lifted card scales 1.03, shadow, others make room with `snappy`,
  `selection()` per slot), "Done" saves order. Long press outside edit mode: context menu Move to
  Top, Delete (existing).
* **Search**: results update as the person types (geocoding with 250 ms debounce (est.), last
  response wins: existing); rows "City" 17 + "Region, Country" 15 secondary, matching characters
  semibold. Tapping a result opens a **preview sheet**: the full location page in a large sheet with
  "Cancel" (leading) and "Add" (trailing, semibold); Add appends the place, closes sheet and search,
  scrolls the list to the new card and flashes it (outline 1.2 s), `notification(success)`. A place
  already saved shows "Already added" instead of Add and its page is opened. No results: "No results
  for "<query>"".
* Offline search: inline message "Search needs an internet connection." (est.).

### 6.10 Data, refresh, units

* Refresh: on launch and when returning to the app if data is older than 10 minutes (existing
  freshness), on pull-down (existing), and every 30 min while the app is visible (est.).
* Stale: when the latest refresh failed and the shown data is older than 1 h, show an inline note
  under H/L: "Updated 2 h ago" with a small warning glyph (existing staleNotice; reword).
* No data and failed: placeholder card with the error sentence and "Try Again" (existing).
* Units default (existing rule): locale-based on device, metric in mock. Temperature unit choice is
  separate from the other units (6.9).
* Attribution line at the bottom of each page (existing, required by the data licence).

### 6.11 Accessibility

* Hero is one accessible element: "Lisbon, 21 degrees, Sunny, high 21, low 14".
* Hourly items: "15:00, 21 degrees, sunny, 10 percent chance of rain".
* Daily rows: "Tuesday, low 14, high 21, sunny".
* Page indicator: "Page 2 of 4, Reykjavik"; adjustable (swipe up/down changes page).

---

## 7. Current Tessera vs spec

Observed by running the prebuilt binaries from `trunk` (`build/bin`, `apps/tools/app-shot.sh`,
`TESSERA_MOCK=1`, software renderer, plus `--gl` for weather) and reading the code. All four apps'
QML test suites pass today (settings 34, files 17, browser 26, weather 23 cases). Screenshots used
for this section: `/tmp/spec-apps-system/*.png` (not committed).

### 7.0 Shared (Kit)

| Area | Today | Spec | Kind |
|---|---|---|---|
| Swipe action background | the red action background of `SwipeActions` shows as a **red fringe on the rounded corners of closed rows' cards** (Settings Wi-Fi "Networks" and "Known Networks" cards, Browser Library bookmarks card) | clipped to the card shape, invisible while closed (2.3) | **broken** (B-K1) |
| Nav bar | solid translucent fill + hairline after scrolling | scroll edge treatment, no hairline (2.2) | wrong |
| Tab bar | full-width opaque strip with hairline, docked | floating material capsule, sliding selection plate, search tab (2.6) | wrong |
| Card radius | 14 | 20 (est.) (2.3) | wrong (minor) |
| Bottom search field with keyboard tracking | missing | 2.5 | missing |
| Row press delay / highlight persistence on pop | press shows immediately, no persisted highlight | 2.3 | missing |

### 7.1 Settings

Exists and works: root list with values; inline search with ranking (title, General, search-only
targets); Wi-Fi (scan, join with password sheet, wrong-password alert, forget by swipe), Bluetooth,
Mobile (SIM PIN), Notifications per app, Sounds, Focus, Display (appearance cards, automatic,
brightness, text size, auto-lock), Wallpaper, Home Screen, Accessibility, Passcode (full flow),
Battery, General > About / Software Update (placeholder) / Date & Time / Language; deep links;
live `shell.conf`/`settings.json` sync.

Wrong vs spec:
* Search sits inline under the large title; no recent searches, no grouped results, no match
  highlighting, no target-row highlight after navigating to a search-only target (3.3).
* General's sub-rows use coloured icon tiles (3.4 General).
* Wi-Fi: no per-network info button / network detail page, no "Other..." row, known networks are
  listed inline as a section rather than behind "Edit"; no "Ask to Join"; no header spinner (the
  "Searching..." row is used instead) (3.4 Wi-Fi).
* Notifications per-app list (mock) includes an app Tessera does not ship ("Mail"); apps show
  letter tiles instead of their real icons (3.4 Notifications).
* "Show Previews" is a bool; spec is a three-way choice.
* Date & Time: with "Set Automatically" off nothing becomes editable (values remain read-only).
* Root lacks the device header, Airplane Mode, Personal Hotspot, Control Center, Privacy &
  Security, Apps, Storage, Keyboard, Shut Down.

Broken (observed):
* **B-S1** red fringe on the Wi-Fi network cards' corners (B-K1).
* **B-S2** Date & Time "Set Automatically" off leaves Time/Date/Time Zone as plain values: the
  person cannot set the clock or zone at all (`DateTimePage.qml`; README admits it).
* **B-S3** Bluetooth page never makes the phone discoverable (README gap): other devices cannot
  find the phone to pair from their side.

### 7.2 Files

Exists and works: Browse (locations, favourites, folders, tags placeholder), Recents (list), folder
list/grid with recursive search, sort, hidden files, selection toolbar, context menu, swipe actions,
rename sheet, new folder sheet, destination picker, image/text preview, trash moves, xdg-open
hand-off, state persistence.

Wrong vs spec:
* Tab bar **slides away** in pushed folders (`FilesApp.qml` `tabsHidden`); spec keeps it (4.1).
* Only two tabs; no search tab; no global search (4.7).
* Recents is a list with a wide date column; spec: icon grid grouped by date, plus recently
  modified files from standard folders (4.5).
* Folder default view is list; no footer "N items, X GB available"; no Compress/Expand zip; tags are
  disabled placeholders; extensions always shown; New Folder asks for a name first instead of
  creating "untitled folder" with inline rename; delete always confirms instead of Undo toast.
* Preview: no zoom-from-cell transition, no swipe between files, no swipe-down dismiss, no chrome
  toggle / black background; PDF compiled out (no QtPdf on Alpine).
* Trash: no Recover ("Put Back") and no 30-day info.
* Sorting under `C.UTF-8` on the phone orders "a10" before "a2" (APKBUILD note) (4.11).

Broken (observed / by inspection):
* **B-F1** On the Browse root the last rows (Music, Videos) render under the opaque tab bar at rest
  and the bar has no scroll edge treatment: text of the rows shows through the bar (screenshot
  `files-main`); the list does scroll, but the bottom inset makes the bar look like it overlaps
  content.
* **B-F2** PDFs never preview on the device (QtPdf not packaged): tapping a PDF launches `xdg-open`,
  which on a stock Tessera image has no PDF viewer registered, so nothing visible happens apart from
  the toast (by inspection of packaging; verify on device).
* **B-F3** Numeric-aware sort is wrong on the phone (C locale), see above.

### 7.3 Browser

Exists and works (mock engine): bottom two-row bar, typing with suggestions, search fallback,
back/forward, progress, pull to refresh, collapse on scroll / expand on scroll up / tap strip, swipe
bar to switch tabs and to create a new tab, tab overview grid with close by x and swipe,
Tabs/Private switch, private profile, library sheet (bookmarks, reading list, history, downloads),
share sheet, downloads to `~/Downloads`, start page favorites and reading list.

Wrong vs spec:
* Only the two-row Bottom layout; no Compact (default) or Top layouts (5.1).
* Bar is an opaque full-width strip with a hairline, not floating material (2.2).
* Suggestions list is drawn at the top of the screen, far from the field at the bottom (5.2).
* Up-scroll expands the bar 1:1 instead of after a threshold; bar is not restored at the page
  bottom (5.3).
* Tab overview: titles above thumbnails, no "N Tabs" group button, no lifted context menu, no zoom
  transitions in/out of a card, no swipe-up gesture to open it (5.4-5.5).
* Library uses a tab bar inside a sheet; history rows lack favicons/time; "Clear" has no time-range
  choice (5.8).
* No find on page, text zoom, request desktop site, tab persistence, back-list menu.

Broken (observed / by inspection):
* **B-B1** Reader view is a placeholder ("Reader view is coming" sheet); the reader button is shown
  on every page (`ReaderSheet.qml`, `AddressBar.qml`). Observed in `b-reader`.
* **B-B2** On the device (`WebPane.qml`, `browserenv.cpp`): no Chromium flags and no mobile user
  agent are set, so `<meta viewport>` is ignored and sites render desktop layouts at a tiny scale
  (by inspection; QtWebEngine defaults). P0 to verify and fix on the FP4.
* **B-B3** Certificate errors are rejected silently (blank page, no explanation) and every
  permission request is denied silently (`WebPane.qml`), so sites needing location/camera fail
  without telling the person.
* **B-B4** The browser is not registered as a URL handler (`x-scheme-handler/http(s)`): links from
  other apps (Messages, Notes, Files) do not open it.
* **B-B5** Red fringe on the Library bookmarks card corners (B-K1).

### 7.4 Weather

Exists and works: pager of places with dots and swipe, animated sky per condition/daylight (sun,
moon, stars, clouds, rain, snow, fog, lightning), hero, hourly strip with summary and sunset
insertion, ten-day card with range bars and current dot, detail tiles (UV, sunset, wind compass,
precipitation, feels like, humidity, visibility, pressure), collapsing header, pull to refresh,
places list with condition-tinted cards, search and add, swipe delete, long-press menu, units
toggle, offline cache and stale notice, mock provider.

Wrong vs spec:
* Pinned header is an **opaque rectangle** in the sky-top colour; it cuts the sun disc and
  cards with a hard edge (`LocationView.qml` `pinnedHeader`); spec: no fill, masked content (6.2).
* No card stacking (sticky card headers with clipping) (6.2).
* Card glyphs carry the wrong meaning: Wind uses the Wi-Fi glyph, Precipitation an inbox tray,
  Visibility a magnifier, Pressure a down arrow, Humidity the info glyph, Feels Like sliders (6.2).
* Hero name is demibold, temperature weight/size differ; hero has no text shadow, so white text
  over white clouds loses contrast (snow page).
* Search adds a place immediately with "+"; spec: preview sheet with Cancel/Add (6.9).
* No detail sheet / charts; no edit mode with reordering; no list-to-page zoom transition; dot taps
  use the ListView highlight animation instead of a spring.
* List title "Places" with a "Forecast" back button (spec: "Weather" list, zoom transition).

Broken (observed):
* **B-W1** Bottom toolbar paints a fixed **dark navy gradient** (`HomeView.qml` `bottomBar`,
  rgba(0.05,0.1,0.2,0.75..0.9)) over every sky: on bright skies it looks like a dark smear and the
  rows under it ("Fri" row of the ten-day card, tile text) turn dark-on-dark and unreadable
  (`weather-main`, `w-swipe`, `w-bottom`, also with `--gl`).
* **B-W2** Rain streaks and snowflakes render with nearly full contrast across card text (Singapore
  thunderstorm, Reykjavik snow), because card fills are too transparent; reads as particles drawn
  over the content (`w-dark-night`, `w-swipe`).
* **B-W3** Software renderer: hourly glyphs leak outside the hourly card (a column of moon glyphs
  painted along the right screen edge after scrolling, `w-scroll`); not visible with `--gl`. Tests
  and screenshots run on software, so screenshots are wrong; fix by not relying on ancestor clip
  for `KitIcon` shapes (clip per delegate or a Kit fix).
* **B-W4** The sun disc is cut in half by the opaque pinned header edge while scrolling
  (`w-bottom`, `w-gl-scroll`).

---

## 8. Implementation tasks

Priorities: **P0** = broken or core to the feel; **P1** = expected behaviour a person will notice
missing; **P2** = completeness. Sizes: S (< 0.5 day), M (0.5-2 days), L (> 2 days). Each task is
scoped to one directory; cross-directory needs are noted as core requests. Acceptance checks name
tests to add (in the app's `tests/`), screenshots (in the app's `screens/`, light + dark) and
`app-shot.sh --script` expect steps.

### Kit (`apps/kit`)

**K1 P0 M - SwipeActions clipping (B-K1).** Clip the action layer to the row's rounded card shape
and hide it entirely (visible: false) while the row offset is 0. Accept: `tst_kitcontrols` case
grabs a closed swipe row in an inset card (`grabToImage`) and asserts no pixel with red > 200 and
green < 120 at the card corners; kitgallery screenshot `swipe-closed.png`.

**K2 P1 M - Scroll edge treatment and floating bars.** Nav bar without hairline; fade/blur band
when content is under it; `KitTheme.material` tokens; material plates for bar buttons (2.2).
Accept: screenshots `kitgallery/screens/navbar-scrolled{,-dark}.png` (+ `--gl`); test asserts
`navBar.edgeEffectOpacity` goes 0 -> 1 between `contentY` 0 and 16.

**K3 P1 M - Floating TabBar** with sliding selection plate, optional search tab and
minimise-on-scroll (2.6). Accept: test taps items and asserts `selectionPlate.x` springs to the item;
search tab expands into a `SearchField` (`objectName: "tabSearchField"`) and focuses it.

**K4 P1 M - Bottom search field** that tracks the keyboard (2.5), recents section helper
(`SearchRecents` model, max 6, persisted by key). Accept: test with a fake `keyboardRectangle`
asserts the field's bottom equals the keyboard top - 8.

**K5 P2 S - Row press delay (80 ms) and highlight kept during push, fading with pop progress** (2.3).
Accept: test presses a row, moves 12 pt, asserts no highlight; taps a navigation row, asserts
`highlighted` true until `stack.progress` returns to 1 after pop.

**K6 P2 S - Card radius token 20** (2.3) and `insetCardRadius` used by `ListSection`/`GroupedListView`;
update kitgallery screenshots.

**K7 P1 S - KitIcon clipping on the software renderer (B-W3)**: shapes must respect an ancestor
`clip: true`. Accept: test renders a KitIcon half outside a clipped parent and asserts the
outside pixels are transparent.

### Settings (`apps/settings`)

**S1 P0 M - Date & Time editing (B-S2).** With automatic off: inline date/time picker rows and a
Time Zone page with search; writes via `timedated` (mockable service `TimeService`). Accept:
`tst_services` covers SetTime/SetTimezone/SetNTP calls on the mock; `tst_settings.qml` turns
automatic off, picks a zone by typing "Lis" and tapping "Lisbon", asserts `TimeService.timezone ===
"Europe/Lisbon"`; screenshots `datetime-manual{,-dark}.png`.

**S2 P0 S - Bluetooth discoverable while the page is open (B-S3).** Set `Discoverable` true on
show, false on hide; footer text with the device name. Accept: mock records discoverable state; test
pushes/pops the page and asserts true/false.

**S3 P1 M - Search per 3.3**: recents, grouped results, semibold match, target-row highlight
(`row-<id>` objectNames + `Catalog.searchOnly[].row`), bottom placement once K4 lands (inline until
then). Accept: test types "bri", taps "Brightness", asserts the Display page is current and
`row-brightness.highlightPulse` ran; reopening search shows "Brightness" under Recent; screenshot
`search-recents.png`.

**S4 P1 M - Wi-Fi per 3.4**: info button + Network page (forget, auto-join, IP/DNS values),
"Other..." hidden-network sheet, known networks moved behind "Edit", header spinner, Ask to Join
menu row. Accept: test taps `info-Fernweh 5G`, asserts Network page shows `ipv4Address` value; Forget
with confirm removes it from `WifiService.known`; screenshots `wifi-network{,-dark}.png`.

**S5 P1 S - General sub-rows without icon tiles**; Notifications list from installed apps with real
icons (`AppCatalog.icon(desktopId)`); mock catalog only lists apps Tessera ships. Accept: test
asserts no `SRow` tile inside GeneralPage; mock catalog contains no unknown ids.

**S6 P1 M - Root additions**: device header card -> About (rename), Airplane Mode toggle (service +
`airplaneMode` in `shell.conf`; core request for the status bar glyph and radio ownership), Storage
page (category bar + app list on a worker). Accept: test toggles Airplane Mode and asserts Wi-Fi and
Bluetooth mocks turn off and restore; screenshots `root{,-dark}.png` regenerated,
`storage{,-dark}.png`.

**S7 P1 S - Notifications previews three-way menu** with migration from the bool key; consumer
change in the notifications module via core request. Accept: `tst_prefsstore` migration case.

**S8 P2 L - Apps page + per-app pages + Privacy & Security** (feature-flagged until the shell
enforces permissions; core request for the permission store). Accept: deep link
`tessera-settings://apps/org.tessera.Browser` opens the Browser page with "Default Browser App" row.

**S9 P2 M - Keyboard page, Control Center page, Transfer or Reset, Shut Down** (each needs a core
request for its consumer).

### Files (`apps/files`)

**F1 P0 S - Keep the tab bar in pushed folders; correct bottom inset (B-F1).** Remove the slide-away;
lists get `bottomPadding` = tab bar height + 16; tab bar hides only in preview and selection mode.
Accept: test pushes Documents and asserts `tabBar.visible && tabBar.y === parent.height -
tabBar.height`; screenshot `documents{,-dark}.png` shows the bar.

**F2 P0 S - Numeric sort under C locale (B-F3).** `QCollator` with explicit `en_US` fallback when
`QLocale().name()` is "C". Accept: `tst_filesbackend` case with `LANG=C.UTF-8` env set in the test
process asserting "a2" < "a10".

**F3 P0 M - PDF preview without QtPdf (B-F2)**: render first pages through `pdftoppm` (poppler-utils,
add to the app's runtime depends via a packaging core request) into cached PNGs, or show a page-1
thumbnail + "Open With..." when no renderer exists; never a silent no-op. Accept: test with a fake
renderer path asserts the preview shows page images; with none, asserts `previewCard` +
`openButton` visible.

**F4 P1 M - Recents per 4.5** (icon grid, date groups, recently modified files from standard
folders). Accept: mock tree with mtimes; test asserts section titles "Today", "Previous 7 Days" and
that folders are excluded; screenshots `recents{,-dark}.png`.

**F5 P1 M - Folder view per 4.3**: icons default, footer with free space, show-extensions option,
more-menu order with sort direction arrows. Accept: test asserts `folderFooter.text` = "7 items, ...
available"; toggling extensions changes `fileCell` labels; screenshots `documents-icons{,-dark}.png`.

**F6 P1 M - Item actions per 4.4**: inline rename (with shake + error caption), New Folder as
"untitled folder" + inline rename, Compress / expand zip (via `QProcess` `bsdtar`/`unzip` or
minizip; worker), Delete with Undo toast. Accept: tests for each: rename clash shows
`renameError`; new folder creates "untitled folder 2" when one exists; zip round trip in
`tst_filesbackend`; delete then `undoButton` restores the file.

**F7 P1 M - Preview per 4.8**: zoom-from-cell, chrome toggle with black background, swipe between
files, swipe-down dismiss. Accept: test opens Sunset.png, swipes left, asserts
`previewPage.path` ends with the next image; drag down 200 pt + release pops; screenshot
`image-preview-chrome-hidden.png`.

**F8 P1 S - Trash per 4.9**: Recover from `.trashinfo`, days-left subtitles, Recover All / Delete
All. Accept: backend test trashes a file, recovers it to its original path (recreating the folder).

**F9 P1 M - Search tab (global search, tokens, recents)** after K3/K4 (local version allowed
meanwhile). Accept: test types "trip" in the search tab, asserts "Trip plan.txt" result with
subtitle "Documents".

**F10 P2 M - Tags** (xattr storage with JSON fallback, tag virtual folders, Tags submenu);
**F11 P2 S** collapsible Browse sections and Edit mode; **F12 P2 S** picker "New Folder"; **F13 P2 M**
drag-to-select in list mode.

### Browser (`apps/browser`)

**B1 P0 M - Web engine device setup (B-B2, B-B3).** Chromium flags (`--enable-viewport`, touch,
overlay scrollbars) before initialise, mobile UA, certificate interstitial page, permission alert
with per-host memory, Qt 6.8 permission API with fallback. Accept: unit test of the flag/UA builder
(`tst_browsercore`: flags appended without clobbering an existing `QTWEBENGINE_CHROMIUM_FLAGS`; UA
contains "Mobile"); device check documented in the README (screenshot of a real site on the FP4 at
phone width).

**B2 P0 L - Reader (B-B1)** per 5.7: extraction script + readability decision, availability
indicator, reader overlay view with themes/fonts/sizes, mock article support. Accept:
`tst_browser.qml`: on the mock article `readerButtonIcon.available === true` and the host text shows
"Reader Available" then the host; tapping enters `readerView` with the article title; Sepia theme
changes `readerView.background`; start page has no reader. C++/JS test for the extractor on 3 fixture
HTML files (article, list page, empty). Screenshots `reader{,-dark,-sepia}.png`.

**B3 P0 S - URL handler (B-B4)**: `.desktop` MimeType + `%u`, single-instance forwarding over the
session bus (pattern from Settings `DeepLink`). Accept: test of the URL argument parser; running
`tessera-app-browser https://orchard.example` twice in mock opens a second tab (scripted in the
README).

**B4 P1 M - Minimise rules per 5.3** (threshold expand, expand at page end, velocity settle).
Accept: tests: scroll down 200 -> `barCollapse === 1`; scroll up 10 -> still 1; up 30 more -> 0;
scroll to bottom -> 0; release at c = 0.4 with downward fling -> 1.

**B5 P1 L - Compact layout (default) + layout setting** per 5.1/5.11, floating material bar,
suggestions anchored above the field (5.2). Accept: screenshots `main{,-dark}.png` (compact),
`main-bottom.png`, `main-top.png`; test switches layout and asserts `moreButton` exists only in
compact; editing places `suggestions` bottom edge at the capsule top.

**B6 P1 M - Tab overview per 5.5**: zoom transitions, title under thumbnail, "N Tabs" group menu,
long-press card menu, swipe-up-on-bar to open. Accept: test drags the bar up 120 pt and asserts
`overviewOpen`; long press `tabCard0` shows the menu with "Close Other Tabs"; screenshots
`overview{,-dark}.png` regenerated.

**B7 P1 M - Library/history per 5.8** (segmented control, favicons, time column, clear with time
ranges, long-press menu, larger history cap). Accept: test clears "Today" and asserts older days
remain; `tst_browsercore` covers the 90-day pruning.

**B8 P1 M - Tab persistence and lazy restore**; **B9 P1 M - Find on page + page menu text zoom +
request desktop site**; **B10 P1 S - back/forward long-press history list**. Accept: each with a
QML test (restart simulated by recreating `BrowserRoot` with the same store path in a temp dir).

**B11 P2 M - Start page Frequently Visited + Recently Closed; theme-colour tint; download progress
ring; offline page; tab discarding (max 3 live engines).**

### Weather (`apps/weather`)

**W1 P0 S - Bottom toolbar material (B-W1).** Replace the navy gradient with a sky-derived material
(tint of the current sky's bottom colour + blur on GL) and a scroll edge fade. Accept: screenshot
`home-light.png` shows no dark band; test asserts `bottomBar` tint equals `Sky.colors(kind,
daylight).bottom` for two different places (sunny, storm).

**W2 P0 M - Pinned header without fill + content mask; hero shadow (B-W4).** Accept: screenshots
`collapsing-{light,dark}.png` show the sun intact above the clip line; test asserts
`pinnedHeader.children[0].opacity === 0` (no fill) while `collapse === 1`.

**W3 P0 S - Card material contrast (B-W2)**: card fill alpha so particles behind are subdued (6.2);
particles never above `weatherScroll` (z order asserted in a test). Accept: screenshots
`storm-night-*.png`, `snow-*.png` regenerated; test grabs a card region on the storm page and asserts
max luminance delta inside the card text area below a threshold (est. 0.25).

**W4 P0 S - Hourly strip clipping (B-W3)** (delegate-level clipping or K7). Accept: screenshot after
scrolling (`collapsing-light.png`) has no glyphs outside cards; test grabs the right 8 pt strip of the
window and asserts it matches the sky colour.

**W5 P1 M - Card stacking (sticky card headers with clipping)** per 6.2. Accept: test scrolls until
`dailyCard` top passes the header and asserts `dailyCard.headerY` stays at the header bottom while
`dailyCard.visibleBodyHeight` decreases; screenshot `stacking-{light,dark}.png`.

**W6 P1 S - Correct tile glyphs** (original SVG paths for wind, droplet, thermometer, humidity, eye,
gauge) and hero typography per 6.2. Accept: screenshots `tiles-*.png` regenerated; reviewer checks
glyph meaning.

**W7 P1 M - Search preview sheet with Cancel/Add, already-added state** (6.9). Accept: test types
"Par", taps "Paris", asserts `previewSheet.visible` and the store unchanged; tapping Add appends Paris
and closes the sheet.

**W8 P1 M - Places list per 6.9**: "Weather" title + more menu (edit, Celsius/Fahrenheit, units
sheet), taller cards with sky backgrounds, edit mode with reorder, zoom transition list <-> page.
Accept: test enters Edit List, drags Oslo to the top, asserts order persisted; screenshots
`places-{light,dark}.png`, `places-edit-light.png`.

**W9 P1 L - Detail sheet with charts** (6.6) for Conditions, Precipitation, Wind, UV first; others P2.
Accept: tapping `hourlyCard` opens `detailSheet` on "Conditions" for today; dragging on `detailChart`
updates `detailChart.scrubHour`; accessibility elements per hour exist; screenshots
`detail-{light,dark}.png`.

**W10 P1 S - Spring paging for dot taps and place selection** (6.8). Accept: test taps `dot2` and
asserts the pager's `contentX` animates via `KitSpring` (intermediate value observed after 50 ms).

**W11 P2 M - Sky upgrade on GL** (ShaderEffect/ParticleSystem layers within the 4 ms budget, parallax,
dimming on collapse, hero-band cloud dimming), item fallback kept for software. **W12 P2 S** units
sheet with per-quantity units. **W13 P2 M** current location page (needs the core location service
request). **W14 P2 M** Air Quality, Averages, Moon tiles.

### Core / shell requests (not app work; file in `docs/core-requests/`)

* Airplane Mode ownership and status-bar glyph (`shell.conf` `airplaneMode`) - for S6.
* Bluetooth pairing agent in the shell - for 3.4 Bluetooth passkey.
* Permission store and enforcement (location, camera, microphone per app) - for S8 and the browser
  permission alerts.
* Location service (current position with permission) - for W13.
* Keyboard settings consumer (`keyboard.*`) - for S9.
* Control Center controls list consumer - for S9.
* Notification previews three-way key consumer - for S7.
* Packaging: `poppler-utils` runtime dependency for the Files app - for F3.
