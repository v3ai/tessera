// NotificationGroup - all notifications of one app (or one thread of an app).
// Collapsed it is the newest card with up to two blank platters peeking out
// below (inset 10 / 20 pt, 8 pt each); expanded (tap the stack) every card is
// listed under a header with the app name, "Show less" and a clear circle that
// turns into a "Clear" capsule on the first tap and clears on the second
// (spec lockscreen.md 6.2-6.4). The change between the two is one spring, so it
// can be reversed mid-flight.
import QtQuick
import Tessera.Core

Item {
    id: root

    // One row of NotificationGroupModel (key, groupKey, history, appName, count, items, ...).
    property var group: ({})
    property bool expanded: false
    property string style: "material"
    // MaterialBackdrop for the cards and peeks (null: each blurs on its own).
    property Item sharedBackdrop: null

    readonly property var items: group.items || []
    readonly property int count: items.length
    readonly property real peekGap: NotificationActions.peekGap
    readonly property int peekCount: Math.min(count - 1, 2)
    readonly property real headerHeight: NotificationActions.groupHeaderHeight + NotificationActions.groupHeaderGap
    readonly property real spacing: NotificationActions.platterGap
    readonly property real progress: Math.max(0, Math.min(1, spring.value))
    // First tap on the clear circle arms it (a "Clear" capsule for 3 s), the second clears.
    property bool clearArmed: false

    signal toggled(bool expanded)
    signal openRequested(var notification, Item origin)
    signal expandRequested(var notification, Item origin)
    signal optionsRequested(var notification, Item anchor)
    signal swipeStarted(Item row)

    property real _expandedHeight: 0
    property real _collapsedHeight: 0
    property real _firstHeight: 0

    height: _collapsedHeight + (_expandedHeight - _collapsedHeight) * progress
    clip: false

    SpringValue {
        id: spring
        preset: NotificationActions.stackSpring
        Component.onCompleted: snapTo(root.expanded ? 1 : 0)
    }
    onExpandedChanged: {
        spring.animateTo(expanded ? 1 : 0)
        clearArmed = false
    }

    // Close every swiped-open row except `keep`.
    function closeRows(keep: var): void {
        for (var i = 0; i < rows.count; ++i) {
            var r = rows.itemAt(i)
            if (r && r !== keep && !r.clearing)
                r.close()
        }
    }

    // Second tap on the armed capsule: the cards slide out right to left, 30 ms apart.
    function clearAll(): void {
        clearArmed = false
        var n = 0
        for (var i = 0; i < rows.count; ++i) {
            var r = rows.itemAt(i)
            if (r && !r.clearing)
                r.clearLater(30 * n++)
        }
    }
    Timer {
        id: disarm
        interval: NotificationActions.clearConfirmMs
        running: root.clearArmed
        onTriggered: root.clearArmed = false
    }

    // The rows are a ListModel of ids that is diffed against `items`, so row delegates (and
    // their springs, swipe state and pending clears) survive every update of the group.
    ListModel { id: rowIds }
    property var _byId: ({})

    function syncRows(): void {
        var list = items
        var map = {}
        var ids = []
        for (var i = 0; i < list.length; ++i) {
            map[list[i].id] = list[i]
            ids.push(list[i].id)
        }
        _byId = map
        // Drop rows whose notification is gone, except those still sliding out.
        for (var r = rowIds.count - 1; r >= 0; --r) {
            if (map[rowIds.get(r).nid] === undefined) {
                var gone = rows.itemAt(r)
                if (!(gone && gone.clearing))
                    rowIds.remove(r)
            }
        }
        var p = 0
        for (var k = 0; k < ids.length; ++k) {
            while (p < rowIds.count && map[rowIds.get(p).nid] === undefined)
                ++p
            if (p < rowIds.count && rowIds.get(p).nid === ids[k]) {
                ++p
                continue
            }
            var found = -1
            for (var j = p + 1; j < rowIds.count; ++j) {
                if (rowIds.get(j).nid === ids[k]) {
                    found = j
                    break
                }
            }
            if (found >= 0)
                rowIds.move(found, p, 1)
            else
                rowIds.insert(p, { nid: ids[k] })
            ++p
        }
        relayout()
    }
    // The swipe-out finished: report it to the store (this may destroy the row delegate).
    function clearRow(nid: var, wholeGroup: var): void {
        // wholeGroup: the ids that were stacked when the swipe started (newer ones are kept)
        var ids = wholeGroup || [nid]
        NotificationStore.clearIds(ids)
        syncRows()
    }
    onItemsChanged: syncRows()
    Component.onCompleted: syncRows()

    function relayout(): void {
        var y = headerHeight
        for (var i = 0; i < rows.count; ++i) {
            var r = rows.itemAt(i)
            if (!r)
                continue
            r.expandedY = y
            y += r.height + spacing
        }
        _expandedHeight = Math.max(y - spacing, headerHeight)
        var first = rows.itemAt(0)
        _firstHeight = first ? first.height : 0
        _collapsedHeight = _firstHeight + peekCount * peekGap
    }
    onPeekCountChanged: relayout()

    // Blank platters of the older cards behind the newest one: same material at
    // 0.75 / 0.5 opacity. Only the strip below the newest card is drawn (the cards
    // are translucent).
    Repeater {
        model: root.peekCount
        delegate: Item {
            id: peek
            required property int index
            readonly property int depth: root.peekCount - index   // furthest first
            readonly property real cardHeight: Theme.radius.banner * 2 + Theme.spacing.xs
            objectName: "stackPeek" + depth
            z: -10 - depth
            x: depth * NotificationActions.peekInset
            width: root.width - 2 * x
            y: root._firstHeight - 2
            height: 2 + depth * root.peekGap
            clip: true
            opacity: (depth === 1 ? 0.75 : 0.5) * (1 - root.progress)
            visible: opacity > 0.01

            Item {
                y: peek.height - peek.cardHeight
                width: peek.width
                height: peek.cardHeight
                Material { anchors.fill: parent; backdrop: root.sharedBackdrop; kind: "regular"; radius: Theme.radius.banner }
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius.banner
                    color: "transparent"
                    border.width: 0.5
                    border.color: Theme.separator
                }
            }
        }
    }

    // Header, visible while expanded: app name, "Show less", clear circle.
    Item {
        id: header
        objectName: "groupHeader"
        width: root.width
        height: NotificationActions.groupHeaderHeight
        opacity: root.progress
        visible: root.progress > 0.01

        ShellText {
            objectName: "groupTitle"
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacing.xs
            anchors.right: buttonsRow.left
            anchors.rightMargin: Theme.spacing.s
            anchors.verticalCenter: parent.verticalCenter
            text: root.group.appName || ""
            elide: Text.ElideRight
            font: Theme.title3
            color: Theme.onWallpaper
        }
        Row {
            id: buttonsRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacing.s
            Item {
                objectName: "showLess"
                height: NotificationActions.smallPillHeight
                width: lessLabel.implicitWidth + 2 * Theme.spacing.m
                Material { anchors.fill: parent; backdrop: root.sharedBackdrop; kind: "ultraThin"; radius: height / 2 }
                ShellText {
                    id: lessLabel
                    anchors.centerIn: parent
                    text: qsTr("Show less")
                    font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
                    color: Theme.label
                }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; enabled: root.expanded; onTapped: root.toggled(false) }
            }
            // Two-step clear: a circle with a cross, then a "Clear" capsule for 3 s.
            Item {
                id: clearCircle
                objectName: "clearGroup"
                readonly property real armedWidth: clearLabel.implicitWidth + 2 * Theme.spacing.m
                height: NotificationActions.smallPillHeight
                width: height + (armedWidth - height) * Math.max(0, arm.value)
                SpringValue { id: arm; preset: NotificationActions.menuSpring }
                Connections {
                    target: root
                    function onClearArmedChanged() { arm.animateTo(root.clearArmed ? 1 : 0) }
                }
                Material { anchors.fill: parent; backdrop: root.sharedBackdrop; kind: "ultraThin"; radius: height / 2 }
                Icon {
                    anchors.centerIn: parent
                    name: "window-close-symbolic"
                    size: 12
                    color: Theme.label
                    opacity: 1 - arm.value
                }
                ShellText {
                    id: clearLabel
                    objectName: "clearGroupLabel"
                    anchors.centerIn: parent
                    text: qsTr("Clear")
                    font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
                    color: Theme.label
                    opacity: arm.value
                }
                TapHandler {
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    enabled: root.expanded
                    onTapped: {
                        if (root.clearArmed)
                            root.clearAll()
                        else
                            root.clearArmed = true
                    }
                }
            }
        }
    }

    Repeater {
        id: rows
        model: rowIds
        onItemAdded: (index, item) => root.relayout()
        onItemRemoved: root.relayout()

        delegate: NotificationRow {
            id: row
            required property int index
            required property int nid
            property real expandedY: root.headerHeight

            objectName: "notificationRow"
            style: root.style
            sharedBackdrop: root.sharedBackdrop
            width: root.width
            // The newest card is always visible; older ones fade in during the first 40 %.
            y: index === 0 ? root.headerHeight * root.progress
                           : Motion.mix(0, expandedY, root.progress)
            z: -index
            opacity: index === 0 ? 1 : Motion.clamp(root.progress / 0.4, 0, 1)
            visible: index === 0 || root.progress > 0.01
            // A collapsed stack swipes as a whole through its top card.
            swipeEnabled: index === 0 || root.expanded
            onHeightChanged: root.relayout()
            Component.onCompleted: notification = root._byId[nid] || ({})

            // A row that is sliding out keeps its last text after the store dropped it.
            Connections {
                target: root
                function on_ByIdChanged(): void {
                    var n = root._byId[row.nid]
                    if (n !== undefined)
                        row.notification = n
                }
            }

            onTapped: {
                if (root.count > 1 && !root.expanded) {
                    root.toggled(true)
                } else {
                    root.openRequested(row.notification, row.icon)
                }
            }
            onExpandRequested: root.expandRequested(row.notification, row.cardItem)
            onOptionsRequested: root.optionsRequested(row.notification, row.cardItem)
            onSwipeStarted: root.swipeStarted(row)
            // Swiping a collapsed stack clears what the stack held when the swipe started.
            property var sweep: null
            onClearingChanged: {
                if (clearing)
                    sweep = (root.count > 1 && !root.expanded)
                            ? root.items.map(function (n) { return n.id }) : null
            }
            onCleared: root.clearRow(row.nid, row.sweep)
        }
    }
}
