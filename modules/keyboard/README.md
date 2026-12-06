# Tessera.Keyboard (keyboard)

On-screen keyboard for shell text fields and Wayland clients (text-input v2/v3 and
qt-text-input-method), drawn by Tessera in the compositor process. Behaviour spec:
`docs/specs/keyboard.md` (sections 2.1-2.14, 2.21-2.24).

Status: **implemented** - Tessera-drawn keys (letters, numbers, symbols, email, url, web
search, number / decimal / phone pads), commit-on-lift touch model with slide correction
and rollover, key previews, long-press alternates, shift / caps lock / auto-capitalisation,
auto-return, delete repeat (characters, then words), double-space full stop, predictive bar
with auto-correction and revert, space-bar trackpad, emoji page, original click sounds,
optional haptics, overlay-aware presentation.

## Owner scope

The agent owning this module may edit only:

- `modules/keyboard/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/keyboard.md` (requests for changes in core, the shell or other modules)

Shell slot: `keyboard` (z 100).

## Architecture

```
Keyboard.qml            slot root; hidden InputPanel (input-context host, `active` = "a field wants
                        the keyboard"); routes engine output to InputContext or to `target`;
                        presentation spring; ShellState writes; sounds; haptics
 ├─ KeyboardEngine (C++) layouts + geometry from width, per-touch state machine, shift / caps /
 │                       auto-cap, layers + auto-return, delete repeat, double space, alternates,
 │                       trackpad (positionAt offset or arrow keys), candidates + auto-correction
 │   └─ WordPredictor    built-in frequency list (assets/words), + /usr/share/hunspell/<lang>.dic
 │                       outside mock, learned words (~/.local/share/tessera/keyboard/learned.txt)
 ├─ KeyboardView         Material panel, PredictiveBar, KeyCap x N, strip buttons, KbBalloon preview,
 │                       alternates strip, EmojiPage; one MultiPointTouchArea -> engine
 └─ EmojiData (C++)      assets/emoji.json (tools/gen-emoji.py from Unicode emoji-test.txt),
                         frequently used with decay (~/.local/share/tessera/keyboard/emoji-usage.json)
```

Output never goes through QtVirtualKeyboard's layouts or input methods. How an edit goes out
depends on the focused client's text-input protocol (`KeyboardEngine.focusProtocol()`):

| Field | Text | Delete | Return, arrows |
|---|---|---|---|
| in-process (shell fields) | `InputContext.commit(text)` | `commit("", -n, n)` once the field has echoed an edit, else Backspace keys | `sendKeyClick` |
| Qt client (`qt_text_input_method_v1`: every Tessera app) | **one key event carrying the text** (`sendKeyClick(key, text)`); emoji as an input method event written to the client's protocol object (`KeyboardEngine.commitToQtClient`) | Backspace key events | key events |
| text-input v2 / v3 (GTK, terminals, ...) | `commit(text)` -> `commit_string` | `delete_surrounding_text` only when `surroundingDeleteSafe()`, else Backspace keys | key events; on v3 Return is the real keyboard key (no text) |

Why:

- **Qt's compositor blocks on the Qt protocol.** `QWaylandQtTextInputMethod::sendInputMethodEvent`
  sends the event and then spins `processEvents()` until the client has answered. Every key typed
  into a Tessera app stopped the shell's GUI thread for as long as the app needed to handle it (and
  ran the event loop recursively inside the key handler; a second key in that time was dropped with
  "Input method event sent while client is updating"). With a client that takes 150 ms per key the
  shell spent 142 ms per key inside the touch handler (worst 2.1 s) and lost characters. Key events
  on the same protocol are not answered, so text now goes out as key events: 1 ms per key, whatever
  the client does. `TESSERA_KEYBOARD_QT_IM_EVENTS=1` brings the old path back for comparison.
