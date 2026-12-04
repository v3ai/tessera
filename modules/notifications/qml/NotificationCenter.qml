// NotificationCenter - the sheet that comes down from the top-left of the
// screen: clock, date, and every notification grouped by app.
//
//  * pull from the top-left edge: the sheet follows the finger 1:1, release
//    hands the finger velocity to a spring (open or back),
//  * open: swipe up from the bottom edge (or tap the handle) to close,
//  * disabled while locked.
import QtQuick
import Tessera.Core

Item {
    id: root

    // 0..1 how far the sheet is down (follows the finger, then the spring).
    readonly property real shown: Math.max(0, Math.min(1, pos.value))
    // Distance the finger moves for the sheet to travel its full height.
    readonly property real travel: Math.max(1, height)

    SpringValue { id: pos; preset: Motion.snappy }

    function _settle(open: var, velocity: var): void {
        // velocity is px/s along the pull; the spring wants units of `shown` per second.
        pos.animateTo(open ? 1 : 0, velocity / root.travel)
    }

    Connections {
        target: ShellState
        function onNcOpenChanged() {
            if (!openGesture.active && !closeGesture.active)
                root._settle(ShellState.ncOpen, 0)
            // What the user looked at in the center is not news any more.
            if (!ShellState.ncOpen)
                NotificationStore.markAllSeen()
        }
        function onLockedChanged() {
            if (ShellState.locked)
                ShellState.ncOpen = false
        }
    }
    Component.onCompleted: pos.snapTo(ShellState.ncOpen ? 1 : 0)

    EdgeSwipeArea {
        id: openGesture
        objectName: "ncGesture"
        name: "notificationcenter"
        edge: EdgeSwipeArea.TopEdge
        rangeStart: 0.0
        rangeEnd: 0.55
        travel: root.travel
        enabled: !ShellState.ncOpen && !ShellState.ccOpen && !ShellState.powerMenuOpen && !ShellState.locked && ShellState.setupComplete
        onMoved: {
            pos.snapTo(Motion.clamp(progress, 0, 1))
            ShellState.ncProgress = Math.max(0, progress)
        }
        onReleased: (velocity) => {
            var open = distance > 0.25 * travel || Motion.project(distance, velocity, 0.998) > 0.4 * travel
            ShellState.ncProgress = 0
            ShellState.ncOpen = open
            root._settle(open, velocity)
        }
        onCanceled: {
            ShellState.ncProgress = 0
            root._settle(ShellState.ncOpen, 0)
        }
    }

    // Swipe up from the bottom edge closes it, the sheet again follows 1:1.
    EdgeSwipeArea {
        id: closeGesture
        objectName: "ncCloseGesture"
        name: "notificationcenter-close"
        z: 1   // above the sheet: sees the press first, so the sheet's drag blocker cannot beat it
        edge: EdgeSwipeArea.BottomEdge
        // Thumbs coming off the bezel are first seen above the 30 pt strip (see EdgeSwipeArea).
        lateZone: ShellState.keyboardVisible ? 0 : Theme.edge.lateZone
        travel: root.travel
        enabled: ShellState.ncOpen && !ShellState.locked
        onMoved: {
            var p = Motion.clamp(1 - progress, 0, 1)
            pos.snapTo(p)
            ShellState.ncProgress = p
        }
        onReleased: (velocity) => {
            var close = distance > 0.25 * travel || Motion.project(distance, velocity, 0.998) > 0.4 * travel
            ShellState.ncProgress = 0
            ShellState.ncOpen = !close
            root._settle(!close, -velocity)
        }
        onCanceled: {
            ShellState.ncProgress = 0
            root._settle(ShellState.ncOpen, 0)
        }
    }

    Item {
        id: sheet
        objectName: "ncSheet"
        width: root.width
        height: root.height
        y: -height * (1 - root.shown)
        visible: root.shown > 0.002

        // One blur of the backdrop for the veil and every card on it.
        MaterialBackdrop {
            id: ncBackdrop
            active: sheet.visible
        }
        Material {
            objectName: "ncVeil"
            anchors.fill: parent
            backdrop: ncBackdrop
            kind: "overlay"
            occlude: true
            strength: Motion.map(root.shown, 0, 0.25, 0, 1)
        }

        // Accept the press so the home screen below never gets the sequence.
        MouseArea {
            objectName: "ncInputShield"
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            // Taps outside the cards close the sheet.
            TapHandler { onTapped: ShellState.ncOpen = false }
            // Claim drags that nothing above wants, so the home screen (and Search)
            // below never see them. It must let other handlers take over: with a finger
            // it can claim the touch before the bottom-edge close gesture (an
            // EdgeSwipeArea, a DragHandler of a derived QML type), which then could never
            // get it back (a mouse happened to reach the gesture first). Items still cannot.
            DragHandler {
                target: null
                grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByHandlersOfSameType
                                | PointerHandler.ApprovesTakeOverByHandlersOfDifferentType
            }
        }

        // The content trails the curtain a little (parallax) so it is readable while pulling.
        Item {
            id: content
            width: sheet.width
            height: sheet.height
            y: (1 - root.shown) * root.height * 0.7
            opacity: Motion.map(root.shown, 0.1, 0.6, 0, 1)

        Column {
            id: head
            x: Theme.margin
            y: Theme.safeArea.top + Theme.spacing.s
            width: sheet.width - 2 * Theme.margin
            spacing: 0

            Item {
                width: parent.width
                height: dateText.implicitHeight + Theme.spacing.xs
                ShellText {
                    id: dateText
                    objectName: "ncDate"
                    anchors.left: parent.left
                    text: Clock.longDate
                    font: Theme.lockDate
                    color: Theme.onWallpaper
                }
                ShellText {
                    anchors.right: parent.right
                    anchors.verticalCenter: dateText.verticalCenter
                    visible: ShellState.doNotDisturb
                    text: qsTr("Do Not Disturb")
                    font: NotificationActions.weighted(Theme.footnote, Font.Medium)
                    color: Theme.onWallpaperSecondary
                }
            }
            Item {
                width: parent.width
                height: titleText.implicitHeight + Theme.spacing.m
                ShellText {
                    id: titleText
                    anchors.left: parent.left
                    text: qsTr("Notifications")
                    font: Theme.title1
                    color: Theme.onWallpaper
                }
                Rectangle {
                    id: clearAll
                    objectName: "ncClearAll"
                    anchors.right: parent.right
                    anchors.verticalCenter: titleText.verticalCenter
                    visible: NotificationStore.lockModel.count > 0
                    height: NotificationActions.pillHeight
                    width: clearAllLabel.implicitWidth + 2 * Theme.spacing.l
                    radius: height / 2
                    color: NotificationActions.glassButton
                    ShellText {
                        id: clearAllLabel
                        anchors.centerIn: parent
                        text: qsTr("Clear All")
                        font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
                        color: Theme.onWallpaper
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: NotificationStore.clear()
                    }
                }
            }
        }

        LockScreenNotifications {
            id: list
            x: 0
            y: head.y + head.height + Theme.spacing.s
            width: sheet.width
            height: sheet.height - y - NotificationActions.ncFooter
            style: "dark"
            sharedBackdrop: ncBackdrop
            // Taps on the empty part of the list close the sheet like taps on the veil.
            // ReleaseWithinBounds grabs the press exclusively: the list (a Flickable)
            // accepts a press on its empty part without grabbing it, so with a
            // passive grab here the home screen's handlers below took the tap too.
            // The list can still take the grab over to scroll.
            TapHandler {
                parent: list
                gesturePolicy: TapHandler.ReleaseWithinBounds
                grabPermissions: PointerHandler.ApprovesTakeOverByItems
                onTapped: ShellState.ncOpen = false
            }
        }

        ShellText {
            objectName: "ncEmpty"
            anchors.centerIn: parent
            visible: NotificationStore.lockModel.count === 0
            text: qsTr("No Notifications")
            font: Theme.title3
            color: Theme.onWallpaperSecondary
        }
        }

        // Grabber: tap to close, drag from the bottom edge to follow with the finger.
        Rectangle {
            objectName: "ncHandle"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.spacing.l
            width: Theme.spacing.xxxl + Theme.spacing.xs
            height: Theme.spacing.xs + 1
            radius: height / 2
            color: NotificationActions.grabber
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: ShellState.ncOpen = false }
        }
    }
}
