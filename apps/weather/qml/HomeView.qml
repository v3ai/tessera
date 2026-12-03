// HomeView - the app's root screen: a horizontal pager of LocationViews (swipe between places),
// a floating toolbar (page dots, places button) and the per-metric detail sheet. Full bleed, no
// navigation bar.
import QtQuick
import QtQuick.Effects
import Tessera.Kit
import "Sky.js" as Sky
import "Glyphs.js" as Glyphs

Item {
    id: home
    objectName: "homeView"
    property var store
    property var stack: null                 // set by NavigationStack
    property string title: "Weather"
    property var ids: []                     // location ids, the pager's model
    property alias currentIndex: pager.currentIndex
    readonly property alias pager: pager
    readonly property alias detailSheet: detail
    readonly property Item currentView: pager.currentItem
    readonly property bool inForeground: Qt.application.state !== Qt.ApplicationSuspended && Qt.application.state !== Qt.ApplicationHidden
    readonly property real toolbarHeight: 50

    function syncIds() {
        const next = store ? store.locations.map(l => l.id) : []
        if (JSON.stringify(next) === JSON.stringify(ids))
            return
        const keep = pager.currentIndex
        ids = next
        Qt.callLater(() => { pager.currentIndex = Math.max(0, Math.min(keep, ids.length - 1)); pager.positionViewAtIndex(pager.currentIndex, ListView.SnapPosition) })
    }

    // ------------------------------------------------------------ programmatic paging
    // A dot tap or a pick in the places list moves the pager with a snappy spring. The pager's
    // range enforcement is off while the spring runs, so the ListView does not fight it.
    property int _jumpTarget: -1
    KitSpring {
        id: pageSpring
        preset: KitMotion.snappy
        onValueChanged: if (home._jumpTarget >= 0) pager.contentX = value
        onSettled: home._finishJump()
    }
    function jumpTo(index) {
        if (index < 0 || index >= ids.length)
            return
        if (index === pager.currentIndex && _jumpTarget < 0)
            return
        _jumpTarget = index
        pager.highlightRangeMode = ListView.NoHighlightRange
        pageSpring.snapTo(pager.contentX)
        pageSpring.animateTo(pager.originX + index * pager.width, 0)
    }
    function _finishJump() {
        if (_jumpTarget < 0)
            return
        const t = _jumpTarget
        _jumpTarget = -1
        pager.contentX = pager.originX + t * pager.width
        pager.currentIndex = t
        pager.highlightRangeMode = ListView.StrictlyEnforceRange
    }
    function goTo(index) {
        Qt.callLater(() => home.jumpTo(index))
    }
    function openPlaces(focusSearch) {
        const page = stack.push(Qt.resolvedUrl("LocationsPage.qml"), { store: home.store, pick: home.goTo, current: pager.currentIndex })
        if (page && focusSearch)
            Qt.callLater(() => page.searchField.forceActiveFocus())
    }
    function openDetail(locId, metric, day) {
        detail.open(locId, metric, day)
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
        // The neighbouring places are built once the place on screen has been shown, not
        // before the first frame (each page is a full forecast).
        cacheBuffer: KitSettings.startupDone ? width : 0
        model: home.ids
        onCurrentIndexChanged: if (count > 1) KitHaptics.selection()
        onMovementStarted: if (home._jumpTarget >= 0) { pageSpring.snapTo(contentX); home._finishJump() }
        delegate: LocationView {
            id: page
            required property string modelData
            required property int index
            width: pager.width
            height: pager.height
            store: home.store
            locId: modelData
            active: home.inForeground && Math.abs(index - pager.currentIndex) <= 1
            // The neighbours are kept ready but their skies only move while they show.
            onScreen: Math.abs(page.x - pager.contentX) < pager.width - 0.5
            onDetailRequested: (metric, day) => home.openDetail(page.locId, metric, day)
        }
    }

    // A touch that lands while a page still coasts vertically would be taken by that page's Flickable
    // (it grabs the press to stop itself), and the pager never saw the horizontal swipe that follows.
    // Stop the coast first, so the touch starts clean and either direction wins as usual. A passive
    // handler over the pager: it observes presses and leaves them to the items below.
    Item {
        objectName: "coastStopper"
        anchors.fill: parent
        PointHandler {
            onActiveChanged: if (active && home.currentView) home.currentView.stopFlick()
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

    // ------------------------------------------------------------ floating toolbar
    // Material over the sky: a blur of the page behind it (GL) and a tint of the current sky's
    // bottom colour, with a scroll edge fade above it so cards dissolve into the sky instead of
    // ending at a hard band.
    Item {
        id: bar
        objectName: "bottomBar"
        visible: home.ids.length > 0
        width: parent.width
        height: home.toolbarHeight + KitTheme.safeBottom
        anchors.bottom: parent.bottom
        readonly property color tint: home.currentView ? home.currentView.skyBottom : KitTheme.groupedBackground
        readonly property real edgeBand: 16
        readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software

        Loader {
            objectName: "barBlur"
            anchors.fill: parent
            active: bar.effects && bar.visible
            sourceComponent: Item {
                ShaderEffectSource {
                    id: behind
                    anchors.fill: parent
                    sourceItem: pager
                    sourceRect: Qt.rect(0, home.height - bar.height, bar.width, bar.height)
                    live: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: behind
                    blurEnabled: true
                    blurMax: 32
                    blur: 1.0
                }
            }
        }
        // Scroll edge fade: from nothing at the inner edge to the sky colour at the screen edge.
        Rectangle {
            objectName: "barEdge"
            y: -bar.edgeBand
            width: parent.width
            height: parent.height + bar.edgeBand
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(bar.tint.r, bar.tint.g, bar.tint.b, 0) }
                GradientStop { position: bar.edgeBand / (bar.height + bar.edgeBand); color: Qt.rgba(bar.tint.r, bar.tint.g, bar.tint.b, bar.effects ? Sky.barTintAlpha : 0.6) }
                GradientStop { position: 1.0; color: Qt.rgba(bar.tint.r, bar.tint.g, bar.tint.b, bar.effects ? Sky.barTintAlpha + 0.1 : 0.92) }
            }
        }
        MouseArea { anchors.fill: parent }       // the bar swallows taps that miss its buttons

        Row {
            id: dots
            objectName: "pageDots"
            anchors.horizontalCenter: parent.horizontalCenter
            height: home.toolbarHeight
            Accessible.role: Accessible.Indicator
            Accessible.name: "Page " + (pager.currentIndex + 1) + " of " + home.ids.length
                             + (home.currentView && home.currentView.loc ? ", " + home.currentView.loc.name : "")
            Repeater {
                model: home.ids.length
                delegate: Item {
                    id: dot
                    required property int index
                    objectName: "dot" + index
                    width: 7 + 9
                    height: home.toolbarHeight
                    readonly property bool on: index === (home._jumpTarget >= 0 ? home._jumpTarget : pager.currentIndex)
                    Rectangle {
                        anchors.centerIn: parent
                        width: 7
                        height: 7
                        radius: 3.5
                        color: Sky.ink
                        opacity: dot.on ? 1 : 0.4
                        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -4
                        onClicked: { KitHaptics.selection(); home.jumpTo(dot.index) }
                        onDoubleClicked: home.jumpTo(dot.index)
                    }
                }
            }
        }
        Item {
            id: listButton
            objectName: "placesButton"
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: (home.toolbarHeight - height) / 2
            width: 44
            height: 44
            Accessible.role: Accessible.Button
            Accessible.name: "Places"
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.list
                size: 22
                strokeWidth: 2.2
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

    DetailSheet {
        id: detail
        objectName: "detailSheet"
        anchors.fill: parent
        store: home.store
    }
}
