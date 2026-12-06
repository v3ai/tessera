// ClockRow - a city in the world clock list: day + offset, city name, time (digital or analog).
import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Item {
    id: row
    property string city
    property var info: ({})
    property bool use24h: true
    property bool analog: false
    property bool editing: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    readonly property bool pressed: area.pressed
    signal clicked()
    signal removeRequested()

    readonly property var _t: Fmt.clockText(info.hour || 0, info.minute || 0, use24h)
    property real _shift: editing ? 44 : 0
    Behavior on _shift { KitSpringBehavior { preset: KitMotion.snappy } }

    implicitWidth: parent ? parent.width : 320
    implicitHeight: 84
    width: parent ? parent.width : implicitWidth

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
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: row.clicked()
    }

    // Remove button, revealed in edit mode.
    Rectangle {
        objectName: "removeCity"
        x: KitTheme.margin - 44 + row._shift
        anchors.verticalCenter: parent.verticalCenter
        width: 24
        height: 24
        radius: 12
        color: KitTheme.red
        opacity: row._shift / 44
        visible: opacity > 0.01
        KitIcon {
            anchors.centerIn: parent
            name: "minus"
            size: 14
            strokeWidth: 3
            color: "#FFFFFF"
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -10
            enabled: row.editing
            onClicked: { KitHaptics.impact(KitHaptics.Light); row.removeRequested() }
        }
    }

    Column {
        x: KitTheme.margin + row._shift
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - (row.analog ? 72 : 150) - KitTheme.margin
        spacing: 1
        KitText {
            objectName: "cityDay"
            width: parent.width
            text: Fmt.dayText(row.info.dayOffset || 0) + ", " + Fmt.offsetText(row.info.deltaMinutes || 0)
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
        KitText {
            objectName: "cityName"
            width: parent.width
            text: row.city
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 24
            font.weight: Font.Normal
        }
    }

    Row {
        visible: !row.analog
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - KitTheme.margin
        spacing: 3
        opacity: 1 - row._shift / 100
        KitText {
            objectName: "cityTime"
            text: row._t.text
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 44
            font.weight: Font.Light
            elide: Text.ElideNone
        }
        KitText {
            visible: row._t.suffix !== ""
            anchors.baseline: parent.children[0].baseline
            text: row._t.suffix
            font.family: KitTheme.fontFamily
            font.pixelSize: 17
            elide: Text.ElideNone
        }
    }
    // Built only while the row shows the analog face: hidden faces in every city row were most of
    // the world clock's first screen (131 items each).
    Loader {
        active: row.analog
        x: row.width - width - KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        opacity: 1 - row._shift / 100
        sourceComponent: AnalogClock {
            objectName: "cityAnalog"
            size: 64
            hours: row.info.hour || 0
            minutes: row.info.minute || 0
            seconds: row.info.second || 0
            faceColor: KitTheme.groupedBackground
        }
    }

    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: KitTheme.margin
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
