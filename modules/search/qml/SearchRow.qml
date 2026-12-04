// Private: one result row (app, setting, contact, calculation, web) in a result card.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: live ? "resultRow" : ""
    Accessible.role: Accessible.Button
    Accessible.name: plainTitle
    Accessible.description: result.subtitle || ""
    Accessible.ignored: !live
    Accessible.onPressAction: activated()

    property var result: ({})
    property bool big: false          // Top Hit presentation
    property bool last: false
    property bool live: true          // false while its section is fading out
    property bool copied: false       // calculator row: result was copied to the clipboard
    property string query: ""         // the part of the title that matches is drawn brighter
    readonly property string plainTitle: result.title || ""
    readonly property string resultKind: result.kind || ""
    readonly property string resultId: result.id || ""
    readonly property bool pressed: tap.pressed
    signal activated()

    width: parent ? parent.width : 0
    // spec 9.5: 52 pt single line, 60 pt with a subtitle, 76 pt top hit
    height: big ? 76 : ((result.subtitle || copied) ? 60 : 52)

    Rectangle {
        anchors.fill: parent
        color: Theme.tileOff
        opacity: root.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
    }

    readonly property real iconSize: big ? 52 : 36

    // Title as styled text: the matched part at full white, the rest at 85 %.
    function esc(t: var): var { return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    readonly property string titleMarkup: {
        const t = plainTitle
        const q = query.trim()
        const i = q.length > 0 ? t.toLowerCase().indexOf(q.toLowerCase()) : -1
        if (i < 0 || resultKind === "calc" || resultKind === "web")
            return esc(t)
        return esc(t.slice(0, i)) + "<font color=\"" + Theme.onWallpaper + "\">" + esc(t.slice(i, i + q.length))
               + "</font>" + esc(t.slice(i + q.length))
    }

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
            readonly property string plain: root.plainTitle
            readonly property bool emphasised: textFormat === Text.StyledText && text !== root.esc(root.plainTitle)
            width: parent.width
            textFormat: Text.StyledText
            text: root.titleMarkup
            font.family: (root.resultKind === "calc" ? Theme.title2 : root.big ? Theme.title3 : Theme.body).family
            font.pixelSize: (root.resultKind === "calc" ? Theme.title2 : root.big ? Theme.title3 : Theme.body).pixelSize
            font.weight: root.big ? Font.DemiBold
                                  : (root.resultKind === "calc" ? Theme.title2 : Theme.body).weight
            // unmatched part: 85 % white
            color: Qt.rgba(Theme.onWallpaper.r, Theme.onWallpaper.g, Theme.onWallpaper.b, 0.85)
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
