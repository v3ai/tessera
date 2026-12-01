import QtQuick
import Tessera.Kit

// Date & Time > Time Zone: every Area/City zone, searchable by city or region. Tapping a city sets
// the zone (timedated SetTimezone) and returns to Date & Time. The search field stays put under
// the bar (the list is rebuilt on every keystroke, so it cannot live inside the list).
Page {
    id: page
    objectName: "timeZonePage"
    title: "Time Zone"
    largeTitle: false

    property string query: ""
    readonly property var zones: TimeService.zones(query)

    Item {
        id: content
        y: page.headerHeight
        width: parent.width
        height: parent.height - y

        SearchField {
            id: search
            objectName: "zoneSearch"
            x: KitTheme.margin
            y: KitTheme.spacing.s
            width: parent.width - 2 * KitTheme.margin
            height: 36
            text: page.query
            placeholder: "Search cities"
            onTextEdited: (t) => page.query = t
            onCancelled: page.query = ""
        }

        GroupedListView {
            id: list
            objectName: "zoneList"
            anchors.fill: parent
            anchors.topMargin: search.y + search.height + KitTheme.spacing.s
            model: page.zones
            rowDelegate: Component {
                ListRow {
                    required property var model
                    required property int index
                    readonly property var zone: model.modelData
                    objectName: "zone-" + zone.city
                    title: zone.city
                    subtitle: zone.region
                    value: zone.offset
                    checkmark: zone.id === TimeService.timezone
                    onClicked: {
                        KitHaptics.selection()
                        TimeService.setTimezone(zone.id)
                        page.stack.pop()
                    }
                }
            }
        }

        EmptyState {
            objectName: "zoneEmpty"
            visible: page.zones.length === 0
            anchors.centerIn: parent
            width: parent.width
            height: 240
            iconName: "globe"
            title: "No Results for “" + page.query + "”"
            message: "Check the spelling or try a nearby city."
        }
    }
}
