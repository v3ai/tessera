import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// Round monogram on the neutral gray gradient (spec 2.2); a person silhouette when there is no
// name (unknown number). Local until the Kit has Avatar { tone: "neutral" }.
//   PersonAvatar { name: "Ada Brandt"; size: 40 }
Item {
    id: root
    property string name
    property string given
    property string family
    property real size: 40
    readonly property string initials: Fmt.initials(given, family, name)
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: PhoneTokens.avatarTop }
            GradientStop { position: 1; color: PhoneTokens.avatarBottom }
        }
    }
    KitText {
        objectName: "avatarInitials"
        anchors.centerIn: parent
        visible: root.initials !== ""
        text: root.initials
        color: PhoneTokens.avatarInk
        font.family: KitTheme.displayFontFamily
        font.pixelSize: Math.round(root.size * 0.40)
        font.weight: Font.DemiBold
        elide: Text.ElideNone
    }
    KitIcon {
        objectName: "avatarSilhouette"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.size * 0.06
        visible: root.initials === ""
        path: Glyphs.person
        filled: true
        strokeWidth: 0.5
        size: root.size * 0.55
        color: PhoneTokens.avatarInk
    }
}
