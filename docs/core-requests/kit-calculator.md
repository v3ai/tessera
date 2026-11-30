# Kit requests from Calculator

Local workarounds are in `apps/calculator/qml/`; nothing blocks the app.

## 1. `KitClipboard` singleton

**What:** `KitClipboard.text` (read/write, notifies on change) and `KitClipboard.hasText`.

**Why:** Qt Quick has no clipboard type. The calculator copies and pastes through a hidden
`TextEdit` (`selectAll(); copy()` / `paste()`), which works but is a hack, cannot tell whether the
clipboard holds text, and every app that needs Copy/Paste (Notes, Messages, Contacts, Files) will
repeat it. A C++ singleton around `QGuiApplication::clipboard()` is a few lines. In TESSERA_MOCK it
should keep an in-process string so tests are hermetic.

**API:** `KitClipboard { readonly property bool hasText; property string text; function clear() }`.

## 2. `Toast` (transient confirmation pill)

**What:** `Toast { function show(text, ms = 1200) }`, a small pill that fades in near the top of the
window (or at an anchor) and out again; no interaction; honours reduce motion.

**Why:** "Copied", "Not a number", "Saved" confirmations are needed by most apps. The calculator has
a local `Rectangle` + `Timer` version (`toast` in `CalculatorView.qml`).

## 3. Icons: `clipboard` (Paste) and `function` / `calculator`

**What:** two line glyphs for `KitIcons.js`: a clipboard (Paste rows in `ContextMenu`) and a calculator
grid. The calculator currently borrows `tray` for Paste.

## 4. (Nice to have) shared exact-decimal helper

`apps/calculator/qml/big.js` + `engine.js` implement arbitrary-precision integers and exact
decimals in plain JS because Qt's JS engine has no `BigInt`. Other apps (a unit converter, a
tip/split helper in Notes or Wallet) could reuse it. If the Kit owner wants it, it can move to
`apps/kit` as `KitDecimal.js` unchanged; the calculator would then import it from there.

## 5. Theme tokens for key fills and an app accent

The calculator derives dark-gray digit and light-gray function fills from `KitTheme.gray` with
`Qt.darker/lighter`, and uses `KitTheme.indigo` as its accent. Tokens like `KitTheme.keyFill`
and a per-app `accent` would remove those local derivations.
