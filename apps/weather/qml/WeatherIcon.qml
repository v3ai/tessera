// WeatherIcon - original colour glyphs for the condition kinds (sun, moon, clouds, rain, snow, bolt).
//   WeatherIcon { kind: "rain"; isDay: true; size: 28 }
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Item {
    id: root
    property string kind: "clear"
    property bool isDay: true
    property real size: 28
    readonly property real u: size / 24
    implicitWidth: size
    implicitHeight: size

    readonly property color sunColor: "#FFC93C"
    readonly property color moonColor: "#F5EBC0"
    readonly property color cloudWhite: "#FFFFFF"
    readonly property color cloudGrey: "#C3CEDD"
    readonly property color cloudDark: "#8E9BB0"
    readonly property color drop: "#58B6FF"
    readonly property string raysPath: "M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4"
    readonly property bool hasSun: kind === "clear" || kind === "partly"
    readonly property bool lowCloud: kind === "clear" ? false : (kind === "partly" || kind === "cloudy")

    // sun / moon
    Item {
        visible: root.hasSun && root.isDay
        x: root.kind === "clear" ? 0 : -root.u * 1
        y: root.kind === "clear" ? 0 : -root.u * 1
        width: root.kind === "clear" ? root.size : root.size * 0.68
        height: width
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.42
            height: width
            radius: width / 2
            color: root.sunColor
        }
        Glyph { anchors.fill: parent; size: parent.width; path: root.raysPath; color: root.sunColor; strokeWidth: 2.2 }
    }
    Glyph {
        visible: root.hasSun && !root.isDay
        x: root.kind === "clear" ? 0 : -root.u * 1
        y: root.kind === "clear" ? 0 : -root.u * 1
        size: root.kind === "clear" ? root.size : root.size * 0.7
        path: Glyphs.moon
        filled: true
        color: root.moonColor
        strokeWidth: 1
    }

    // clouds
    CloudShape {   // back cloud of the overcast icon
        visible: root.kind === "cloudy"
        x: root.u * 0.5
        y: root.u * 3
        width: root.u * 15
        color: root.cloudDark
    }
    CloudShape {
        visible: root.kind === "partly"
        x: root.u * 6
        y: root.u * 9.5
        width: root.u * 17
        color: root.cloudWhite
        bottomColor: root.cloudGrey
    }
    CloudShape {
        visible: root.kind === "cloudy"
        x: root.u * 4.5
        y: root.u * 8.5
        width: root.u * 18
        color: root.cloudWhite
        bottomColor: root.cloudGrey
    }
    CloudShape {   // precipitation / fog / storm clouds sit high, the weather under them
        visible: root.kind !== "clear" && root.kind !== "partly" && root.kind !== "cloudy"
        x: root.u * 2
        y: root.u * 2.5
        width: root.u * 20
        color: root.kind === "thunder" || root.kind === "heavyrain" ? root.cloudGrey : root.cloudWhite
        bottomColor: root.kind === "thunder" || root.kind === "heavyrain" ? root.cloudDark : root.cloudGrey
    }

    // precipitation
    Glyph {
        visible: root.kind === "drizzle"
        anchors.fill: parent
        size: root.size
        path: "M8 16.5l-.6 1.6M12 17.5l-.6 1.6M16 16.5l-.6 1.6"
        color: root.drop
        strokeWidth: 1.8
    }
    Glyph {
        visible: root.kind === "rain" || root.kind === "heavyrain" || root.kind === "sleet"
        anchors.fill: parent
        size: root.size
        path: root.kind === "heavyrain" ? "M7 15.5l-1.4 4M11.5 15.5l-1.4 4M16 15.5l-1.4 4M9.2 19.5l-.8 2.2M13.8 19.5l-.8 2.2"
                                        : "M8 15.5l-1.6 4.2M12.5 15.5l-1.6 4.2M17 15.5l-1.6 4.2"
        color: root.drop
        strokeWidth: 2
    }
    Glyph {
        visible: root.kind === "sleet" || root.kind === "snow"
        anchors.fill: parent
        size: root.size
        path: root.kind === "snow" ? "M7.5 17.5h.01M12 19.5h.01M16.5 17.5h.01M9.5 21.5h.01M14.5 21.5h.01"
                                   : "M10 18.5h.01M14.5 21h.01"
        color: root.cloudWhite
        strokeWidth: 3
    }
    Glyph {
        visible: root.kind === "fog"
        anchors.fill: parent
        size: root.size
        path: "M4 16.5h13M7 20h13M4 23h9"
        color: root.cloudGrey
        strokeWidth: 1.8
    }
    Glyph {
        visible: root.kind === "thunder"
        anchors.fill: parent
        size: root.size
        path: "M13.5 13l-3.5 5.2h3l-1.4 4.3 4.4-6h-3z"
        color: "#FFD23F"
        filled: true
        strokeWidth: 1
    }
}
