import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs

// A plain-list row (spec 2.3, 3.3, 3.4): avatar, title (red for missed calls, " (3)" count),
// a second line with a small glyph, a trailing value and an info button. In edit mode the content
// slides right and a red minus circle appears; favorites add a drag handle at the trailing edge.
// The press highlight waits 80 ms so a flick does not flash rows.
Item {
    id: row
    property string title
    property string titleSuffix
    property color titleColor: KitTheme.label
    property string subtitle
    property string subtitleGlyph            // SVG path drawn before the subtitle
    property string value
    property bool showInfo: false
    property bool showAvatar: true
    property string avatarName
    property bool editing: false
    property bool showHandle: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    readonly property bool pressed: area.pressed
    readonly property alias handleArea: handle
    readonly property real shift: shiftSpring.value
    signal clicked()
    signal infoClicked()
    signal longPressed(real x, real y)
    signal minusClicked()

    implicitWidth: parent ? parent.width : KitTheme.screenWidth
    implicitHeight: PhoneTokens.phoneRowHeight
    width: parent ? parent.width : implicitWidth
    height: implicitHeight

    Accessible.role: Accessible.Button
    Accessible.name: title + (titleSuffix !== "" ? titleSuffix : "") + (subtitle !== "" ? ", " + subtitle : "") + (value !== "" ? ", " + value : "")

    KitSpring {
        id: shiftSpring
        preset: KitMotion.standard
        epsilon: 0.05
    }
    onEditingChanged: shiftSpring.animateTo(editing ? PhoneTokens.editShift : 0)
    Component.onCompleted: shiftSpring.snapTo(editing ? PhoneTokens.editShift : 0)

    // Press highlight: on after a short delay (cancelled by a scroll), fades out on release.
    property bool _lit: false
    Timer {
        id: pressDelay
        interval: PhoneTokens.pressDelayMs
        onTriggered: row._lit = true
    }
    Rectangle {
        objectName: "rowHighlight"
        anchors.fill: parent
        color: KitTheme.pressedFill
        opacity: row._lit ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row._lit ? 0 : KitMotion.slow } }
    }

    // Edit mode: red minus circle in the space the content slid away from.
    Item {
        id: minus
        objectName: "minusButton"
        x: 0
        width: KitTheme.margin + PhoneTokens.minusSize + KitTheme.spacing.s
        height: parent.height
        visible: row.shift > 1
        opacity: Math.min(1, row.shift / PhoneTokens.editShift)
        Rectangle {
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            width: PhoneTokens.minusSize
            height: width
            radius: width / 2
            color: KitTheme.red
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.minus
                size: parent.width
                strokeWidth: 2.6
                color: PhoneTokens.callInk
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: row.editing
            onClicked: row.minusClicked()
            Accessible.role: Accessible.Button
            Accessible.name: "Delete " + row.title
        }
    }

    Item {
        id: content
        x: row.shift
        width: row.width
        height: row.height

        PersonAvatar {
            objectName: "rowAvatar"
            visible: row.showAvatar
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            size: PhoneTokens.rowAvatar
            name: row.avatarName
        }

        Column {
            id: textCol
            x: row.showAvatar ? PhoneTokens.rowTextX : KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, valueText.x - x - KitTheme.spacing.s)
            spacing: 1
            KitText {
                objectName: "rowTitle"
                width: parent.width
                text: row.title + row.titleSuffix
                color: row.titleColor
                font: PhoneTokens.rowTitleFont
            }
            Row {
                visible: row.subtitle !== ""
                spacing: KitTheme.spacing.xs
                KitIcon {
                    visible: row.subtitleGlyph !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    path: row.subtitleGlyph
                    size: 12
                    strokeWidth: 2.6
                    color: KitTheme.secondaryLabel
                }
                KitText {
                    objectName: "rowSubtitle"
                    text: row.subtitle
                    font: KitTheme.subheadline
                    color: KitTheme.secondaryLabel
                    width: Math.min(implicitWidth, textCol.width - (row.subtitleGlyph !== "" ? 16 : 0))
                }
            }
        }

        // Time column: its right edge sits where the info button starts.
        KitText {
            id: valueText
            objectName: "rowValue"
            visible: row.value !== ""
            anchors.verticalCenter: parent.verticalCenter
            x: row.width - KitTheme.margin - (row.showInfo || row.showHandle ? 44 : 0) - width
            width: Math.min(implicitWidth, row.width * 0.36)
            text: row.value
            font: KitTheme.subheadline
            color: KitTheme.secondaryLabel
            horizontalAlignment: Text.AlignRight
            opacity: row.editing ? 0 : 1
        }
    }

    // Separator: from the text start to the trailing edge, none under the last row.
    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: textCol.x + row.shift
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.rightMargin: row.showInfo && !row.editing ? KitTheme.margin + 44 : 0
        enabled: !row.editing
        pressAndHoldInterval: 500
        onPressed: pressDelay.restart()
        onCanceled: { pressDelay.stop(); row._lit = false }
        onReleased: { pressDelay.stop(); row._lit = false }
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
        onPressAndHold: (m) => { pressDelay.stop(); row._lit = false; row.longPressed(m.x, m.y) }
    }

    // Info button: a 44 pt hit area, drawn as a small filled disc with an "i".
    Item {
        id: infoButton
        objectName: "infoButton"
        visible: row.showInfo
        enabled: !row.editing
        opacity: row.editing ? 0 : 1
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.005 } }
        x: row.width - KitTheme.margin - 44
        width: 44
        height: 44
        anchors.verticalCenter: parent.verticalCenter
        Accessible.role: Accessible.Button
        Accessible.name: "More info about " + row.title
        Rectangle {
            anchors.centerIn: parent
            width: PhoneTokens.infoDisc
            height: width
            radius: width / 2
            color: infoArea.pressed ? KitTheme.secondaryFill : KitTheme.tertiaryFill
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.infoI
                size: 16
                strokeWidth: 3
                color: KitTheme.accent
            }
        }
        MouseArea {
            id: infoArea
            anchors.fill: parent
            onClicked: row.infoClicked()
            onDoubleClicked: row.infoClicked()
        }
    }

    // Reorder handle (favorites in edit mode).
    Item {
        id: handle
        objectName: "dragHandle"
        visible: row.showHandle && row.shift > 1
        opacity: Math.min(1, row.shift / PhoneTokens.editShift)
        x: row.width - KitTheme.margin - 44
        width: 44 + KitTheme.margin
        height: parent.height
        Accessible.role: Accessible.Button
        Accessible.name: "Reorder " + row.title
        KitIcon {
            x: (44 - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            path: Glyphs.handle
            size: 22
            color: KitTheme.tertiaryLabel
        }
        MouseArea {
            id: handleMouse
            anchors.fill: parent
            enabled: row.showHandle && row.editing
            preventStealing: true
            property real startY: 0
            onPressed: (m) => { startY = mapToItem(null, m.x, m.y).y; row.reorderStarted() }
            onPositionChanged: (m) => row.reorderMoved(mapToItem(null, m.x, m.y).y - startY)
            onReleased: row.reorderEnded()
            onCanceled: row.reorderEnded()
        }
    }
    signal reorderStarted()
    signal reorderMoved(real dy)
    signal reorderEnded()
}
