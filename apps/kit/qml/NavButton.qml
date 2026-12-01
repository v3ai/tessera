// NavButton - text and/or icon button for a Page's leading / trailing bar slots.
//   Page { trailing: NavButton { iconName: "plus"; onClicked: ... } }
//   Page { leading: NavButton { text: "Edit" } }
import QtQuick

Item {
    id: root
    property string text
    property string iconName
    property bool bold: false
    property bool destructive: false
    property bool enabled: true
    property color tint: destructive ? KitTheme.red : KitTheme.accent
    readonly property bool pressed: area.pressed
    signal clicked()

    implicitWidth: Math.max(44, row.implicitWidth + 12)
    implicitHeight: 44
    opacity: !enabled ? 0.4 : (pressed ? 0.45 : 1.0)
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: KitTheme.spacing.xs
        KitIcon {
            visible: root.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.iconName
            size: 24
            color: root.tint
        }
        KitText {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.tint
            objectName: "navButtonLabel"
            // Bar buttons follow the text size up to xxxLarge (foundations spec 3.4).
            font: root.bold ? KitTheme.barButtonEmphasized : KitTheme.barButton
            elide: Text.ElideNone
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()     // a fast second tap must count too
    }
}
