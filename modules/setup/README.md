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
  - The passcode is the account password (task SU-1). The Passcode step asks for the password
    chosen when installing ("Enter the password you chose when installing"; keypad or, for
    letters, "Use Keyboard"), then a new code twice, and calls
    `passcodeAuth.changeCode(old, new, kind)`. The new code is 6 digits by default; "Passcode
    Options" (under the keypad while nothing is typed) offers 4 digits, 6 digits or a custom
    numeric code (4 to 32 digits, confirmed with Next). 4 and 6 digits submit on the last digit.
    A wrong old password goes back to the first screen. It ends with a "Set Up Face Unlock
    Later" note.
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
# Passcode step: Get Started, skip Language and Wi-Fi, old password 123456 (mock), Next
P='{"tap":[196,780]},{"wait":700},{"tap":[196,780]},{"wait":700},{"tap":[196,780]},{"wait":900},{"tap":[103,361]},{"tap":[197,361]},{"tap":[291,361]},{"tap":[103,447]},{"tap":[197,447]},{"tap":[291,447]},{"wait":200},{"tap":[196,731]},{"wait":900}'
build/bin/tessera-shot --state '{"setupComplete":false}' --script "[$P,{\"tap\":[197,680]},{\"wait\":800}]" --out modules/setup/screens/setup-passcode-options.png
build/bin/tessera-shot --state '{"setupComplete":false}' --script "[$P,{\"tap\":[197,680]},{\"wait\":800},{\"tap\":[197,609]},{\"wait\":900},{\"tap\":[103,350]},{\"tap\":[197,350]},{\"wait\":500}]" --out modules/setup/screens/setup-passcode-4digit.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
