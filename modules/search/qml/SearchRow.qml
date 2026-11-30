// Private: one result row (app, setting, contact, calculation, web) in a result card.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: live ? "resultRow" : ""

    property var result: ({})
    property bool big: false          // Top Hit presentation
    property bool last: false
    property bool live: true          // false while its section is fading out
    property bool copied: false       // calculator row: result was copied to the clipboard
    readonly property string resultKind: result.kind || ""
    readonly property string resultId: result.id || ""
    readonly property bool pressed: tap.pressed
    signal activated()

    width: parent ? parent.width : 0
    height: big ? 72 : 56

    Rectangle {
        anchors.fill: parent
        color: Theme.tileOff
        opacity: root.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
    }

    readonly property real iconSize: big ? 48 : 36

    Item {
        id: iconSlot
        x: Theme.spacing.l
        anchors.verticalCenter: parent.verticalCenter
        width: root.iconSize
        height: root.iconSize

        AppIcon {
            visible: root.resultKind === "app"
            anchors.fill: parent
            appId: root.result.appId || ""
            size: root.iconSize
        }
        Rectangle {
            visible: root.resultKind !== "app"
            anchors.fill: parent
            radius: Theme.radius.icon(root.iconSize)
            color: root.resultKind === "calc" ? Theme.orange
                   : root.resultKind === "web" ? Theme.blue
                   : root.resultKind === "contact" ? Theme.gray : Theme.gray
            Icon {
                anchors.centerIn: parent
                name: root.result.icon || ""
                color: Theme.onWallpaper
                size: root.iconSize * 0.58
            }
        }
    }

    Column {
        anchors.left: iconSlot.right
        anchors.leftMargin: Theme.spacing.m
        anchors.right: parent.right
        anchors.rightMargin: Theme.spacing.l
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        ShellText {
            objectName: "rowTitle"
            width: parent.width
            text: root.result.title || ""
            font: root.resultKind === "calc" ? Theme.title2 : root.big ? Theme.title3 : Theme.body
            color: Theme.onWallpaper
        }
        ShellText {
            visible: text.length > 0
            width: parent.width
            objectName: "rowSubtitle"
            text: root.copied ? "Copied" : (root.result.subtitle || "")
            font: Theme.footnote
            color: root.copied ? Theme.accent : Theme.onWallpaperSecondary
        }
    }

    Rectangle {
        visible: !root.last
        anchors.bottom: parent.bottom
        anchors.left: iconSlot.right
        anchors.leftMargin: Theme.spacing.m
        anchors.right: parent.right
        height: 1
        color: Theme.tileOff
    }

    TapHandler {
        id: tap
        gesturePolicy: TapHandler.ReleaseWithinBounds   // exclusive: the backdrop must not also see this tap
        onTapped: root.activated()
    }
}
