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

    function goTo(n: var, velocity: var): void {
        step = Motion.clamp(n, 0, stepCount - 1)
        track.animateTo(step, velocity)
    }
    // The passcode step changes the account password through services' PasscodeAuth
    // (docs/specs/biometrics.md, SU-1), which the lock screen verifies against. Without it
    // (older services) the step is skipped: a code that locks nothing would be a false promise.
    property bool passcodeStepEnabled: store.passcodeAuth !== null
    function next(): void {
        if (step < stepCount - 1) {
            Haptics.selection()
            const n = step + 1
            goTo(n === stepPasscode && !passcodeStepEnabled ? n + 1 : n)
        }
    }
    // A page that is saving something (the passcode) cannot be left until it is done.
    property bool leaveBlocked: false
    function back(): void {
        if (step > 0 && !leaveBlocked) {
            const n = step - 1
            goTo(n === stepPasscode && !passcodeStepEnabled ? n - 1 : n)
        }
    }

    // Appearance: "light" | "dark" | "auto". Writes ShellState.darkMode.
    function isNight(hour: var): bool { return hour >= 19 || hour < 7 }
    function setAppearance(mode: var): void {
        store.appearance = mode
        applyAppearance()
    }
    function applyAppearance(): void {
        const m = store.appearance
        ShellState.darkMode = m === "dark" || (m === "auto" && isNight(Clock.now.getHours()))
    }
    readonly property alias autoTimer: autoTimer
    Timer {
        id: autoTimer
        interval: 60000
        repeat: true
        // Also runs after setup: Auto keeps following the schedule while the shell is up.
        running: store.appearance === "auto" && (root.visible || store.complete)
        onTriggered: root.applyAppearance()
    }

    // The store (settings.json) and ShellState.setupComplete (shell.conf) are two copies of
    // one fact. If the shell state was lost, the store restores it; the stored appearance is
    // re-applied once so Auto/Dark survive a restart.
    function syncFromStore(): void {
        if (store.complete) {
            if (!ShellState.setupComplete)
                ShellState.setupComplete = true
            applyAppearance()
        }
    }
    Component.onCompleted: syncFromStore()
    function finish(): void {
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

    // The pages (~1200 items, animated glows) exist only while the assistant is on screen: they
    // are built when setup is incomplete and dropped once its exit animation has ended. The
    // assistant itself stays (its appearance timer keeps running and a reset rebuilds the pages).
    Loader {
        id: pages
        objectName: "setupPages"
        anchors.fill: parent
        active: !ShellState.setupComplete || exit.running
        sourceComponent: Item {
            HelloPage { assistant: root; index: root.stepHello; onPrimaryClicked: root.next() }
            LanguagePage { assistant: root; index: root.stepLanguage }
            WifiPage { assistant: root; index: root.stepWifi }
            PasscodePage { assistant: root; index: root.stepPasscode }
            AppearancePage { assistant: root; index: root.stepAppearance }
            AccessibilityPage { assistant: root; index: root.stepMotion }
            DonePage { assistant: root; index: root.stepDone }
        }
    }

    // Back gesture: drag from the left edge, the page follows the finger 1:1.
    Item {
        id: edge
        objectName: "backEdge"
        width: Theme.edge.side + 8
        height: parent.height
        z: 50
        enabled: root.step > 0 && !root.leaving && !root.leaveBlocked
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
                    const goBack = Motion.project(dx, vx, 0.998) > w / 2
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
