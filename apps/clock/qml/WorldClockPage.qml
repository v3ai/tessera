import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Page {
    id: page
    objectName: "worldClockPage"
    title: "World Clock"

    property var cities: []
    property bool editing: false
    property var analogZones: ({})          // zone+name -> true when the row shows a face
    readonly property real now: ClockCore.now
    readonly property bool use24h: ClockCore.use24h
    readonly property var local: ClockCore.zoneInfo(ClockCore.localZone, now)

    function addCity(c) {
        const next = cities.slice()
        next.push({ name: c.name, zone: c.zone, country: c.country })
        cities = next
        ClockCore.saveCities(cities)
    }
    function removeCityAt(i) {
        const next = cities.slice()
        next.splice(i, 1)
        cities = next
        ClockCore.saveCities(cities)
        if (cities.length === 0)
            editing = false
    }
    function toggleFace(key) {
        const m = Object.assign({}, analogZones)
        m[key] = !m[key]
        analogZones = m
    }
    Component.onCompleted: cities = ClockCore.loadCities()

    leading: NavButton {
        objectName: "editCities"
        tint: KitTheme.orange
        visible: page.cities.length > 0
        text: page.editing ? "Done" : "Edit"
        bold: page.editing
        onClicked: page.editing = !page.editing
    }
    trailing: NavButton {
        objectName: "addCity"
        tint: KitTheme.orange
        iconName: "plus"
        onClicked: _picker().openPicker()
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent

        // This device's own time, large.
        Item {
            width: list.width
            height: 268
            AnalogClock {
                objectName: "heroClock"
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                size: 196
                hours: page.local.hour || 0
                minutes: page.local.minute || 0
                seconds: page.local.second || 0
            }
            KitText {
                objectName: "heroDate"
                width: parent.width
                y: 212
                horizontalAlignment: Text.AlignHCenter
                text: Fmt.dateText(page.now, page.local.offsetMinutes || 0)
                font: KitTheme.headline
            }
            KitText {
                width: parent.width
                y: 236
                horizontalAlignment: Text.AlignHCenter
                text: ClockCore.localZone.replace(/_/g, " ").replace("/", " / ") + " (" + (page.local.abbreviation || "") + ")"
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
        }

        ListSection {
            visible: page.cities.length > 0
            Repeater {
                model: page.cities
                delegate: SwipeActions {
                    id: swipe
                    required property var modelData
                    required property int index
                    objectName: "citySwipe_" + modelData.name
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: (name) => { KitHaptics.impact(KitHaptics.Medium); page.removeCityAt(index) }
                    ClockRow {
                        objectName: "cityRow_" + swipe.modelData.name
                        city: swipe.modelData.name
                        info: ClockCore.zoneInfo(swipe.modelData.zone, page.now)
                        use24h: page.use24h
                        editing: page.editing
                        analog: !!page.analogZones[swipe.modelData.name + swipe.modelData.zone]
                        onClicked: if (!page.editing) {
                            KitHaptics.selection()
                            page.toggleFace(swipe.modelData.name + swipe.modelData.zone)
                        }
                        onRemoveRequested: page.removeCityAt(swipe.index)
                    }
                }
            }
        }

        KitText {
            visible: page.cities.length === 0
            width: list.width
            horizontalAlignment: Text.AlignHCenter
            topPadding: 24
            text: "Add a city with +"
            font: KitTheme.subheadline
            color: KitTheme.secondaryLabel
        }
        KitText {
            visible: page.cities.length > 0
            width: list.width
            horizontalAlignment: Text.AlignHCenter
            topPadding: 12
            text: "Tap a city to switch between digits and a clock face."
            font: KitTheme.footnote
            color: KitTheme.tertiaryLabel
        }
    }

    // Not part of the first screen: built right after the app's first frame, or at the first use.
    function _picker() {
        pickerLoader.active = true
        return pickerLoader.item
    }
    Loader {
        id: pickerLoader
        anchors.fill: parent
        active: KitSettings.startupDone
        sourceComponent: CityPicker {
            id: picker
            anchors.fill: parent
            chosen: page.cities
            onPicked: (c) => { KitHaptics.notification(KitHaptics.Success); page.addCity(c) }
        }
    }
}
