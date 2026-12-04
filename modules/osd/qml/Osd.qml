// Osd - volume/brightness HUD and small top toasts.
//   show("volume") / show("brightness")   capsule at the hardware-key edge
//   toast("Silent mode", "notifications-disabled-symbolic")   capsule at the top
//
// Triggers (spec 7.1): only hardware keys show the HUD. Volume keys (Audio
// changes the level itself), brightness keys (stepped here by 1/16). Changes
// made by Control Center, Settings or the HUD's own drag never pop it, and
// nothing shows while Control Center or the power sheet is open. Ringer
// (silent) and orientation-lock changes show a toast.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    property string kind: ""   // "volume" | "brightness" | "" (hidden)
    property string toastText: ""
    property bool toastShown: false
    property int hideDelay: 1500        // after the last key press
    property int touchHideDelay: 2000   // after the finger lifts
    property int toastDelay: 2000
    // side of the screen next to the volume keys (FP4: right)
    property string keySide: (Session.device && Session.device.volumeKeysSide) ? Session.device.volumeKeysSide : "right"
    // vertical centre of the volume key pair (device profile; fallback 0.35 H)
    property real keysCenterY: (Session.device && Session.device.volumeKeysCenterY > 0)
                               ? Session.device.volumeKeysCenterY : 0.35 * height
    // one brightness key press
    property real brightnessStep: 1 / 16
    // true while a HUD may not appear (Control Center sliders show the change)
    readonly property bool suppressed: ShellState.ccOpen || ShellState.powerMenuOpen

    // appear spring (0 hidden .. 1 in place) and whether it is still moving
    readonly property real appearValue: appear.value
    readonly property bool appearing: appear.running

    property bool _shown: false
    property bool _dragging: false
    property string _toastIcon: ""
    property bool _toastSlashed: false
    property bool _volumeMoved: false
    property bool _limitBuzzed: false

    function show(k: var): void {
        if (suppressed)
            return
        kind = k
        _shown = true
        appear.animateTo(1)
        hideTimer.interval = hideDelay
        hideTimer.restart()
    }
    function hide(): void {
        _shown = false
        hideTimer.stop()
        appear.animateTo(0)
    }
    function dismissToast(): void {
        toastTimer.stop()
        toastShown = false
        toastAppear.animateTo(0)
    }
    function toast(text: var, icon: var, slashed: var): void {
        if (toastShown) { toastPulse.snapTo(0.06); toastPulse.animateTo(0) }
        toastText = text
        _toastIcon = icon || ""
        _toastSlashed = !!slashed
        toastShown = true
        toastAppear.animateTo(1)
        toastTimer.restart()
        Haptics.selection()
    }

    // A key press that cannot move the level further: stretch, one haptic per arrival.
    function _limitPress(up: var): void {
        if (kind !== "" && _shown)
            pill.bumpLimit(up)
        if (!_limitBuzzed) {
            Haptics.impact(Haptics.Rigid)
            _limitBuzzed = true
        }
    }
    function _volumeKey(up: var): void {
        // Audio has already applied the step (it is connected first).
        var lvl = Audio.muted ? 0 : Audio.volume
        var atLimit = up ? lvl >= 1 : lvl <= 0
        var moved = _volumeMoved
        _volumeMoved = false
        if (suppressed)
            return
        show("volume")
        if (atLimit && !moved)
            _limitPress(up)
        else if (!atLimit)
            _limitBuzzed = false
    }
    function brightnessKey(up: var): void {
        var b = Display.brightness
        var nb = Motion.clamp(b + (up ? brightnessStep : -brightnessStep), 0.01, 1)
        if (nb !== b)
            Display.brightness = nb
        if (suppressed)
            return
        show("brightness")
        if (nb === b)
            _limitPress(up)
        else
            _limitBuzzed = false
    }

    readonly property real _level: kind === "brightness" ? Display.brightness : (Audio.muted ? 0 : Audio.volume)
    readonly property string _icon: {
        if (kind === "brightness") return "display-brightness-symbolic"
        if (Audio.muted || Audio.volume <= 0) return "audio-volume-muted-symbolic"
        if (Audio.volume < 0.34) return "audio-volume-low-symbolic"
        if (Audio.volume < 0.67) return "audio-volume-medium-symbolic"
        return "audio-volume-high-symbolic"
    }

    onSuppressedChanged: if (suppressed && _shown && !_dragging) hide()

    Connections {
        target: HardwareKeys
        // No key haptics: the physical key is the feedback.
        function onVolumeUp() { root._volumeKey(true) }
        function onVolumeDown() { root._volumeKey(false) }
        function onKeyEvent(key, pressed) {
            // Emitted before Audio applies the step: start tracking this press.
            if (pressed && (key === "volumeUp" || key === "volumeDown")) root._volumeMoved = false
            // Brightness keys, once core maps them (core-request in docs/core-requests/osd.md).
            if (pressed && key === "brightnessUp") root.brightnessKey(true)
            else if (pressed && key === "brightnessDown") root.brightnessKey(false)
        }
    }
    // Until core forwards brightness keys, catch them here (they pass through
    // HardwareKeys unhandled, so this never double-steps).
    Shortcut {
        sequences: ["Monitor Brightness Up"]
        context: Qt.ApplicationShortcut
        onActivated: root.brightnessKey(true)
    }
    Shortcut {
        sequences: ["Monitor Brightness Down"]
        context: Qt.ApplicationShortcut
        onActivated: root.brightnessKey(false)
    }
    Connections {
        target: Audio
        function onVolumeChanged() { root._volumeMoved = true }
        function onMutedChanged() { root._volumeMoved = true }
        function onSilentModeChanged() {
            root.toast(Audio.silentMode ? qsTr("Silent mode") : qsTr("Ringer on"),
                       "bell", Audio.silentMode)
        }
    }
    Connections {
        target: ShellState
        function onRotationLockedChanged() {
            root.toast(ShellState.rotationLocked ? qsTr("Orientation lock on") : qsTr("Orientation lock off"),
                       "object-rotate-right-symbolic")
        }
    }

    Timer { id: hideTimer; interval: root.hideDelay; onTriggered: if (!root._dragging) root.hide() }
    Timer {
        id: toastTimer; interval: root.toastDelay
        onTriggered: { root.toastShown = false; toastAppear.animateTo(0) }
    }

    SpringValue {
        id: appear
        // in: bouncy; out: smooth (spec 7.3)
        preset: root._shown ? Motion.bouncy : Motion.smooth
        onRunningChanged: if (!running && value < 0.005 && !root._shown) root.kind = ""
    }
    SpringValue { id: toastAppear; preset: Motion.bouncy }
    SpringValue { id: toastPulse; preset: Motion.bouncy; value: 0 }

    // One blur of the underlay for the pill and the toast: sliding, stretching and
    // bouncing them then costs no re-capture and re-blur (~7 passes) per frame.
    MaterialBackdrop {
        id: osdBackdrop
        active: pill.visible || toastItem.visible
        blur: Theme.materials.thick.blur
        secondBlur: Theme.materials.thin.blur
    }

    OsdPill {
        id: pill
        objectName: "osdHud"
        sharedBackdrop: osdBackdrop
        visible: root.kind !== "" || appear.value > 0.005
        side: root.keySide
        readonly property real a: Motion.clamp(appear.value, 0, 1.2)
        readonly property real slide: Motion.reduced ? 0 : (1 - Math.min(1, a)) * width
        y: Math.round(root.keysCenterY - height / 2)
        x: root.keySide === "left" ? -slide : root.width - width + slide
        opacity: Motion.reduced ? Math.min(1, a) : Math.min(1, a * 1.5)
        transform: Scale {
            origin.y: pill.height / 2
            yScale: Motion.reduced ? 1 : 0.8 + 0.2 * pill.a
        }
        level: root._level
        iconName: root._icon
        silent: root.kind === "volume" && Audio.silentMode
        Accessible.role: Accessible.Indicator
        Accessible.name: (root.kind === "brightness" ? qsTr("Brightness") : qsTr("Volume")) + " "
                         + Math.round(root._level * 100) + qsTr(" percent")
        onUserLevel: (v) => {
            if (root.kind === "brightness") Display.brightness = Math.max(0.01, v)
            else { Audio.volume = v; if (v > 0) Audio.muted = false }
        }
        onInteracting: (active) => {
            root._dragging = active
            if (active) {
                hideTimer.stop()
                // grabbing a pill that is sliding away brings it back
                if (!root._shown) { root._shown = true; appear.animateTo(1) }
            } else {
                hideTimer.interval = root.touchHideDelay
                hideTimer.restart()
            }
        }
        onFlungAway: root.hide()
    }

    OsdToast {
        id: toastItem
        objectName: "osdToast"
        sharedBackdrop: osdBackdrop
        text: root.toastText
        iconName: root._toastIcon
        slashed: root._toastSlashed
        visible: root.toastShown || toastAppear.value > 0.005
        anchors.horizontalCenter: parent.horizontalCenter
        // Spec 7.4: top edge at statusBarHeight + 6, appears from 20 pt above at
        // scale 0.9 with the bouncy spring; Reduce Motion fades only.
        readonly property real restY: Theme.statusBarHeight + 6
        y: ShellState.reduceMotion ? restY : restY - (1 - toastAppear.value) * 20
        opacity: Motion.clamp(toastAppear.value * 1.5, 0, 1)
        scale: ShellState.reduceMotion ? 1 : 0.9 + 0.1 * Math.min(1, toastAppear.value) + toastPulse.value

        MouseArea {
            objectName: "osdToastTouch"
            anchors.fill: parent
            anchors.margins: -Theme.spacing.s
            property real startY: 0
            onPressed: (m) => startY = m.y
            onReleased: (m) => { if (m.y - startY < -12 || Math.abs(m.y - startY) < 6) root.dismissToast() }
        }
    }
}
