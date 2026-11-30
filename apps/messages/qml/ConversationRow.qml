import QtQuick
import Tessera.Kit

// One row of the conversation list: unread dot, avatar, name + time, two-line snippet.
// Wrapped by SwipeActions, which forwards isFirst / isLast / cornerRadius.
Item {
    id: row
    property string name
    property string snippet
    property string timeLabel
    property int unread: 0
    property bool known: false
    property bool lastOutgoing: false
    property int lastStatus: 0
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    implicitHeight: 78
    implicitWidth: parent ? parent.width : 320
    width: implicitWidth

    Rectangle {
        anchors.fill: parent
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row.pressed ? 0 : KitMotion.normal } }
    }

    Badge {
        objectName: "unreadDot"
        dot: true
        visible: row.unread > 0
        tint: KitTheme.accent
        x: 9
        anchors.verticalCenter: parent.verticalCenter
    }

    Item {
        id: avatar
        x: 28
        anchors.verticalCenter: parent.verticalCenter
        width: 48
        height: 48
        Avatar {
            anchors.fill: parent
            visible: row.known
            name: row.name
            size: 48
        }
        Rectangle {
            anchors.fill: parent
            visible: !row.known
            radius: width / 2
            color: KitTheme.gray
            KitIcon {
                anchors.centerIn: parent
                name: "person"
                size: 26
                color: "white"   // on-accent label colour (token requested, see core-requests)
            }
        }
    }

    Item {
        id: texts
        x: 88
        width: row.width - x - KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        height: nameText.implicitHeight + snippetText.implicitHeight + 2

        KitText {
            id: nameText
            objectName: "convName"
            width: parent.width - timeText.implicitWidth - 28
            text: row.name
            font: KitTheme.headline
        }
        KitText {
            id: timeText
            objectName: "convTime"
            anchors.right: chevron.left
            anchors.rightMargin: 4
            anchors.baseline: nameText.baseline
            text: row.timeLabel
            font: KitTheme.subheadline
            color: row.unread > 0 ? KitTheme.accent : KitTheme.secondaryLabel
        }
        KitIcon {
            id: chevron
            anchors.right: parent.right
            anchors.verticalCenter: nameText.verticalCenter
            name: "chevron-right"
            size: 14
            strokeWidth: 2.6
            color: KitTheme.tertiaryLabel
        }
        KitText {
            id: snippetText
            objectName: "convSnippet"
            anchors.top: nameText.bottom
            anchors.topMargin: 2
            width: parent.width
            text: (row.lastOutgoing && row.lastStatus === 3 ? qsTr("Not delivered: ") : "") + row.snippet
            font: KitTheme.subheadline
            color: row.lastOutgoing && row.lastStatus === 3 ? KitTheme.red : KitTheme.secondaryLabel
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: 88
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }
}
