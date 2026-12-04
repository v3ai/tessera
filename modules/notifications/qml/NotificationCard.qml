// NotificationCard - the visual of one notification (a "platter"): app tile,
// title, time, up to four body lines, an optional picture and (when expanded)
// action buttons. Used for banners, list rows and the long look.
//
//   NotificationCard { notification: NotificationStore.get(id) }
//
// Every card sits on the `regular` material (spec lockscreen.md 5.1). The old
// `style` property is kept for callers; "dark" no longer draws a different tile.
import QtQuick
import Tessera.Core

Item {
    id: root

    property var notification: ({})
    property string style: "material"
    // 0 = at rest (body clipped to collapsedLines), 1 = full body + actions.
    property real expansion: 0
    property int collapsedLines: NotificationActions.collapsedBodyLines
    // The glass is drawn by an outer Material when this is false (banner owns one).
    property bool drawBackground: true
    // A MaterialBackdrop the glass samples instead of blurring on its own (the center's).
    property Item sharedBackdrop: null
    // What the glass blurs when it has no shared backdrop (the lock screen: its wallpaper).
    property Item backdropSource: Backdrops.underlay
    // Lines of the body at expansion 1 (the long look shows it all).
    property int expandedLines: 12
    // Action buttons below the body while expanded (the long look shows them in a menu instead).
    property bool showActions: true

    // Settings > Notifications > Show Previews (always / when unlocked / never): hidden, the card
    // shows the app name and "Notification" (or the app's own hint) and no picture.
    readonly property bool previewHidden: _hidden
    readonly property string shownTitle: previewHidden ? (notification.appName || "")
                                                       : (notification.summary || notification.appName || "")
    readonly property string shownBody: previewHidden ? (notification.hiddenBody || qsTr("Notification"))
                                                      : (notification.body || "")
    readonly property string level: notification.level || (notification.urgency >= 2 ? "critical" : "active")
    // "Urgent" / "Time-sensitive" tag above the title.
    readonly property string tag: level === "critical" ? qsTr("Urgent")
                                : level === "time-sensitive" ? qsTr("Time-sensitive") : ""
    readonly property bool muted: NotificationStore.mutedApps.indexOf(notification.appKey || notification.group || "") >= 0
    readonly property color primary: Theme.label
    readonly property color secondary: Theme.secondaryLabel
    readonly property real pad: NotificationActions.platterPadding
    readonly property var buttons: (notification.actions || []).filter(function (a) { return a.key !== "default" })
    // Something is hidden at rest: more body text or action buttons.
    readonly property bool expandable: fullBodyHeight > restBodyHeight + 1 || (showActions && buttons.length > 0)
    readonly property real lineHeight: bodyText.lineCount > 0 ? bodyText.contentHeight / bodyText.lineCount : 0
    readonly property real restBodyHeight: lineHeight * Math.min(bodyText.lineCount, collapsedLines)
    readonly property real fullBodyHeight: bodyText.contentHeight
    // Lines of the body visible right now (tests: <= 4 at rest).
    readonly property int visibleLines: lineHeight > 0 ? Math.round(bodyBox.height / lineHeight) : 0
    readonly property real actionButtonHeight: 38
    readonly property real actionsHeight: showActions && buttons.length > 0
        ? buttons.length * actionButtonHeight + (buttons.length - 1) * Theme.spacing.xs : 0
    readonly property string picture: previewHidden ? "" : (notification.imagePath || "")
    readonly property Item iconItem: icon
    readonly property real textHeight: (tagText.visible ? tagText.height : 0) + head.height
                                       + (bodyBox.height > 0 ? bodyBox.height + 1 : 0)
    // A one-line card centres its tile vertically (5.1).
    readonly property bool singleLine: !tagText.visible && bodyBox.height <= 0

    signal actionTriggered(string key)

    implicitWidth: 371
    // The height the content needs; implicitHeight follows it (on a spring during a reveal).
    readonly property real naturalHeight: Math.max(NotificationActions.minCardHeight,
                             pad * 2 + textHeight + actionBox.height + (actionBox.height > 0 ? Theme.spacing.s : 0),
                             picture.length > 0 ? pad * 2 + NotificationActions.thumbSize : 0)
    implicitHeight: revealing ? revealHeight.value : naturalHeight

    // Previews revealed while still locked (face match, biometrics spec 7.4): the text cross-fades
    // to the full content (Motion.normal) and the height springs to its new size (Motion.standard).
    // Hiding again (screen off, re-lock) is silent: no animation.
    // True from a reveal until the height spring has settled.
    property bool revealing: false
    property bool _hidden: true
    Component.onCompleted: _hidden = NotificationStore.previewsHidden
    Connections {
        target: NotificationStore
        function onPreviewsChanged() { root._syncHidden() }
    }
    function _syncHidden(): void {
        const hidden = NotificationStore.previewsHidden
        if (hidden === _hidden)
            return
        if (hidden || !visible) {
            revealing = false
            revealFade.stop()
            column.opacity = 1
            _hidden = hidden
            return
        }
        // Start the spring at the current (hidden) height, then show the content.
        revealHeight.snapTo(implicitHeight)
        revealing = true
        _hidden = false
        revealHeight.animateTo(naturalHeight)
        revealFade.restart()
    }
    onNaturalHeightChanged: if (revealing) revealHeight.animateTo(naturalHeight)
    SpringValue {
        id: revealHeight
        preset: Motion.standard
        onRunningChanged: if (!running && root.revealing) root.revealing = false
    }
    SequentialAnimation {
        id: revealFade
        NumberAnimation { target: column; property: "opacity"; to: 0.0; duration: 0 }
        NumberAnimation { target: column; property: "opacity"; to: 1.0; duration: Motion.normal }
    }

    Material {
        anchors.fill: parent
        visible: root.drawBackground
        backdrop: root.sharedBackdrop
        source: root.sharedBackdrop && root.sharedBackdrop.source ? root.sharedBackdrop.source : root.backdropSource
        kind: "regular"
        radius: Theme.radius.banner
    }
    Rectangle {
        anchors.fill: parent
        visible: root.drawBackground
        radius: Theme.radius.banner
        color: "transparent"
        border.width: 0.5
        border.color: Theme.separator
    }

    NotificationIcon {
        id: icon
        x: root.pad
        y: root.singleLine ? (Math.min(root.height, NotificationActions.minCardHeight) - height) / 2 : root.pad
        appId: root.notification.appId || ""
        iconName: root.notification.iconName || ""
        appName: root.notification.appName || ""
        size: NotificationActions.tileSize
    }

    // Contact photo / attached picture on the right of the body (image-data, image-path).
    Image {
        id: thumb
        objectName: "cardPicture"
        x: root.width - root.pad - width
        y: column.y + (tagText.visible ? tagText.height : 0) + head.height + 1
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
        x: root.pad + icon.width + 10
        y: root.singleLine ? (Math.min(root.height, NotificationActions.minCardHeight) - head.height) / 2 : root.pad
        width: root.width - x - root.pad
        readonly property real bodyWidth: width - (thumb.visible ? NotificationActions.thumbSize + Theme.spacing.m : 0)

        ShellText {
            id: tagText
            objectName: "cardTag"
            visible: root.tag.length > 0
            text: root.tag
            font: NotificationActions.weighted(Theme.caption1, Font.DemiBold)
            color: root.level === "critical" ? NotificationActions.urgentTag : NotificationActions.timeSensitiveTag
        }

        Item {
            id: head
            y: tagText.visible ? tagText.height : 0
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
                objectName: "cardTime"
                anchors.right: mutedBell.visible ? mutedBell.left : parent.right
                anchors.rightMargin: mutedBell.visible ? Theme.spacing.xs : 0
                anchors.baseline: title.baseline
                text: NotificationActions.relativeTime(root.notification.time)
                font: Theme.footnote
                color: root.secondary
            }
            // Muted app: a small crossed-out bell after the time (7.6).
            Icon {
                id: mutedBell
                objectName: "cardMuted"
                visible: root.muted
                anchors.right: parent.right
                anchors.verticalCenter: stamp.verticalCenter
                name: "notifications-disabled-symbolic"
                color: root.secondary
                size: 12
            }
        }

        // Clipped to `collapsedLines` at rest, grows with `expansion`.
        Item {
            id: bodyBox
            y: head.y + head.height + 1
            width: column.bodyWidth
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
                maximumLineCount: Math.max(root.collapsedLines, root.expandedLines)
                elide: Text.ElideRight
            }
        }
    }

    // Action buttons (second line of a banner when it is pulled open).
    Item {
        id: actionBox
        x: root.pad
        y: column.y + root.textHeight + Theme.spacing.s
        width: root.width - 2 * root.pad
        height: root.actionsHeight * root.expansion
        opacity: root.expansion
        clip: true
        visible: root.showActions && root.buttons.length > 0

        Column {
            width: parent.width
            spacing: Theme.spacing.xs
            Repeater {
                model: root.showActions ? root.buttons : []
                delegate: Rectangle {
                    required property var modelData
                    objectName: "action." + modelData.key
                    width: parent.width
                    height: root.actionButtonHeight
                    radius: Theme.radius.medium
                    color: Theme.fill
                    ShellText {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.spacing.m
                        anchors.rightMargin: Theme.spacing.m
                        horizontalAlignment: Text.AlignLeft
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: modelData.label
                        font: NotificationActions.weighted(Theme.subheadline, Font.Medium)
                        color: modelData.destructive ? Theme.red : Theme.blue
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
