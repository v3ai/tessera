// LocationCard - one place in the list: its sky colours, name, local time, condition and temperature.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

Item {
    id: card
    property var loc
    property var fc: null
    property bool imperial: false
    property real nowLocal: 0
    signal clicked()
    signal longPressed(real x, real y)

    readonly property real daylight: fc ? Fmt.daylight(fc, nowLocal) : 1
    readonly property string kind: fc ? fc.current.kind : "cloudy"
    readonly property var pal: Sky.colors(kind, daylight, KitTheme.dark ? 0.8 : 1)
    implicitHeight: 96
    height: implicitHeight

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: KitTheme.radius.large
        gradient: Gradient {
            GradientStop { position: 0.0; color: card.pal.top }
            GradientStop { position: 1.0; color: card.pal.bottom }
        }
        opacity: area.pressed ? 0.82 : 1
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy } }
    }
    KitText {
        objectName: "cardName"
        x: 16
        y: 12
        width: parent.width - 130
        text: card.loc ? card.loc.name : ""
        font.family: KitTheme.displayFontFamily
        font.pixelSize: KitTheme.title2.pixelSize
        font.weight: Font.DemiBold
        color: Sky.ink
    }
    KitText {
        x: 16
        y: 40
        width: parent.width - 130
        text: card.fc ? Fmt.hhmm(card.nowLocal) : ""
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        color: Sky.inkSecondary
    }
    KitText {
        x: 16
        y: parent.height - height - 12
        width: parent.width - 130
        text: card.fc ? card.fc.current.text : "Loading..."
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
    }
    KitText {
        objectName: "cardTemp"
        x: parent.width - width - 16
        y: 6
        width: 110
        horizontalAlignment: Text.AlignRight
        text: card.fc ? Fmt.temp(card.fc.current.temp, card.imperial) : "--"
        font.family: KitTheme.displayFontFamily
        font.pixelSize: 50
        font.weight: Font.Light
        color: Sky.ink
    }
    KitText {
        x: parent.width - width - 16
        y: parent.height - height - 12
        width: 110
        horizontalAlignment: Text.AlignRight
        text: card.fc && card.fc.daily.length > 0 ? "H:" + Fmt.temp(card.fc.daily[0].max, card.imperial) + "  L:" + Fmt.temp(card.fc.daily[0].min, card.imperial) : ""
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.subheadline.pixelSize
        font.weight: Font.Medium
        color: Sky.ink
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: card.clicked()
        onDoubleClicked: card.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); card.longPressed(m.x, m.y) }
    }
}
