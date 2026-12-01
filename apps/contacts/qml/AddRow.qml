import QtQuick
import Tessera.Kit

// "add phone" style row of the edit form: green plus disc and a caption.
Item {
    id: root
    property string text
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property bool pressed: area.pressed
    signal clicked()

    width: parent ? parent.width : 320
    height: KitTheme.rowHeight

    Rectangle {
        anchors.fill: parent
        topLeftRadius: root.isFirst ? root.cornerRadius : 0
        topRightRadius: root.isFirst ? root.cornerRadius : 0
        bottomLeftRadius: root.isLast ? root.cornerRadius : 0
        bottomRightRadius: root.isLast ? root.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: root.pressed ? 1 : 0
    }
    Rectangle {
        id: disc
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22
        radius: 11
        color: KitTheme.green
        FormGlyph { anchors.centerIn: parent; name: "plus"; size: 14; strokeWidth: 3; color: ContactsTokens.onAccent }
    }
    KitText {
        x: KitTheme.margin + 22 + KitTheme.spacing.m
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
    }
    Rectangle {
        visible: root.showSeparator
        anchors.bottom: parent.bottom
        x: KitTheme.margin + 22 + KitTheme.spacing.m
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: { KitHaptics.selection(); root.clicked() }
    }
}
