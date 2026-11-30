// NotificationGroup - all notifications of one app. Collapsed it is the newest
// card with the edges of the older ones peeking out below; expanded (tap the
// stack) every card is listed under a "Show Less / Clear All" header.
// The change between the two is one spring, so it can be reversed mid-flight.
import QtQuick
import Tessera.Core

Item {
    id: root

    // One row of NotificationGroupModel (key, appName, count, items, ...).
    property var group: ({})
    property bool expanded: false
    property string style: "material"

    readonly property var items: group.items || []
    readonly property int count: items.length
    readonly property real peekGap: 9
    readonly property int peekCount: Math.min(count - 1, 2)
    readonly property real headerHeight: 34
    readonly property real spacing: Theme.spacing.s
    readonly property real progress: Math.max(0, Math.min(1, spring.value))
    readonly property bool onDark: style === "dark"

    signal toggled(bool expanded)
    signal openRequested(var notification, Item origin)

    property real _expandedHeight: 0
    property real _collapsedHeight: 0
    property real _firstHeight: 0

    height: _collapsedHeight + (_expandedHeight - _collapsedHeight) * progress
    clip: false

    SpringValue {
        id: spring
        preset: Motion.snappy
        Component.onCompleted: snapTo(root.expanded ? 1 : 0)
    }
    onExpandedChanged: spring.animateTo(expanded ? 1 : 0)

    function relayout() {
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
    onCountChanged: Qt.callLater(relayout)
    onPeekCountChanged: Qt.callLater(relayout)

    // Edges of the older cards behind the newest one. Only the strip below the
    // newest card is drawn (the cards are translucent).
    Repeater {
        model: root.peekCount
        delegate: Item {
            id: peek
            required property int index
            readonly property int depth: root.peekCount - index   // furthest first
            objectName: "stackPeek" + depth
            z: -10 - depth
            x: depth * 12
            width: root.width - 2 * x
            y: root._firstHeight - 2
            height: 2 + depth * root.peekGap
            clip: true
            opacity: 1 - root.progress

            Rectangle {
                y: peek.height - 48
                width: peek.width
                height: 48
                radius: Theme.radius.banner
                color: root.onDark ? Qt.rgba(1, 1, 1, 0.11 - 0.025 * peek.depth) : Theme.fill
                border.width: 0.5
                border.color: root.onDark ? Qt.rgba(1, 1, 1, 0.08) : Theme.separator
            }
        }
    }

    // Header, visible while expanded.
    Item {
        id: header
        objectName: "groupHeader"
        width: root.width
        height: root.headerHeight
        opacity: root.progress
        visible: root.progress > 0.01

        ShellText {
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacing.xs
            anchors.verticalCenter: parent.verticalCenter
            text: (root.group.appName || "").toUpperCase()
            font: NotificationActions.weighted(Theme.caption1, Font.DemiBold)
            color: root.onDark ? Theme.onWallpaperSecondary : Theme.secondaryLabel
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacing.s
            Rectangle {
                objectName: "showLess"
                height: 26
                width: lessLabel.implicitWidth + 2 * Theme.spacing.m
                radius: height / 2
                color: root.onDark ? Qt.rgba(1, 1, 1, 0.2) : Theme.fill
                ShellText {
                    id: lessLabel
                    anchors.centerIn: parent
                    text: qsTr("Show Less")
                    font: NotificationActions.weighted(Theme.footnote, Font.Medium)
                    color: root.onDark ? Theme.onWallpaper : Theme.label
                }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; enabled: root.expanded; onTapped: root.toggled(false) }
            }
            Rectangle {
                objectName: "clearGroup"
                height: 26
                width: clearLabel.implicitWidth + 2 * Theme.spacing.m
                radius: height / 2
                color: root.onDark ? Qt.rgba(1, 1, 1, 0.2) : Theme.fill
                ShellText {
                    id: clearLabel
                    anchors.centerIn: parent
                    text: qsTr("Clear All")
                    font: NotificationActions.weighted(Theme.footnote, Font.Medium)
                    color: root.onDark ? Theme.onWallpaper : Theme.label
                }
                TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
                    enabled: root.expanded
                    onTapped: {
                        Haptics.impact(Haptics.Light)
                        NotificationStore.clearGroup(root.group.key)
                    }
                }
            }
        }
    }

    Repeater {
        id: rows
        model: root.items
        onItemAdded: (index, item) => Qt.callLater(root.relayout)
        onItemRemoved: Qt.callLater(root.relayout)

        delegate: NotificationRow {
            id: row
            required property int index
            required property var modelData
            property real expandedY: root.headerHeight

            objectName: "notificationRow"
            notification: modelData
            style: root.style
            width: root.width
            // The newest card is always visible; older ones fade in while expanding.
            y: index === 0 ? root.headerHeight * root.progress
                           : Motion.mix(0, expandedY, root.progress)
            z: -index
            opacity: index === 0 ? 1 : root.progress
            visible: index === 0 || root.progress > 0.01
            onHeightChanged: Qt.callLater(root.relayout)

            onTapped: {
                if (root.count > 1 && !root.expanded) {
                    root.toggled(true)
                    Haptics.selection()
                } else {
                    root.openRequested(modelData, row.icon)
                }
            }
            onCleared: {
                if (root.count > 1 && !root.expanded)
                    NotificationStore.clearGroup(root.group.key)
                else
                    NotificationStore.dismiss(modelData.id)
            }
        }
    }
}
