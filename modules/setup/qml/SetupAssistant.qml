// SetupAssistant — the first-run assistant (shell slot "setup", z 95). Visible until
// ShellState.setupComplete. Steps are pages on a spring-driven horizontal track;
// the left edge drags back 1:1. See ../README.md.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    objectName: "setupAssistant"

    // Step indices (page order).
    readonly property int stepHello: 0
    readonly property int stepLanguage: 1
    readonly property int stepWifi: 2
    readonly property int stepPasscode: 3
    readonly property int stepAppearance: 4
    readonly property int stepMotion: 5
    readonly property int stepDone: 6
    readonly property int stepCount: 7

    property int step: 0
    // Animated (fractional) page position, follows the finger while dragging back.
    readonly property real position: track.value
    readonly property alias store: store
    readonly property bool leaving: exit.running
    readonly property bool dragging: backDrag.active

    visible: !ShellState.setupComplete || exit.running
    opacity: 1 - Motion.clamp(exit.value, 0, 1)
    scale: 1 + Motion.clamp(exit.value, 0, 1) * 0.04
    // Completing is a short cross-fade into the home screen.

    SetupStore { id: store }
    SpringValue { id: track; preset: Motion.snappy }
    SpringValue { id: exit; preset: Motion.smooth; epsilon: 0.002 }

    function goTo(n, velocity) {
        step = Motion.clamp(n, 0, stepCount - 1)
        track.animateTo(step, velocity)
    }
    function next() {
        if (step < stepCount - 1) {
            Haptics.selection()
            goTo(step + 1)
        }
    }
    function back() {
        if (step > 0)
            goTo(step - 1)
    }

    // Appearance: "light" | "dark" | "auto". Writes ShellState.darkMode.
    function isNight(hour) { return hour >= 19 || hour < 7 }
    function setAppearance(mode) {
        store.appearance = mode
        applyAppearance()
    }
    function applyAppearance() {
        const m = store.appearance
        ShellState.darkMode = m === "dark" || (m === "auto" && isNight(Clock.now.getHours()))
    }
    Timer {
        interval: 60000
        repeat: true
        running: store.appearance === "auto" && root.visible
        onTriggered: root.applyAppearance()
    }

    function finish() {
        store.complete = true
        ShellState.setupComplete = true
        Haptics.notification(Haptics.Success)
        exit.snapTo(0)
        exit.animateTo(1)
    }

    // A session that is set up again from scratch (tests, "reset") restarts at the greeting.
    Connections {
        target: ShellState
        function onSetupCompleteChanged() {
            if (!ShellState.setupComplete) {
                exit.stop()
                exit.snapTo(0)
                root.step = 0
                track.snapTo(0)
            }
        }
    }

    // Swallow input while visible.
    MouseArea { anchors.fill: parent }

    HelloPage { assistant: root; index: root.stepHello; onPrimaryClicked: root.next() }
    LanguagePage { assistant: root; index: root.stepLanguage }
    WifiPage { assistant: root; index: root.stepWifi }
    PasscodePage { assistant: root; index: root.stepPasscode }
    AppearancePage { assistant: root; index: root.stepAppearance }
    AccessibilityPage { assistant: root; index: root.stepMotion }
    DonePage { assistant: root; index: root.stepDone }

    // Back gesture: drag from the left edge, the page follows the finger 1:1.
    Item {
        id: edge
        objectName: "backEdge"
        width: Theme.edge.side + 8
        height: parent.height
        z: 50
        enabled: root.step > 0 && !root.leaving
        property real startPos: 0
        property real dx: 0
        property double lastMove: 0
        DragHandler {
            id: backDrag
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    track.stop()
                    edge.startPos = root.step
                } else {
                    const w = root.width
                    const dx = edge.dx
                    // A finger that rested before lifting has no fling velocity.
                    const vx = Date.now() - edge.lastMove > 80 ? 0 : centroid.velocity.x
                    const goBack = Motion.project(dx, vx) > w / 2
                    root.goTo(goBack ? root.step - 1 : root.step, -vx / w)
                    if (goBack)
                        Haptics.impact(Haptics.Light)
                }
            }
            onCentroidChanged: {
                if (!active)
                    return
                const dx = Math.max(0, centroid.position.x - centroid.pressPosition.x)
                edge.dx = dx
                edge.lastMove = Date.now()
                track.snapTo(edge.startPos - dx / root.width)
            }
        }
    }
}
