// Osd — volume/brightness HUD and small top toasts.
//   show("volume") / show("brightness")   slim pill at the hardware-key edge
//   toast("Silent mode", "notifications-disabled-symbolic")   capsule at the top
// Volume keys, ringer (silent) changes and the orientation lock trigger these
// by themselves. Reads Audio/Display, writes only Audio.volume/Display.brightness
// while the pill is dragged.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    property string kind: ""   // "volume" | "brightness" | "" (hidden)
    property string toastText: ""
    property bool toastShown: false
    property int hideDelay: 1500
    property int toastDelay: 2000
    // side of the screen next to the volume keys (FP4: right)
    property string keySide: (Session.device && Session.device.volumeKeysSide) ? Session.device.volumeKeysSide : "right"

    property bool _shown: false
    property bool _held: false
    property bool _dragging: false
    property string _toastIcon: ""

    function show(k) {
        kind = k
        _shown = true
        appear.animateTo(1)
        bump()
        hideTimer.restart()
    }
    function hide() {
        _shown = false
        appear.animateTo(0)
    }
    function dismissToast() {
        toastTimer.stop()
        toastShown = false
        toastAppear.animateTo(0)
    }
    function toast(text, icon) {
        if (toastShown) { toastPulse.snapTo(0.06); toastPulse.animateTo(0) }
        toastText = text
        _toastIcon = icon || ""
        toastShown = true
        toastAppear.animateTo(1)
        toastTimer.restart()
        Haptics.selection()
    }
    function bump() {
        pill.grown = true
        growTimer.restart()
    }

    readonly property real _level: kind === "brightness" ? Display.brightness : (Audio.muted ? 0 : Audio.volume)
    readonly property string _icon: {
        if (kind === "brightness") return "display-brightness-symbolic"
        if (Audio.muted || Audio.volume <= 0) return "audio-volume-muted-symbolic"
        if (Audio.volume < 0.34) return "audio-volume-low-symbolic"
        if (Audio.volume < 0.67) return "audio-volume-medium-symbolic"
        return "audio-volume-high-symbolic"
    }

    Connections {
        target: HardwareKeys
        function onVolumeUp() { root.show("volume"); Haptics.selection() }
        function onVolumeDown() { root.show("volume"); Haptics.selection() }
        function onKeyEvent(key, pressed) {
            if (key === "volumeUp" || key === "volumeDown") {
                root._held = pressed
                if (!pressed) growTimer.restart()
            }
        }
    }
    Connections {
        target: Audio
        function onSilentModeChanged() {
            root.toast(Audio.silentMode ? qsTr("Silent mode") : qsTr("Ringer on"),
                       Audio.silentMode ? "notifications-disabled-symbolic" : "notification-symbolic")
        }
    }
    Connections {
        target: Display
        function onBrightnessChanged() { if (!root._dragging) root.show("brightness") }
    }
    Connections {
        target: ShellState
        function onRotationLockedChanged() {
            root.toast(ShellState.rotationLocked ? qsTr("Orientation lock on") : qsTr("Orientation lock off"),
                       "object-rotate-right-symbolic")
        }
    }

    Timer { id: hideTimer; interval: root.hideDelay; onTriggered: if (!root._dragging) root.hide() }
    Timer { id: growTimer; interval: 220; onTriggered: if (!root._held) pill.grown = false }
    Timer {
        id: toastTimer; interval: root.toastDelay
        onTriggered: { root.toastShown = false; toastAppear.animateTo(0) }
    }

    SpringValue {
        id: appear
        preset: Motion.bouncy
        onRunningChanged: if (!running && value < 0.005 && !root._shown) root.kind = ""
    }
    SpringValue { id: toastAppear; preset: Motion.bouncy }
    SpringValue { id: toastPulse; preset: Motion.bouncy; value: 0 }

    OsdPill {
        id: pill
        objectName: "osdHud"
        visible: root.kind !== "" || appear.value > 0.005
        readonly property real edgeGap: Theme.spacing.m
        y: Math.round((root.height - height) / 2)
        x: root.keySide === "left" ? edgeGap - (1 - appear.value) * (width + edgeGap)
                                   : root.width - width - edgeGap + (1 - appear.value) * (width + edgeGap)
        opacity: Math.min(1, appear.value * 1.5)
        level: root._level
        iconName: root._icon
        silent: root.kind === "volume" && Audio.silentMode
        onUserLevel: (v) => {
            if (root.kind === "brightness") Display.brightness = v
            else { Audio.volume = v; if (v > 0) Audio.muted = false }
        }
        onInteracting: (active) => {
            root._dragging = active
            if (active) {
                hideTimer.stop()
                // grabbing a pill that is sliding away brings it back
                if (!root._shown) { root._shown = true; appear.animateTo(1) }
            } else hideTimer.restart()
        }
    }

    OsdToast {
        id: toastItem
        objectName: "osdToast"
        text: root.toastText
        iconName: root._toastIcon
        visible: root.toastShown || toastAppear.value > 0.005
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.statusBarHeight + Theme.spacing.s - (1 - toastAppear.value) * (height + Theme.statusBarHeight)
        opacity: Math.min(1, toastAppear.value * 1.5)
        scale: 0.9 + 0.1 * Math.min(1, toastAppear.value) + toastPulse.value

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
