// SetupGroup — rounded container for SetupRows (a "grouped list"). Rows stack vertically.
import QtQuick
import Tessera.Core

Item {
    id: root
    default property alias rows: column.data
    property string header

    implicitHeight: (headerText.visible ? headerText.implicitHeight + Theme.spacing.s : 0) + card.height
    height: implicitHeight

    ShellText {
        id: headerText
        visible: root.header.length > 0
        x: Theme.margin + Theme.spacing.xs
        text: root.header.toUpperCase()
        font: Theme.footnote
        color: Theme.secondaryLabel
    }
    Rectangle {
        id: card
        y: headerText.visible ? headerText.implicitHeight + Theme.spacing.s : 0
        width: parent.width
        height: column.height
        radius: Theme.radius.medium + 2
        color: Theme.secondaryBackground
        clip: true
        Column {
            id: column
            width: parent.width
        }
    }
}
