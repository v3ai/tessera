// ClockWidget — analog and/or digital clock.
//
//   face: "auto" (small: analog, medium/large: digital + analog), "analog", "digital"
//   city / utcOffsetMinutes: optional world-clock label and offset (NaN = local)
import QtQuick
import Tessera.Core

WidgetFrame {
    id: root
    size: "small"
    property string face: "auto"
    property string city: ""
    property real utcOffsetMinutes: NaN

    readonly property string effectiveFace: face !== "auto" ? face : (isSmall ? "analog" : "both")
    readonly property bool showAnalog: effectiveFace !== "digital"
    readonly property bool showDigital: effectiveFace !== "analog"
    readonly property date localNow: isNaN(utcOffsetMinutes)
        ? Clock.now : new Date(Clock.now.getTime() + (utcOffsetMinutes + Clock.now.getTimezoneOffset()) * 60000)
    readonly property string timeText: isNaN(utcOffsetMinutes)
        ? Clock.time : Qt.formatTime(localNow, Clock.use24h ? "H:mm" : "h:mm")

    AnalogClock {
        id: analog
        objectName: "widgetAnalog"
        visible: root.showAnalog
        utcOffsetMinutes: root.utcOffsetMinutes
        showSeconds: true
        // small: fills the tile; medium: right half; large: top, leaving room for the digits
        width: root.isLarge ? Math.min(root.innerWidth, root.innerHeight - 84)
             : root.showDigital ? root.innerHeight : Math.min(root.innerWidth, root.innerHeight)
        height: width
        x: root.isMedium && root.showDigital ? root.innerWidth - width : (root.innerWidth - width) / 2
        y: root.isLarge ? 0 : (root.innerHeight - height) / 2
    }

    Column {
        id: digits
        visible: root.showDigital
        spacing: 0
        // medium: left column, vertically centred; large: centred below the face; small digital: centred
        x: root.isLarge ? 0 : 0
        y: root.isLarge ? root.innerHeight - height : (root.innerHeight - height) / 2
        width: root.isLarge ? root.innerWidth : root.innerWidth - (root.showAnalog && root.isMedium ? analog.width + Theme.spacing.s : 0)

        ShellText {
            objectName: "widgetCity"
            width: parent.width
            visible: root.city.length > 0
            text: root.city
            font: WidgetStyle.font(13, Font.DemiBold, 0)
            color: Theme.orange
            horizontalAlignment: root.isLarge ? Text.AlignHCenter : Text.AlignLeft
        }
        ShellText {
            objectName: "widgetTime"
            width: parent.width
            text: root.timeText
            font: WidgetStyle.font(root.isSmall ? 40 : root.isMedium ? 52 : 46, Font.Light, -1)
            color: Theme.label
            horizontalAlignment: root.isLarge ? Text.AlignHCenter : Text.AlignLeft
        }
        ShellText {
            objectName: "widgetDate"
            width: parent.width
            text: Qt.formatDate(root.localNow, "dddd d MMMM")
            font: Theme.subheadline
            color: Theme.secondaryLabel
            horizontalAlignment: root.isLarge ? Text.AlignHCenter : Text.AlignLeft
        }
    }

    // The analog face sits left of nothing when the digits are hidden; keep a date caption for small analog.
    ShellText {
        objectName: "widgetCityAnalog"
        visible: root.showAnalog && !root.showDigital && root.city.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        text: root.city
        font: Theme.caption1
        color: Theme.secondaryLabel
    }
}
