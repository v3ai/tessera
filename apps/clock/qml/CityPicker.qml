// CityPicker - sheet with a search field over the bundled city list.
//   CityPicker { id: picker; anchors.fill: parent; chosenZones: [...]; onPicked: (city) => ... }
import QtQuick
import Tessera.Kit

Sheet {
    id: sheet
    objectName: "cityPicker"
    title: "Choose a City"
    detents: ["large"]
    property var chosen: []         // [{name, zone}] already in the list
    property string query: ""
    signal picked(var city)

    readonly property var all: ClockCore.cities()
    readonly property var matches: {
        const q = query.trim().toLowerCase()
        const out = []
        for (const c of all) {
            if (q === "" || c.name.toLowerCase().indexOf(q) >= 0 || c.country.toLowerCase().indexOf(q) >= 0)
                out.push({ name: c.name, zone: c.zone, country: c.country, initial: c.name.charAt(0) })
        }
        return out
    }
    function isChosen(c) {
        for (const x of chosen)
            if (x.name === c.name && x.zone === c.zone)
                return true
        return false
    }
    function openPicker() {
        query = ""
        search.text = ""
        present("large")
    }

    trailing: NavButton {
        objectName: "cityCancel"
        tint: KitTheme.orange
        text: "Cancel"
        onClicked: sheet.dismiss()
    }

    SearchField {
        id: search
        objectName: "citySearch"
        x: KitTheme.margin
        width: parent.width - 2 * KitTheme.margin
        placeholder: "Search cities"
        onTextEdited: (t) => sheet.query = t
    }

    GroupedListView {
        id: cityList
        objectName: "cityList"
        y: search.height + KitTheme.spacing.s
        width: parent.width
        height: parent.height - y
        model: sheet.matches
        sectionProperty: sheet.query === "" ? "initial" : ""
        rowDelegate: Component {
            ListRow {
                required property var model
                required property int index
                objectName: "cityRow_" + model.name
                title: model.name
                value: model.country
                checkmark: sheet.isChosen(model)
                onClicked: {
                    if (sheet.isChosen(model))
                        return
                    sheet.picked({ name: model.name, zone: model.zone, country: model.country })
                    sheet.dismiss()
                }
            }
        }
    }
}
