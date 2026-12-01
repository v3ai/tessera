import QtQuick
import Tessera.Kit

// A button row: the label in the accent colour (red when destructive), leading aligned or centred
// when it is the only row of its card. Tapping runs the action (onClicked).
//   ButtonRow { text: "Shut Down"; onClicked: ... }
ListRow {
    id: row
    property string text
    property bool centered: false

    Accessible.role: Accessible.Button
    Accessible.name: text

    KitText {
        parent: row
        objectName: "buttonLabel"
        x: row.centered ? (row.width - width) / 2 : row.textLeft
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, row.width - 2 * KitTheme.margin)
        text: row.text
        color: row.destructive ? KitTheme.red : KitTheme.accent
    }
}
