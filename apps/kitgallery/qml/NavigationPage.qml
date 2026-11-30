import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Navigation"
    property Item gallery: null

    leading: NavButton { text: "Edit" }
    trailing: [
        NavButton { objectName: "shareButton"; iconName: "share" },
        NavButton { objectName: "addButton"; iconName: "plus"; onClicked: page.stack.push(Qt.resolvedUrl("InlinePage.qml"), {}) }
    ]

    InsetGroupedList {
        id: list
        objectName: "list"
        anchors.fill: parent
        ListSection {
            header: "Scroll to collapse the large title"
            footer: "Drag from the left edge to go back; the page underneath moves with a parallax."
            ListRow { objectName: "pushInline"; title: "Push a page with an inline title"; chevron: true; onClicked: page.stack.push(Qt.resolvedUrl("InlinePage.qml"), {}) }
            Repeater {
                model: 24
                delegate: ListRow {
                    required property int index
                    title: "Item " + (index + 1)
                    value: index % 3 === 0 ? "Detail" : ""
                    chevron: true
                }
            }
        }
    }
}
