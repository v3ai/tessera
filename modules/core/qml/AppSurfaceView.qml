// AppSurfaceView — renders one AppWindowModel entry: the live Wayland surface
// (ShellSurfaceItem, popups included) or, for mock windows, a placeholder.
//
//   AppSurfaceView { window: AppWindowModel.get(0); width: ...; height: ... }
//
// Several views of one window may exist at once (app layer + switcher card);
// set `interactive: false` on all but the one that should receive input.
// takeFocus() gives the live surface Qt focus, the seat's keyboard focus and
// text-input focus (needed for the on-screen keyboard); only call it on the
// view that holds the input (`focusable`, by default the interactive one).
//
// A client wider than the view (a desktop app that draws at its own minimum size
// although it was configured to the app area) is scaled down to the view's width,
// keeping its aspect, top-left aligned; input maps back through the transform.
// Height alone never scales (the keyboard shortens app views on purpose).
import QtQuick
import QtWayland.Compositor

Item {
    id: root
    // A row from AppWindowModel (get()/window() map, or model data in a delegate).
    property var window: null
    property bool interactive: true
    // May take the focus while not interactive: the app layer's view during the launch
    // animation, so a client that focuses a text field at start has text-input focus when
    // it enables it (Qt's compositor drops text-input requests from an unfocused client).
    property bool focusable: interactive
    readonly property var shellSurface: window && window.shellSurface ? window.shellSurface : null
    readonly property bool isMock: shellSurface === null
    readonly property int windowId: window && window.windowId !== undefined ? window.windowId : -1
    // Size the client's current buffer covers, in points (0 for mock windows).
    readonly property real surfaceWidth: isMock ? 0 : surfaceItem.width
    readonly property real surfaceHeight: isMock ? 0 : surfaceItem.height
    // < 1 while the client's buffer is wider than the view (see above).
    readonly property real fitScale: !isMock && width > 0 && surfaceItem.width > width + 0.5
                                     ? width / surfaceItem.width : 1

    function takeFocus() {
        if (!isMock && focusable)
            surfaceItem.takeFocus()
    }

    clip: true

    AppShellSurfaceItem {
        id: surfaceItem
        visible: !root.isMock
        shellSurface: root.shellSurface
        autoCreatePopupItems: true
        // The built-in xdg integration repositions moveItem on maximize/move
        // requests; layout belongs to the shell, so give it a dummy.
        moveItem: Item {}
        inputEventsEnabled: root.interactive
        touchEventsEnabled: root.interactive
        transform: Scale { xScale: root.fitScale; yScale: root.fitScale }
    }

    Loader {
        anchors.fill: parent
        active: root.isMock && root.window !== null
        sourceComponent: Rectangle {
            readonly property color tint: root.window && root.window.color ? root.window.color : Theme.gray
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.lighter(tint, 1.35) }
                GradientStop { position: 1.0; color: Qt.darker(tint, 1.25) }
            }
            Column {
                anchors.centerIn: parent
                spacing: Theme.spacing.m
                AppIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    appId: root.window && root.window.appId ? root.window.appId : ""
                    size: 88
                }
                ShellText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.window ? (root.window.name || root.window.title || "") : ""
                    font: Theme.title2
                    color: "white"
                }
                ShellText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "mock window"
                    font: Theme.footnote
                    color: Qt.rgba(1, 1, 1, 0.7)
                }
            }
        }
    }
}
