// PowerSheet - what the long press on the power key opens (overlays spec 8): the
// screen below blurs and dims, a slide-to-power-off track, Restart, an emergency
// track and a round Cancel. No title. Touches outside the controls do nothing.
// While the power knob moves, the other controls fade and the screen darkens with it.
//
// Committing power off or restart fades the other controls, then the screen to
// black with a small spinner, and only then asks PowerController to act.
// Dismissed by Cancel, a short press of the power key (PowerController), an
// incoming call, or `idleTimeoutMs` without touches.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    objectName: "powerSheet"

    readonly property bool open: ShellState.powerMenuOpen
    // 0..1, springs (the veil).
    readonly property real presence: present.value
    readonly property alias powerSlider: powerSlide
    readonly property alias emergencySlider: emergencySlide
    // "" | "power" | "reboot": a commit is running (fade, black, then the action).
    readonly property string committing: _committing
    property int idleTimeoutMs: PowerStyle.idleTimeoutMs

    property string _committing: ""

    visible: open || presence > 0.001 || _committing !== ""

    // ------------------------------------------------------------ motion
    SpringValue { id: present; preset: Motion.smooth }
    SpringValue { id: dropIn; preset: Motion.bouncy }      // power slider from 40 pt above
    SpringValue { id: rise1; preset: Motion.smooth }       // restart
    SpringValue { id: rise2; preset: Motion.smooth }       // emergency
    SpringValue { id: rise3; preset: Motion.smooth }       // cancel
    readonly property var _rises: [rise1, rise2, rise3]
    property int _stagger: 0
    Timer {
        id: staggerTimer
        interval: PowerStyle.staggerMs
        repeat: true
        onTriggered: {
            root._rises[root._stagger].animateTo(1)
            if (++root._stagger >= root._rises.length)
                stop()
        }
    }
    function _to(sv: var, v: var): void {
        if (ShellState.reduceMotion) sv.snapTo(v)
        else sv.animateTo(v)
    }
    onOpenChanged: {
        if (open) {
            _committing = ""
            controlsFade.stop()
            blackout.stop()
            root.controlsOpacity = 1
            root.blackOpacity = 0
            powerSlide.reset()
            emergencySlide.reset()
            Haptics.impact(Haptics.Medium)
            _to(present, 1)
            _to(dropIn, 1)
            if (ShellState.reduceMotion) {
                for (const r of _rises) r.snapTo(1)
            } else {
                _stagger = 0
                staggerTimer.restart()
            }
            idleTimer.restart()
        } else {
            staggerTimer.stop()
            idleTimer.stop()
            _endCommit()
            for (const sv of [present, dropIn, rise1, rise2, rise3])
                _to(sv, 0)
        }
    }
    Component.onCompleted: {
        const v = open ? 1 : 0
        for (const sv of [present, dropIn, rise1, rise2, rise3])
            sv.snapTo(v)
    }

    function close(): void { ShellState.powerMenuOpen = false }

    // ------------------------------------------------------------ dismissal
    Timer {
        id: idleTimer
        objectName: "powerIdleTimer"
        interval: root.idleTimeoutMs
        onTriggered: if (root._committing === "") root.close()
    }
    Connections {
        target: Telephony
        // the call UI wins
        function onCallStateChanged() {
            if (Telephony.callState === "ringing" && root.open && root._committing === "")
                root.close()
        }
    }

    // ------------------------------------------------------------ commit sequence
    property real controlsOpacity: 1
    property real blackOpacity: 0
    NumberAnimation {
        id: controlsFade
        target: root; property: "controlsOpacity"; to: 0
        duration: PowerStyle.fadeOutMs
    }
    NumberAnimation {
        id: blackout
        target: root; property: "blackOpacity"; to: 1
        duration: PowerStyle.blackoutMs
        onFinished: {
            if (root._committing === "power")
                PowerController.powerOff()
            else if (root._committing === "reboot")
                PowerController.reboot()
            // Still here a while later (mock, or the request was refused): give the screen back.
            stillAlive.restart()
        }
    }
    Timer {
        id: stillAlive
        interval: 4000
        onTriggered: root.close()
    }
    function _endCommit(): void {
        stillAlive.stop()
        controlsFade.stop()
        blackout.stop()
        _committing = ""
        controlsOpacity = 1
        blackOpacity = 0
    }
    function commit(kind: var): void {
        if (_committing !== "")
            return
        _committing = kind
        idleTimer.stop()
        Haptics.impact(Haptics.Heavy)
        controlsFade.restart()
        blackout.restart()
    }

    // ------------------------------------------------------------ backdrop
    Material {
        id: backdropMaterial
        anchors.fill: parent
        kind: "overlay"
        opacity: Motion.clamp(root.presence, 0, 1)
        // The veil folded into the tint: one full-screen blend less per frame. With the
        // material at opacity s, tint (c1, a1) then veil (c2, a2) at opacity s give the
        // same pixels as one tint of alpha a1 + a2 - s a1 a2 and premultiplied colour
        // c1 (1 - s a2) + c2 at opacity s. Software rendering and Reduce Transparency keep
        // the material's own fill and the separate veil.
        tint: effectsAvailable ? root._foldTint(spec.tint, PowerStyle.veil, opacity) : undefined
    }
    Rectangle {
        objectName: "powerVeil"
        anchors.fill: parent
        visible: !backdropMaterial.effectsAvailable
        color: PowerStyle.veil
        opacity: Motion.clamp(root.presence, 0, 1)
    }
    function _foldTint(t1: var, t2: var, s: var): var {
        s = Math.max(s, 0.001)
        const a = t1.a + t2.a - s * t1.a * t2.a
        if (a <= 0)
            return Qt.rgba(0, 0, 0, 0)
        const k1 = t1.a * (1 - s * t2.a), k2 = t2.a
        return Qt.rgba((t1.r * k1 + t2.r * k2) / a, (t1.g * k1 + t2.g * k2) / a, (t1.b * k1 + t2.b * k2) / a, a)
    }

    Rectangle {
        objectName: "powerDarken"
        anchors.fill: parent
        color: PowerStyle.black
        opacity: powerSlide.progress * PowerStyle.slideDarken * Motion.clamp(root.presence, 0, 1)
        visible: opacity > 0.001
    }

    // Takes every press so nothing underneath reacts; taps outside the controls do nothing.
    MouseArea {
        objectName: "powerScrim"
        anchors.fill: parent
        enabled: root.open || root._committing !== ""
    }

    // ------------------------------------------------------------ controls
    readonly property real trackWidth: width - 2 * PowerStyle.sideInset
    // What is left of Restart, the emergency track and Cancel: they go as the power knob moves.
    readonly property real othersOpacity: controlsOpacity
        * Motion.clamp(1 - powerSlide.progress / PowerStyle.slideFadeEnd, 0, 1)
    readonly property real powerTop: Theme.statusBarHeight + PowerStyle.trackTopGap

    PowerSlider {
        id: powerSlide
        objectName: "powerSlider"
        x: PowerStyle.sideInset
        y: root.powerTop - (1 - dropIn.value) * (ShellState.reduceMotion ? 0 : PowerStyle.dropDistance)
        width: root.trackWidth
        height: PowerStyle.trackHeight
        opacity: Motion.clamp(dropIn.value, 0, 1) * (root._committing === "power" ? 1 : root.controlsOpacity)
        enabled: root._committing === ""
        text: qsTr("slide to power off")
        onCommitted: root.commit("power")
    }

    // Restart
    Rectangle {
        objectName: "rebootButton"
        x: PowerStyle.sideInset
        y: root.powerTop + PowerStyle.trackHeight + PowerStyle.buttonGap
           + (1 - rise1.value) * (ShellState.reduceMotion ? 0 : PowerStyle.riseDistance)
        width: root.trackWidth
        height: PowerStyle.buttonHeight
        radius: height / 2
        color: rebootArea.pressed ? PowerStyle.glassPressed : PowerStyle.glass
        opacity: Motion.clamp(rise1.value, 0, 1) * root.othersOpacity
        scale: rebootArea.pressed ? 0.97 : 1
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Restart")
        ShellText {
            anchors.centerIn: parent
            text: qsTr("Restart")
            font: Theme.headline
            color: Theme.onWallpaper
        }
        MouseArea {
            id: rebootArea
            anchors.fill: parent
            enabled: root._committing === ""
            onClicked: root.commit("reboot")
        }
    }

    PowerSlider {
        id: emergencySlide
        objectName: "emergencySlider"
        x: PowerStyle.sideInset
        y: Math.round(root.height * PowerStyle.emergencyTop)
           + (1 - rise2.value) * (ShellState.reduceMotion ? 0 : PowerStyle.riseDistance)
        width: root.trackWidth
        height: PowerStyle.trackHeight
        opacity: Motion.clamp(rise2.value, 0, 1) * root.othersOpacity
        enabled: root._committing === ""
        shimmer: false
        text: qsTr("Emergency call")
        icon: "call-start-symbolic"
        knobColor: Theme.red
        glyphColor: Theme.onWallpaper
        onCommitted: {
            Haptics.notification(Haptics.Warning)
            PowerController.requestEmergency()
            root.close()
        }
    }

    // Cancel: round glass button, label below.
    Item {
        id: cancelBox
        objectName: "powerCancelBox"
        width: PowerStyle.cancelSize
        height: PowerStyle.cancelSize
        x: (root.width - width) / 2
        y: root.height - PowerStyle.cancelBottomInset - height
           + (1 - rise3.value) * (ShellState.reduceMotion ? 0 : PowerStyle.riseDistance)
        opacity: Motion.clamp(rise3.value, 0, 1) * root.othersOpacity

        Rectangle {
            id: cancel
            objectName: "powerCancel"
            anchors.fill: parent
            radius: width / 2
            color: cancelArea.pressed ? PowerStyle.glassPressed : PowerStyle.glass
            scale: cancelArea.pressed ? 0.92 : 1
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Cancel")
            Repeater {
                model: [45, -45]
                delegate: Rectangle {
                    required property int modelData
                    anchors.centerIn: parent
                    width: PowerStyle.cancelGlyph
                    height: PowerStyle.cancelStroke
                    radius: height / 2
                    rotation: modelData
                    antialiasing: true
                    color: Theme.onWallpaper
                }
            }
            MouseArea {
                id: cancelArea
                anchors.fill: parent
                anchors.margins: -4
                enabled: root._committing === ""
                onClicked: {
                    Haptics.selection()
                    root.close()
                }
            }
        }
        ShellText {
            objectName: "powerCancelLabel"
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height + PowerStyle.cancelLabelGap
            text: qsTr("Cancel")
            font: Theme.footnote
            color: Theme.onWallpaper
        }
    }

    // ------------------------------------------------------------ blackout
    Rectangle {
        objectName: "powerBlackout"
        anchors.fill: parent
        color: PowerStyle.black
        opacity: root.blackOpacity
        visible: opacity > 0.001
        Spinner {
            anchors.centerIn: parent
            running: parent.visible
        }
    }

    // Small white activity indicator (eight fading ticks).
    component Spinner: Item {
        id: spin
        objectName: "powerSpinner"
        property bool running: false
        width: PowerStyle.spinnerSize
        height: PowerStyle.spinnerSize
        property int step: 0
        Timer {
            interval: 100
            repeat: true
            running: spin.running && spin.visible
            onTriggered: spin.step = (spin.step + 1) % 8
        }
        Repeater {
            model: 8
            delegate: Item {
                required property int index
                width: spin.width
                height: spin.height
                rotation: index * 45      // around the centre
                Rectangle {
                    x: (parent.width - width) / 2
                    width: 3
                    height: spin.height * 0.3
                    radius: 1.5
                    color: Theme.onWallpaper
                    opacity: 0.25 + 0.75 * (((parent.index - spin.step + 8) % 8) / 7)
                }
            }
        }
    }

    // Any touch on the sheet restarts the idle timer. Topmost and passive, so it sees
    // every press before the controls and the scrim take it.
    Item {
        anchors.fill: parent
        PointHandler {
            onActiveChanged: if (active && root.open && root._committing === "") idleTimer.restart()
        }
    }
}
