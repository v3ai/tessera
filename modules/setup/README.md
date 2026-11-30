# Tessera.Setup (setup)

First-boot assistant (language, wifi, passcode, appearance).

Status: **implemented** - seven-step assistant with spring page transitions, module-local settings store.

## Owner scope

The agent owning this module may edit only:

- `modules/setup/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/setup.md` (requests for changes in core, the shell or other modules)

Shell slot: `setup` (z 95).

## Public QML API (`import Tessera.Setup`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **SetupAssistant** (`objectName setupAssistant`)
  - `step` (int, 0..6), `position` (real, animated page index), `store` (SetupStore),
    `next()`, `back()`, `goTo(n)`, `finish()`, `setAppearance("light"|"dark"|"auto")`
  - pages (objectName): `page_hello` (button `getStarted`), `page_language`, `page_wifi`
    (sheet `passwordSheet`, field `passwordField`, buttons `join`/`cancel`, rows `ap_<ssid>`),
    `page_passcode` (keys `key0`..`key9`, `keyDelete`), `page_appearance`
    (`appearance_light|dark|auto`), `page_accessibility` (switch `reduceMotion`), `page_done`
    (button `finish`). Every page has `back`, `primary`, `secondary` children.
  - left-edge drag (strip `backEdge`) goes back, the page follows the finger 1:1 and the
    release velocity feeds the spring.
- **SetupStore** (C++, `QML_ELEMENT`, one instance inside SetupAssistant): `language`,
  `region`, `appearance`, `complete`, `passcodeSet`, `setPasscode(code)`,
  `verifyPasscode(code)`, `clearPasscode()`, static `verifyAt(path, code)`. File:
  `~/.config/tessera/settings.json` (keys `setup`, `passcode`; other keys preserved; memory
  only when `TESSERA_EPHEMERAL`). The passcode is salted PBKDF2-HMAC-SHA256 hashed (100k iterations; legacy `sha256-iter` files still verify). A 6 digit PIN only protects against casual access unless the lock screen adds back-off, never
  stored in clear. A shared service is requested in `docs/core-requests/setup.md`.

Steps: Hello (original glyph-by-glyph greeting in 13 languages) -> Language & Region ->
Wi-Fi (optional, "Set Up Later") -> Passcode (optional) -> Appearance (live) -> Motion
(Reduce Motion) -> Done.

## ShellState

Reads: setupComplete

Writes: setupComplete, darkMode, reduceMotion (accessibility page)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Shown only while setupComplete is false; finishing sets it (test exists). Completion is also stored in `settings.json` (`setup.complete`); at startup the store restores `ShellState.setupComplete` if shell.conf lost it and re-applies the stored appearance once (Auto keeps following the schedule while the shell runs)
- Steps are pages with spring transitions; Back works
- Screens: `setup-hello.png`, `setup-wifi.png` (+ `setup-language`, `setup-wifi-password`, `setup-passcode`, `setup-appearance`, `setup-motion`, `setup-done`, each also as `-dark`)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L setup` passes with no QML warnings
- Existing tests in `modules/setup/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/setup/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Animated multilingual "Hello"
- [x] Wifi page using Network service
- [x] Passcode creation (step is skipped while `SetupAssistant.passcodeStepEnabled` is false: nothing enforces the code until the shared Passcode service lands, see core-requests; flip it to true then)
- [x] Light/dark choice
- [x] Reduce Motion choice

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L setup --output-on-failure
build/bin/tessera-shot --state '{"setupComplete":false}' --out modules/setup/screens/setup-hello.png
build/bin/tessera-shot --state '{"setupComplete":false}' --script '[{"tap":[196,780]},{"wait":500}]' --out modules/setup/screens/setup-wifi.png   # tap Get Started
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
