// PerfOverlay - a small translucent pill under the status bar with the last second of frame
// statistics: fps, frame time median / worst (ms), dropped frames (interval > 1.5 x vsync) and the
// GPU's load and clock ("n/a" where the kernel does not offer them). Developer aid: Settings >
// Developer > Performance Overlay (developer.perfOverlay); shell/Main.qml loads it only while on.
//
// It never takes touches (no handlers, not even hover), and never asks for frames itself: PerfStats
// samples only while the shell renders, twice a second, and shows "idle" when nothing animates. The
// hitch time (late ms per second of interaction: < 5 good, 5-10 noticeable, > 10 act) is the "hitch" figure.
// Developer aid only: while it is loaded, the Connections below name what the user is doing (switcher, home
// page, ...) for the per-interaction log lines and time app launches. The last ten seconds also go to ~/.local/state/tessera/perf.log (see PerfStats).
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "perfOverlay"
    // Measure while on screen; tests and tools may drive `stats` directly instead.
    property bool measuring: visible
    readonly property alias stats: stats
    readonly property string text: format(stats)
    readonly property real pillY: Theme.statusBarHeight + Theme.spacing.xs

    enabled: false          // belt and braces: no input events reach this item or its children
    width: parent ? parent.width : Theme.screenWidth
    height: parent ? parent.height : Theme.screenHeight

    function ms(v: var): var { return v > 0 ? v.toFixed(1) : "-" }
    function format(s: var): var {
        const gpu = (s.gpuLoad >= 0 ? s.gpuLoad + "%" : "n/a") + (s.gpuMHz >= 0 ? " " + s.gpuMHz + " MHz" : "")
        if (s.idle)
            return "idle  ·  GPU " + gpu
        const hitch = s.hitchMs === undefined ? "" : "  ·  hitch " + s.hitchMs.toFixed(1) + " ms/s"
        return s.fps + " fps  ·  " + ms(s.medianMs) + " / " + ms(s.worstMs) + " ms  ·  drop " + s.dropped
               + hitch + "  ·  GPU " + gpu
    }

    PerfStats {
        id: stats
        window: root.Window.window
        active: root.measuring
    }

    // Names for the interaction lines: the overlay or transition that just started or ended.
    Connections {
        target: ShellState
        enabled: root.measuring
        function onSwitcherOpenChanged() { stats.noteInteraction(ShellState.switcherOpen ? "switcher-open" : "switcher-close") }
        function onCcOpenChanged() { stats.noteInteraction(ShellState.ccOpen ? "cc-open" : "cc-close") }
        function onNcOpenChanged() { stats.noteInteraction(ShellState.ncOpen ? "nc-open" : "nc-close") }
        function onSearchOpenChanged() { stats.noteInteraction(ShellState.searchOpen ? "search-open" : "search-close") }
        function onAppLibraryOpenChanged() { stats.noteInteraction(ShellState.appLibraryOpen ? "library-open" : "library-close") }
        function onFolderOpenChanged() { stats.noteInteraction(ShellState.folderOpen ? "folder-open" : "folder-close") }
        function onEditModeChanged() { stats.noteInteraction(ShellState.editMode ? "edit-on" : "edit-off") }
        function onHomePageChanged() { stats.noteInteraction("home-page") }
        function onAppVisibleChanged() { stats.noteInteraction(ShellState.appVisible ? "app-open" : "app-close") }
        function onLockedChanged() { stats.noteInteraction(ShellState.locked ? "lock" : "unlock") }
        function onKeyboardVisibleChanged() { stats.noteInteraction(ShellState.keyboardVisible ? "keyboard-show" : "keyboard-hide") }
        function onActiveGestureChanged() { if (ShellState.activeGesture !== "") stats.noteInteraction("gesture:" + ShellState.activeGesture) }
        // The tap of an app launch (icon, search result, notification): the start of its timeline.
        function onLaunchSerialChanged() {
            const id = ShellState.launchingAppId
            stats.launchTapped(id, AppWindowModel.findByAppId(id) >= 0)
        }
    }

    // First buffer of the launched app: the window of the launch appears.
    Connections {
        target: AppWindowModel
        enabled: root.measuring
        function onWindowAdded(windowId: int): void {
            const w = AppWindowModel.window(windowId)
            if (w.appId)
                stats.windowMapped(w.appId, w.surface)
        }
    }

    Rectangle {
        id: pill
        objectName: "perfOverlayPill"
        x: (root.width - width) / 2
        y: root.pillY
        width: label.implicitWidth + Theme.spacing.m * 2
        height: label.implicitHeight + Theme.spacing.xs * 2
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.62)
        border.width: 0.5
        border.color: Qt.rgba(1, 1, 1, 0.18)

        Text {
            id: label
            objectName: "perfOverlayText"
            anchors.centerIn: parent
            text: root.text
            color: stats.idle ? Qt.rgba(1, 1, 1, 1)
                 : stats.hitchMs > 10 ? Theme.red
                 : stats.hitchMs >= 5 || stats.dropped > 0 ? Theme.orange : Qt.rgba(1, 1, 1, 1)
            readonly property var style: Theme.textStyle("caption2", { emphasized: true, capped: true }).font
            font.family: style.family
            font.pixelSize: style.pixelSize
            font.weight: style.weight
            font.features: Theme.tabularFeatures
        }
    }
}
