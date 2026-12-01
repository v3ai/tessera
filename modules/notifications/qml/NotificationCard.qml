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

    // Settings > Notifications > Show Previews (always / when unlocked / never): hidden, the card
    // shows the app name and "Notification" (or the app's own hint) and no picture.
    readonly property bool previewHidden: NotificationStore.previewsHidden
    readonly property string shownTitle: previewHidden ? (notification.appName || "")
                                                       : (notification.summary || notification.appName || "")
    readonly property string shownBody: previewHidden ? (notification.hiddenBody || qsTr("Notification"))
                                                      : (notification.body || "")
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
    readonly property real actionButtonHeight: 38
    readonly property real actionsHeight: buttons.length > 0
        ? buttons.length * actionButtonHeight + (buttons.length - 1) * Theme.spacing.xs : 0
    readonly property string picture: previewHidden ? "" : (notification.imagePath || "")
    readonly property real thumbReserve: picture.length > 0 ? NotificationActions.thumbSize + Theme.spacing.m : 0
    readonly property Item iconItem: icon

    signal actionTriggered(string key)

    implicitWidth: 360
    implicitHeight: Math.max(pad * 2 + head.height + (bodyBox.height > 0 ? bodyBox.height + 1 : 0) + actionBox.height,
                             picture.length > 0 ? pad * 2 + NotificationActions.thumbSize : 0)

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
        color: NotificationActions.glass
    }
    Rectangle {
        anchors.fill: parent
        visible: root.drawBackground
        radius: Theme.radius.banner
        color: "transparent"
        border.width: 0.5
        border.color: root.onDark ? NotificationActions.glassEdge : Theme.separator
    }

    NotificationIcon {
        id: icon
        x: root.pad
        y: root.pad
        appId: root.notification.appId || ""
        iconName: root.notification.iconName || ""
        appName: root.notification.appName || ""
        size: NotificationActions.tileSize
    }

    // Contact photo / attached picture on the right (image-data, image-path).
    Image {
        id: thumb
        objectName: "cardPicture"
        x: root.width - root.pad - width
        y: root.pad
        width: NotificationActions.thumbSize
        height: width
        visible: root.picture.length > 0 && status === Image.Ready
        source: root.picture.length > 0
                ? "image://tessera/appicon/picture?icon=" + encodeURIComponent(root.picture) + "&name=" : ""
        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(width * Screen.devicePixelRatio))
        smooth: true
        asynchronous: true
    }

    Item {
        id: column
        x: root.pad + icon.width + Theme.spacing.m
        y: root.pad
        width: root.width - x - root.pad - (thumb.visible ? NotificationActions.thumbSize + Theme.spacing.m : 0)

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
                text: root.shownTitle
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
            height: root.shownBody.length > 0
                    ? root.restBodyHeight + (root.fullBodyHeight - root.restBodyHeight) * root.expansion : 0
            clip: true
            ShellText {
                id: bodyText
                objectName: "cardBody"
                width: bodyBox.width
                text: root.shownBody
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

        Column {
            width: parent.width
            spacing: Theme.spacing.xs
            Repeater {
                model: root.buttons
                delegate: Rectangle {
                    required property var modelData
                    objectName: "action." + modelData.key
                    width: parent.width
                    height: root.actionButtonHeight
                    radius: Theme.radius.medium
                    color: root.onDark ? NotificationActions.glassButton : Theme.fill
                    ShellText {
                        id: label
                        anchors.fill: parent
                        anchors.leftMargin: Theme.spacing.m
                        anchors.rightMargin: Theme.spacing.m
                        horizontalAlignment: Text.AlignLeft
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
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
