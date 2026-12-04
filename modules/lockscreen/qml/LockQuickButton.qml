// LockQuickButton - round flashlight/camera style button for the lock screen
// corners. It only fires after a press-and-hold (so a pocket touch does
// nothing): the circle grows under the finger, ticks when the hold completes
// and pops. A plain tap just nudges the button.
import QtQuick
import Tessera.Core

Item {
    id: root

    // freedesktop symbolic icon name, or "flashlight" for the bundled torch SVG.
    property string glyph: "camera-photo-symbolic"
    // Filled (white circle, dark glyph), e.g. flashlight on.
    property bool active: false
    property int holdMs: 400
    readonly property bool pressed: tap.pressed
    readonly property real scaleValue: _scale.value
    // Spoken name ("Flashlight", "Camera") and state ("off").
    property string label: ""
    property string stateText: ""
    signal activated()

    Accessible.role: Accessible.Button
    Accessible.name: (stateText.length > 0 ? label + ", " + stateText : label) + ". " + qsTr("Hold to activate")
    // Assistive tech has no press-and-hold: its press action activates directly.
    Accessible.onPressAction: activated()

    width: 50
    height: 50

    SpringValue { id: _scale; preset: Motion.bouncy; Component.onCompleted: snapTo(1) }
    // 1 -> pressed (bigger, finger would cover it otherwise), 2 -> hold pop
    onPressedChanged: {
        if (pressed)
            _scale.animateTo(1.16)
        else
            _scale.animateTo(1.0)
    }

    function _pop(): void {
        _scale.snapTo(1.16)
        _scale.animateTo(1.0, -2.2)
    }

    Item {
        anchors.fill: parent
        scale: _scale.value
        transformOrigin: Item.Center

        Rectangle {
            id: disc
            anchors.fill: parent
            radius: width / 2
            color: root.active ? "#FFFFFF" : Qt.rgba(0.12, 0.12, 0.14, 0.45)
            Behavior on color { ColorAnimation { duration: Motion.fast } }
            border.width: 0.5
            border.color: Qt.rgba(1, 1, 1, 0.18)
        }
        // Light veil so the circle reads on bright wallpapers too.
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.22)
            opacity: root.active ? 0 : (root.pressed ? 1 : 0.55)
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }

        Icon {
            anchors.centerIn: parent
            visible: root.glyph !== "flashlight"
            // (no theme lookup for the bundled torch: it is not a theme icon)
            name: visible ? root.glyph : ""
            size: 22
            color: root.active ? "#1C1C1E" : Theme.onWallpaper
        }
        Image {
            visible: root.glyph === "flashlight"
            anchors.centerIn: parent
            width: 24
            height: 24
            sourceSize: Qt.size(48, 48)
            smooth: true
            source: "qrc:/qt/qml/Tessera/LockScreen/assets/flashlight-" + (root.active ? "dark" : "white") + ".svg"
        }
    }

    TapHandler {
        id: tap
        longPressThreshold: root.holdMs / 1000
        onLongPressed: {
            Haptics.impact(Haptics.Heavy)
            root._pop()
            root.activated()
        }
        // Released before the hold completed: a small refusal nudge, no action.
        onTapped: root._pop()
    }
}
