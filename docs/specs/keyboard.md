# Keyboard and text entry: clean-room specification

Status: spec, v1 (2026-12). Owner of the implementation: `modules/keyboard`
(on-screen keyboard), `apps/kit` (text fields and text interaction inside
apps), `modules/core` (shell-side text interaction, settings keys, tokens),
plus small adoption tasks in apps and other modules (section 4).

This document is written from studying the reference platform's behaviour.
Implementers must build from this text only. Numbers marked **(est.)** are
engineering values chosen where the reference material gives no figure;
numbers without the mark were measured from reference figures (ratios
converted to Tessera's 393 pt wide portrait screen) or are stated facts.
Glyphs are described in words; draw them as original SVGs in
`modules/keyboard/assets/` (or use freedesktop icons) and say "original work"
in the commit body.

Contents

1. Overview and design intent
2. Behaviour spec
   - 2.1 Architecture (who draws what, process boundaries)
   - 2.2 Geometry and metrics
   - 2.3 Visual style, light and dark
   - 2.4 Layouts per keyboard type
   - 2.5 Key touch model (press, release, rollover, hit regions)
   - 2.6 Key preview pop-up
   - 2.7 Long-press alternates
   - 2.8 Shift, auto-capitalisation, caps lock
   - 2.9 Layer switching (letters, numbers, symbols, emoji)
   - 2.10 Delete, space, return
   - 2.11 Predictive bar, auto-correction, completions
   - 2.12 Space-bar trackpad (cursor movement)
   - 2.13 Emoji keyboard
   - 2.14 Presentation: show, hide, resize, overlays
   - 2.15 Text fields (kit and shell)
   - 2.16 Caret
   - 2.17 Text selection gestures and handles
   - 2.18 Loupe (magnifier)
   - 2.19 Edit menu
   - 2.20 Undo and redo
   - 2.21 Haptics and sounds
   - 2.22 Accessibility
   - 2.23 Settings
   - 2.24 Edge cases
3. Current Tessera vs spec
4. Implementation tasks

---

## 1. Overview and design intent

Text entry is the thing people touch most after the Home Screen. The goal is
a keyboard that feels fast and forgiving: big keys with no dead zones,
instant visual confirmation of every touch (pop-up previews), text inserted
on finger lift so that a slide to the neighbouring key fixes a mistake before
it happens, automatic capitals and full stops, and a suggestion strip that
fixes typos without being asked. Around the keyboard, text fields behave the
same everywhere: one tap puts the caret, a press-and-hold shows a magnifier
for precise placement, a double tap selects a word with two drag handles,
and a floating capsule menu offers Cut / Copy / Paste.

Principles:

- **Commit on lift.** A character key inserts its text when the finger lifts,
  using the key under the finger at that moment. The visual response (key
  highlight + preview) is immediate on touch-down.
- **No dead zones.** Every point of the key area belongs to exactly one key.
- **Calm motion.** The keyboard slides with a critically damped spring (no
  bounce: its bottom edge is pinned to the screen). Pop-ups appear without
  animation; they must never lag the finger.
- **The keyboard is a system surface.** It is drawn by the shell (compositor
  process) for every app and every shell field. Selection UI (caret, handles,
  loupe, edit menu) is drawn by whoever owns the text: kit inside apps, core
  inside the shell.
- **Same look in both appearances.** Light and dark are first-class, chosen
  from `ShellState.darkMode`.

---

## 2. Behaviour spec

### 2.1 Architecture

```
 compositor process (tessera)                         app process (kit)
 ┌──────────────────────────────────────────────┐     ┌───────────────────────────┐
 │ Keyboard.qml (slot z 100)                    │     │ KitTextField / KitTextArea│
 │  ├─ InputPanel (QtVirtualKeyboard, hidden)   │     │  ├─ TextInput / TextEdit  │
 │  │   = input context host, "active" source  │     │  ├─ KitTextInteraction    │
 │  ├─ KeyboardView (Tessera-drawn keys, bar,   │     │  │   caret, handles, loupe│
 │  │   previews, trackpad, emoji)              │     │  └─ KitEditMenu           │
 │  └─ KeyboardEngine (C++ or QML controller):  │     └─────────────▲─────────────┘
 │      shift state machine, layers, repeat,    │                   │ text-input v3 /
 │      double-space, auto-return, candidates   │                   │ qt-text-input-method
 │      → InputContext.inputEngine (commit,     │───────────────────┘ (+ wl_keyboard keys
 │        preedit, key events, word candidates) │                      for arrows/delete)
 │ Shell text fields (search, app library,      │
 │  folder rename, setup) + core TextInteraction│
 └──────────────────────────────────────────────┘
```

Rules:

1. Keep `InputPanel` instantiated (objectName `inputPanel`, public contract)
   but **do not show it**: `visible: false` (or opacity 0 and no input). It
   keeps QtVirtualKeyboard's input context wired up, and its `active`
   property is the single source of truth for "a text field wants the
   keyboard".
2. Draw all keys yourself (`KeyboardView`). Do not use the QtVirtualKeyboard
   style/layout system: it cannot do commit-on-lift with slide correction,
   per-touch previews outside the panel bounds, the space-bar trackpad, or a
   custom emoji page.
3. Route output through `InputContext.inputEngine`:
   - characters: `virtualKeyClick(key, text, modifiers)` so the active input
     method (hunspell when available) maintains preedit and candidates;
   - delete, arrows, return: `virtualKeyClick(Qt.Key_Backspace / Key_Left /
     Key_Right / Key_Up / Key_Down / Key_Return, "", modifiers)`;
   - candidates: `inputEngine.wordCandidateListModel` (count, data, `selectItem(i)`);
   - shift/caps state is owned by Tessera's engine, not by
     `InputContext.shiftHandler` (keep the two in sync by setting
     `InputContext.shiftHandler` state only if the hunspell method needs it).
4. Read the focused field's traits from the input context:
   `InputContext.inputMethodHints` (Qt hints, also filled from text-input v3
   content purpose/hints), `Qt.inputMethod.queryFocusObject(Qt.ImEnterKeyType, 0)`
   for the return key type (Qt clients over qt-text-input-method and in-process
   fields), `Qt.ImSurroundingText` / `Qt.ImCursorPosition` /
   `Qt.ImAnchorPosition` for auto-capitalisation and the double-space rule.
   When a query returns nothing (plain text-input v3 clients), fall back to
   defaults (letters layer, return glyph, sentence capitalisation).
5. **Testability without the plugin.** `KeyboardEngine` must not require
   `InputContext`: it emits `commitText(string)`, `keyAction(int key, int
   modifiers)`, `selectCandidate(int)`; `Keyboard.qml` connects these to the
   input engine when it exists. Tests connect them to a plain `TextInput`.
   Public tool/test properties on `Keyboard`: `previewVisible` (bool, forces
   the view on screen as if a field were focused), `previewHints` (int, Qt
   input method hints), `previewEnterKey` (int, Qt.EnterKey*), `previewLayer`
   ("letters" | "numbers" | "symbols" | "emoji"). With these, tessera-shot and
   QML tests can render and drive every layout on hosts without the plugin.

### 2.2 Geometry and metrics

All values in points (pt) for the portrait FP4 profile: W = 393, screen
height 851, `Theme.homeIndicatorHeight` = 21. Formulas use W so other widths
work.

Vertical structure (top to bottom):

| Band | Height | Notes |
|---|---|---|
| Predictive bar | 44 | Absent for pads, secure fields, `ImhNoPredictiveText`. Figure ratio gives 45-52 incl. top padding. |
| Key area | 216 | 6 top padding + 4 rows x 42 + 3 gaps x 12 + 6 bottom padding |
| Bottom strip | 63 | Emoji / globe button left, hide-keyboard button right; the lower 21 pt is the home-indicator zone |
| **Total, with bar** | **323** | Reference is 336 on a device with a 34 pt home-indicator inset; 336 - 13 = 323 |
| **Total, without bar** | **279** | |

Letter keys (all letter-type layouts):

| Metric | Value | Source |
|---|---|---|
| Side inset (screen edge to first key) | 3 | figure |
| Horizontal gap between keys | 6 | figure ratio 0.19 of pitch gives 6-7 |
| Letter key width k | (W - 2x3 - 9x6) / 10 = **33.3** | figure ratio |
| Letter pitch p | k + 6 = 39.3 | |
| Key height | **42** | figure ratio (key h / row pitch = 0.75 → 41-42) |
| Row pitch | 54 (gap 12) | figure |
| Key corner radius | 7 | figure ratio 0.2 of key width |
| Row 1 (10 keys) x | 3 + i·p | |
| Row 2 (9 keys) x | 3 + p/2 + i·p (indented half a pitch, centred) | figure |
| Row 3 shift | x 3, width 42 | figure (41) |
| Row 3 letters (7) | width k, pitch p, block centred: x0 = (W - (7k + 36)) / 2 = 62 | figure |
| Row 3 delete | x W - 45, width 42 | figure |
| Row 4 mode key ("123"/"ABC") | x 3, width 92 | figure (92.4) |
| Row 4 return | x W - 95, width 92 | figure |
| Row 4 space | between, x 101, width W - 202 = 191 | figure (189) |

Row tops relative to the key area top: 6, 60, 114, 168.

Row 4 variants (gap 6 between all keys, mode key and return always 92 wide):

| Keyboard type | Row 4 between mode key and return |
|---|---|
| default, ascii, name | space (191) |
| email | space (fills, 95), "@" (42), "." (42) |
| url | space bar (W - 6 - 184 - 2 * (42 + 6) = 95), then "/" and "." at 42 each, as the email row; a space key because address fields double as search boxes |
| web search | space (fills, 143), "." (42); return shows "Go" |
| numbers / symbols layers | space (191); mode key reads "ABC" |

Numbers layer row 3 (also symbols layer): "#+=" (or "123" on the symbols
layer) at x 3 width 44; delete at x W - 47 width 44; five punctuation keys
width 48, gap 8, centred (x0 = (W - 272) / 2 = 60.5). Rows 1-2 of the
numbers/symbols layers use the 10-key letter geometry.

Number pad family (number pad, decimal pad, phone pad):

| Metric | Value |
|---|---|
| Columns | 3, side inset 5, column gap 12, key width (W - 10 - 24) / 3 = **119.7** (figure) |
| Rows | 4, key height **46**, row gap 7, top padding 6, bottom padding 5 (key area 216) |
| Key radius | 8 (est.) |
| Bottom-left cell | empty (number pad), decimal separator key (decimal pad), "+*#" key (phone pad) |
| Bottom-right cell | delete glyph with **no key cap** (drawn on the keyboard background), highlight cap only while pressed |
| Bottom strip | 63, buttons hidden (keeps the keyboard height equal to the letters keyboard without bar) |
| Total | 279 |

Bottom strip:

| Element | Value |
|---|---|
| Left button (emoji, or globe when > 1 language) | 40 x 40, centre x 42, centre y 22 below the key area bottom (est.) |
| Right button (hide keyboard) | 40 x 40, centre x W - 42, same y (est.) |
| Glyph size | 26 (est.) |
| Home-indicator zone | bottom 21 pt: no button, **no touch handling** (see 2.14) |

Text sizes (all Inter, `Theme.fontFamily`):

| Text | Size / weight |
|---|---|
| Letter key label | 22, Regular (est. from cap-height ratio) |
| Digits and punctuation on rows 1-3 | 22, Regular |
| Function labels ("123", "ABC", "#+=", return words) | 16, Regular (est.) |
| Number-pad digit | 26, Regular (est.) |
| Number-pad letters under the digit ("ABC", "DEF" ...) | 10, DemiBold, letter spacing 2 (est.) |
| Preview balloon glyph | 34, Regular (est.) |
| Alternates strip glyph | 26, Regular (est.) |
| Predictive candidate | 16, Regular; scales down to 0.8 then elides right (est.) |

Key labels do **not** follow `Theme.textScale` (the keyboard has fixed
metrics); with `Theme.boldText` use Medium instead of Regular.

### 2.3 Visual style, light and dark

The keyboard panel is a frosted surface. It samples `Backdrops.underlay`
(it lives above the underlay, so no recursion), blurred, with an opaque-ish
tint so key contrast does not depend on the app behind it.

| Token (local `KbStyle`, file a core-request to add `Theme.keyboard.*`) | Light | Dark |
|---|---|---|
| Panel tint over blur | `#E3E5E9` at 0.86 | `#171717` at 0.86 |
| Panel fallback (software renderer) | `#E3E5E9` opaque | `#171717` opaque |
| Panel top corner radius | 26 (est.; reference panel is rounded at the top) | same |
| Panel bottom corners | square (the physical display mask rounds them) | same |
| Key fill (all keys incl. shift, delete, mode, space, return) | `#FFFFFF` | `#404040` |
| Key fill pressed | `#C9CCD2` (est.) | `#6A6A6A` (est.) |
| Key label | `#000000` (`Theme.label`) | `#FFFFFF` |
| Key shadow | none | none |
| Action return key (Go, Search, Send, Join, Route, Done, Continue) | `Theme.accent` fill, white label | same |
| Disabled return label | `Theme.tertiaryLabel` | same |
| Predictive separators | `#D9DBDF`, 1 x 16 pt, vertically centred | `#2E2E2E` (est.) |
| Predictive text | `Theme.label`; the quoted "as typed" word `Theme.secondaryLabel` | same |
| Auto-correction highlight behind the centre candidate | key fill colour, radius 8, inset 4 (est.) | same |
| Bottom-strip glyphs | `Theme.label` at 0.75 (est.) | same |
| Preview balloon / alternates strip fill | key fill colour + soft shadow (y 2, blur 10, black 0.22) (est.) | key fill, shadow black 0.5 (est.) |
| Alternates highlight | `Theme.accent`, radius 7, glyph white | same |

Appearance source: `ShellState.darkMode`. In-process shell fields that sit
on dark content regardless of the system appearance (for example a password
prompt over a dark overlay) may force the dark keyboard through a public
property `Keyboard.forceDark` (est.); app fields cannot. Switching appearance
while visible is instant.

Glyphs to draw (original SVGs, 1.75 pt stroke at 24 pt box, rounded caps):

- shift off: an upward arrow outline (arrow head on a short stem, hollow);
- shift on: the same arrow, filled;
- caps lock: filled arrow plus a short horizontal bar under it;
- delete: a pentagon "tag" pointing left with a small x inside; filled
  variant while pressed;
- return (default): a line that runs down then turns left, ending in an
  arrow head pointing left;
- emoji: an outlined round face with two eyes and a smile;
- globe: a circle with one meridian ellipse and two latitude lines;
- hide keyboard: a small keyboard outline above a downward chevron.

### 2.4 Layouts per keyboard type

Selection from Qt hints (text-input v3 content purposes are mapped by Qt to
the same hints) and the return key type:

| Condition (first match wins) | Keyboard |
|---|---|
| `ImhDigitsOnly` (purpose digits, pin) | number pad |
| `ImhFormattedNumbersOnly` (purpose number) | decimal pad |
| `ImhDialableCharactersOnly` (purpose phone) | phone pad |
| `ImhEmailCharactersOnly` (purpose email) | email |
| `ImhUrlCharactersOnly` (purpose url) | url |
| `ImhPreferNumbers` (purpose date, time, datetime) | numbers layer first (letters reachable with "ABC") |
| `EnterKeySearch` on a single-line field without other hints | web search |
| anything else | default |

Modifiers on top of the layout:

| Hint | Effect |
|---|---|
| `ImhHiddenText` / `ImhSensitiveData` | secure: no predictive bar, no auto-correction, no learning, no previews of history; key previews still shown |
| `ImhNoPredictiveText` | no bar (keyboard 44 shorter) and no auto-correction |
| `ImhNoAutoUppercase` | auto-capitalisation off |
| `ImhPreferUppercase` | auto-capitalise every word (names) |
| `ImhUppercaseOnly` | caps lock forced on, shift key disabled |
| `ImhLowercaseOnly` | shift key disabled |
| `ImhMultiLine` | return inserts a newline and always shows the return glyph |
| `ImhLatinOnly` | globe button hidden |

Letters layer (US English, lower-case labels when unshifted, upper-case when
shifted or caps lock):

```
row 1:  q  w  e  r  t  y  u  i  o  p
row 2:    a  s  d  f  g  h  j  k  l
row 3: [shift]  z  x  c  v  b  n  m  [delete]
row 4: [123] [          space          ] [return]
```

Numbers layer ("123"):

```
row 1:  1  2  3  4  5  6  7  8  9  0
row 2:  -  /  :  ;  (  )  $  &  @  "
row 3: [#+=]   .   ,   ?   !   '   [delete]
row 4: [ABC] [          space          ] [return]
```

Symbols layer ("#+="):

```
row 1:  [  ]  {  }  #  %  ^  *  +  =
row 2:  _  \  |  ~  <  >  €  £  ¥  •
row 3: [123]   .   ,   ?   !   '   [delete]
row 4: [ABC] [          space          ] [return]
```

On the numbers and symbols layers of the **url** keyboard, row 4 keeps the
url keys ("/" and "."); on **email**, "@" and ".".

Number pad:

```
 1        2 ABC     3 DEF
 4 GHI    5 JKL     6 MNO
 7 PQRS   8 TUV     9 WXYZ
 (empty)  0         [delete]
```

Decimal pad: as number pad, bottom-left = the locale's decimal separator
(`Qt.locale().decimalPoint`). Phone pad: bottom-left key labelled "+*#";
tapping it swaps the grid to a second page of dialling symbols:

```
 +   *   #
 (   )   -
 ,   ;   /
 [123]  0   [delete]
```

(The second page's bottom-left key returns to digits.) Long-press on "0"
inserts "+". The phone pad shows the letters under 2-9 like the number pad.

Return key label by type (Qt `EnterKey*` / text-input):

| Type | Label | Style |
|---|---|---|
| Default, Return, multi-line | return glyph | neutral |
| Done | "Done" | action (accent) |
| Go | "Go" | action |
| Search | "Search" | action |
| Send | "Send" | action |
| Next | "Next" | neutral |
| Previous | "Prev" | neutral |
| Join / Route / Continue (kit-only extension via `KitTextField.returnKey`) | "Join" / "Route" / "Continue" | action |

The return key is disabled (label dimmed, presses ignored, no sound) when the
focused field asks for automatic enabling and its text is empty: in-process
fields via `EnterKeyAction.enabled`, kit fields via
`KitTextField.returnKeyAutoEnable` (Search and Send default to true).

### 2.5 Key touch model

Hit regions:

- Each key's touch region is its visual rect grown by half the gap on each
  side; outermost keys extend to the panel edge; row 1 extends up to the key
  area top (6 pt padding), row 4 extends down to the key area bottom. Row 2's
  `a` and `l` extend to the panel edges (covering the half-pitch indent). Row
  3's `z` and `m` extend halfway into the space towards shift and delete.
- There is no point in the key area that maps to no key.
- The predictive bar and bottom strip have their own regions; the bottom
  21 pt of the strip is not a touch target at all (it belongs to the home
  gesture, 2.14).

Per-touch state machine (each finger independent; up to 5 fingers):

| Event | Character key | Function key (shift, mode, delete, return, globe, emoji) |
|---|---|---|
| down | key under finger = *current*; highlight + preview shown at once; key-down sound and haptic | highlight; sound and haptic; shift/mode act **on down** (2.8, 2.9); delete starts repeat timer |
| move | if the finger is over another character key, that becomes *current* (preview moves, no new sound/haptic) | finger may slide off: function key stays highlighted until up; return and delete are cancelled if the finger leaves the key's region by more than 20 pt (est.) |
| up | commit *current*'s text; hide preview | return: act on up if still inside; mode-key slide gesture (2.9) |
| up more than 20 pt above the panel top (est.) | cancel, nothing inserted | cancel |
| second finger down while first still on a character key (rollover) | commit the first finger's *current* key immediately, then treat the first finger as consumed (its later up does nothing) | n/a |
| cancel (touch cancelled by the system) | nothing inserted | nothing |

Additional rules:

- Text from one touch is never inserted twice; a touch whose key was
  committed by rollover is dead.
- A touch that started in the predictive bar or bottom strip never selects a
  key, and vice versa.
- Ghost-touch guard: ignore touch-downs closer than 30 ms (est.) to the
  previous touch-down at the same position (within 4 pt). Real double taps on
  the same key are slower than this.
- Hold on a character key with alternates for 450 ms (est.) → alternates
  strip (2.7). Hold on space for 500 ms (est.) → trackpad (2.12).

### 2.6 Key preview pop-up

Shown for character keys of the letters, numbers and symbols layers (not
for function keys, space, number-pad keys, emoji cells). Can be disabled in
Settings (Character Preview).

Shape: a single balloon outline made of

- the **stem**: exactly the pressed key's rect (k x 42), which covers the key;
- the **neck**: 10 pt (est.) of height above the key top, narrowing from the
  head's width to the key's width with concave corners of radius 8 (est.);
- the **head**: rounded rect, width 1.6 k = 53 pt (est.), height 54 pt
  (est.), corner radius 10 (est.).

Total height 42 + 10 + 54 = 106 pt; the head's top is 64 pt above the key
top. For row 1 this rises above the panel (over the predictive bar and app
content): previews live in a layer that is **not clipped** by the panel and
draws above the bar.

Edge keys: if the head would come closer than 2 pt to a screen edge, shift
the head inward by the overflow; the neck stays attached to the key, so the
balloon becomes asymmetric (q, a, p, l, 1, 0, -, ").

Content: the key's current text (respecting shift) at 34 pt, centred in the
head. Fill and shadow per 2.3.

Timing: appears in the same frame as touch-down, no scale or fade; moves
instantly when the *current* key changes; disappears in the frame the touch
ends. With two fingers down, only the most recent touch shows a preview.

### 2.7 Long-press alternates

Holding a character key that has alternates for 450 ms (est.) replaces the
preview with an **alternates strip**:

- Strip: single row of cells, cell 37 x 50 pt (est.), strip corner radius 10
  (est.), fill and shadow as the balloon. Positioned where the balloon head
  would be (bottom edge 10 pt above the key top), joined to the key by the
  same neck.
- Order: the base character first, then the variants, laid out from the
  pressed key towards the side with more room (keys right of centre grow to
  the left), and the whole strip clamped 3 pt inside the screen.
- Initial highlight: the cell above the finger (the base character).
  Haptic selection on appear.
- Moving: the highlight follows the finger's **x only**; beyond the ends it
  clamps to the first/last cell. Each highlight change gives
  `Haptics.selection()`.
- Moving the finger down more than 54 pt (est.) below the key's bottom clears
  the highlight; release then inserts nothing. Moving back re-highlights.
- Release: insert the highlighted cell's text, hide the strip.
- Shift applies: on a shifted key the variants are upper-case.

Alternates (Tessera's own ordering; characters are Unicode facts):

| Key | Alternates |
|---|---|
| a | à á â ä æ ã å ā |
| c | ç ć č |
| e | è é ê ë ē ė ę |
| i | î ï í ī į ì |
| l | ł |
| n | ñ ń |
| o | ô ö ò ó œ ø ō õ |
| s | ß ś š |
| u | û ü ù ú ū |
| y | ÿ |
| z | ž ź ż |
| 0 | ° |
| - | – — • |
| / | \ |
| $ | ¢ £ € ¥ ₩ ₹ |
| & | § |
| " | „ “ ” « » |
| ' | ‘ ’ ` |
| . | … |
| ? | ¿ |
| ! | ¡ |
| % | ‰ |
| .com (url) | .net .org .edu .eu .io (est.: list from the locale) |
| 0 (phone pad) | + |

### 2.8 Shift, auto-capitalisation, caps lock

States: `Off`, `Shifted` (one-shot), `CapsLock`.

| Input | From Off | From Shifted | From CapsLock |
|---|---|---|---|
| tap shift (down) | Shifted | Off, unless this is the second tap within 350 ms (est.) of the previous shift tap → CapsLock | Off |
| double tap shift (two downs ≤ 350 ms) | → CapsLock | → CapsLock | n/a |
| character committed | Off | Off (one-shot consumed) | stays |
| shift held while other fingers type | letters typed while shift is held are upper-case; on shift up → Off if any letter was typed during the hold | same | stays |
| press shift, slide to a letter, lift | inserts upper-case letter, → Off | same | n/a |
| auto-capitalisation trigger (below) | Shifted | stays | stays |

- Caps lock can be disabled in Settings (Enable Caps Lock); then double tap
  just toggles Shifted.
- Entering CapsLock: `Haptics.selection()`.
- Labels: Off shows lower-case letters and the outline arrow; Shifted shows
  upper-case and the filled arrow; CapsLock upper-case and the filled arrow
  with bar.

Auto-capitalisation (setting Auto-Capitalization, default on; off for
email, url, secure, `ImhNoAutoUppercase`). The engine sets Shifted when the
keyboard appears or the caret moves, and after every commit, if:

- sentence mode (default): the text before the caret is empty, or ends in
  `.`, `!`, `?` (optionally followed by closing quotes/brackets) followed by
  at least one space, or ends with a newline;
- words mode (`ImhPreferUppercase`): additionally after any space.

It turns Shifted off again if the user moves the caret to a place where the
rule no longer holds. Surrounding text comes from `Qt.ImSurroundingText`;
when unknown (plain text-input v3 client without surrounding text) only the
"keyboard appears in an empty field" rule applies (est.).

### 2.9 Layer switching

- Mode key "123" (letters) → numbers layer; "ABC" → letters; "#+=" → symbols;
  "123" on the symbols layer → numbers. Switching happens **on touch-down**
  and is instant (no animation).
- **Auto-return:** after switching to numbers by tapping "123", typing a
  space, or a `'` apostrophe, or a return returns to letters. Typing digits
  or other punctuation stays. Not applied when the field's default is the
  numbers layer (`ImhPreferNumbers`).
- **Slide gesture:** press "123", slide onto a key of the numbers layer
  (which appeared on the down), lift: that character is inserted and the
  keyboard returns to letters. Same for "#+=" and for shift.
- Emoji button (bottom strip) → emoji page (2.13); its "ABC" key → letters.
- Globe button: tap → next enabled language layout (P2); long-press → list
  of languages plus "Emoji" as a menu above the button (P2).
- The hide-keyboard button calls `Qt.inputMethod.hide()` (the field keeps its
  text; focus stays where it is).

### 2.10 Delete, space, return

Delete:

- Tap: with a selection, delete the selection; else delete one grapheme
  (one emoji with modifiers counts as one).
- Hold: first repeat after 500 ms (est.), then one character every 100 ms
  (est.). After 2.0 s of holding (est.), switch to deleting **one word** per
  step every 200 ms (est.). Lift stops. The key stays highlighted while held.
- Sound and haptic only on the initial press (no per-repeat haptic).
- Right after an auto-correction (2.11), the first delete removes the
  trailing space and re-opens the word, and the predictive bar shows the
  original spelling in quotes as the left candidate.

Space:

- Inserts " ". Commits pending auto-correction first (2.11).
- **Double-space full stop:** if the user taps space twice within 600 ms
  (est.) and the character before the first space is a letter or digit,
  replace that space with ". " (setting "." Shortcut, default on; off in
  secure, email, url fields). Auto-capitalisation then engages.
- Hold 500 ms (est.) without moving more than 10 pt → trackpad (2.12).
  Moving more than 10 pt before the timer cancels the hold and the touch
  behaves like a normal space press.

Return:

- Inserts newline in multi-line fields; otherwise sends `Key_Return` to the
  field (which fires `accepted` / the app's action).
- Action labels per 2.4. Commits pending auto-correction first.
- Not repeated on hold.

### 2.11 Predictive bar, auto-correction, completions

Bar layout: 3 equal slots across the full width (each W/3), separators
between them (2.3). The **centre** slot is the primary suggestion.

Content rules:

| Situation | Left | Centre | Right |
|---|---|---|---|
| Typing a word; engine has a confident correction | the typed word in curly quotes (“teh”) | the correction (highlighted: it will be applied by space) | next candidate |
| Typing a word; it is correct or no confident correction | the typed word in quotes | best completion | next completion |
| Caret after a space (word finished) | next-word predictions (P2; until then: empty) | | |
| Empty field, caret at start | sentence starters from the locale list (est.: "I", "The", "I'm"); P2 | | |
| Just after an auto-correction (until next key) | the original word in quotes (tap = revert) | — | — |

Interaction:

- Tap a slot: replace the current word (preedit or the word before the
  caret) with that slot's text, then insert one space unless the next
  character is already a space or closing punctuation. `Haptics.selection()`.
  Tapping the quoted typed word keeps it as typed and **learns** it (never
  auto-correct it again; stored in the user dictionary).
- Slots crossfade when content changes (`Motion.fast` opacity, no movement).
- Hidden bar: pads, secure fields, `ImhNoPredictiveText`, setting Predictive
  off (then the keyboard is 279 tall).

Auto-correction (setting Auto-Correction, default on; off for secure, email,
url, `ImhNoPredictiveText`):

- Triggered when the word is finished by space, return or one of
  `. , ; : ! ?` and the centre slot is highlighted.
- Confidence rule (est.): the word is not in the dictionary or user
  dictionary, is at least 2 letters, contains no digits, no `@`, no `/`, no
  upper-case letter after the first, and the best suggestion is within edit
  distance 2 (transpositions count 1).
- The replacement preserves case pattern (Teh → The, TEH → THE).
- Never correct a word the user reverted or tapped as typed (learned list).
- Spell-check underline of misspelled words inside fields is the field
  owner's job (kit: P2).

Engine: QtVirtualKeyboard's hunspell input method (needs the hunspell plugin
and a dictionary package on the device; section 4 core task). Learned words:
`~/.local/share/tessera/keyboard/learned.txt` (est.), never written in mock or
ephemeral mode.

### 2.12 Space-bar trackpad (cursor movement)

Entering: hold space 500 ms (est.) without moving > 10 pt.

On enter:

- `Haptics.impact(Light)`.
- Every key label, the predictive bar content and the bottom-strip glyphs
  fade to 0 and key fills fade to the panel tint (opacity spring
  `Motion.snappy`): the keyboard becomes one blank pad.
- No character is inserted (the space press is consumed).

Moving (finger anywhere on screen; tracking continues outside the panel):

- In-process fields and kit apps that implement the floating-cursor
  extension: the target point = caret position at entry + finger delta x
  gain. Gain 1.0 below 300 pt/s, rising linearly to 1.8 at 1000 pt/s and
  above (est.). The real caret snaps to `positionAt(target)` every frame; a
  ghost caret (accent at 0.4 alpha, 2 pt wide, follows the unsnapped target)
  is drawn by the field owner (P2 for apps).
- Wayland clients without the extension: convert the delta to arrow keys:
  one `Key_Left/Right` per 8 pt of horizontal travel (est.), one
  `Key_Up/Down` per 22 pt of vertical travel (est.), counted from the last
  emitted step (accumulator, so slow and fast movement both work).
- Edge scrolling is the field's business: moving the caret off-screen
  scrolls the field as usual.

Selection while in trackpad mode (P1): a tap of a second finger on the
keyboard toggles "extend": further movement extends the selection (in
process: `select(anchor, pos)`; clients: Shift + arrows). `Haptics.selection()`
on toggle.

Exit: lift the (first) finger. Labels fade back (`Motion.snappy`), caret
stays, no edit menu is shown. Cancel (system touch cancel): same as lift.

### 2.13 Emoji keyboard

Reached from the bottom-strip emoji button. Same total height as the
letters keyboard with bar (323) so apps do not re-layout.

| Region | Spec |
|---|---|
| Search field (P2) | 36 pt capsule at the top, placeholder "Search emoji" |
| Section heading | 12 pt DemiBold `Theme.secondaryLabel`, upper case, 8 pt left inset, sticks to the left while its section scrolls |
| Grid | horizontally scrolling columns, 5 rows, cell 44 x 44 (est.), emoji glyph 32 pt, pages flow left to right by section; flick with normal scroll physics (no paging) |
| Category bar | 36 pt row above the bottom strip: "ABC" key (left, 44 wide), 9 category glyph buttons (frequently used, smileys and people, animals and nature, food and drink, activity, travel and places, objects, symbols, flags), delete (right); the current section's glyph has a `Theme.fill` circle behind it |
| Bottom strip | as letters (hide button) |

Behaviour:

- Tap an emoji → commit it, add it to "frequently used" (top 30, ordered by
  use count with decay; est.), stay on the emoji page.
- Tap a category glyph → scroll the grid so that section starts at the left
  edge (spring `Motion.standard`). The category highlight follows the scroll
  position.
- Long-press (450 ms, est.) on an emoji with skin-tone variants → strip with
  the 6 variants like 2.7; the chosen tone is remembered per emoji (P2).
- Key preview: none; the pressed cell shows a `Theme.fill` rounded rect.
- Emoji data: generated at build time from the Unicode `emoji-test.txt`
  (fully-qualified entries, Unicode's group order) into
  `modules/keyboard/assets/emoji.json`. Glyphs come from a freely licensed
  colour emoji font (Noto Color Emoji, SIL OFL) installed on the system;
  never ship emoji images copied from anywhere.
- Secure fields and pads hide the emoji button.

### 2.14 Presentation: show, hide, resize, overlays

Show:

- Trigger: `InputPanel.active` becomes true (a field gained focus and asked
  for the input panel).
- The panel slides up from below the screen: y from `height` to 0 relative
  to its rest position, spring `{ response: 0.38, dampingFraction: 1.0 }`
  (est.; local `KbMotion.present`, core-request to add `Motion.keyboard`).
  Under `ShellState.reduceMotion`: 150 ms opacity fade in place, no slide
  (the Motion durations already scale).
- `ShellState.keyboardVisible = true` and `ShellState.keyboardHeight =
  <target total height>` are written **when the slide starts** (apps resize
  once, in parallel with the slide; the keyboard covers the area being
  re-laid out).

Hide:

- Trigger: `InputPanel.active` becomes false. Debounce 60 ms (est.): if a new
  field focuses within that time (focus moving between two fields), do not
  hide; just switch layout.
- Slide down with the same spring. `keyboardVisible = false` and
  `keyboardHeight = 0` are written when the slide starts.
- Any visible preview, alternates strip or trackpad mode is cancelled first.

Height change while visible (bar appears/disappears, emoji page, pad vs
letters): animate the panel height with `KbMotion.present`; write the new
`keyboardHeight` immediately.

Overlays: while any of `ShellState.ccOpen`, the notification center, the app
switcher, the power menu, or `locked` is active (or their `*Progress` > 0),
the keyboard slides out of view **without** changing `keyboardVisible` /
`keyboardHeight` (the app need not re-layout) and without dropping focus; when
the overlay closes it slides back. Rationale: the keyboard's slot is z 100,
above all of these.

Home gesture: the keyboard must not accept touches that start in the bottom
`Theme.homeIndicatorHeight` (21 pt) of the screen, so the app switcher's
bottom-edge swipe (24 pt strip) keeps working with the keyboard up. The home
indicator itself must stay visible above the keyboard (shell task, section 4).

Interactive dismiss from scrolling (P2, kit): when the app's content is
dragged downward across the keyboard's top edge, the app may call
`Qt.inputMethod.hide()` on release if the drag ended inside the keyboard area
with downward velocity > 300 pt/s (est.). Finger-following dismissal needs a
protocol for the app to drive the keyboard offset and is out of scope.

### 2.15 Text fields

Kit components (apps) and the equivalent core components (shell) share one
spec. Apps must stop hand-rolling `TextInput` rows.

`KitTextField` (single line):

| Property | Default | Notes |
|---|---|---|
| `text`, `placeholder` | "" | placeholder `KitTheme.tertiaryLabel` (est.), hidden as soon as text is non-empty (not on focus) |
| `contentType` | "text" | "text", "name", "email", "url", "phone", "number", "decimal", "digits", "password", "search", "username", "oneTimeCode" → maps to `inputMethodHints` (table below) |
| `returnKey` | "default" | "default", "done", "go", "search", "send", "next", "prev", "join", "route", "continue" → `EnterKey.type` (+ kit-only label via `EnterKeyAction` where available) |
| `returnKeyAutoEnable` | true for search/send | |
| `clearButton` | "whileEditing" | "never", "whileEditing", "always"; circle 17 pt, `secondaryLabel` fill, x glyph in background colour; tap clears and keeps focus |
| `autocapitalization` | per contentType | "none", "words", "sentences", "all" |
| `autocorrection` | per contentType | bool |
| `secure` | contentType == password | `echoMode: TextInput.Password`, mask "•", last typed character visible for 1000 ms (est., `passwordMaskDelay`); no Copy/Cut in the edit menu |
| `leading` / `trailing` | null | optional items (search glyph, buttons) |
| `style` | "plain" | "plain" (inside a list row), "rounded" (36 pt high, radius 10, `KitTheme.tertiaryFill`) |

contentType → hints:

| contentType | Qt hints |
|---|---|
| text | none (sentences, autocorrect) |
| name | `ImhPreferUppercase` |
| email, username | `ImhEmailCharactersOnly` (username: `ImhNoAutoUppercase | ImhNoPredictiveText`) |
| url | `ImhUrlCharactersOnly` |
| phone | `ImhDialableCharactersOnly` |
| number / decimal | `ImhFormattedNumbersOnly` |
| digits, oneTimeCode | `ImhDigitsOnly` |
| password | `ImhHiddenText | ImhSensitiveData | ImhNoPredictiveText | ImhNoAutoUppercase` |
| search | `ImhNoAutoUppercase` (est.: keep predictions), `EnterKeySearch` |

`KitTextArea` (multi-line): same, plus `ImhMultiLine`, scrolls inside its
own Flickable or the page's, keeps the caret visible (2.16).

Shell fields (search overlay, app library search, folder rename, setup
Wi-Fi password) use the core equivalents with the same API.

### 2.16 Caret

| Metric | Value |
|---|---|
| Width | 2 pt, radius 1 |
| Height | the line's height at the caret (font ascent + descent; 21-22 pt for 17 pt body) |
| Colour | `accent` (field tint) |
| Blink | solid while typing or moving; starts blinking 500 ms (est.) after the last edit/move; period 1000 ms: 500 ms visible, 500 ms hidden, each transition a 100 ms (est.) opacity fade; under reduce motion no fade |
| Visible when | field focused and selection empty |

Keep-visible: whenever the caret moves or the field's visible height shrinks
(keyboard), the enclosing Flickable scrolls so the caret rect plus 8 pt (est.)
margin is inside the visible area (minimal scroll, spring `Motion.smooth`
unless the user is dragging).

### 2.17 Text selection gestures and handles

Gestures on an **editable** field (all touch-only; mouse keeps Qt's desktop
behaviour via `selectByMouse` limited to mouse devices):

| Gesture | Unfocused field | Focused field |
|---|---|---|
| tap | focus; single-line: caret at end of text (est.); multi-line: caret at the nearest word boundary to the tap | caret to the nearest word boundary; if the tap hits the caret (within 22 pt) toggle the caret edit menu; if a selection exists, collapse it to the tap position |
| double tap (2nd tap ≤ 300 ms, ≤ 20 pt from the first; est.) | focus + select the word under the finger | select the word (whitespace: select the run of whitespace) + edit menu |
| triple tap | select the paragraph | same |
| long press (500 ms, est.) | focus + caret drag with loupe | caret drag with loupe; release → caret edit menu |
| touch down on the caret (22 pt hit radius) and move > 4 pt | n/a | caret follows immediately with loupe, no delay |
| touch down on a selection handle and move | n/a | drag that handle with loupe |
| pan anywhere else | scrolls the content; never selects | scrolls; hides the edit menu while scrolling |

On **read-only selectable** text (labels the app opts in, trashed notes,
message bubbles): long press selects the word + handles + menu (Copy, Select
All, Share); double tap does the same; taps elsewhere clear the selection.

Caret drag: the caret snaps to the character boundary nearest to the finger
point raised by an offset so the finger does not hide it (target = finger y -
30 pt, est.). Drag near the visible edge (within 24 pt, est.) auto-scrolls at
a speed proportional to the depth, up to 600 pt/s (est.).

Selection appearance:

| Element | Value |
|---|---|
| Highlight | accent at 0.25 alpha (light), 0.35 (dark) (est.), rects per line, text colour **unchanged** (never set `selectedTextColor` to a different colour) |
| Handle bar | 2 pt wide, accent, height = line height at that end |
| Start knob | circle 10 pt (est.), accent, centred on the bar's top end |
| End knob | same, on the bar's bottom end |
| Hit area | 44 x 44 pt centred on the knob, extended to cover the whole bar |

Handle drag:

- On press, remember the offset between finger and the handle's text anchor
  point; keep it during the drag (no jump).
- Character granularity. The selection can never be empty: the dragged
  handle stops one character from the other end (handles never cross).
- Loupe shows at the dragged end; edit menu hides during the drag and comes
  back on release.
- Auto-scroll as for caret drag.

### 2.18 Loupe (magnifier)

| Metric | Value |
|---|---|
| Shape | capsule 120 x 44 pt, radius 22 (est.) |
| Magnification | 1.25x (est.) |
| Border | 0.5 pt `separator`, shadow y 4, blur 14, black 0.2 (est.) |
| Position | horizontally centred on the caret (or dragged handle) x, clamped 8 pt inside the window; bottom edge 10 pt above the top of the caret line (est.); never covers the finger |
| Content | live copy of the field's content around the caret, magnified, including the caret / handle itself; background = field background |
| Appear | from the caret point: scale 0.4 → 1 and opacity 0 → 1, spring `{ response: 0.25, dampingFraction: 0.8 }` (est.) |
| Follow | x follows the caret with `Motion.interactive` (it glides between snapped positions, never jitters) |
| Disappear | shrink back to the caret, `Motion.fast` |
| Reduce motion | fade only |

Implementation hint: `ShaderEffectSource { sourceItem: <content>; sourceRect:
<rect around caret>; live: true }` scaled into a clipped capsule. In the
software renderer (tests) it may render without effects; it must not warn.

### 2.19 Edit menu

A horizontal capsule of commands above (or below) the selection or caret.

| Metric | Value |
|---|---|
| Height | 40 pt (est. from figure ratio), corner radius 20 (full capsule) |
| Background | `Material { kind: "chrome" }` (apps: kit material equivalent), shadow y 4, blur 16, black 0.15 (est.) |
| Item | label `callout` (16 pt), horizontal padding 14 pt (est.) |
| Separators | 1 x 18 pt `separator`, between items |
| Disabled item | `tertiaryLabel`, not tappable |
| Overflow | when items do not fit in W - 16, the last slot is a 32 pt circle with a right chevron (`fill` background, est.); tapping it expands the menu into a vertical list (context-menu style, rows 44 pt) in place |
| Pressed item | `fill` background behind the item |

Contents and order:

| Context | Items |
|---|---|
| Caret, field non-empty | Select, Select All, Paste* |
| Caret, field empty | Paste* (no menu at all if the clipboard is empty) |
| Selection, editable | Cut, Copy, Paste*, Select All (if not everything is selected), Share… (apps) , then app items |
| Selection, read-only | Copy, Select All, Share… |
| Secure field | Paste* only (no Cut / Copy / Share) |

\* Paste only when the clipboard holds text (`canPaste`).

Actions: Cut → clipboard, delete, caret, menu closes. Copy → clipboard,
selection and handles stay, menu closes. Paste → replace selection / insert
at caret, caret after the pasted text, menu closes. Select → select the word
at or before the caret, menu re-opens for the selection. Select All → select
all, menu re-opens. No confirmations (undo exists).

Placement:

- Horizontal centre: the caret x, or the centre of the selection's bounding
  box restricted to the visible lines; clamped to [8, W - 8 - width].
- Vertical: bottom edge 8 pt above the selection top (above the start
  knob); if that would cross the window top safe area (status bar for shell
  fields), place it 8 pt below the selection bottom (below the end knob);
  if the selection is taller than the visible area, centre it in the visible
  area. Never under the keyboard.
- No pointer arrow.

Motion: appear scale 0.9 → 1 + opacity, spring `{ response: 0.3,
dampingFraction: 0.85 }` (est.); disappear opacity `Motion.fast`. Hides
during scroll and handle/caret drag; re-appears 150 ms (est.) after the
scroll settles if the selection is still visible.

Dismiss: tap outside (the tap also performs its normal action), any typing,
field losing focus, Escape key.

### 2.20 Undo and redo (P2)

- Three-finger swipe left = undo, right = redo; three-finger double tap =
  undo (est. thresholds: 3 touches, horizontal travel ≥ 60 pt, ≤ 400 ms).
- Feedback: a small capsule at the top centre of the window, 32 pt high,
  "Undo" / "Redo" with a curved-arrow glyph, chrome material, shown for
  800 ms (est.), fade.
- The field's own undo stack (`TextInput.undo()/redo()`); typing groups by
  word.

### 2.21 Haptics and sounds

| Event | Haptic (if `keyboard.haptics` on) | Sound (if `sound.keyboardClicks` on) |
|---|---|---|
| Character / space key down | `Haptics.selection()` | "letter" click |
| Delete down | `Haptics.selection()` | "delete" click (lower) |
| Shift, mode, return, emoji, globe down | `Haptics.selection()` | "modifier" click |
| Caps lock engaged | `Haptics.selection()` | — |
| Alternates strip appears / highlight changes | `Haptics.selection()` | — |
| Trackpad mode entered | `Haptics.impact(Light)` | — |
| Candidate tapped | `Haptics.selection()` | "letter" click |
| Delete auto-repeat | none | none |

Sounds: three short original clicks (generated, < 30 ms, 48 kHz WAV) in
`modules/keyboard/assets/sounds/`, played with low-latency `SoundEffect`
(QtMultimedia) on touch-**down**. Respect the system silent state if one
exists in services. Defaults (Vera 0.6.1): clicks **off** and keyboard haptics
**off** (keyboard, Phone keypad, passcode pads); both are one switch away in Settings.

### 2.22 Accessibility

- Every key is an `Accessible.Button` with a name: the character ("q",
  "Q" when shifted), or "Shift", "Caps Lock", "Delete", "Space", "Return" /
  its label, "Numbers", "Letters", "Symbols", "Emoji", "Next keyboard",
  "Hide keyboard". Candidates: "Suggestion: <word>".
- `objectName`s for tests: panel `keyboardView`, bar `predictiveBar`, keys
  `key_<id>` (`key_q`, `key_shift`, `key_delete`, `key_space`, `key_return`,
  `key_mode`, `key_symbols`), candidates `candidate_0..2`, preview
  `keyPreview`, alternates `alternatesStrip`, emoji grid `emojiGrid`,
  bottom buttons `emojiButton`, `hideButton`.
- Reduce motion: fade instead of slide (2.14), no loupe scale, no caret
  fade.
- Bold text: key labels Medium.
- Increase contrast (if Tessera gains it): key fills get a 1 pt `separator`
  border.
- RTL: letter layouts of RTL languages are mirrored by their own layout file;
  the function keys keep their positions (shift left, delete right). LTR
  layouts never mirror.

### 2.23 Settings

Keys in `settings.json` (core adds them to `LiveSettings`; Settings app shows
them under General > Keyboard, and Sounds & Haptics):

| Key | Default | Effect |
|---|---|---|
| `keyboard.autoCapitalization` | true | 2.8 |
| `keyboard.autoCorrection` | true | 2.11 |
| `keyboard.checkSpelling` | true | kit spell underline (P2) |
| `keyboard.capsLock` | true | 2.8 |
| `keyboard.predictive` | true | bar shown |
| `keyboard.smartPunctuation` | true | curly quotes, "--" → "—" (P2) |
| `keyboard.characterPreview` | true | 2.6 |
| `keyboard.periodShortcut` | true | 2.10 double-space |
| `keyboard.haptics` | false | 2.21 |
| `sound.keyboardClicks` | true | exists |
| `keyboard.languages` | ["en_US"] | globe button when > 1 (P2) |

All apply live (no restart), like `sound.keyboardClicks` today.

### 2.24 Edge cases

- **Field changes type while the keyboard is up** (focus moves from an email
  field to a password field): swap layout instantly, animate height, reset
  shift state, cancel previews/strip/trackpad.
- **Field loses focus during a gesture** (app closes): cancel everything,
  hide.
- **Rotation**: the shell is portrait only; landscape keyboard is out of
  scope (P2 when the shell rotates).
- **Physical keyboard attached** (P2): hide the on-screen keyboard and show
  only the predictive bar docked at the bottom.
- **Lock screen**: the passcode uses its own keypad; the keyboard must not
  appear for lock-screen fields unless the lock screen asks (text
  passwords, P2).
- **Very long candidate**: shrink to 0.8 x, then elide right.
- **Fast typing with rollover** (2.5): text order is the order of
  touch-downs, never the order of lifts.
- **Touch starts in the app and slides onto the keyboard**: ignored by the
  keyboard (touch belongs to the app).
- **Clipboard empty / non-text**: no Paste item.
- **Selection extends beyond the visible area**: handles of off-screen ends
  are hidden; menu centred in the visible part.
- **Preedit active and the caret is moved by touch**: commit the preedit
  first (no lost characters).
- **Emoji with ZWJ sequences / flags**: delete removes the whole cluster.
- **Mock mode** (`TESSERA_MOCK=1`): everything renders; no dictionary needed
  (candidates come from a small built-in word list, est. 2000 words, so
  screenshots show a populated bar).

---

## 3. Current Tessera vs spec

Probed on 2026-12-01 with the prebuilt binaries in
`.claude/worktrees/trunk/build/bin` (`tessera-shot`, `apps/tools/app-shot.sh`)
and by reading the code. Screenshots under `/tmp/spec-keyboard/`.

### 3.1 What exists

- `modules/keyboard/qml/Keyboard.qml` (29 lines, marked STUB): a stock
  QtVirtualKeyboard `InputPanel` docked at the bottom, sliding with
  `SpringBehavior { preset: Motion.smooth }`, writing `keyboardVisible` and
  `keyboardHeight`; `clicksEnabled` follows `sound.keyboardClicks` live.
- `modules/keyboard/tests/tst_keyboard.qml`: two tests (hidden until needed;
  clicks flag follows settings).
- `modules/keyboard/tests/client/main.cpp`: a minimal Wayland client with a
  focused `TextInput` meant for an end-to-end test.
- `modules/appswitcher/qml/AppWindowLayer.qml`: shrinks the focused app by
  `ShellState.keyboardHeight` and routes Qt/text-input focus to the focused
  surface (`appInputAllowed` = not locked, not search, not switcher-dropped).
- `apps/kit/qml/SearchField.qml`: a search capsule with clear and Cancel; no
  general text field component exists. Apps hand-roll fields
  (`contacts/FormField`, `calendar/FieldRow`, `settings/FieldRow`,
  `files/NameField`, `reminders/LineInput`, `notes/EditorPage`,
  `messages/InputBar`, `browser/AddressBar`, ...), most with
  `selectionColor: KitTheme.accent` and ad-hoc hints.
- `shell/main.cpp` sets `QT_IM_MODULE(S)=qtvirtualkeyboard`;
  `shell/Compositor.qml` installs text-input v2, v3 and qt-text-input-method.

### 3.2 Broken when run

1. **The keyboard never appears on the dev host.** `tessera-shot --state
   '{"searchOpen":true}'` then tapping the search field at (150, 67):
   `ShellState.keyboardVisible=false`, `keyboardHeight=0`,
   `Qt.inputMethod.visible=false`. Root cause (already in
   `docs/core-requests/keyboard.md` §1, still open, "deferred (packaging)"):
   `platforminputcontexts/libqtvirtualkeyboardplugin.so` is not installed
   (`qt6-virtualkeyboard-plugin` missing; only `compose` and `ibus` plugins
   present). Consequence: no keyboard behaviour is exercised by any ctest or
   screenshot, on this host or in CI.
2. **README screenshot recipe is wrong.** `modules/keyboard/README.md`
   taps `[196,90]`, which is just below the search field (field spans about
   y 48-88 pt), and the `keyboard-numbers.png` command is identical to
   `keyboard.png` (no step presses the numbers key). `modules/keyboard/screens/`
   is empty: none of the three required screenshots exists.
3. **Stock keyboard look when forced on.** Forcing `InputPanel.active = true`
   in a harness (`/tmp/spec-keyboard/Force.qml`, `forced.png`):
   - dark charcoal panel while the system is in light mode (ignores
     `ShellState.darkMode`);
   - 123 pt tall for the full 393 pt width (spec 323 / 279); keys about
     28 pt tall (spec 42), square-ish caps, generic font instead of Inter,
     small labels;
   - no predictive bar, no previews in Tessera style, a globe key and a
     "hide keyboard" key inside the bottom row, a "!?" secondary label on
     the period key;
   - the bottom row sits flush with the screen bottom: it covers the
     home-indicator strip and would swallow the home gesture (keyboard slot
     z 100 is above the app switcher's edge area at z 30).
4. **End-to-end test hook missing.** `tests/client/main.cpp` and core-request
   §2 describe `TESSERA_KEYBOARD_SELFTYPE` handled by `Keyboard.qml`; the
   hook does not exist, and no ctest launches `tessera-keyboard-client`.
5. **Keyboard above Control Center (by inspection, unverifiable on this host).**
   `AppWindowLayer.appInputAllowed` ignores `ccOpen`, the notification center
   and the power menu, and the keyboard slot is z 100: with a focused app field,
   pulling Control Center down would leave the keyboard drawn on top of it.
6. **Touch text interaction in apps is desktop-style.** Notes editor via
   `app-shot.sh` (mouse events; `notes-lp1.png`, `notes-drag.png`,
   `notes-lp.png`):
   - long-press in the body only moves the caret: no loupe, no edit menu;
   - press-drag across text creates a selection instead of scrolling;
   - double-click selects a word with no handles and no edit menu;
   - there is **no Cut / Copy / Paste UI anywhere** on touch;
   - the selection is painted as an opaque accent block with white text
     (`selectedTextColor: "white"` in `apps/notes/qml/EditorPage.qml`), which
     reveals the hidden checklist markup "- [ ]" as white glyphs over the
     checkboxes.
7. **Return key types barely used.** Only `browser/AddressBar` (Go),
   `kit/SearchField` (Search), `notes/NameSheet`, `files/NameField`,
   `reminders/LineInput` set `EnterKey.type`; the shell's search overlay field
   sets none (spec: Search), and most email/phone/url fields set no matching
   content hints (contacts `FormField` passes hints but adds
   `ImhNoPredictiveText` everywhere).

### 3.3 Missing (not broken, just absent)

Everything in 2.2-2.13 (Tessera layouts, metrics, style, previews,
alternates, shift state machine, auto-capitalisation, auto-return, delete
repeat, double-space full stop, predictive bar, auto-correction, trackpad,
emoji page, return key labels, pads), 2.14's overlay and home-gesture rules,
kit and core text fields with caret, handles, loupe and edit menu
(2.15-2.19), undo gestures (2.20), key sounds (the flag exists, no sound) and
key haptics (2.21), keyboard settings beyond clicks (2.23), accessibility
names (2.22).

### 3.4 Wrong by design in the current stub

- `keyboardHeight` mirrors `panel.height` live; it must be the settled target
  height written at the start of the slide (2.14).
- `Motion.smooth` (response 0.5) is slower than the reference slide; use the
  dedicated preset (2.14).
- QtVirtualKeyboard's own layouts/styles are not a viable base for the
  touch model (2.1 rule 2); the stub's approach must be replaced, keeping the
  hidden `InputPanel` as host.

---

## 4. Implementation tasks

Ownership follows AGENTS.md: each task touches one directory. Tasks for
`modules/core`, `shell` or packaging are written as core-requests by the
module that needs them and implemented by the owner.

### P0 (broken, or core to the feel)

**K1. modules/core (+ packaging owner): ship the input-context plugin and dictionaries. S**
- Add `qt6-virtualkeyboard-plugin` (Debian/Ubuntu dev host, CI) and
  `qt6-qtvirtualkeyboard`, `hunspell`, `hunspell-en-us` (est. package name),
  `font-noto-emoji` to the postmarketOS depends; document in
  `docs/HOST-DEPS.md` / `docs/TESTING.md`.
- One startup warning when `QT_IM_MODULE=qtvirtualkeyboard` is requested but
  `Qt.inputMethod` cannot reach the plugin (a public-API probe is enough:
  `typeof InputContext === "undefined"` from a tiny QML check, or attempt
  `QInputMethod::show()` and read back).
- Acceptance: on the dev host, `tessera-shot --state '{"searchOpen":true}'
  --script '[{"tap":[150,67]},{"wait":600},{"expect":{"keyboardVisible":true}}]'`
  exits 0.

**K2. modules/keyboard: Tessera keyboard view and engine (letters, numbers, symbols). L**
- Spec 2.1-2.4, 2.9, 2.22. Hidden `InputPanel` host; `KeyboardView` +
  `KeyboardEngine` (C++ or QML, testable without the plugin); layouts as
  data (JSON or QML models) in `modules/keyboard/qml/layouts/`; metrics
  computed from width; style tokens local (`KbStyle`), light/dark; panel
  Material; bottom strip; home-indicator strip not interactive; public test
  props `previewVisible`, `previewHints`, `previewEnterKey`, `previewLayer`.
- Writes only `keyboardVisible`, `keyboardHeight` (target height).
- Tests (`tst_keyboard.qml`): geometry (key_q x = 3, width 33.3 ± 0.1;
  key_space width 191 ± 0.5 at 393; total height 323 / 279); each layer's key
  set; mode key switching on press; no dead zones (sample a 2 pt grid over the
  key area, every point maps to a key); bottom 21 pt does not accept touches;
  dark/light fills follow `ShellState.darkMode`.
- Screens (scale 2): `keyboard.png`, `keyboard-dark.png`,
  `keyboard-numbers.png`, `keyboard-symbols.png`, made with
  `tessera-shot --component Tessera.Keyboard/Keyboard --props
  '{"previewVisible":true,"previewLayer":"numbers"}'` until K1 lands, then
  with a real focused search field.

**K3. modules/keyboard: touch model, previews, sounds and haptics. M**
- Spec 2.5, 2.6, 2.21. Commit on lift, slide correction, rollover, cancel
  above panel, previews with unclipped balloons and edge asymmetry, pressed
  fills, original click sounds in `assets/sounds/` (state "original work"),
  `keyboard.haptics` gate (temporary local default false until K12 lands).
- Tests: press q, move to w, release → "w" committed; press a then press s
  before releasing a → "as"; release 30 pt above panel → nothing; preview
  visible on press with `objectName: "keyPreview"`, x within screen for
  `key_q` and `key_p`; delete/shift have no preview.
- Screens: `keyboard-preview.png` (finger held on `g`), via
  `{"press":[...]}` + `{"shot":...}`.

**K4. modules/keyboard: shift state machine, auto-capitalisation, auto-return, delete repeat, double-space. M**
- Spec 2.8, 2.9 (auto-return, slide gesture), 2.10.
- Tests: field empty → shifted on show; "Hi. " → shifted; double tap shift
  → caps lock (`key_shift` state "capsLock"); 123, "5", space → back to
  letters; hold delete 2.5 s on "one two three four" deletes words; "word" +
  space + space within 600 ms → "word. ".
- Screens: `keyboard-capslock.png`.

**K5. modules/keyboard: keyboard types and return key. M**
- Spec 2.4 tables: number pad, decimal pad, phone pad (two pages), email,
  url (no space), web search, secure; return labels and action styling;
  auto-enable.
- Tests: for each hint → expected layer/key ids; `EnterKeySearch` →
  `key_return` text "Search" and action style; empty field + auto-enable →
  return disabled.
- Screens: `keyboard-numpad.png`, `keyboard-phonepad.png`,
  `keyboard-email.png`, `keyboard-url.png`.

**K6. modules/keyboard: presentation, overlays, end-to-end hook, README. S**
- Spec 2.14: `KbMotion.present` spring, debounce, target-height writes,
  slide away while CC / notification center / switcher / power / lock is up
  (without touching `keyboardVisible`), cancel gestures on hide.
- Implement `TESSERA_KEYBOARD_SELFTYPE` (core-request §2) and register a
  compositor ctest (via `scripts/run-nested.sh`) that types into
  `tessera-keyboard-client`; QSKIP when the plugin is absent.
- Fix README commands (tap the field at y 67; numbers shot taps `key_mode`).
- Tests: `ccOpen = true` → `keyboardView` y off-screen and
  `keyboardHeight` unchanged; reduce motion → no slide.
- tessera-shot check: `--state '{"searchOpen":true}' --script
  '[{"tap":[150,67]},{"wait":600},{"expect":{"keyboardVisible":true}},
  {"state":{"ccOpen":true}},{"wait":600},{"expect":{"keyboardVisible":true}}]'`
  plus a screenshot `keyboard-under-cc.png` showing CC with no keyboard on top.

**K7. shell: keep the home indicator above the keyboard. S** (core-owned
`shell/Main.qml`; core-request from keyboard)
- Either draw the home indicator in a layer above z 100 or let the keyboard
  host a non-interactive indicator bound to the app switcher's state.
- Acceptance: with the keyboard up, the home indicator is visible and a
  bottom-edge swipe from y 845 goes home (`tessera-shot --windows notes`
  focused field script + `{"expect":{"appVisible":false}}`).

**K8. apps/kit: KitTextField, KitTextArea, caret and selection painting. M**
- Spec 2.15, 2.16, selection appearance of 2.17. contentType → hints,
  returnKey, clear button, secure field, placeholder rules, caret blink,
  keep-caret-visible, highlight that keeps text colour.
- Tests (`apps/kit/tests`): contentType "email" → `inputMethodHints` has
  `ImhEmailCharactersOnly`; clear button clears and keeps focus; caret
  solid while typing then blinking; `selectedTextColor` equals text colour.
- Screens: kitgallery `kit-textfields.png`, `kit-textfields-dark.png`.

**K9. apps/kit: touch selection gestures, handles and loupe. L**
- Spec 2.17, 2.18: tap/double/triple/long-press, caret drag, handle drag with
  offset, no crossing, auto-scroll, pan scrolls, read-only selection mode,
  mouse keeps desktop selection.
- Tests: double tap on "hello world" at "world" → selection 6..11 and two
  handles visible; drag end handle left past the start → selection length ≥ 1;
  long press → `loupe` visible, release → loupe hidden and caret moved; a
  vertical drag in a KitTextArea scrolls and does not select.
- Screens: `kit-selection.png`, `kit-loupe.png` (app-shot with
  `{"longpress":...}` + `"release": false` style drag).

**K10. apps/kit: edit menu and clipboard. M**
- Spec 2.19: items per context, placement above/below, overflow chevron,
  actions, dismissal, motion.
- Tests: caret + empty clipboard + non-empty field → items [Select, Select
  All]; after Copy, Paste appears; secure field → no Copy; menu y is above the
  selection unless the selection is within 48 pt of the window top.
- Screens: `kit-editmenu.png`, `kit-editmenu-dark.png`.

### P1

**K11. modules/keyboard: predictive bar and auto-correction. L**
- Spec 2.11 (bar, tap to accept, quoted typed word, learned words,
  auto-correct on boundary with case preservation, revert by delete);
  built-in mock word list for `TESSERA_MOCK=1`.
- Tests (mock list): type "teh" → candidate_1 "the" highlighted; space →
  field "the "; delete → "the" with candidate_0 "“teh”"; tap it → "teh "
  and learned; secure field → bar hidden and height 279.
- Screens: `keyboard-predictive.png`.

**K12. modules/core: keyboard settings keys and tokens. S**
- `LiveSettings` keys from 2.23; `Motion.keyboard` preset
  `{ response: 0.38, dampingFraction: 1.0 }`; optional `Theme.keyboard`
  colour tokens (2.3). Update `docs/SETTINGS-KEYS.md`.
- Tests: `core.tst_livesettings` new keys apply live.

**K13. apps/settings: Keyboard settings page and Keyboard Haptics toggle. S**
- General > Keyboard with the toggles of 2.23; Sounds & Haptics gets
  "Keyboard Haptics" next to "Keyboard Clicks".
- Tests: toggles write the keys; screens `settings-keyboard.png`.

**K14. modules/keyboard: long-press alternates. M**
- Spec 2.7 (timing, placement, highlight by x, cancel band, table).
- Tests: hold e 500 ms → `alternatesStrip` with 8 cells (base + 7); the strip
  grows to the right for `e` (left half), so moving right by 2 cell widths and
  releasing inserts "é"; moving down 60 pt instead → release inserts nothing.
- Screens: `keyboard-accents.png`.

**K15. modules/keyboard: space-bar trackpad. M**
- Spec 2.12: hold detection, blank-pad visual, gain curve, in-process
  positionAt path, arrow-key accumulator path for clients, two-finger extend.
- Tests: in-process TextInput "abcdef" caret 0; hold space 600 ms, move
  +40 pt → caret moved right (> 0), no space inserted; labels opacity 0 while
  held, 1 after release.
- Screens: `keyboard-trackpad.png`.

**K16. modules/keyboard: emoji page. L**
- Spec 2.13: data generator from Unicode `emoji-test.txt` (build-time
  script under `modules/keyboard/tools/`), grid, categories, frequently used,
  ABC/delete. Needs K1's emoji font.
- Tests: tap emoji → committed; tap "food" category → grid contentX at the
  section start; frequently used updated.
- Screens: `keyboard-emoji.png`, `keyboard-emoji-dark.png`.

**K17. modules/core: shell-side text interaction. L** (core-owned; requested by
search, applibrary, homescreen, setup, keyboard)
- Same as K8-K10 for in-process shell fields (caret, handles, loupe, edit
  menu) plus the floating ghost caret for the trackpad (2.12), as public
  core components (`TextField`, `TextInteraction`).
- Tests in `modules/core/tests`.

**K18. apps/kit: keyboard-aware scrolling and return-key flow. M**
- Spec 2.15-2.16: caret kept 8 pt above the keyboard after the window
  shrinks; `returnKey: "next"` moves focus to the next `KitTextField` in
  the page; P2 hook for release-to-dismiss (2.14).
- Tests: a page with 10 fields, focus the last, window height reduced by
  323 → its rect inside the visible area.

**K19. apps/notes: adopt kit text interaction, fix selection colours. S**
- Remove `selectedTextColor: "white"`, use the kit highlight; long-press
  and double-tap behave per 2.17; checklist markup stays hidden when
  selected.
- Screens: `notes-selection.png`.

**K20. apps/contacts: correct content types for fields. S**
- Email → contentType "email", phone → "phone", URL → "url", names →
  "name"; stop forcing `ImhNoPredictiveText` on every field.
- Tests: field hints per row type.

### P2

**K21. modules/keyboard: languages and globe button. M** — 2.9 globe, language
name on space for 1.5 s after switching (est.), per-language layouts and
dictionaries, long-press language list.

**K22. modules/keyboard: next-word prediction, sentence starters, smart punctuation. M** —
2.11 rows 3-4; 2.23 smart punctuation; small on-device bigram model from
the learned text (never in mock/ephemeral).

**K23. apps/kit: undo/redo gestures and HUD. M** — 2.20.

**K24. modules/search: search field traits. S** — `EnterKey.type:
Qt.EnterKeySearch` and return-key auto-enable on the overlay field;
App Library search the same (separate task in `modules/applibrary`).

**K25. apps/messages: message field. S** — multi-line field via
`KitTextArea`, predictive on, emoji button visible, Send button outside the
keyboard stays the action (return inserts newline).

**K26. apps/browser: address bar. S** — contentType "url" with web-search
fallback (2.4 web search layout when the text is not URL-like is not
possible mid-edit; keep url layout), Go return, select-all on focus.

**K27. apps/kit: interactive keyboard dismiss on scroll. S** — 2.14 last
paragraph, opt-in `KitPage.keyboardDismiss: "onDrag" | "interactive"`.
