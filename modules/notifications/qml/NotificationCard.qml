// NotificationCard - the visual of one notification: app tile, title, time,
// body and (when expanded) action buttons. Used for banners and list rows.
//
//   NotificationCard { notification: NotificationStore.get(id); style: "material" }
//
// style "material": frosted glass with normal labels (banners, lock screen).
// style "dark": translucent white tile for use on the Notification Center veil.
import QtQuick
import Tessera.Core

Item {
    id: root

    property var notification: ({})
    property string style: "material"
    // 0 = at rest (body clipped to collapsedLines), 1 = full body + actions.
    property real expansion: 0
    property int collapsedLines: 2
    // The glass is drawn by an outer Material when this is false (banner owns one).
    property bool drawBackground: true

    readonly property bool onDark: style === "dark"
    readonly property color primary: onDark ? Theme.onWallpaper : Theme.label
    readonly property color secondary: onDark ? Theme.onWallpaperSecondary : Theme.secondaryLabel
    readonly property real pad: Theme.spacing.m + 2
    readonly property var buttons: (notification.actions || []).filter(function (a) { return a.key !== "default" })
    // Something is hidden at rest: more body text or action buttons.
    readonly property bool expandable: fullBodyHeight > restBodyHeight + 1 || buttons.length > 0
    readonly property real restBodyHeight: bodyText.lineCount > 0
                                           ? bodyText.contentHeight / bodyText.lineCount * Math.min(bodyText.lineCount, collapsedLines) : 0
    readonly property real fullBodyHeight: bodyText.contentHeight
    readonly property real actionsHeight: buttons.length > 0 ? 40 : 0
    readonly property Item iconItem: icon

    signal actionTriggered(string key)

    implicitWidth: 360
    implicitHeight: pad * 2 + head.height + (bodyBox.height > 0 ? bodyBox.height + 1 : 0) + actionBox.height

    Material {
        anchors.fill: parent
        visible: root.drawBackground && !root.onDark
        kind: "regular"
        radius: Theme.radius.banner
    }
    Rectangle {
        anchors.fill: parent
        visible: root.drawBackground && root.onDark
        radius: Theme.radius.banner
        color: Qt.rgba(1, 1, 1, 0.16)
    }
    Rectangle {
        anchors.fill: parent
        visible: root.drawBackground
        radius: Theme.radius.banner
        color: "transparent"
        border.width: 0.5
        border.color: root.onDark ? Qt.rgba(1, 1, 1, 0.12) : Theme.separator
    }

    NotificationIcon {
        id: icon
        x: root.pad
        y: root.pad
        appId: root.notification.appId || ""
        iconName: root.notification.iconName || ""
        appName: root.notification.appName || ""
        size: 38
    }

    Item {
        id: column
        x: root.pad + icon.width + Theme.spacing.m
        y: root.pad
        width: root.width - x - root.pad

        Item {
            id: head
            width: column.width
            height: Math.max(title.implicitHeight, stamp.implicitHeight)
            ShellText {
                id: title
                objectName: "cardTitle"
                anchors.left: parent.left
                anchors.right: stamp.left
                anchors.rightMargin: Theme.spacing.s
                text: root.notification.summary || root.notification.appName || ""
                font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
                color: root.primary
            }
            ShellText {
                id: stamp
                anchors.right: parent.right
                anchors.baseline: title.baseline
                text: NotificationActions.relativeTime(root.notification.time)
                font: Theme.caption1
                color: root.secondary
            }
        }

        // Clipped to `collapsedLines` at rest, grows with `expansion`.
        Item {
            id: bodyBox
            y: head.height + 1
            width: column.width
            height: (root.notification.body || "").length > 0
                    ? root.restBodyHeight + (root.fullBodyHeight - root.restBodyHeight) * root.expansion : 0
            clip: true
            ShellText {
                id: bodyText
                objectName: "cardBody"
                width: bodyBox.width
                text: root.notification.body || ""
                font: Theme.subheadline
                color: root.primary
                wrapMode: Text.Wrap
                maximumLineCount: 8
                elide: Text.ElideRight
            }
        }
    }

    // Action buttons (second line of a banner when it is pulled open).
    Item {
        id: actionBox
        x: root.pad
        y: root.pad + head.height + (bodyBox.height > 0 ? bodyBox.height + 1 : 0) + Theme.spacing.s
        width: root.width - 2 * root.pad
        height: root.actionsHeight * root.expansion
        opacity: root.expansion
        clip: true
        visible: root.buttons.length > 0

        Row {
            spacing: Theme.spacing.s
            Repeater {
                model: root.buttons
                delegate: Rectangle {
                    required property var modelData
                    objectName: "action." + modelData.key
                    height: 32
                    width: Math.max(72, label.implicitWidth + 2 * Theme.spacing.l)
                    radius: height / 2
                    color: root.onDark ? Qt.rgba(1, 1, 1, 0.2) : Theme.fill
                    ShellText {
                        id: label
                        anchors.centerIn: parent
                        text: modelData.label
                        font: NotificationActions.weighted(Theme.subheadline, Font.Medium)
                        color: root.onDark ? Theme.onWallpaper : Theme.blue
                    }
                    TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
                        enabled: root.expansion > 0.5
                        onTapped: root.actionTriggered(modelData.key)
                    }
                }
            }
        }
    }
}
