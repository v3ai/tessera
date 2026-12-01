// STUB — Tessera.AppSwitcher / AppWindowLayer. See ../README.md for the contract.
// Shows the foreground app window inside Theme.appArea (fullscreen windows
// cover the whole screen), its dialogs centred above it, and routes keyboard
// focus. No animation yet.
import QtQuick
import Tessera.Core

Item {
    id: root

    // Part of the screen the on-screen keyboard covers while it serves an app:
    // apps shrink instead of hiding their focused field under the keyboard.
    readonly property real keyboardOverlap: ShellState.keyboardVisible && AppWindowModel.activeWindowId >= 0
                                            && !ShellState.locked ? ShellState.keyboardHeight : 0

    // Tell clients how big their windows are (points; AppWindowModel converts
    // to surface units).
    Binding {
        target: AppWindowModel
        property: "windowSize"
        // Clients keep their size while AppSwitcher animates the app as a card.
        when: !SwitcherState.overlay
        restoreMode: Binding.RestoreNone
        value: Qt.size(Theme.appArea.width, Math.max(0, Theme.appArea.height - root.keyboardOverlap))
    }
    Binding {
        target: AppWindowModel
        property: "fullscreenSize"
        when: !SwitcherState.overlay
        restoreMode: Binding.RestoreNone
        value: Qt.size(Theme.screenWidth, Math.max(0, Theme.screenHeight - root.keyboardOverlap))
    }

    // Opaque backdrop behind the foreground app (covers the status bar strip too).
    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: AppWindowModel.activeWindowId >= 0 && !SwitcherState.overlay
    }

    Repeater {
        id: windows
        model: AppWindowModel
        delegate: AppSurfaceView {
            id: view
            required property var model
            required property bool active
            required property bool focused
            required property bool fullscreen
            required property int parentWindowId
            required property int rootWindowId
            readonly property bool isDialog: parentWindowId >= 0
            // While AppSwitcher animates the app as a card it owns the pixels.
            readonly property bool shown: !SwitcherState.overlay
                                          && (active || (isDialog && rootWindowId === AppWindowModel.activeWindowId))
            // During a gesture the live surface stays in the scene, invisible,
            // while it holds keyboard focus (AppSwitcher draws the card).
            readonly property bool holdsInput: shown || (SwitcherState.overlay && !SwitcherState.inputDropped
                                                          && (active || (isDialog && rootWindowId === AppWindowModel.activeWindowId)))

            window: model
            visible: holdsInput
            opacity: shown ? 1 : 0
            interactive: shown && !ShellState.locked
            // Launch animation: not interactive yet, but focus (and text-input focus) is
            // the app's already, so a field it focuses at start brings up the keyboard.
            focusable: holdsInput && !ShellState.locked
            z: isDialog ? 2 : 0
            // App windows fill the app area (or the screen); dialogs keep their
            // own size, centred in the app area and clamped to it.
            x: isDialog ? Theme.appArea.x + Math.max(0, (Theme.appArea.width - width) / 2)
                        : (fullscreen ? 0 : Theme.appArea.x)
            y: isDialog ? Theme.appArea.y + Math.max(0, (Theme.appArea.height - root.keyboardOverlap - height) / 2)
                        : (fullscreen ? 0 : Theme.appArea.y)
            width: isDialog ? Math.min(surfaceWidth, Theme.appArea.width)
                            : (fullscreen ? Theme.screenWidth : Theme.appArea.width)
            height: isDialog ? Math.min(surfaceHeight, Theme.appArea.height)
                             : (fullscreen ? Theme.screenHeight : Theme.appArea.height) - root.keyboardOverlap

            onFocusedChanged: focusSync.restart()
            onShownChanged: focusSync.restart()
            onHoldsInputChanged: focusSync.restart()
        }
    }

    // Dim the app behind a dialog.
    Rectangle {
        anchors.fill: parent
        z: 1
        color: Theme.dimmer
        // Focus sits on a dialog exactly when a dialog of the active app is up.
        visible: !SwitcherState.overlay && AppWindowModel.focusWindowId >= 0
                 && AppWindowModel.focusWindowId !== AppWindowModel.activeWindowId
    }

    // --- keyboard / text-input focus -------------------------------------------
    // The focused window gets Qt focus + text-input focus (so the on-screen
    // keyboard serves it) only while the shell is unlocked and no shell text
    // overlay is up. Otherwise focus leaves the app surfaces, so nothing typed on
    // the lock screen or home screen reaches a hidden app.
    readonly property bool appInputAllowed: !ShellState.locked && !ShellState.searchOpen && !SwitcherState.inputDropped
    onAppInputAllowedChanged: focusSync.restart()
    Connections {
        target: AppWindowModel
        function onFocusChanged() { focusSync.restart() }
    }
    Timer {
        id: focusSync
        interval: 0
        onTriggered: root.syncFocus()
    }

    function surfaceHasFocus() {
        const w = root.Window.window
        for (let it = w ? w.activeFocusItem : null; it; it = it.parent)
            if (it === root)
                return true
        return false
    }

    function syncFocus() {
        if (appInputAllowed) {
            for (let i = 0; i < windows.count; ++i) {
                const v = windows.itemAt(i)
                if (v && v.focused && v.holdsInput && !v.isMock) {
                    v.takeFocus()
                    return
                }
            }
        }
        // Nobody may type into an app: drop focus, but only if an app surface
        // holds it (never steal it from a shell text field such as search).
        if (surfaceHasFocus()) {
            Qt.inputMethod.hide()
            focusSink.forceActiveFocus()
        }
    }
    // Real focus sink: the window's contentItem is the root focus scope, so
    // forceActiveFocus() on it just falls back to the surface's scoped child.
    Item { id: focusSink; objectName: "focusSink"; visible: false; focus: false }
    // Launch zoom, close-to-icon and gesture scaling are drawn by AppSwitcher
    // (z 30) while SwitcherState.overlay is set; this layer shows the app at rest.
}
