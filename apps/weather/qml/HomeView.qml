// HomeView - the app's root screen: a horizontal pager of LocationViews (swipe between places),
// page dots and the button that opens the places list. Full bleed, no navigation bar.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky

Item {
    id: home
    property var store
    property var stack: null                 // set by NavigationStack
    property string title: "Forecast"
    property var ids: []                     // location ids, the pager's model
    property alias currentIndex: pager.currentIndex
    readonly property alias pager: pager
    readonly property bool inForeground: Qt.application.state !== Qt.ApplicationSuspended && Qt.application.state !== Qt.ApplicationHidden

    function syncIds() {
        const next = store ? store.locations.map(l => l.id) : []
        if (JSON.stringify(next) === JSON.stringify(ids))
            return
        const keep = pager.currentIndex
        ids = next
        Qt.callLater(() => { pager.currentIndex = Math.max(0, Math.min(keep, ids.length - 1)); pager.positionViewAtIndex(pager.currentIndex, ListView.SnapPosition) })
    }
    function goTo(index) {
        Qt.callLater(() => {
            if (index >= 0 && index < ids.length)
                pager.currentIndex = index
        })
    }
    function openPlaces(focusSearch) {
        const page = stack.push(Qt.resolvedUrl("LocationsPage.qml"), { store: home.store, pick: home.goTo, current: pager.currentIndex })
        if (page && focusSearch)
            Qt.callLater(() => page.searchField.forceActiveFocus())
    }

    onStoreChanged: syncIds()
    Component.onCompleted: syncIds()
    Connections {
        target: home.store
        function onLocationsChanged() { home.syncIds() }
    }

    Rectangle {
        anchors.fill: parent
        color: KitTheme.groupedBackground
    }

    ListView {
        id: pager
        objectName: "pager"
        anchors.fill: parent
        orientation: ListView.Horizontal
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        highlightMoveDuration: KitMotion.reduced ? 0 : 380
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickDeceleration: 4000
        cacheBuffer: width
        model: home.ids
        onCurrentIndexChanged: if (count > 1) KitHaptics.selection()
        delegate: LocationView {
            required property string modelData
            required property int index
            width: pager.width
            height: pager.height
            store: home.store
            locId: modelData
            active: home.inForeground && Math.abs(index - pager.currentIndex) <= 1
        }
    }

    EmptyState {
        objectName: "emptyState"
        visible: home.ids.length === 0
        anchors.fill: parent
        iconName: "globe"
        title: "No places yet"
        message: "Add a city to see its forecast."
        actionText: "Add a place"
        onAction: home.openPlaces(true)
    }

    // ------------------------------------------------------------ bottom bar
    Item {
        id: bar
        objectName: "bottomBar"
        visible: home.ids.length > 0
        width: parent.width
        height: 56 + KitTheme.safeBottom
        anchors.bottom: parent.bottom
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.45 : 0.30) }
            }
        }
        Row {
            id: dots
            objectName: "pageDots"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 12
            height: 24
            spacing: 4
            Repeater {
                model: home.ids.length
                delegate: Item {
                    id: dot
                    required property int index
                    objectName: "dot" + index
                    width: 16
                    height: 24
                    readonly property bool on: index === pager.currentIndex
                    Rectangle {
                        anchors.centerIn: parent
                        width: dot.on ? 9 : 7
                        height: width
                        radius: width / 2
                        color: Sky.ink
                        opacity: dot.on ? 1 : 0.4
                        Behavior on width { KitSpringBehavior { preset: KitMotion.snappy } }
                        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: pager.currentIndex = dot.index
                        onDoubleClicked: pager.currentIndex = dot.index
                    }
                }
            }
        }
        Item {
            id: listButton
            objectName: "placesButton"
            anchors.right: parent.right
            anchors.rightMargin: 6
            y: 4
            width: 48
            height: 48
            KitIcon {
                anchors.centerIn: parent
                name: "list"
                size: 24
                color: Sky.ink
                opacity: listArea.pressed ? 0.5 : 1
            }
            MouseArea {
                id: listArea
                anchors.fill: parent
                onClicked: home.openPlaces(false)
                onDoubleClicked: home.openPlaces(false)
            }
        }
    }
}
