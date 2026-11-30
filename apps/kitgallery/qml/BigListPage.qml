import QtQuick
import Tessera.Kit

// 1000 model rows in a virtualized, sectioned inset list.
Page {
    id: page
    title: "Big list"
    property Item gallery: null

    ListModel { id: people }
    Component.onCompleted: {
        const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        for (let i = 0; i < 1000; ++i) {
            const l = letters[Math.floor(i / 40)]
            people.append({ "initial": l, "name": l + "ontact " + (i % 40 + 1), "detail": "Entry " + i })
        }
    }

    GroupedListView {
        id: list
        objectName: "bigList"
        anchors.fill: parent
        model: people
        sectionProperty: "initial"
        rowDelegate: Component {
            ListRow {
                required property var model
                required property int index
                title: model.name
                value: model.detail
                chevron: true
            }
        }
    }
}
