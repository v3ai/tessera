// Tessera.AppSwitcher / AppWindowLayer. See ../README.md for the contract.
// Shows the foreground app window at rest, its dialogs centred above it, and
// routes keyboard focus. Every app window is drawn in its screen frame
// (AppSurfaceView `frame`): edge-to-edge (Kit) windows and fullscreen clients
// cover the whole screen, other clients the app area below the status bar with
// the strip above them in the colour of their top edge (sampled here, while
// shown). Gestures and zooms are drawn by AppSwitcher.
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

    // Safe-area insets of edge-to-edge windows (points). The keyboard replaces the bottom
    // inset while it shortens the windows. AppWindowModel hands them to Kit apps.
    Binding {
        target: AppWindowModel
        property: "safeArea"
        when: !SwitcherState.overlay
        restoreMode: Binding.RestoreNone
        value: ({ top: Theme.safeArea.top, right: Theme.safeArea.right, left: Theme.safeArea.left,
                  bottom: root.keyboardOverlap > 0 ? 0 : Theme.safeArea.bottom })
    }

    // An app window is on screen at rest (not drawn as a card by AppSwitcher): the status bar
    // takes its style from that window (shell Main.qml, AppWindowModel.activeBarStyle).
    readonly property bool appAtRest: AppWindowModel.activeWindowId >= 0 && !SwitcherState.overlay

    // Opaque backdrop behind the foreground app, only seen where a client has not drawn yet
    // (the window frames cover the screen, status bar strip included).
    Rectangle {
        objectName: "appBackdrop"
        anchors.fill: parent
        color: Theme.background
        visible: root.appAtRest
    }

    Repeater {
        id: windows
        model: AppWindowModel
        delegate: AppSurfaceView {
            id: view
            objectName: "appWindowView"
            required property var model
            required property bool active
            required property bool focused
            required property bool fullscreen
            required property int parentWindowId
            required property int rootWindowId
            required property bool edgeToEdge
            readonly property bool isDialog: parentWindowId >= 0
            // While AppSwitcher animates the app as a card it owns the pixels.
            readonly property bool shown: !SwitcherState.overlay
                                          && (active || (isDialog && rootWindowId === AppWindowModel.activeWindowId))
            // During a gesture the live surface stays in the scene, invisible,
            // while it holds keyboard focus (AppSwitcher draws the card).
            readonly property bool holdsInput: shown || (SwitcherState.overlay && !SwitcherState.inputDropped
                                                          && (active || (isDialog && rootWindowId === AppWindowModel.activeWindowId)))

            window: model
            frame: !isDialog
            sampleTopEdge: shown && !isDialog && !edgeToEdge && !fullscreen
            visible: holdsInput
            opacity: shown ? 1 : 0
            interactive: shown && !ShellState.locked
            // Launch animation: not interactive yet, but focus (and text-input focus) is
            // the app's already, so a field it focuses at start brings up the keyboard.
            focusable: holdsInput && !ShellState.locked
            z: isDialog ? 2 : 0
            // App windows: their screen frame (the client inside it, see AppSurfaceView);
            // dialogs keep their own size, centred in the app area and clamped to it.
            x: isDialog ? Theme.appArea.x + Math.max(0, (Theme.appArea.width - width) / 2) : 0
            y: isDialog ? Theme.appArea.y + Math.max(0, (Theme.appArea.height - root.keyboardOverlap - height) / 2) : 0
            width: isDialog ? Math.min(surfaceWidth, Theme.appArea.width) : Theme.screenWidth
            height: isDialog ? Math.min(surfaceHeight, Theme.appArea.height)
                             : Theme.screenHeight - root.keyboardOverlap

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

    function surfaceHasFocus(): bool {
        const w = root.Window.window
        for (let it = w ? w.activeFocusItem : null; it; it = it.parent)
            if (it === root)
                return true
        return false
    }

    function syncFocus(): void {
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
