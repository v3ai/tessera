// AlarmRow - one alarm in an inset list: big time, label + repeat line, switch.
// Works inside SwipeActions / ListSection (isFirst, isLast and cornerRadius are set from there).
import QtQuick
import Tessera.Kit

Item {
    id: row
    Accessible.role: Accessible.Button
    Accessible.name: [row.timeText + (row.suffix !== "" ? " " + row.suffix : ""), row.label, row.repeat,
                      row.checked ? qsTr("on") : qsTr("off")].filter(s => s !== "").join(", ")
    Accessible.onPressAction: row.clicked()
    property string timeText
    property string suffix
    property string label
    property string repeat
    property bool checked: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    readonly property bool pressed: area.pressed
    signal clicked()
    signal toggled(bool on)
    signal longPressed(real x, real y)

    implicitWidth: parent ? parent.width : 320
    implicitHeight: 88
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
        anchors.rightMargin: 76
        onClicked: row.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }

    Row {
        id: timeRow
        x: KitTheme.margin
        y: 12
        spacing: 4
        opacity: row.checked ? 1 : 0.45
        Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
        KitText {
            objectName: "alarmTime"
            text: row.timeText
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 46
            font.weight: Font.Light
            elide: Text.ElideNone
        }
        KitText {
            visible: row.suffix !== ""
            anchors.baseline: parent.children[0].baseline
            text: row.suffix
            font.family: KitTheme.fontFamily
            font.pixelSize: 20
            font.weight: Font.Normal
            elide: Text.ElideNone
        }
    }
    KitText {
        objectName: "alarmSubtitle"
        x: KitTheme.margin
        y: timeRow.y + timeRow.height - 2
        width: row.width - 76 - x
        text: row.label !== "" ? row.label + ", " + row.repeat : row.repeat
        font: KitTheme.subheadline
        color: KitTheme.secondaryLabel
    }

    Toggle {
        objectName: "alarmSwitch"
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - KitTheme.margin
        onToggled: row.toggled(checked)
        Binding on checked { value: row.checked }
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
