// Placeholder — visual marker for unimplemented module UI (stubs only).
// Replace it with the real component; never ship it in a finished module.
import QtQuick

Rectangle {
    id: root
    property string title
    property string note

    radius: Theme.radius.large
    color: Qt.rgba(0.55, 0.35, 0.95, 0.30)
    border.color: Qt.rgba(0.75, 0.6, 1.0, 0.9)
    border.width: 1.5
    implicitWidth: 240
    implicitHeight: 96

    Column {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.spacing.l
        spacing: Theme.spacing.xs
        ShellText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.title
            font: Theme.headline
            color: "white"
        }
        ShellText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: text.length > 0
            text: root.note
            font: Theme.footnote
            color: Qt.rgba(1, 1, 1, 0.8)
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }
}
