import QtQuick
import Tessera.Kit
import TesseraApp.Music

// A list row with cover art (or a track number) in front: songs, albums, artists, playlists.
// Works inside GroupedListView cells and ListSection (it takes isFirst / isLast / cornerRadius).
Item {
    id: row
    Accessible.role: Accessible.Button
    Accessible.name: [row.title, row.subtitle, row.value].filter(s => s !== "").join(", ")
    Accessible.selected: row.active
    Accessible.onPressAction: row.clicked()
    property string title
    property string subtitle
    property string value
    property url art
    property string seed
    property bool showArt: true
    property bool round: false
    property real artSize: 48
    property string leadingText              // e.g. a track number; replaces the art
    property bool chevron: false
    property bool active: false              // the current track: pink title, equalizer
    property bool isFirst: false
    property bool isLast: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    default property alias trailingContent: trailing.data
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    implicitWidth: parent ? parent.width : 320
    implicitHeight: showArt ? artSize + 16 : 52
    width: parent ? parent.width : implicitWidth

    readonly property real textLeft: KitTheme.margin + (showArt ? artSize + KitTheme.spacing.m : (leadingText !== "" ? 30 + KitTheme.spacing.s : 0))

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row.pressed ? 0 : KitMotion.normal } }
    }

    CoverArt {
        visible: row.showArt
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: row.artSize
        height: row.artSize
        source: row.art
        seed: row.seed
        round: row.round
        radius: row.artSize > 60 ? KitTheme.radius.small : 6
    }
    KitText {
        visible: !row.showArt && row.leadingText !== ""
        x: KitTheme.margin
        width: 30
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignLeft
        text: row.leadingText
        font: KitTheme.callout
        color: row.active ? KitTheme.pink : KitTheme.secondaryLabel
        opacity: row.active ? 0 : 1
    }
    // Equalizers only exist on the current track's row: every other row would otherwise run a
    // hidden animation (and keep the window repainting) the whole time music plays.
    Loader {
        active: row.active && !row.showArt
        visible: active
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: Equalizer {
            width: 16
            height: 14
            running: Player.playing
        }
    }

    Column {
        x: row.textLeft
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, trailingRow.x - x - KitTheme.spacing.s)
        spacing: 1
        KitText {
            objectName: "rowTitle"
            width: parent.width
            text: row.title
            color: row.active ? KitTheme.pink : KitTheme.label
        }
        KitText {
            objectName: "rowSubtitle"
            width: parent.width
            visible: row.subtitle !== ""
            text: row.subtitle
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }

    Row {
        id: trailingRow
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - KitTheme.margin
        spacing: KitTheme.spacing.s
        Loader {
            active: row.active && row.showArt
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Equalizer {
                width: 16
                height: 14
                running: Player.playing
            }
        }
        KitText {
            visible: row.value !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            color: KitTheme.secondaryLabel
            font: KitTheme.callout
            width: Math.min(implicitWidth, row.width * 0.4)
        }
        Item {
            id: trailing
            width: childrenRect.width
            height: childrenRect.height
            anchors.verticalCenter: parent.verticalCenter
        }
        KitIcon {
            visible: row.chevron
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 16
            strokeWidth: 2.6
            color: KitTheme.tertiaryLabel
        }
    }

    Rectangle {
        visible: row.showSeparator
        anchors.bottom: parent.bottom
        x: row.textLeft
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
