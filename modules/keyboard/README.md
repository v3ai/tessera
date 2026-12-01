# Tessera.Keyboard (keyboard)

On-screen keyboard (Qt Virtual Keyboard in the compositor process) for shell text fields and Wayland clients via text-input.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/keyboard/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/keyboard.md` (requests for changes in core, the shell or other modules)

Shell slot: `keyboard` (z 100).

## Public QML API (`import Tessera.Keyboard`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Keyboard**
  - child objectName: `inputPanel`

## Settings

`Keyboard.clicksEnabled` follows `sound.keyboardClicks` (Settings > Sounds & Haptics) live. The style has no key sound yet, so the flag is
what a future click must check.

## ShellState

Reads: locked, darkMode

Writes: keyboardVisible, keyboardHeight

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Hidden until an input field focuses (test exists)
- Typing into a Wayland client works (text-input-v3/v2/qt). UNPROVEN TODAY: the keyboard never came up for a client in the architect's probe even with the surface focused. Own an end-to-end ctest: a tiny Qt Quick client with a focused TextInput launched via scripts/run-nested.sh, keys injected with `InputContext.inputEngine.virtualKeyClick`, assert the client prints the text. Focus routing itself lives in AppWindowLayer (appswitcher) + AppWindowModel (core); file a core-request if they need changes
- Custom style: rounded key caps, Inter labels, no borrowed fonts or sounds
- Screens: `keyboard.png`, `keyboard-dark.png`, `keyboard-numbers.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L keyboard` passes with no QML warnings
- Existing tests in `modules/keyboard/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/keyboard/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Key pop-up preview
- [ ] Shift/caps double-tap
- [ ] Long-press accents
- [ ] Space-bar trackpad (later)
- [ ] Haptics on key press (Haptics.selection)

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L keyboard --output-on-failure
build/bin/tessera-shot --state '{"searchOpen":true}' --script '[{"tap":[196,90]},{"wait":500}]' --out modules/keyboard/screens/keyboard.png   # focus a text field
build/bin/tessera-shot --dark --state '{"searchOpen":true}' --script '[{"tap":[196,90]},{"wait":500}]' --out modules/keyboard/screens/keyboard-dark.png
build/bin/tessera-shot --state '{"searchOpen":true}' --script '[{"tap":[196,90]},{"wait":500}]' --out modules/keyboard/screens/keyboard-numbers.png   # then tap the ?123 key
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
