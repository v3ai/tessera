// LocationCard - one place in the list (spec 6.9): its sky colours with a static cloud / sun / moon
// hint, name, local time, condition, temperature and the day's high and low. `edit` (0..1) shrinks it
// to a 64 pt row for Edit List: only the name and time stay.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

Item {
    id: card
    Accessible.role: Accessible.Button
    Accessible.name: card.loc ? card.loc.name + (card.fc ? ", " + Math.round(card.imperial ? Fmt.toF(card.fc.current.temp) : card.fc.current.temp) + " degrees, " + card.fc.current.text : "") : ""
    Accessible.onPressAction: if (card.edit < 0.01) card.clicked()
    property var loc
    property var fc: null
    property bool imperial: false
    property real nowLocal: 0
    property real edit: 0                     // 0 = card, 1 = edit row
    signal clicked()
    signal longPressed(real x, real y)

    // Local tokens (spec 6.9, est.).
    readonly property real fullHeight: 116
    readonly property real editHeight: 64
    readonly property real pad: 16

    readonly property real daylight: fc ? Fmt.daylight(fc, nowLocal) : 1
    readonly property string kind: fc ? fc.current.kind : "cloudy"
    readonly property var pal: Sky.colors(kind, daylight, KitTheme.dark ? 0.8 : 1)
    readonly property bool clear: kind === "clear"
    readonly property real details: 1 - KitMotion.clamp(edit * 1.6, 0, 1)   // fades before the row is short
    implicitHeight: fullHeight + (editHeight - fullHeight) * edit
    height: implicitHeight

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: KitTheme.radius.large
        clip: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: card.pal.top }
            GradientStop { position: 1.0; color: card.pal.bottom }
        }
        opacity: area.pressed ? 0.82 : 1
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy } }

        // Static hint of the sky (no particles in the list): a sun or moon when clear, a cloud otherwise.
        Rectangle {
            objectName: "cardSun"
            visible: card.clear
            x: parent.width * 0.36
            y: -height * 0.4
            width: 92
            height: 92
            radius: width / 2
            // Opaque blends: the software renderer has no group opacity, overlaps would show.
            readonly property color glow: Sky.ink
            color: Qt.tint(card.pal.top, Qt.rgba(glow.r, glow.g, glow.b, card.daylight > 0.5 ? 0.3 : 0.2))
            opacity: card.details
        }
        CloudShape {
            objectName: "cardCloud"
            visible: !card.clear
            x: parent.width * 0.42
            y: parent.height * 0.42
            width: 150
            color: Qt.tint(card.pal.bottom, Qt.rgba(1, 1, 1, 0.16))
            opacity: card.details
        }
    }
    KitText {
        objectName: "cardName"
        x: card.pad
        y: 12 - 2 * card.edit
        width: parent.width - 2 * card.pad - (130 * card.details)
        text: card.loc ? card.loc.name : ""
        font.family: KitTheme.displayFontFamily
        font.pixelSize: KitTheme.title2.pixelSize
        font.weight: Font.Bold
        color: Sky.ink
        style: Text.Raised
        styleColor: Sky.textShadow
    }
    KitText {
        objectName: "cardTime"
        x: card.pad
        y: 42 - 6 * card.edit
        width: parent.width - 2 * card.pad - 130
        text: card.fc ? Fmt.hhmm(card.nowLocal) : ""
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        font.weight: Font.Medium
        color: Sky.inkSecondary
    }
    KitText {
        objectName: "cardCondition"
        x: card.pad
        y: parent.height - height - 12
        width: parent.width - 2 * card.pad - 130
        opacity: card.details
        visible: opacity > 0.01
        text: card.fc ? card.fc.current.text : "Loading..."
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
        style: Text.Raised
        styleColor: Sky.textShadow
    }
    KitText {
        objectName: "cardTemp"
        x: parent.width - width - card.pad
        y: 4
        width: 120
        opacity: card.details
        visible: opacity > 0.01
        horizontalAlignment: Text.AlignRight
        text: card.fc ? Fmt.temp(card.fc.current.temp, card.imperial) : "--"
        font.family: KitTheme.displayFontFamily
        font.pixelSize: 52
        font.weight: Font.Light
        color: Sky.ink
        style: Text.Raised
        styleColor: Sky.textShadow
    }
    KitText {
        objectName: "cardHighLow"
        x: parent.width - width - card.pad
        y: parent.height - height - 12
        width: 130
        opacity: card.details
        visible: opacity > 0.01
        horizontalAlignment: Text.AlignRight
        text: card.fc && card.fc.daily.length > 0 ? "H:" + Fmt.temp(card.fc.daily[0].max, card.imperial) + "  L:" + Fmt.temp(card.fc.daily[0].min, card.imperial) : ""
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
        style: Text.Raised
        styleColor: Sky.textShadow
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: card.edit < 0.01
        onClicked: card.clicked()
        onDoubleClicked: card.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); card.longPressed(m.x, m.y) }
    }
}
