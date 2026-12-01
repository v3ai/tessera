import QtQuick
import Tessera.Kit

// Avatar of a conversation partner: the Kit monogram for a contact, a neutral gray gradient with
// a person silhouette for an unknown number (spec 2.2; the gradient is the Kit request K-2 look).
Item {
    id: root
    property string name
    property bool known: false
    property real size: 44
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    Avatar {
        anchors.fill: parent
        visible: root.known
        name: root.name
        size: root.size
    }
    Rectangle {
        objectName: "unknownAvatar"
        anchors.fill: parent
        visible: !root.known
        radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: MessagesTokens.avatarTop }
            GradientStop { position: 1; color: MessagesTokens.avatarBottom }
        }
        KitIcon {
            anchors.centerIn: parent
            name: "person"
            size: root.size * 0.55
            strokeWidth: 2.2
            color: MessagesTokens.onAccent
        }
    }
}
