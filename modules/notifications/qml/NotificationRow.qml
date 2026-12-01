// NotificationRow - one swipeable notification in a list.
//
// Drag left: the card follows the finger 1:1 and reveals "Mute" and "Clear".
// Release past the reveal width keeps them open, a long or fast swipe clears
// the notification. Everything is spring driven and interruptible.
import QtQuick
import Tessera.Core

Item {
    id: root

    property var notification: ({})
    property string style: "material"
    // Disable the swipe (e.g. while the list is a collapsed stack peek).
    property bool swipeEnabled: true

    readonly property real revealWidth: 2 * buttonWidth + Theme.spacing.s
    readonly property real buttonWidth: NotificationActions.swipeButtonWidth
    readonly property real offset: slide.value
    readonly property bool revealed: slide.target <= -revealWidth + 1
    readonly property string appKey: notification.appKey || notification.group || ""
    readonly property bool muted: NotificationStore.mutedApps.indexOf(appKey) >= 0
    // True while the card slides out; the row stays alive until the clear is reported.
    property bool clearing: false
    readonly property Item cardItem: card
    readonly property Item icon: card.iconItem

    signal tapped()
    signal cleared()
    // Long press (or the pull-down handled by the list): open the expanded card with its actions.
    signal expandRequested()

    implicitHeight: card.implicitHeight
    height: implicitHeight

    function close() { slide.animateTo(0) }
    function reveal() { slide.animateTo(-revealWidth) }

    SpringValue { id: slide; preset: Motion.snappy }

    // Revealed buttons sit behind the card, right aligned.
    Row {
        id: buttons
        x: root.width - width
        y: (root.height - height) / 2
        spacing: Theme.spacing.s
        opacity: Motion.map(-root.offset, 0, root.revealWidth * 0.5, 0, 1)
        visible: root.offset < -1

        Rectangle {
            objectName: "muteButton"
            width: root.buttonWidth
            height: card.height
            radius: Theme.radius.banner
            color: Theme.orange
            ShellText {
                anchors.centerIn: parent
                text: root.muted ? qsTr("Unmute") : qsTr("Mute")
                font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
                color: NotificationActions.onAccent
            }
            TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: {
                    NotificationStore.setMuted(root.appKey, !root.muted)
                    Haptics.selection()
                    root.close()
                }
            }
        }
        Rectangle {
            objectName: "clearButton"
            width: root.buttonWidth
            height: card.height
            radius: Theme.radius.banner
            color: Theme.red
            ShellText {
                anchors.centerIn: parent
                text: qsTr("Clear")
                font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
                color: NotificationActions.onAccent
            }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clearNow() }
        }
    }

    function clearNow() {
        clearing = true
        slide.animateTo(-root.width - Theme.spacing.xxl)
        clearTimer.restart()
    }
    // Let the swipe-out spring play before the row disappears from the model.
    Timer {
        id: clearTimer
        interval: Motion.normal
        onTriggered: {
            root.clearing = false
            root.cleared()
        }
    }

    NotificationCard {
        id: card
        objectName: "notificationCard"
        width: root.width
        x: root.offset
        notification: root.notification
        style: root.style

        TapHandler {
            id: cardTap
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onLongPressed: {
                if (!root.revealed && !root.clearing) {
                    Haptics.impact(Haptics.Medium)
                    root.expandRequested()
                }
            }
            onTapped: {
                if (root.clearing)
                    return
                if (root.revealed)
                    root.close()
                else
                    root.tapped()
            }
        }

        DragHandler {
            id: drag
            enabled: root.swipeEnabled
            xAxis.enabled: true
            yAxis.enabled: false
            target: null
            dragThreshold: Theme.edge.dragThreshold
            // Axis lock: a drag that is mostly vertical is not ours (the list scrolls instead).
            // A horizontal one is, and then nothing below (home pager, sheet shield, unlock
            // gesture) may take it over.
            property bool vertical: false
            grabPermissions: vertical ? (PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything)
                                      : PointerHandler.CanTakeOverFromAnything
            property real startOffset: 0
            property real lastMove: 0
            onActiveChanged: {
                if (active) {
                    var dx = centroid.position.x - centroid.pressPosition.x
                    var dy = centroid.position.y - centroid.pressPosition.y
                    vertical = Math.abs(dy) > 1.2 * Math.abs(dx)
                    startOffset = slide.value
                    return
                }
                if (vertical) {
                    vertical = false
                    return
                }
                // The finger velocity goes to the spring (zero if it rested before lifting).
                var v = Date.now() - lastMove > 80 ? 0 : slide.velocity
                var projected = Motion.project(root.offset, v)
                if (projected < -root.width * 0.6 || root.offset < -root.width * 0.55) {
                    root.clearNow()
                } else if (projected < -root.revealWidth * 0.5) {
                    slide.animateTo(-root.revealWidth, v)
                } else {
                    slide.animateTo(0, v)
                }
            }
            onTranslationChanged: {
                if (!active || vertical)
                    return
                lastMove = Date.now()
                var x = startOffset + translation.x
                // Rubber band when pushed right of rest.
                slide.snapTo(x > 0 ? Motion.rubberBand(x, root.width) : x)
            }
        }
    }
}
