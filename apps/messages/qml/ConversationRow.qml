import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// One row of the conversation list (spec 5.2): unread dot, 44 pt avatar, name + time + chevron,
// two-line preview ("Draft:" in red when there is unsent text), crossed bell when muted.
Item {
    id: row
    property string name
    property string snippet
    property string draft
    property string timeLabel
    property int unread: 0
    property bool known: false
    property bool muted: false
    property bool lastOutgoing: false
    property int lastStatus: 0
    property bool isLast: false
    property bool isFirst: false
    // Highlight only after a short hold that did not become a scroll (2.3).
    readonly property bool pressed: area.pressed && pressDelay.elapsed
    signal clicked()
    signal longPressed(real x, real y)

    implicitHeight: MessagesTokens.rowHeight
    implicitWidth: parent ? parent.width : 320
    width: implicitWidth

    Accessible.role: Accessible.Button
    Accessible.name: [row.name, row.unread > 0 ? qsTr("unread") : "", row.timeLabel, row.draft !== "" ? qsTr("Draft: %1").arg(row.draft) : row.snippet]
                     .filter(s => s !== "").join(", ")

    Rectangle {
        anchors.fill: parent
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row.pressed ? 0 : KitMotion.slow } }
    }

    Rectangle {
        objectName: "unreadDot"
        visible: row.unread > 0
        width: MessagesTokens.unreadDot
        height: width
        radius: width / 2
        color: KitTheme.accent
        x: 10 - width / 2
        anchors.verticalCenter: parent.verticalCenter
    }

    PersonAvatar {
        id: avatar
        x: 20
        anchors.verticalCenter: parent.verticalCenter
        size: MessagesTokens.rowAvatar
        name: row.name
        known: row.known
    }

    Item {
        id: texts
        x: MessagesTokens.rowTextX
        width: row.width - x - KitTheme.margin
        y: 10
        height: row.height - y

        KitText {
            id: nameText
            objectName: "convName"
            width: mutedIcon.x - KitTheme.spacing.s
            text: row.name
            font: KitTheme.headline
            elide: Text.ElideRight
        }
        // Trailing: [crossed bell] time > , baseline-aligned with the name.
        KitIcon {
            id: chevron
            anchors.right: parent.right
            anchors.verticalCenter: timeText.verticalCenter
            name: "chevron-right"
            width: 7
            height: 12
            size: 13
            strokeWidth: 2.6
            color: KitTheme.tertiaryLabel
        }
        KitText {
            id: timeText
            objectName: "convTime"
            anchors.right: chevron.left
            anchors.rightMargin: KitTheme.spacing.xs + 2
            anchors.baseline: nameText.baseline
            text: row.timeLabel
            font: KitTheme.subheadline
            color: KitTheme.secondaryLabel          // never accent (5.2)
        }
        KitIcon {
            id: mutedIcon
            objectName: "mutedIcon"
            visible: row.muted
            anchors.right: timeText.left
            anchors.rightMargin: visible ? KitTheme.spacing.xs : 0
            anchors.verticalCenter: timeText.verticalCenter
            width: visible ? 12 : 0
            path: Glyphs.bellSlash
            size: 12
            strokeWidth: 2.4
            color: KitTheme.tertiaryLabel
        }
        KitText {
            id: snippetText
            objectName: "convSnippet"
            anchors.top: nameText.bottom
            anchors.topMargin: 1
            width: parent.width
            textFormat: Text.StyledText
            text: {
                const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                if (row.draft !== "")
                    return "<font color=\"" + KitTheme.red + "\">" + qsTr("Draft:") + "</font> " + esc(row.draft)
                if (row.lastOutgoing && row.lastStatus === 3)
                    return "<font color=\"" + KitTheme.red + "\">" + qsTr("Not Delivered:") + "</font> " + esc(row.snippet)
                return esc(row.snippet)
            }
            font: KitTheme.subheadline
            color: KitTheme.secondaryLabel
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: MessagesTokens.rowTextX
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    Timer {
        id: pressDelay
        property bool elapsed: false
        interval: MessagesTokens.pressDelay
        onTriggered: elapsed = true
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onPressed: { pressDelay.elapsed = false; pressDelay.restart() }
        onReleased: pressDelay.stop()
        onCanceled: { pressDelay.stop(); pressDelay.elapsed = false }
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
        onPressAndHold: (m) => row.longPressed(m.x, m.y)
    }
}
