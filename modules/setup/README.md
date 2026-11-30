# Tessera.Setup (setup)

First-boot assistant (language, wifi, passcode, appearance).

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/setup/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/setup.md` (requests for changes in core, the shell or other modules)

Shell slot: `setup` (z 95).

## Public QML API (`import Tessera.Setup`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **SetupAssistant**
  - child objectName `getStarted`

## ShellState

Reads: setupComplete

Writes: setupComplete, darkMode, reduceMotion (accessibility page)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Shown only while setupComplete is false; finishing sets it (test exists; persisted via QSettings unless ephemeral)
- Steps are pages with spring transitions; Back works
- Screens: `setup-hello.png`, `setup-wifi.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L setup` passes with no QML warnings
- Existing tests in `modules/setup/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/setup/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Animated multilingual "Hello"
- [ ] Wifi page using Network service
- [ ] Passcode creation
- [ ] Light/dark choice
- [ ] Reduce Motion choice

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L setup --output-on-failure
build/bin/tessera-shot --state '{"setupComplete":false}' --out modules/setup/screens/setup-hello.png
build/bin/tessera-shot --state '{"setupComplete":false}' --script '[{"tap":[196,780]},{"wait":500}]' --out modules/setup/screens/setup-wifi.png   # tap Get Started
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
