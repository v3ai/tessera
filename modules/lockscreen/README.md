# Tessera.LockScreen (lockscreen)

Date and big clock, notifications, swipe-up to unlock, passcode pad, quick buttons.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/lockscreen/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/lockscreen.md` (requests for changes in core, the shell or other modules)

Shell slot: `lockscreen` (z 40).

## Public QML API (`import Tessera.LockScreen`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **LockScreen**
  - child objectNames: `lockDate`, `lockClock`, `unlockGesture`

## ShellState

Reads: locked, screenOn, darkMode, reduceMotion; Services: Media, Flashlight, Battery (charging)

Writes: locked (false on successful unlock); lockProgress

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Visible only when locked; swipe up unlocks, short slow swipe stays locked (tests exist)
- Optional passcode (PAM via a small helper; mock accepts 1234) before unlocking
- lockProgress drives the lock layer up and the home wallpaper zoom
- Screens: `lock.png`, `lock-passcode.png`, `lock-charging.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L lockscreen` passes with no QML warnings
- Existing tests in `modules/lockscreen/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/lockscreen/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Big thin clock with date above
- [ ] Lock follows finger, spring finish
- [ ] Passcode pad with dots and shake on error
- [ ] Flashlight/camera buttons (long press)
- [ ] Wake on power button (Power module flips screenOn)
- [ ] Now playing on lock

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L lockscreen --output-on-failure
build/bin/tessera-shot --state '{"locked":true}' --out modules/lockscreen/screens/lock.png
build/bin/tessera-shot --state '{"locked":true}' --script '[{"drag":{"from":[196,845],"to":[196,300],"ms":250}},{"wait":500}]' --out modules/lockscreen/screens/lock-passcode.png   # with a mock passcode set
build/bin/tessera-shot --state '{"locked":true}' --set '{"Battery":{"charging":true}}' --out modules/lockscreen/screens/lock-charging.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
