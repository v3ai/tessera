// SetupButton — full-width pill button of the assistant. `prominent` = filled accent
// button, otherwise a text button.
import QtQuick
import Tessera.Core

Item {
    id: root
    property string text
    property bool prominent: true
    readonly property bool pressed: tap.pressed
    signal clicked()

    implicitHeight: prominent ? 50 : 44
    height: implicitHeight
    Accessible.role: Accessible.Button
    Accessible.name: root.text
    Accessible.onPressAction: if (root.enabled) root.clicked()

    // The pressed scale lives on an inner item: scaling the item that owns the TapHandler moves
    // the touch point under the finger and loops the binding while the page slides.
    Item {
        id: body
        anchors.fill: parent
        scale: tap.pressed && root.enabled ? 0.97 : 1
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Rectangle {
            anchors.fill: parent
            radius: Theme.radius.medium + 2
            color: !root.prominent ? "transparent" : (root.enabled ? Theme.accent : Theme.fill)
            opacity: tap.pressed && root.enabled ? 0.8 : 1
        }
        ShellText {
            anchors.centerIn: parent
            width: parent.width - Theme.spacing.l * 2
            horizontalAlignment: Text.AlignHCenter
            text: root.text
            font: root.prominent ? Theme.headline : Theme.body
            color: root.prominent ? (root.enabled ? "white" : Theme.tertiaryLabel) : Theme.accent
            opacity: !root.prominent && tap.pressed ? 0.5 : 1
        }
    }
    TapHandler {
        id: tap
        enabled: root.enabled
        onTapped: {
            Haptics.selection()
            root.clicked()
        }
    }
}
