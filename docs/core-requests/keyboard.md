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

## 3. Keyboard spec follow-ups (docs/specs/keyboard.md, implementation wave)

The keyboard module now draws its own keys (KeyboardView + KeyboardEngine) and works
around everything below locally. Requests, by spec task:

1. **K1 (packaging / CI): input-context plugin, dictionary, emoji font.** Still the reason
   no real field brings the keyboard up on the dev host. Packages: `qt6-virtualkeyboard-plugin`
   (Debian/Ubuntu, CI), `qt6-qtvirtualkeyboard`, `hunspell-en-us` (any `/usr/share/hunspell/en_US.dic`
   works: the keyboard reads the word list directly, outside mock mode), `font-noto-emoji`
   (postmarketOS) / `fonts-noto-color-emoji` (Debian). With the plugin installed,
   ctest `keyboard.e2e_selftype` stops skipping and must pass.
   The hook is implemented: `TESSERA_KEYBOARD_SELFTYPE=<text>` types `<text>` through the
   keyboard engine once a field first asks for the panel (logs `keyboard: self-typing ...`).
2. **K7 (shell): home indicator above the keyboard.** The keyboard slot (z 100) covers the
   app switcher's home indicator (z 30). The keyboard already leaves the bottom
   `Theme.homeIndicatorHeight` free of touch handling, so the bottom-edge swipe works; the
   indicator itself is hidden. Proposal: draw the indicator in a non-interactive item above
   z 100 in `shell/Main.qml`, bound to the app switcher's state (or let the keyboard host a
   copy if appswitcher exposes `HomeIndicator` publicly).
3. **K12 (core): settings keys and tokens.**
   - `LiveSettings`: `keyboard.autoCapitalization`, `keyboard.autoCorrection`,
     `keyboard.checkSpelling`, `keyboard.capsLock`, `keyboard.predictive`,
     `keyboard.smartPunctuation`, `keyboard.characterPreview`, `keyboard.periodShortcut`
     (all default true), `keyboard.haptics` (default **false**), `keyboard.languages`
     (default `["en_US"]`), plus `docs/SETTINGS-KEYS.md`. Today `qml/KbSettings.qml` reads them
     with `SettingsStore.value()` + `revision`; switching is a one-file change.
   - `Motion.keyboard: ({ response: 0.38, dampingFraction: 1.0 })` (local: `KbMotion.present`).
   - Optional `Theme.keyboard.*` colours (local: `KbStyle`, values from spec 2.3).
4. **K13 (apps/settings): Keyboard page and "Keyboard Haptics" toggle** writing the keys above.
5. **K17 (core): shell-side text interaction** (`TextField`, `TextInteraction` with caret,
   handles, loupe, edit menu) and a floating ghost caret while the trackpad runs. The
   keyboard moves the caret of in-process fields itself (`InputContext.inputItem.positionAt`)
   and sends arrow keys to Wayland clients.
6. **K24 (search, applibrary): field traits.** Set `EnterKey.type: Qt.EnterKeySearch` on the
   search overlay and App Library fields: the keyboard then shows the web-search layout and
   an accent "Search" key that is disabled while the field is empty.
7. **Selection-aware focus routing (appswitcher):** `AppWindowLayer.appInputAllowed` ignores
   `ccOpen`, the notification center and the power menu. The keyboard now slides away under
   those overlays without dropping `keyboardVisible`, so no change is required; listed for
   completeness (spec 3.2 item 5).

## 4. Kit text components (apps/kit, spec K8-K10, K18)

`KitTextField`, `KitTextArea`, `KitTextInteraction`, `KitEditMenu`, `KitLoupe` and
`KitClipboard` are in Tessera.Kit (apps/kit/README.md). Follow-ups outside my paths:

1. **apps/kitgallery:** a "Text" page using them (the spec names kitgallery screenshots;
   until then they come from `apps/kit/screens/TextDemo.qml` via
   `apps/kit/screens/make-text-screens.sh`).
2. **apps/notes (K19), apps/messages (K25), apps/browser (K26):** replace hand-rolled
   `TextInput` / `TextEdit` rows with the kit fields; notes must drop
   `selectedTextColor: "white"`.
3. **Core (K17):** the same interaction for shell fields; `KitTextInteraction.qml` has no kit
   dependencies beyond tokens and `KitClipboard`, so it can be ported 1:1.
4. **Wayland traits:** `returnKeyAutoEnable` and the kit-only return labels (join, route,
   continue -> Go) cannot cross text-input-v3; the keyboard derives auto-enable from
   Search / Send.

## 5. What is behind the keyboard over an app (fix/keyboard-latency)

Device report: "the keyboard takes a while to come up and shows black behind it". The app
layer (`modules/appswitcher/qml/AppWindowLayer.qml`) shortens the focused app by
`ShellState.keyboardHeight` the moment the keyboard starts to slide, and `AppSurfaceView`
clipped the client to that shorter view: until the keyboard had slid up, the strip between
the app and the panel showed the layer's black backdrop (every show), and once it rested, the
panel's rounded top corners showed black and its translucent Material blurred black (light
panel `#C3C5C8` instead of `#E3E5E9`).

Done on this branch, in core, with the orchestrator's go-ahead (core owner, please review):
`modules/core/qml/AppSurfaceView.qml` gained `bottomOverhang` (default: the keyboard height
for the interactive view of a top-level window while the keyboard is up and the shell is
unlocked) and an edge fill (the buffer's bottom row stretched over what the buffer does not
cover of the overhang, and of the view for 1 s after the keyboard went away). Switcher cards
(`interactive: false`) and dialogs are unchanged.

Follow-ups:

1. **appswitcher:** set `bottomOverhang: root.keyboardOverlap` on the app layer's delegate
   (dialogs 0) so the view does not have to derive it from ShellState itself; the default
   could then become 0.
2. **shell (FYI, done):** `--eval` objects now stay alive (`shell/main.cpp`), so a script can install a
   probe with Connections (`modules/keyboard/tools/kb-timing.sh`).

## Dictation: the voice module's engine in the Registry

The microphone button (README "Dictation") finds the speech engine at run time as
`Registry.object("VoiceEngine")`, so the keyboard needs no `DEPENDS Tessera.Voice` (a sibling
edge). **voice:** please register it, e.g. in `VoiceOverlay.qml` next to "Vera":
`Component.onCompleted: Registry.registerObject("VoiceEngine", VoiceEngine)` (or from
`VoiceEngine`'s constructor). Until then the button shows "Dictation is not available".
