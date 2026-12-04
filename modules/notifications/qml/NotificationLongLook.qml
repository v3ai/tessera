// NotificationLongLook - the expanded notification (spec lockscreen.md 8): the
// screen behind blurs and dims, the card grows out of the row (or banner) it
// came from to show the whole text with a header and a close button, and the
// actions sit in their own menu platter 8 pt below it.
//
//   NotificationLongLook { anchors.fill: parent; onActionTriggered: (id, key) => ... }
//   longLook.show(notification, originItem)
//
// Dismiss: tap the backdrop, the close button, swipe the card up (follows the
// finger, release past 30 % of its height or flick), or pick an action.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "longLook"

    property var notification: null
    readonly property bool isOpen: notification !== null
    // 0 closed .. 1 open; the frame, the backdrop and the menu all follow it.
    readonly property real progress: grow.value
    // Wallpaper item to blur behind the card (the lock screen passes its own; elsewhere the
    // underlay). The software renderer only dims.
    property Item backdropSource: Backdrops.underlay
    // Close upwards (off the top) instead of back into the origin: banners.
    property bool closeOffTop: false
    readonly property int maxActions: 4

    readonly property Item frameItem: frame
    readonly property Item backdropItem: backdrop
    readonly property Item cardItem: card
    readonly property Item menuItem: menu
    readonly property var actions: notification
        ? (notification.actions || []).filter(function (a) { return a.key !== "default" }).slice(0, maxActions) : []

    signal actionTriggered(int id, string key)
    signal bodyTapped(var notification, Item iconItem)
    signal dismissed()

    // Origin frame in our coordinates.
    property rect _origin: Qt.rect(0, 0, 0, 0)
    property bool _closing: false

    readonly property var openSpring: ShellState.reduceMotion ? ({ response: 0.36, dampingFraction: 1.0 })
                                                              : ({ response: 0.36, dampingFraction: 0.82 })
    readonly property var closeSpring: ({ response: 0.30, dampingFraction: 1.0 })
    readonly property real menuGap: NotificationActions.platterGap
    readonly property real rowHeight: 44
    readonly property real closeSize: 28
    readonly property real headerIcon: 20
    readonly property real pictureMaxHeight: 240
    readonly property real pad: NotificationActions.platterPadding
    readonly property real platterWidth: width - 2 * NotificationActions.platterInset

    function show(n: var, origin: var): void {
        if (!n || !n.id)
            return
        lift.snapTo(0)
        grow.snapTo(0)
        _closing = false
        notification = n
        var r = origin && origin.width > 0 ? origin.mapToItem(root, 0, 0) : null
        _origin = r ? Qt.rect(r.x, r.y, origin.width, origin.height)
                    : Qt.rect(NotificationActions.platterInset, height / 3, platterWidth, NotificationActions.minCardHeight)
        grow.preset = openSpring
        grow.animateTo(1)
    }
    function hide(): void {
        if (!notification || _closing)
            return
        _closing = true
        grow.preset = closeSpring
        if (closeOffTop)
            lift.animateTo(-(targetY + frame.height + Theme.spacing.xl))
        grow.animateTo(0)
        if (!grow.running)   // closed before it opened: no spring to wait for
            _finish()
    }
    // Swipe up: the card leaves off the top with the finger's velocity.
    function _flyUp(velocity: var): void {
        if (!notification || _closing)
            return
        _closing = true
        grow.preset = closeSpring
        lift.animateTo(-(targetY + frame.height + Theme.spacing.xl), velocity)
        grow.animateTo(0)
        if (!grow.running)
            _finish()
    }
    function _finish(): void {
        notification = null
        _closing = false
        lift.snapTo(0)
        dismissed()
    }

    SpringValue {
        id: grow
        preset: root.openSpring
        onSettled: {
            if (value < 0.01 && root._closing)
                root._finish()
        }
    }
    // Vertical offset of the card from the finger (swipe up to dismiss).
    SpringValue { id: lift; preset: Motion.snappy }

    Connections {
        target: NotificationStore
        function onClosed(id) {
            if (root.notification && root.notification.id === id)
                root.hide()
        }
        function onUpdated(id) {
            if (root.notification && root.notification.id === id && !root._closing)
                root.notification = NotificationStore.get(id)
        }
    }

    visible: isOpen

    // ---- backdrop: blur + 25 % black (GL), the plain dimmer on the software renderer
    Item {
        id: backdrop
        objectName: "longLookBackdrop"
        anchors.fill: parent
        opacity: grow.value
        Material {
            id: blurred
            anchors.fill: parent
            source: root.backdropSource
            kind: "overlay"
            tint: Qt.rgba(0, 0, 0, 0.25)
            visible: effectsAvailable
        }
        Rectangle {
            anchors.fill: parent
            color: Theme.dimmer
            visible: !blurred.effectsAvailable
        }
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: root.hide()
        }
    }

    // Fully open frame: top at the origin if card + menu fit above screenHeight - 24, else moved
    // up; never above the safe area + 8.
    readonly property real fullHeight: card.fullHeight + (actions.length > 0 ? menuGap + menu.fullHeight : 0)
    readonly property real targetY: Math.max(Theme.safeArea.top + Theme.spacing.s,
                                             Math.min(_origin.y, height - Theme.spacing.xl - fullHeight))

    // The card and the menu, growing out of the origin frame. Tests know it as `expandedCard`.
    Item {
        id: frame
        objectName: "expandedCard"
        readonly property real expansion: grow.value
        x: root._origin.x + (NotificationActions.platterInset - root._origin.x) * grow.value
        y: root._origin.y + (root.targetY - root._origin.y) * grow.value + lift.value
        width: root._origin.width + (root.platterWidth - root._origin.width) * grow.value
        height: card.height + (root.actions.length > 0 ? root.menuGap + menu.height : 0)

        Item {
            id: card
            objectName: "longLookCard"
            width: parent.width
            readonly property real bodyMax: root.height * 0.6
            readonly property real contentHeight: header.height + textCol.height + root.pad
            readonly property real fullHeight: header.height + Math.min(textCol.height, bodyMax) + root.pad
            height: root._origin.height + (fullHeight - root._origin.height) * Math.max(0, grow.value)
            clip: true

            Material { anchors.fill: parent; kind: "regular"; radius: Theme.radius.banner; source: root.backdropSource }
            Rectangle {
                anchors.fill: parent
                radius: Theme.radius.banner
                color: "transparent"
                border.width: 0.5
                border.color: Theme.separator
            }

            // Header: app icon, app name, time, close button.
            Item {
                id: header
                width: parent.width
                height: root.pad + root.closeSize + Theme.spacing.s
                NotificationIcon {
                    id: icon
                    x: root.pad
                    y: root.pad + (root.closeSize - height) / 2
                    size: root.headerIcon
                    appId: root.notification ? (root.notification.appId || "") : ""
                    iconName: root.notification ? (root.notification.iconName || "") : ""
                    appName: root.notification ? (root.notification.appName || "") : ""
                }
                ShellText {
                    id: appLabel
                    objectName: "longLookApp"
                    anchors.left: icon.right
                    anchors.leftMargin: Theme.spacing.s
                    anchors.right: closeButton.left
                    anchors.rightMargin: Theme.spacing.s
                    anchors.verticalCenter: icon.verticalCenter
                    text: root.notification
                          ? (root.notification.appName || "") + "  " + NotificationActions.relativeTime(root.notification.time)
                          : ""
                    font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
                    color: Theme.secondaryLabel
                    elide: Text.ElideRight
                }
                Rectangle {
                    id: closeButton
                    objectName: "longLookClose"
                    x: parent.width - root.pad - width
                    y: root.pad
                    width: root.closeSize
                    height: width
                    radius: width / 2
                    color: Theme.fill
                    Icon {
                        anchors.centerIn: parent
                        name: "window-close-symbolic"
                        size: 14
                        color: Theme.secondaryLabel
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        margin: Theme.spacing.s
                        onTapped: root.hide()
                    }
                }
            }

            // Title, full body (scrolls past 60 % of the screen), picture.
            Flickable {
                id: textFlick
                objectName: "longLookScroll"
                y: header.height
                width: parent.width
                height: Math.min(textCol.height, card.bodyMax)
                contentHeight: textCol.height
                interactive: textCol.height > card.bodyMax
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Column {
                    id: textCol
                    x: root.pad
                    width: card.width - 2 * root.pad
                    spacing: 2
                    readonly property bool hidden: NotificationStore.previewsHidden
                    ShellText {
                        objectName: "longLookTitle"
                        width: parent.width
                        text: !root.notification ? ""
                              : textCol.hidden ? (root.notification.appName || "")
                              : (root.notification.summary || root.notification.appName || "")
                        font: Theme.headline
                        color: Theme.label
                        wrapMode: Text.Wrap
                    }
                    ShellText {
                        objectName: "longLookBody"
                        width: parent.width
                        visible: text.length > 0
                        text: !root.notification ? ""
                              : textCol.hidden ? (root.notification.hiddenBody || qsTr("Notification"))
                              : (root.notification.body || "")
                        font: Theme.body
                        color: Theme.label
                        wrapMode: Text.Wrap
                    }
                    Item { width: 1; height: picture.visible ? Theme.spacing.s : 0 }
                    Image {
                        id: picture
                        objectName: "longLookPicture"
                        readonly property string path: root.notification && !textCol.hidden ? (root.notification.imagePath || "") : ""
                        width: parent.width
                        height: status === Image.Ready && implicitWidth > 0
                                ? Math.min(root.pictureMaxHeight, width * implicitHeight / implicitWidth) : 0
                        visible: path.length > 0 && status === Image.Ready
                        fillMode: Image.PreserveAspectFit
                        horizontalAlignment: Image.AlignLeft
                        source: path.length > 0 ? (path.indexOf("/") === 0 ? "file://" + path : path) : ""
                        asynchronous: true
                    }
                }
                TapHandler {
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: {
                        var n = root.notification
                        root.hide()
                        root.bodyTapped(n, icon)
                    }
                }
            }

            // Swipe the card up to dismiss it; a short swipe springs back.
            DragHandler {
                id: swipe
                target: null
                xAxis.enabled: false
                enabled: grow.value > 0.9 && !root._closing
                grabPermissions: PointerHandler.CanTakeOverFromAnything
                property real lastMove: 0
                onTranslationChanged: {
                    if (!active)
                        return
                    lastMove = Date.now()
                    var t = translation.y
                    lift.snapTo(t < 0 ? t : Motion.rubberBand(t, 120, 0.55))
                }
                onActiveChanged: {
                    if (active)
                        return
                    var v = Date.now() - lastMove > 80 ? 0 : lift.velocity
                    if (lift.value < -card.height * 0.3 || Motion.project(lift.value, v, 0.998) < -card.height * 0.6 || v < -500)
                        root._flyUp(Math.min(0, v))
                    else
                        lift.animateTo(0, v)
                }
            }
        }

        // Action menu platter, 8 pt below the card.
        Item {
            id: menu
            objectName: "longLookMenu"
            y: card.height + root.menuGap
            width: parent.width
            visible: root.actions.length > 0
            readonly property real fullHeight: root.actions.length * root.rowHeight
            height: fullHeight * Math.min(1, Math.max(0, grow.value))
            opacity: Motion.map(grow.value, 0.3, 0.8, 0, 1)
            clip: true

            Material { anchors.fill: parent; kind: "thick"; radius: NotificationActions.menuRadius; source: root.backdropSource }

            Column {
                width: parent.width
                Repeater {
                    model: root.actions
                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        objectName: "action." + modelData.key
                        width: menu.width
                        height: root.rowHeight
                        // Rows fade in one after the other (about 20 ms apart).
                        opacity: Motion.map(grow.value, 0.5 + index * 0.06, 0.8 + index * 0.06, 0, 1)
                        Rectangle {
                            anchors.fill: parent
                            color: Theme.fill
                            visible: rowTap.pressed
                        }
                        ShellText {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.spacing.l
                            anchors.rightMargin: Theme.spacing.l
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: row.modelData.label
                            font: Theme.body
                            color: row.modelData.destructive ? Theme.red : Theme.label
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 0.5
                            color: Theme.separator
                            visible: row.index < root.actions.length - 1
                        }
                        TapHandler {
                            id: rowTap
                            gesturePolicy: TapHandler.ReleaseWithinBounds
                            enabled: grow.value > 0.5 && !root._closing
                            onTapped: {
                                Haptics.selection()
                                var id = root.notification.id
                                root.hide()
                                root.actionTriggered(id, row.modelData.key)
                            }
                        }
                    }
                }
            }
        }
    }
}
