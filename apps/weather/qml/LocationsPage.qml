// LocationsPage - saved places as sky-coloured cards (swipe to remove, long press for more), a
// search field backed by the geocoding service, and a more menu (spec 6.9): Edit List (rows with a
// remove button and a drag handle to reorder) and Celsius / Fahrenheit.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

Page {
    id: page
    title: "Weather"
    backTitle: "Forecast"
    property var store
    property var pick: function (index) { }       // called with the index of the place to show
    property int current: 0
    readonly property bool searchMode: search.active || search.text !== ""
    readonly property string searchText: search.text.trim()
    // A request is about to go out (debounce), is out, or the shown answer is for older text.
    readonly property bool searchPending: searchText.length >= 2 && (debounce.running || store.searching || store.searchQuery !== searchText)
    readonly property alias searchField: search
    readonly property alias contextMenu: menu
    readonly property alias previewSheet: preview
    readonly property alias moreMenu: more
    // Edit List: cards shrink to rows with a remove button and a drag handle.
    property bool editing: false
    readonly property real editMix: editSpring.value
    KitSpring {
        id: editSpring
        preset: KitMotion.smooth
        value: 0
    }
    onEditingChanged: editSpring.animateTo(editing ? 1 : 0, 0)
    function setEditing(on) {
        if (on) {
            debounce.stop()
            search.cancel()
            page.store.clearSearch()
        }
        editing = on
    }
    // Local tokens (spec 6.9, est.).
    readonly property real cardGap: 10
    readonly property real editInset: 40          // room for the remove button
    // Reorder state: the slot being dragged, where it would land, and its finger offset.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragDy: 0
    readonly property real rowStep: 64 + cardGap

    trailing: NavButton {
        objectName: page.editing ? "placesDone" : "placesMore"
        iconName: page.editing ? "" : "ellipsis"
        text: page.editing ? "Done" : ""
        bold: page.editing
        onClicked: {
            if (page.editing) {
                page.setEditing(false)
                return
            }
            more.popupFrom(this, width / 2, height, [
                { text: "Edit List", icon: "pencil" },
                { text: "Celsius", icon: page.store && !page.store.imperial ? "check" : undefined },
                { text: "Fahrenheit", icon: page.store && page.store.imperial ? "check" : undefined }
            ])
        }
    }
    // The card of a place that was just added flashes its outline (spec 6.9).
    property string flashId: ""

    function select(index) {
        KitHaptics.selection()
        if (page.pick)
            page.pick(index)
        if (page.stack)
            page.stack.pop()
    }

    Timer {
        id: debounce
        interval: 250
        onTriggered: page.store.search(search.text)
    }

    Flickable {
        id: flick
        objectName: "placesFlick"
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height + KitTheme.spacing.xxl + KitTheme.safeBottom
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
            id: col
            width: flick.width
            spacing: 12

            Item {
                width: parent.width
                height: 40
                SearchField {
                    id: search
                    objectName: "searchField"
                    x: KitTheme.margin
                    y: 2
                    width: parent.width - 2 * KitTheme.margin
                    enabled: !page.editing
                    opacity: 1 - 0.5 * page.editMix
                    placeholder: "Search for a city or airport"
                    onTextEdited: debounce.restart()
                    onCancelled: { debounce.stop(); page.store.clearSearch() }
                }
            }

            // ------------------------------------------------ saved places
            Column {
                id: places
                objectName: "placesList"
                visible: !page.searchMode
                width: parent.width
                spacing: page.cardGap
                Repeater {
                    model: page.store ? page.store.locations : []
                    delegate: Item {
                        id: slot
                        required property var modelData
                        required property int index
                        objectName: "place" + index
                        width: places.width
                        height: swipe.height
                        // Reorder: the dragged slot follows the finger (lifted); the ones it passes
                        // move one row the other way.
                        readonly property bool lifted: page.dragFrom === index
                        readonly property real shift: {
                            if (page.dragFrom < 0 || lifted)
                                return 0
                            if (page.dragFrom < index && index <= page.dragTo)
                                return -page.rowStep
                            if (page.dragTo <= index && index < page.dragFrom)
                                return page.rowStep
                            return 0
                        }
                        property real shiftShown: shift
                        Behavior on shiftShown { KitSpringBehavior { preset: KitMotion.snappy } }
                        z: lifted ? 2 : 0
                        transform: Translate { y: slot.lifted ? page.dragDy : slot.shiftShown }
                        scale: slot.lifted ? 1.03 : 1
                        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

                        // Edit List: remove button (leading) and drag handle (trailing).
                        Item {
                            objectName: "editRemove" + slot.index
                            x: KitTheme.insetMargin + (page.editInset - width) / 2 - 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: 28
                            opacity: page.editMix
                            visible: opacity > 0.01
                            Rectangle {
                                anchors.centerIn: parent
                                width: 22
                                height: 22
                                radius: 11
                                color: KitTheme.red
                                Rectangle { anchors.centerIn: parent; width: 10; height: 2; radius: 1; color: "white" }
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -8
                                enabled: page.editing
                                onClicked: {
                                    KitHaptics.impact(KitHaptics.Light)
                                    page.store.removeLocation(slot.modelData.id)
                                }
                            }
                        }
                        Rectangle {
                            objectName: "liftShadow"
                            x: swipe.x
                            y: 6
                            width: swipe.width
                            height: swipe.height
                            radius: KitTheme.radius.large
                            color: Sky.ringColor
                            opacity: slot.lifted ? 0.6 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
                        }
                        // Drag handle over the card's right end while editing (outside the disabled SwipeActions).
                        Item {
                            objectName: "dragHandle" + slot.index
                            x: swipe.x + swipe.width - width
                            z: 1
                            width: 56
                            height: swipe.height
                            opacity: page.editMix
                            visible: opacity > 0.01
                            Column {
                                anchors.centerIn: parent
                                spacing: 4
                                Repeater {
                                    model: 3
                                    Rectangle { width: 20; height: 2; radius: 1; color: Sky.inkSecondary }
                                }
                            }
                            DragHandler {
                                target: null
                                enabled: page.editing
                                xAxis.enabled: false
                                onActiveChanged: {
                                    if (active) {
                                        KitHaptics.impact(KitHaptics.Light)
                                        page.dragFrom = slot.index
                                        page.dragTo = slot.index
                                        page.dragDy = 0
                                        return
                                    }
                                    const from = page.dragFrom
                                    const to = page.dragTo
                                    page.dragFrom = -1
                                    page.dragTo = -1
                                    page.dragDy = 0
                                    if (from >= 0 && to !== from)
                                        page.store.moveLocation(from, to)
                                }
                                onTranslationChanged: {
                                    if (!active)
                                        return
                                    page.dragDy = translation.y
                                    const n = page.store.locations.length
                                    const to = Math.max(0, Math.min(n - 1, slot.index + Math.round(translation.y / page.rowStep)))
                                    if (to !== page.dragTo) {
                                        page.dragTo = to
                                        KitHaptics.selection()
                                    }
                                }
                            }
                        }
                        SwipeActions {
                            id: swipe
                            objectName: "placeSwipe" + slot.index
                            enabled: !page.editing
                            x: KitTheme.insetMargin + page.editInset * page.editMix
                            width: parent.width - 2 * KitTheme.insetMargin - page.editInset * page.editMix
                            background: "transparent"
                            isFirst: true
                            isLast: true
                            cornerRadius: KitTheme.radius.large
                            // Only exists while the row is moved, so no red edge shows behind the rounded card.
                            actions: swipe.revealed > 0.5 ? [{ name: "remove", text: "Remove", color: KitTheme.red }] : []
                            onTriggered: (name) => { if (name === "remove") page.store.removeLocation(slot.modelData.id) }
                            LocationCard {
                                id: card
                                objectName: "locationCard"
                                width: parent.width
                                edit: page.editMix
                                loc: slot.modelData
                                fc: page.store.forecasts[slot.modelData.id] !== undefined ? page.store.forecasts[slot.modelData.id] : null
                                imperial: page.store.imperial
                                nowLocal: fc ? Fmt.localNow(fc, page.store.nowMs()) : 0
                                onClicked: page.select(slot.index)
                                Rectangle {
                                    objectName: "flash"
                                    anchors.fill: parent
                                    radius: KitTheme.radius.large
                                    color: "transparent"
                                    border.width: 3
                                    border.color: KitTheme.accent
                                    opacity: page.flashId === slot.modelData.id ? 1 : 0
                                    visible: opacity > 0.01
                                    Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
                                }
                                onLongPressed: (x, y) => {
                                    menu.target = slot.index
                                    menu.rows = slot.index === 0 ? [{ text: "Remove", icon: "trash", destructive: true }]
                                                                 : [{ text: "Move to top", icon: "arrow-up" }, { text: "Remove", icon: "trash", destructive: true }]
                                    menu.popupFrom(card, x, y, menu.rows)
                                }
                            }
                        }
                    }
                }
            }

            KitText {
                objectName: "emptyPlaces"
                visible: !page.searchMode && page.store && page.store.locations.length === 0
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
                text: "No places yet. Search for a city to see its forecast."
                font: KitTheme.callout
                color: KitTheme.secondaryLabel
            }

            // ------------------------------------------------ search results
            ListSection {
                id: results
                objectName: "searchResults"
                visible: page.searchMode && page.store.searchResults.length > 0
                header: "Places"
                Repeater {
                    model: page.store ? page.store.searchResults : []
                    delegate: ListRow {
                        id: hit
                        required property var modelData
                        required property int index
                        objectName: "result" + index
                        readonly property bool known: page.store.indexOf(modelData.id) >= 0
                        title: modelData.name
                        subtitle: [modelData.region, modelData.country].filter(s => s !== "" && s !== modelData.name).join(", ")
                        KitIcon {
                            name: hit.known ? "check" : "plus"
                            size: 20
                            strokeWidth: 2.4
                            color: hit.known ? KitTheme.secondaryLabel : KitTheme.accent
                        }
                        // A saved place opens its page; a new one opens the preview sheet first.
                        onClicked: {
                            const i = page.store.indexOf(modelData.id)
                            if (i >= 0)
                                page.select(i)
                            else
                                preview.open(modelData)
                        }
                    }
                }
            }
            Item {
                objectName: "searchStatus"
                visible: page.searchMode && page.store.searchResults.length === 0
                width: parent.width
                height: 120
                Spinner {
                    visible: page.searchPending
                    anchors.centerIn: parent
                    size: 28
                }
                KitText {
                    objectName: "searchMessage"
                    visible: !page.searchPending
                    x: KitTheme.margin * 2
                    width: parent.width - 4 * KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    text: page.searchText.length < 2 ? "Type at least two letters of a city name."
                          : (page.store.searchError !== "" ? page.store.searchError
                                                           : "No places match \"" + page.store.searchQuery + "\".")
                    font: KitTheme.callout
                    color: KitTheme.secondaryLabel
                }
            }

            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                topPadding: 4
                text: page.store && page.store.mock ? "Sample data, no network" : "Weather data by Open-Meteo.com"
                font: KitTheme.caption1
                color: KitTheme.tertiaryLabel
            }
        }
    }

    PreviewSheet {
        id: preview
        objectName: "previewSheet"
        anchors.fill: parent
        store: page.store
        onAdded: (i) => {
            debounce.stop()
            search.cancel()
            page.store.clearSearch()
            const loc = page.store.locations[i]
            if (!loc)
                return
            page.flashId = loc.id
            flashTimer.restart()
            Qt.callLater(() => {
                const card = places.children[i]
                if (card)
                    flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, card.mapToItem(col, 0, 0).y - KitTheme.margin))
            })
        }
    }
    Timer {
        id: flashTimer
        interval: 1200
        onTriggered: page.flashId = ""
    }

    // More menu: Edit List, then the temperature unit (it also switches the other units until a
    // per-quantity units sheet exists, W12).
    ContextMenu {
        id: more
        objectName: "placesMoreMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            if (i === 0)
                page.setEditing(true)
            else
                page.store.imperial = (i === 2)
        }
    }

    ContextMenu {
        id: menu
        anchors.fill: parent
        property int target: -1
        property var rows: []
        items: []
        onTriggered: (i) => {
            const loc = page.store.locations[menu.target]
            if (!loc)
                return
            // Entries differ for the first place (no "Move to top").
            const labels = menu.rows.map(r => r.text)
            if (labels[i] === "Move to top")
                page.store.moveLocation(menu.target, 0)
            else if (labels[i] === "Remove")
                page.store.removeLocation(loc.id)
        }
    }
}
