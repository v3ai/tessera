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
    (sheet `passwordSheet`, field `passwordField`, buttons `join`/`cancel`, rows `ap_<ssid>`,
    text `wifiStatus` for an open network's progress/error; the sheet closes only with Cancel),
    `page_passcode` (keys `key0`..`key9`, `keyDelete`, `oldField` / `oldFieldBox`, `useKeyboard`,
    `faceLater`, link `passcodeOptions`, sheet `passcodeOptionsSheet` with rows `passcodeOption4`,
    `passcodeOption6`, `passcodeOptionCustom`, `passcodeOptionsCancel`, text `passcodeOptionsMessage`;
    `phase` "old" | "create" | "confirm" | "saving" | "set"; `newKind` "digits" | "custom",
    `newLength` 4 | 6, `chooseFormat(kind, length)`), `page_appearance`
    (`appearance_light|dark|auto`), `page_accessibility` (switch `reduceMotion`), `page_done`
    (button `finish`). Every page has `back`, `primary`, `secondary` children.
  - left-edge drag (strip `backEdge`) goes back, the page follows the finger 1:1 and the
    release velocity feeds the spring.
- **SetupStore** (C++, `QML_ELEMENT`, one instance inside SetupAssistant): `language`,
  `region`, `appearance`, `complete`, `passcodeAuth`, `passcodeSet`, `setPasscode(code)`,
  `verifyPasscode(code)`, `clearPasscode()`, static `verifyAt(path, code)`. File:
  `~/.config/tessera/settings.json` (key `setup`; other keys preserved; memory only when
  `TESSERA_EPHEMERAL`).
  - `passcodeAuth`: what changes the passcode (docs/specs/biometrics.md 3.6): services'
    `PasscodeAuth` singleton, else Registry `"PasscodeAuth"`, else null; writable (tests inject
    a fake with `changeCode(old, new, kind)` -> `changeFinished(ok, error)`).
  - The passcode is the account password (task SU-1). The Passcode step opens on "Create a
    Passcode": the user picks any code, confirms it, and the page calls
    `passcodeAuth.changeCode(old, new, kind)` with the install default (`147147`, see
    docs/INSTALL-FP4.md; the mock backend's code in mock mode) as the old password, so nobody
    types it. Only if that is refused (`wrongOld`: installed with another password) does it ask
    "Enter the password you chose when installing" once (keypad or, for letters, "Use
    Keyboard") and then sets the code already chosen; a wrong password there asks again. The
    new code is 4 digits by default; "Passcode Options" (under the keypad while nothing is
    typed) offers 4 digits, 6 digits or a custom numeric code (4 to 32 digits, confirmed with
    Next). 4 and 6 digits submit on the last digit. It ends with a "Set Up Face Unlock Later"
    note. "Change Passcode" afterwards asks for the code just set.
  - The new code also becomes the password for logging in on the text console, for sudo and
    for SSH (password login). The options sheet and the "Passcode Set" screen say so; a 4-digit
    code is quick to guess over the network, so prefer SSH keys when SSH is reachable.
  - The legacy pbkdf2 `passcode` record is no longer written or removed (PasscodeAuth migrates
    it, spec 4.8); `setPasscode`/`verifyPasscode`/`clearPasscode` remain for compatibility and
    work in memory only. `verifyAt(path, code)` still reads an existing record.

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
- Screens: `setup-hello.png`, `setup-wifi.png` (+ `setup-language`, `setup-wifi-password`, `setup-passcode`, `setup-appearance`, `setup-motion`, `setup-done`, each also as `-dark`); `setup-passcode-set.png`, `setup-passcode-wrong.png`, `setup-passcode-options.png`, `setup-passcode-4digit.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L setup` passes with no QML warnings
- Existing tests in `modules/setup/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/setup/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Animated multilingual "Hello"
- [x] Wifi page using Network service
- [x] Passcode creation (changes the account password through services' `PasscodeAuth`; `SetupAssistant.passcodeStepEnabled` follows `store.passcodeAuth`, so the step is skipped while no such service exists)
- [x] Light/dark choice
- [x] Reduce Motion choice

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L setup --output-on-failure
build/bin/tessera-shot --state '{"setupComplete":false}' --out modules/setup/screens/setup-hello.png
build/bin/tessera-shot --state '{"setupComplete":false}' --script '[{"tap":[196,780]},{"wait":500}]' --out modules/setup/screens/setup-wifi.png   # tap Get Started
# Passcode step: Get Started, skip Language and Wi-Fi (opens on Create a Passcode, 4 digits)
P='{"tap":[196,780]},{"wait":700},{"tap":[196,780]},{"wait":700},{"tap":[196,780]},{"wait":900}'
build/bin/tessera-shot --state '{"setupComplete":false}' --script "[$P,{\"tap\":[197,680]},{\"wait\":800}]" --out modules/setup/screens/setup-passcode-options.png
build/bin/tessera-shot --state '{"setupComplete":false}' --script "[$P,{\"tap\":[197,680]},{\"wait\":800},{\"tap\":[197,609]},{\"wait\":900},{\"tap\":[103,350]},{\"tap\":[197,350]},{\"wait\":500}]" --out modules/setup/screens/setup-passcode-4digit.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
