# Core requests from keyboard

## 1. The platform input context plugin is missing on the dev host (root cause of "the keyboard never comes up")

Findings from probing a real nested client (`tessera-keyboard-client`, a Qt Quick
window with a focused TextInput, run through `scripts/run-nested.sh`):

- The compositor side is fine. The client binds `qt_text_input_method_manager_v1`,
  sends `enter`, `show_input_panel` and `enable`, and tessera gives the surface
  item Qt active focus (`Window.activeFocusItem` is the `QWaylandQuickShellSurfaceItem`).
- `Qt.inputMethod.visible` still never becomes true, and even a plain in-shell
  `TextInput` followed by `Qt.inputMethod.show()` leaves `InputPanel.active`
  false. `QT_IM_MODULE=qtvirtualkeyboard` has no effect because the platform
  plugin `platforminputcontexts/libqtvirtualkeyboardplugin.so` is not installed:
  `ls /usr/lib/x86_64-linux-gnu/qt6/plugins/platforminputcontexts/` only lists
  `compose` and `ibus`. The QML module (`qml6-module-qtquick-virtualkeyboard`)
  is installed, so the build and the stub test pass, but nothing ever activates
  it, and the `InputContext` singleton is undefined in QML.
- On Debian/Ubuntu the plugin is its own package: `qt6-virtualkeyboard-plugin`.
  On postmarketOS it ships in `qt6-qtvirtualkeyboard` (already present in the
  pmbootstrap chroot).

Requests (core/CI owned):

1. Add `qt6-virtualkeyboard-plugin` to the dev-host and CI package lists (and
   docs/TESTING.md prerequisites), and to the postmarketOS package depends
   (`qt6-qtvirtualkeyboard`, plus `hunspell` and a dictionary for suggestions).
2. Optionally make `tessera` and `tessera-shot` print one warning at startup when
   `QT_IM_MODULE=qtvirtualkeyboard` is requested but the plugin cannot be loaded
   (check `QPlatformInputContextFactory::requested()` / `QGuiApplication::inputMethod()`),
   so this failure is not silent.
3. Once the plugin is installed, keyboard-module tests that need `InputContext`
   will be written to `QSKIP` when it is unavailable, so hosts without it stay green.

## 2. Test hook (no core change needed, FYI)

The end-to-end test needs to press keys inside the compositor process. The
keyboard module will read `TESSERA_KEYBOARD_SELFTYPE=<text>` and type it through
`InputContext.inputEngine.virtualKeyClick` once the panel is active. It is inert
unless the variable is set.

## Core status (core/requests wave)

- Platform input context plugin on the dev host / package lists: **deferred (packaging).** `packaging/` and CI package lists are not owned by core. Needs `qt6-virtualkeyboard-plugin` (Debian/Ubuntu) and `qt6-qtvirtualkeyboard` + `hunspell` (postmarketOS) added by the packaging owner.
- Startup warning when `QT_IM_MODULE=qtvirtualkeyboard` cannot load: **deferred.** Requires private QtGui API (`QPlatformInputContextFactory`); no stable public equivalent.
- Test hook: informational.
