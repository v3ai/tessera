import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Contacts"
    property int taps: 0

    trailing: NavButton {
        objectName: "addButton"
        iconName: "plus"
        onClicked: page.taps++
    }

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Getting started"
            footer: "Replace these rows with your app. Components live in apps/kit."
            ListRow {
                objectName: "tapsRow"
                title: "Plus button taps"
                value: String(page.taps)
            }
            ListRow {
                objectName: "detailRow"
                title: "Details"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("DetailPage.qml"), { title: "Details" })
            }
        }
    }
}