- **Qt's compositor loses input method events for Qt clients once a text-input-v3 object exists.**
  `QWaylandInputMethodControl::inputMethodEvent` picks the seat's `QWaylandTextInputV3` whenever
  there is one, without looking at the protocol of the focused client; for a Qt-protocol client
  that object has no resource and the event is dropped. The object is created by the first v3
  client of a session (foot, any GTK app): from then on no typed character reached any Tessera
  app until the shell was restarted, only keys did. (`TESSERA_KEYBOARD_QT_IM_EVENTS=1 ctest -R
  keyboard.e2e_selftype` shows it: the v3 object exists from the start now.) Key events are routed
  by the client's protocol and are not affected; the one thing a key event cannot carry (emoji:
  Qt's text items do not insert a key's text that starts with half a surrogate pair) is written to
  the client's `qt_text_input_method_v1` object directly, as a plain commit.
- **A terminal needs real keys.** foot (and any client that never calls `set_surrounding_text`)
  ignores `delete_surrounding_text`; Qt's compositor answers "surrounding text" for every v3 client
  (empty, or still the previous client's), so the keyboard believed it could delete that way and
  Backspace did nothing after the first typed character. A deletion now goes out as "delete
  surrounding text" only when the owner has echoed one of our edits since it got the keyboard and
  its text matches ours (`surroundingDeleteSafe()`); in every other case as Backspace key presses
  (one per grapheme), which every client understands.
- **The owner answers later.** With `asynchronous` (everything behind the input context) the engine
  keeps the text it expects after each of its own edits (`m_pendingEchoes`). A report equal to one
  of them is an echo of that edit and never takes a newer edit back; text and caret of one report are
  handled together; a report that matches nothing while edits are on their way is taken only after
  the owner has been quiet for 250 ms. The predictive bar is looked up 30 ms after the key went out
  (and at once before a boundary that may apply a correction), not in front of it.
- The shell creates the seat's text-input-v3 object at start (`shell/src/textinputprimer.*`): Qt
  creates it with the first client that asks, and a surface that existed before never got the
  keyboard (the first GTK app of a session).

Local tokens: `KbStyle` (colours, metrics, type), `KbMotion` (`present` spring, fades),
`KbSettings` (`keyboard.*` keys of settings.json, read through `SettingsStore` until core adds
them to `LiveSettings`). Glyphs (shift, caps lock, delete, return, emoji, globe, microphone, hide keyboard,
emoji categories) are original line drawings in `qml/KbGlyphs.js`. Clicks are original,
generated by `tools/gen-clicks.py` into `assets/sounds/`.

## Dictation (microphone button)

The bottom right of the strip is a microphone (it replaced the hide-keyboard button; the
keyboard still hides when the field loses focus). Tap it to dictate into the focused field, tap
again to stop: the recognised words are typed with a separating space, capitalised when shift is
on, lower-cased when the recogniser writes ALL CAPS. While listening the button is an accent
circle and the strip shows "Listening", then the words heard so far (`dictationHint`). Hidden in
password fields and on the pads.

- Touch area: exactly the drawn 40 pt circle (`engine.micButtonRect`, hit-tested as a circle by
  `KeyboardEngine`). The touch must start and end on it: taps beside it, swipes that start
  elsewhere and presses that slide off do nothing.
- Engine: `engine.dictation` (`KbDictation`, C++) drives the object registered as
  `Registry.object("VoiceEngine")` (modules/voice, on-device sherpa-onnx; no build or import
  dependency), or any object set as `dictation.voice` (tests use a stand-in). States
  `idle` / `listening` / `unavailable`. Without an engine, or when it is not available (no models,
  no microphone), a tap shows "Dictation is not available" (or the engine's `errorString`) for
  2.5 s with an error haptic and types nothing. Hiding the keyboard cancels a running dictation;
  results the assistant asked for are ignored (only a listen this keyboard started counts).

## Public QML API (`import Tessera.Keyboard`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Keyboard**
  - child objectName: `inputPanel` (hidden QtVirtualKeyboard `InputPanel`, never drawn)
  - `clicksEnabled` (bool, read-only): `sound.keyboardClicks`, live
  - `hapticsEnabled` (bool, read-only): `keyboard.haptics`, live (default off)
  - `previewVisible` (bool), `previewHints` (int, Qt input method hints), `previewEnterKey`
    (int, `Qt.EnterKey*`), `previewLayer` ("letters" | "numbers" | "symbols" | "emoji"),
    `previewReturnAutoEnable` (bool): tool / test hooks that show the keyboard as if such a
    field were focused (tessera-shot, QML tests, hosts without the plugin)
  - `target` (Item): an in-process `TextInput` / `TextEdit` that receives the keys and
    provides the text around the caret instead of the input context (tests, tools)
  - `forceDark` (bool): dark keyboard regardless of `ShellState.darkMode` (shell fields over dark content).
    Also dark while `ShellState.searchOpen` (the search overlay is always a dark veil), and while
    the focused in-process field has a truthy `keyboardDark` property
  - `presented` (bool, read-only): a field has the keyboard (debounced 60 ms)
  - `warmedUp` (bool, read-only): the boot-time warm-up draw is done (tests)
  - `overlayHidden` (bool, read-only): slid away under an overlay
  - `engine`, `view`, `emojiData`: the parts (tests)
  - `lastSound`, `soundCount`: last requested click (tests)
- objectNames: `keyboardView`, `keyboardContent`, `keyboardTouchArea`, `predictiveBar`,
  `candidate_0..2`, `key_<id>` (`key_q`, `key_shift`, `key_delete`, `key_space`, `key_return`,
  `key_mode`, `key_symbols`, `key_at`, `key_dot`, `key_slash`, `key_decimal`,
  `key_phoneSymbols`, `key_phoneDigits`, `key_1`...), `keyPreview`, `keyPreviewText`,
  `alternatesStrip`, `alternate_<i>`, `emojiButton` / `globeButton`, `micButton` (`micListening`),
  `dictationHint`, `emojiPage`,
  `emojiGrid`, `emojiCategory_<id>`, `emojiAbc`, `emojiDelete`, `emojiTones`.
  `key_shift.state` is "off" | "shifted" | "capsLock". `keyboardMaterial` (the panel; `radius` is
  `KbStyle.panelRadius` 26 under the predictive bar or the emoji band, `panelRadiusCompact` 12 when
  the first key row is the top of the panel).

## Settings

| Key | Default | Effect |
|---|---|---|
| `sound.keyboardClicks` | true | key clicks (LiveSettings) |
| `keyboard.haptics` | false | `Haptics.selection()` per key, `impact(Light)` entering the trackpad |
| `keyboard.autoCapitalization` | true | spec 2.8 |
| `keyboard.autoCorrection` | true | spec 2.11 |
| `keyboard.capsLock` | true | double-tap shift locks |
| `keyboard.predictive` | true | bar shown (keyboard 323 / 279 pt) |
| `keyboard.characterPreview` | true | key preview balloons |
| `keyboard.periodShortcut` | true | double space -> ". " |
| `keyboard.smartPunctuation` | true | "--" -> em dash |
| `keyboard.languages` | ["en_US"] | globe button when > 1 (layouts in `assets/layouts/<lang>.json`) |

All apply live.

## ShellState

Reads: locked, darkMode, reduceMotion, ccOpen, ccProgress, ncOpen, ncProgress, switcherOpen, switcherProgress, powerMenuOpen

Writes: keyboardVisible, keyboardHeight

`keyboardVisible` / `keyboardHeight` (the target total height, 323 with the bar, 279 without)
are written when the slide starts. Overlays (Control Center, notification center, switcher,
power menu, lock) slide the keyboard away without touching either.

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Hidden until an input field focuses (test exists)
- Typing into a Wayland client works (text-input-v3/v2/qt): ctest `keyboard.e2e_selftype`
  (nested tessera + `tessera-keyboard-client`, typed through `TESSERA_KEYBOARD_SELFTYPE`).
  `keyboard.e2e_caret` types a word, sends Left arrow keys (what the space-bar trackpad sends,
  `TESSERA_KEYBOARD_SELFTYPE_LEFT`) and types again: the platform plugin's own input method is
  detached on creation, otherwise it turns the word under the caret into a preedit that is
  re-committed on the next key. The emoji page lists only emoji the fonts in use can draw.
  Skips (exit 77) on hosts without `qt6-virtualkeyboard-plugin` (core-request §1 / spec K1).
- A field that asked for the keyboard before the keyboard slot existed (a client or the setup
  assistant focused during boot) gets it when the slot loads: `Keyboard` re-queries the input
  method on creation (`tst_keyboardlate.qml`, ctest `keyboard.e2e_late` with the slot held back
  3 s). The shell runs with `QT_VIRTUALKEYBOARD_DESKTOP_DISABLE=1`: otherwise such an early
  request makes the plugin open its own desktop panel window, which takes the focus.
- Custom style: rounded key caps, Inter labels, no borrowed fonts or sounds
- Geometry per spec 2.2 (key_q x 3 / width 33.3, space 191, totals 323 / 279), no dead zones,
  home-indicator strip (bottom 21 pt) never takes touches
- Strip buttons (emoji / globe left, hide right) take touches from their screen edge to 32 pt
  past the glyph centre (the 40 pt circle plus 12 pt); the middle of the strip is dead
  (`engine.stripButtonAt(x, y)`)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L keyboard` passes with no QML warnings
- Screenshots committed to `modules/keyboard/screens/` (see below)

## Tests

`tests/tst_keyboard.qml` (drives real touches through the view into a `TextInput` target):
geometry, layers, mode switch on press, no dead zones (2 pt grid, six layouts), home strip,
light / dark fills, accessibility names, slide correction, rollover (multi-touch), cancel
above the panel, previews (edge keys inside the screen, none for function keys), pressed
fill, haptics gate, auto-capitalisation, caps lock, shift and mode slide gestures,
auto-return, delete tap / repeat / words / selection / emoji cluster, double space, keyboard
types per hint, url / email / web search geometry, phone pad pages and long-press 0, return
labels and action style, auto-enable, multi-line return, secure fields, upper-case only,
target-height writes, hide debounce, overlays, reduce motion, microphone button (tap toggles
dictation, taps beside it / swipes onto it / sliding off do nothing, unavailable and error
hints, cancel on hide, none in password fields), cancel on hide,
predictive bar + auto-correction + revert + learning, candidate tap, case pattern,
corrections off, alternates (grow right / left, cancel band), trackpad (in-process caret and
arrow keys), space moved = space, emoji page (category jump, commit, frequently used, ABC),
emoji delete, skin tones, smart dash, sentence starters, layer switches keep the key caps.

`tests/tst_keyboardasync.qml` (the engine with an owner that answers later): the key goes out
before the bar lookup, a boundary still corrects the right word, a terminal that never reports
text and stale text of another client get Backspace keys, an echo makes "delete surrounding" safe,
text and caret of one report are one update, the same text expected twice, a word deleted with keys
is followed step by step, an unexpected report waits for quiet. `test_topRowInsidePanel` (in
`tst_keyboard.qml`): the caps of the first row stay inside the panel's rounded corners with and
without the bar, pads included, at 360 / 393 / 412 pt.

End to end (nested shell, real clients): `keyboard.e2e_emoji` (a letter, an emoji, an accented
letter into a Qt client), `keyboard.e2e_slowclient` (a Qt client that stalls 300 ms
per key: typing must not take the shell that long), `keyboard.e2e_terminal`
(`tessera-keyboard-rawclient`, a text-input-v3 client that behaves like a terminal: "lsx",
Backspace, " -la", Return arrive as the line "ls -la"), `keyboard.e2e_field_v3` (the same client
as a text field that reports its text and creates its text input late, like GTK).

`tests/tst_keyboardpresent.qml`: the boot warm-up draws the panel only below the screen edge
and stops, a show during the warm-up is undisturbed, and the app view's keyboard inset
(core `AppSurfaceView.bottomOverhang`: top-level interactive views only, not while locked).

`tests/tst_wordpredictor.cpp`: edit distance, corrections and completions, answers with an
80k word (synthetic, hermetic) dictionary pinned to the plain scan, and timing guards
(lookups and load, best of several runs).

## Performance

- Warm-up: once the slot exists and the shell has drawn a frame, the panel is drawn for
  `KbMotion.warmupFrames` (2) frames just below the screen edge and hidden again. The first
  show then finds the key caps' nodes, the glyph cache entries, the glyph shapes and the
  Material's capture and blur pipelines built (host, GL: first show's first panel frame
  31 -> 16 ms, the same as later shows; on the phone's GPU the shader pipelines are the
  bigger part). Measured with `tools/kb-timing.sh`.
- Show path: a field's text-input enable reaches `InputPanel.active`, `presented`, the
  ShellState writes and the client's configure in the same event-loop turn (host: 2 ms from
  the client's focus); the slide starts on the next animation tick, spring `KbMotion.present`
  per spec 2.14 (90 % in 240 ms, settled ~490 ms). No show delay; hiding waits the 60 ms
  debounce (spec).

- Typing (`tools/kb-typing.sh`: real touches on the caps into a real client, host numbers; the
  phone is 5-8x slower): time inside the two touch calls per key 1.8 -> 0.75 ms, scene graph
  polish over 62 keys 263 -> 100 ms (single frames of 5-12 ms gone), and no wait for the client
  (see the protocol table above). What changed besides the routing:
  - the key preview balloon is no longer hidden with `visible` (a `Shape` that becomes visible
    again re-triangulates its outline and re-renders its shadow layer on every key press); a pool
    of `KbStyle.previewBalloons` balloons, one per outline in use (centred, left edge, right edge,
    wide key), is moved and shown by opacity;
  - `KbGlyph` keeps every glyph it has shown (delete / pressed delete, shift / shifted / caps
    lock are built once) instead of destroying and creating `Shape` items on each change;
  - pressed state is written to the caps that change, not evaluated by a binding in all 35;
  - the engine's `keys` list is converted to JS once per layout, not on every preview.
- Lookups (`WordPredictor::suggest`, 30 ms after the key for clients, see above) skip the edit
  distance for words whose letter sets differ in more than two letters (a per-word letter
  mask computed at load), compute the distance without heap allocations and stop collecting
  completions once the best `max` are in (the scan goes by rank). Same answers. Host, 80k
  words: 15.4 -> 4.2 ms for six typical words, 7.4 -> 1.1 ms for the slowest (a long
  misspelling).
- The word list (built-in + system hunspell) loads on a worker thread when the engine is
  created or the language changes, instead of on the GUI thread at the first key press.
- `KeyboardView` keeps a pool of key caps that only grows: a layer or layout switch (123,
  #+=, ABC, a new field) rebinds the caps instead of destroying and creating ~35 items with
  texts and glyph shapes: 5.2 -> 1.1 ms per switch on the host. The engine's `keys` and
  `pressedKeys` lists are converted to JS once per change for all caps.

## Screens

Made by `modules/keyboard/tools/shots.sh` (tessera-shot, scale 2, `previewVisible` hook until
the input-context plugin ships; the shell shots use `Registry.object("slot.keyboard")`):

`keyboard.png`, `keyboard-dark.png`, `keyboard-dictation.png` (microphone tapped without a speech
engine: "Dictation is not available"), `keyboard-dictation-listening.png` (whole shell, mock
speech engine: listening), `keyboard-numbers.png`, `keyboard-symbols.png`,
`keyboard-preview.png` (finger held on g), `keyboard-capslock.png`, `keyboard-numpad.png`,
`keyboard-phonepad.png`, `keyboard-email.png`, `keyboard-url.png`, `keyboard-search.png`,
`keyboard-predictive.png` ("teh" -> "the"), `keyboard-accents.png`, `keyboard-trackpad.png`,
`keyboard-emoji.png`, `keyboard-emoji-dark.png`, `keyboard-shell.png` (search overlay with the
keyboard), `keyboard-under-cc.png` (Control Center open: keyboard slid away),
`keyboard-over-app-slide.png` (90 ms into the slide over mock Notes: the app, not black, under
the rising panel), `keyboard-over-app.png`, `keyboard-over-app-dark.png` (settled: the rounded
corners and the Material show the app's colour).

`keyboard-slide-before.png` / `keyboard-slide-after.png`: the same frame of the slide over the
home screen, before and after the glass fix below.

The dev host has no colour emoji font: the emoji page shows monochrome fallback glyphs there
(Noto Color Emoji is a packaging dependency, core-request §1).

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L keyboard --output-on-failure
modules/keyboard/tools/shots.sh                               # all screenshots
build/bin/tessera-shot --component Tessera.Keyboard/Keyboard --props '{"previewVisible":true,"previewLayer":"numbers"}' --out /tmp/kb.png
# With the plugin installed: focus the search field (y 67) and let the real keyboard come up.
build/bin/tessera-shot --state '{"searchOpen":true}' --script '[{"tap":[150,67]},{"wait":600},{"expect":{"keyboardVisible":true}}]' --out /tmp/kb-real.png
modules/keyboard/tools/gen-emoji.py path/to/emoji-test.txt > modules/keyboard/assets/emoji.json
modules/keyboard/tools/gen-clicks.py modules/keyboard/assets/sounds
# Show / hide timing and mid-slide screenshots with a real client (Xvfb, GL, needs the plugin):
modules/keyboard/tools/kb-timing.sh --shots 60,150,600 [--dark] [-- --focus-after 1500 --unfocus-after 1500 --cycles 3 --slow-resize 250]
```

## Glass while the panel moves

The panel's Material is not drawn while the panel slides or changes height (`KeyboardView.settled`
false): a flat denser tint (`KbStyle.panelFlatTint`, object `keyboardFlatGlass`) covers it at once and
the Material is hidden, so it captures and blurs nothing during the motion. The live capture
followed the panel's rect while what is behind it changed in the same frames (the app makes
room, the dock fades), which showed as coloured blobs smearing under the keys. When the panel
rests the blur fades in (`glassMix`, `KbMotion.glass`). Reduce Transparency and the software
renderer have no blur, so the Material is simply always shown there. The blur amount is the
local `KeyboardView.glassBlur` (to follow `display.blurQuality` later). Test:
`test_glassStillWhileSliding`.

## Behind the keyboard over an app

The app layer shortens the focused app by `keyboardHeight` when the slide starts. Core's
`AppSurfaceView` lets that app's view draw down under the keyboard (`bottomOverhang`): the
client's previous, taller buffer until it draws at the new size, then its bottom row stretched
under the panel. So neither the slide nor the panel's rounded corners and translucent Material
ever show the black backdrop of the app layer, also with a client that takes a while to
re-layout (`--slow-resize`). Hiding: the stretched row covers the strip the client has not
redrawn yet for up to 1 s. (docs/core-requests/keyboard.md section 5.)

## Not done / deviations

- Globe / multiple languages (P2): engine and layout files support it (`keyboard.languages`,
  language name on the space bar for 1.5 s); only `en_US.json` ships, and the long-press
  language list is not built.
- Next-word predictions (P2) are learned in memory from typed text only when learning is
  allowed (never in mock / ephemeral sessions) and are not persisted.
- Emoji search field (P2) and remembering the chosen skin tone (P2) are not built; long-press
  offers the six tones.
- Floating ghost caret during the trackpad is the field owner's job (kit / core, P2).
- Physical keyboard docking, landscape: out of scope (spec 2.24).
