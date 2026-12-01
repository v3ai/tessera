import QtQuick
import Tessera.Kit

// A slim notice strip under the navigation bar ("Text messaging unavailable", storage trouble).
Rectangle {
    id: banner
    property string text
    property bool warning: false
    implicitHeight: label.implicitHeight + 2 * KitTheme.spacing.s + 2
    height: visible ? implicitHeight : 0
    visible: text !== ""
    color: warning ? Qt.alpha(KitTheme.red, 0.14) : KitTheme.secondaryFill

    KitText {
        id: label
        objectName: "bannerText"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: banner.text
        font: KitTheme.footnote
        color: banner.warning ? KitTheme.red : KitTheme.secondaryLabel
    }
}
