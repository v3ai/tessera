// EmptyState - centred icon, title, message and an optional action button.
//   EmptyState { iconName: "tray"; title: "No notes"; message: "Tap + to add one."; actionText: "New note" }
import QtQuick

Item {
    id: root
    property string iconName: "tray"
    property string title
    property string message
    property string actionText
    signal action()

    implicitWidth: 320
    implicitHeight: col.implicitHeight

    Column {
        id: col
        anchors.centerIn: parent
        width: Math.min(root.width - 2 * KitTheme.margin * 2, 300)
        spacing: KitTheme.spacing.s

        KitIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.iconName
            size: 56
            strokeWidth: 1.5
            color: KitTheme.tertiaryLabel
        }
        Item { width: 1; height: KitTheme.spacing.xs }
        KitText {
            objectName: "emptyTitle"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.title
            font: KitTheme.title3
            visible: text !== ""
            wrapMode: Text.WordWrap
        }
        KitText {
            objectName: "emptyMessage"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.message
            font: KitTheme.callout
            color: KitTheme.secondaryLabel
            visible: text !== ""
            wrapMode: Text.WordWrap
        }
        Item { width: 1; height: KitTheme.spacing.s; visible: root.actionText !== "" }
        KitButton {
            objectName: "emptyAction"
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.actionText !== ""
            text: root.actionText
            style: "tinted"
            compact: true
            onClicked: root.action()
        }
    }
}
