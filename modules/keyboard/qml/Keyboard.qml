// STUB — Tessera.Keyboard / Keyboard. See ../README.md for the contract.
// Stock QtVirtualKeyboard panel docked at the bottom; reports its geometry
// to ShellState. Requires QT_IM_MODULE=qtvirtualkeyboard in the shell process
// (set by main.cpp / tests / tessera-shot).
import QtQuick
import QtQuick.VirtualKeyboard
import Tessera.Core

Item {
    id: root

    // Settings > Sounds & Haptics > Keyboard Clicks, live. The module has no key sound yet (stub style):
    // whatever plays one must check this first.
    readonly property bool clicksEnabled: LiveSettings.keyboardClicks

    InputPanel {
        id: panel
        objectName: "inputPanel"
        width: root.width
        y: active ? root.height - height : root.height
        visible: y < root.height
        Behavior on y { SpringBehavior { preset: Motion.smooth } }
    }

    Binding { target: ShellState; property: "keyboardVisible"; value: panel.active }
    Binding { target: ShellState; property: "keyboardHeight"; value: panel.active ? panel.height : 0 }
    // TODO(keyboard): custom style (assets/style), layouts, key click + Haptics.selection(),
    // long-press accents, emoji, number row, predictive bar.
}
