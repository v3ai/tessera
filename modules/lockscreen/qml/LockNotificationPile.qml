// LockNotificationPile - the "stack" and "count" display modes of the lock
// screen's recent notifications (spec lockscreen.md 3.7).
//
//   stack: every recent notification in one pile, the newest card on top with
//          up to two blank platters peeking out below and a "+N" capsule on
//          the right when more than three are waiting.
//   count: one "3 Notifications" capsule.
//
// A tap asks the lock screen to show the list instead (`tapped()`).
import QtQuick
import Tessera.Core
import Tessera.Notifications

Item {
    id: root

    property string mode: "stack"      // "stack" | "count"
    // What the cards blur: the lock screen passes its wallpaper. (The default, the underlay, is
    // the home screen under the lock screen: it changes on every frame of an unlock swipe, and
    // each card then captured and blurred it again.)
    property Item backdropSource: Backdrops.underlay
    property int count: 0
    // The newest recent notification (a NotificationStore row map).
    property var notification: ({})
    readonly property int layers: Math.min(Math.max(count - 1, 0), 2)
    readonly property real peekGap: NotificationActions.peekGap

    signal tapped()

    implicitHeight: mode === "count" ? countCapsule.height
                                     : card.height + layers * peekGap
    height: implicitHeight

    // ---- stack
    Repeater {
        model: root.mode === "stack" ? root.layers : 0
        delegate: Item {
            id: peek
            required property int index
            readonly property int depth: root.layers - index   // furthest first
            objectName: "pilePeek" + depth
            z: -10 - depth
            x: NotificationActions.platterInset + depth * NotificationActions.peekInset
            width: root.width - 2 * x
            y: card.height - Theme.radius.banner * 2
            height: Theme.radius.banner * 2 + depth * root.peekGap
            opacity: depth === 1 ? 0.75 : 0.5
            Material { anchors.fill: parent; kind: "regular"; radius: Theme.radius.banner; source: root.backdropSource }
            Rectangle {
                anchors.fill: parent
                radius: Theme.radius.banner
                color: "transparent"
                border.width: 0.5
                border.color: Theme.separator
            }
        }
    }
    NotificationCard {
        id: card
        objectName: "pileCard"
        backdropSource: root.backdropSource
        visible: root.mode === "stack"
        x: NotificationActions.platterInset
        width: root.width - 2 * x
        notification: root.notification
    }
    // "+N" capsule at the right of the pile when more than three are waiting.
    Item {
        objectName: "pileMore"
        visible: root.mode === "stack" && root.count > 3
        anchors.right: card.right
        anchors.rightMargin: NotificationActions.platterPadding
        y: card.height - height / 2
        z: 1
        width: moreLabel.implicitWidth + 2 * Theme.spacing.s
        height: 22
        Material { anchors.fill: parent; kind: "ultraThin"; radius: height / 2; source: root.backdropSource }
        ShellText {
            id: moreLabel
            anchors.centerIn: parent
            text: "+" + (root.count - 1)
            font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
            color: Theme.label
        }
    }

    // ---- count
    Item {
        id: countCapsule
        objectName: "pileCount"
        visible: root.mode === "count"
        anchors.horizontalCenter: parent.horizontalCenter
        width: countLabel.implicitWidth + 2 * Theme.spacing.l
        height: 36
        Material { anchors.fill: parent; kind: "ultraThin"; radius: height / 2; source: root.backdropSource }
        ShellText {
            id: countLabel
            anchors.centerIn: parent
            text: root.count === 1 ? qsTr("1 Notification") : qsTr("%1 Notifications").arg(root.count)
            font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
            color: Theme.label
        }
    }

    TapHandler {
        objectName: "pileTap"
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: root.tapped()
    }
}
