# Tessera.Power (power)

Power key handling: short press locks/blanks, long press opens the power sheet (power off, restart, emergency).

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/power/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/power.md` (requests for changes in core, the shell or other modules)

Shell slot: `power` (z 90).

## Public QML API (`import Tessera.Power`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **PowerLayer**
  - child objectName `powerSheet`

## ShellState

Reads: locked, screenOn, lowPowerMode

Writes: locked, screenOn, powerMenuOpen; lowPowerMode (battery-low prompt; controlcenter writes it too)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Short press locks; long press opens the sheet with a haptic (tests exist)
- Slide-to-power-off control; calls logind PowerOff/Reboot (mock: logs only)
- Screen off via Display service when locking
- Screens: `power-sheet.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L power` passes with no QML warnings
- Existing tests in `modules/power/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/power/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Slide to power off track
- [ ] Emergency SOS slider (later)
- [ ] Cancel button
- [ ] Blur everything below

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L power --output-on-failure
build/bin/tessera-shot --state '{"powerMenuOpen":true}' --out modules/power/screens/power-sheet.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
