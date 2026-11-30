# Calculator

A phone calculator: large round keys (digits dark gray, functions light gray, operators in an
amber accent), exact decimal arithmetic, phone-style operator precedence, a scientific panel
and a history sheet. Original icon (`assets/icon.svg`), original copy.

Works with `TESSERA_MOCK=1` and on a device alike: it needs no service, no network and
stores nothing (history lives for the session).

## Behaviour

* **Chained operations** with precedence: `2 + 3 x 4 =` is 14. The display shows the running value
  as soon as an operator binds (`2 + 3 x` shows 3, `2 x 3 +` shows 6). Pressing another operator
  replaces the pending one (`2 + x 3 =` is 6). The small line above the number shows the
  expression so far. The pending operator key is drawn inverted.
* **AC / C**: C clears the number being typed, AC clears everything.
* **+/-** ("plus-minus" key), **%**: `50 %` is 0.5; after `+` or `-` the percentage is of the left
  operand (`200 + 10 % =` is 220).
* **Repeat equals**: `2 + 3 = =` gives 8, then 11.
* **Exact decimals**: arithmetic is done on arbitrary-precision decimals, so `0.1 + 0.2` is `0.3`.
  `+ - x` and integer powers are exact; division and roots carry 40 digits; results show 12 significant
  digits (whole numbers up to 15 digits in full), larger or smaller values switch to `1.5e20` style.
* **Display**: right aligned, thousands separators, font shrinks to fit (down to a minimum), up to
  15 typed digits.
* **Swipe on the display** (either direction, every 36 pt) deletes the last typed digit; the
  number follows the finger and springs back. **Long press** opens Copy / Paste (context menu).
  Paste accepts `1,234.5` style text.
* **History sheet** (clock button): detents medium/large, newest first, tap a row to reuse the
  result, Clear in the header.
* **Scientific panel** (`fx` button): slides in above the keypad, the keys shrink from circles to pills.
  Parentheses, x^2, x^3, x^y, 1/x, sqrt, cube root, y-th root, factorial, sin/cos/tan, ln, log, pi, e,
  Rand, Deg/Rad and **2nd** (asin/acos/atan, e^x, 10^x). Degree mode is exact at multiples of
  90 degrees (`sin 180` is 0, `tan 90` is Error).
* Errors (divide by zero, domain) show `Error` with a shake and a haptic; any number key recovers.

## Structure

```
assets/icon.svg           app icon (original work)
qml/Main.qml              AppWindow { CalculatorView }
qml/CalculatorView.qml    display, keypad, scientific panel, history sheet, copy/paste
qml/CalcKey.qml           one round key (kinds: digit, func, op, sci)
qml/CalcEngine.qml        QML face of the state machine: key methods + mirrored properties
qml/engine.js             decimals + state machine (no QML, no I/O)
qml/big.js                arbitrary-precision integers (Qt's JS engine has no BigInt)
tests/tst_big.qml         big integer arithmetic: known values, 400 random divMod identities
tests/tst_engine.qml      decimals, precedence, percent, repeat equals, parentheses, scientific, trig
tests/tst_calculator.qml  UI: taps, swipe delete, sci panel, history sheet, copy/paste, long press
screens/                  light + dark screenshots (apps/tools/app-shot.sh)
```

## Data

None persisted. No contacts, no shell settings, no system services.

## Tests

`scripts/test.sh -L app.calculator`: `app.calculator.shot`, `tst_big`, `tst_engine`, `tst_calculator`.

## TODO / known gaps

* History is not persisted between launches (would need a small C++ store under `AppDataLocation`).
* No landscape layout (the shell is portrait only); no memory keys (mc, m+, m-, mr).
* Trig/log/exp go through doubles (15 digits); only + - x / roots and integer powers are exact.
* Paste goes through a hidden `TextEdit` until Kit gets a clipboard type (docs/core-requests/kit-calculator.md).
* Copy/Paste haptics and the display shake are untested on a real device.
