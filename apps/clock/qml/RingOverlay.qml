// RingOverlay - full-screen alert while an alarm or timer is going off. Always dark, whatever
// the theme, like a lock-screen alert. Snooze (alarms that allow it) and Stop.
import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Item {
    id: root
    objectName: "ringOverlay"
    readonly property var ring: AlarmManager.ring
    readonly property bool active: AlarmManager.ringing
    readonly property bool isTimer: ring.kind === "timer"
    readonly property var t: Fmt.clockText(ring.hour || 0, ring.minute || 0, ClockCore.use24h)

    visible: _show.value > 0.001
    opacity: Math.min(1, _show.value)
    z: 100

    KitSpring {
        id: _show
        response: 0.45
        dampingFraction: 1.0
        epsilon: 0.0005
    }
    onActiveChanged: _show.animateTo(active ? 1 : 0, 0)

    // Swallow touches while visible.
    MouseArea { anchors.fill: parent; enabled: root.visible }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: root.isTimer ? "#1A2A44" : "#2B1B3F" }
            GradientStop { position: 1; color: "#06070B" }
        }
    }

    Item {
        id: pulse
        anchors.horizontalCenter: parent.horizontalCenter
        y: 110
        width: 120
        height: 120
        Rectangle {
            id: halo
            anchors.centerIn: parent
            width: 120
            height: 120
            radius: 60
            color: root.isTimer ? "#3B8CFF" : "#FF8A1F"
            opacity: 0.22
            SequentialAnimation on scale {
                running: root.visible && !KitMotion.reduced
                loops: Animation.Infinite
                NumberAnimation { from: 0.72; to: 1.1; duration: 900; easing.type: Easing.OutQuad }
                NumberAnimation { from: 1.1; to: 0.72; duration: 900; easing.type: Easing.InQuad }
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 76
            height: 76
            radius: 38
            color: root.isTimer ? "#3B8CFF" : "#FF8A1F"
            KitIcon {
                anchors.centerIn: parent
                name: root.isTimer ? "clock" : "bell"
                size: 38
                strokeWidth: 2.2
                color: "#FFFFFF"
            }
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 270
        width: parent.width - 2 * KitTheme.margin
        spacing: 6
        KitText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.isTimer ? "Timer" : "Alarm"
            font: KitTheme.headline
            color: "#B9BCC9"
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !root.isTimer
            spacing: 6
            KitText {
                objectName: "ringTime"
                text: root.t.text
                font.family: KitTheme.displayFontFamily
                font.pixelSize: 84
                font.weight: Font.Thin
                color: "#FFFFFF"
                elide: Text.ElideNone
            }
            KitText {
                visible: root.t.suffix !== ""
                anchors.baseline: parent.children[0].baseline
                text: root.t.suffix
                font.pixelSize: 24
                color: "#FFFFFF"
                elide: Text.ElideNone
            }
        }
        KitText {
            visible: root.isTimer
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Time is up"
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 54
            font.weight: Font.Thin
            color: "#FFFFFF"
        }
        KitText {
            objectName: "ringTitle"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.ring.title || ""
            font: KitTheme.title3
            color: "#FFFFFF"
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: KitTheme.safeBottom + 48
        width: parent.width - 2 * KitTheme.margin - 16
        spacing: 14
        Rectangle {
            objectName: "ringSnooze"
            visible: root.ring.canSnooze === true
            width: parent.width
            height: 58
            radius: 29
            color: snoozeArea.pressed ? "#4A4D5A" : "#33353F"
            KitText {
                anchors.centerIn: parent
                text: "Snooze " + AlarmManager.snoozeMinutes + " min"
                font: KitTheme.headline
                color: "#FFFFFF"
                elide: Text.ElideNone
            }
            MouseArea {
                id: snoozeArea
                anchors.fill: parent
                onClicked: { KitHaptics.impact(KitHaptics.Medium); AlarmManager.snoozeRinging() }
            }
        }
        Rectangle {
            objectName: "ringStop"
            width: parent.width
            height: 58
            radius: 29
            color: stopArea.pressed ? "#E0372F" : "#FF4B41"
            KitText {
                anchors.centerIn: parent
                text: "Stop"
                font: KitTheme.headline
                color: "#FFFFFF"
                elide: Text.ElideNone
            }
            MouseArea {
                id: stopArea
                anchors.fill: parent
                onClicked: { KitHaptics.impact(KitHaptics.Medium); AlarmManager.stopRinging() }
            }
        }
    }

    // Haptic pulse until dismissed.
    Timer {
        interval: 1100
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: KitHaptics.notification(KitHaptics.Warning)
    }
}
