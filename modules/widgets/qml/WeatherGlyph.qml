// WeatherGlyph — weather condition icon drawn from rounded shapes (original art).
//   condition: clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, thunder
import QtQuick
import Tessera.Core

Item {
    id: root
    property string condition: "clear"
    property bool isDay: true
    property real size: 32
    implicitWidth: size
    implicitHeight: size

    readonly property bool hasCloud: condition !== "clear" && condition !== "fog"
    readonly property bool hasSun: (condition === "clear" || condition === "partlyCloudy") && isDay
    readonly property bool hasMoon: (condition === "clear" || condition === "partlyCloudy") && !isDay
    readonly property bool dark: condition === "rain" || condition === "thunder" || condition === "drizzle"
    readonly property color cloudColor: dark ? (ShellState.darkMode ? "#8E9AB4" : "#9AA6BE")
                                             : (ShellState.darkMode ? "#D5DBE8" : "#FFFFFF")
    readonly property color cloudEdge: dark ? "#6F7B96" : (ShellState.darkMode ? "#B9C2D6" : "#D2DAEA")
    // the sun/moon/cloud group shifts when both are shown
    readonly property bool both: condition === "partlyCloudy"

    // ---- sun --------------------------------------------------------------------
    Item {
        visible: root.hasSun
        width: root.size * (root.both ? 0.62 : 0.8)
        height: width
        x: root.both ? root.size * 0.04 : (root.size - width) / 2
        y: root.both ? root.size * 0.02 : (root.size - height) / 2
        Repeater {
            model: 8
            Item {
                required property int index
                anchors.centerIn: parent
                rotation: index * 45
                Rectangle {
                    x: -width / 2
                    y: -parent.parent.width / 2
                    width: Math.max(1.5, root.size * 0.05)
                    height: root.size * 0.1
                    radius: width / 2
                    color: Theme.yellow
                }
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.62
            height: width
            radius: width / 2
            gradient: Gradient {
                GradientStop { position: 0; color: "#FFE066" }
                GradientStop { position: 1; color: Theme.orange }
            }
        }
    }
    // ---- moon (crescent from two discs) --------------------------------------------
    Item {
        visible: root.hasMoon
        width: root.size * (root.both ? 0.5 : 0.62)
        height: width
        x: root.both ? root.size * 0.06 : (root.size - width) / 2
        y: root.both ? root.size * 0.04 : (root.size - height) / 2
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "#E9ECF6"
        }
        Rectangle {
            x: parent.width * 0.52; y: parent.height * 0.1
            width: parent.width * 0.5; height: width; radius: width / 2
            color: "#DDE1EF"
            visible: false
        }
        Rectangle { x: parent.width * 0.22; y: parent.height * 0.55; width: parent.width * 0.18; height: width; radius: width / 2; color: "#C9CEE0" }
        Rectangle { x: parent.width * 0.5; y: parent.height * 0.25; width: parent.width * 0.12; height: width; radius: width / 2; color: "#C9CEE0" }
        Rectangle { x: parent.width * 0.58; y: parent.height * 0.6; width: parent.width * 0.22; height: width; radius: width / 2; color: "#D3D8E8" }
    }

    // ---- cloud ----------------------------------------------------------------------
    Item {
        id: cloud
        visible: root.hasCloud
        readonly property real s: root.both ? 0.74 : 0.9
        width: root.size * s
        height: width * 0.7
        x: root.both ? root.size - width - root.size * 0.02 : (root.size - width) / 2
        y: root.both ? root.size * 0.3 : root.size * (condition === "cloudy" ? 0.15 : 0.05)
        readonly property string condition: root.condition
        Rectangle { // base
            x: 0; y: parent.height * 0.4; width: parent.width; height: parent.height * 0.6
            radius: height / 2
            color: root.cloudColor
            border.width: 0.5; border.color: root.cloudEdge
        }
        Rectangle { // left bump
            x: parent.width * 0.14; y: parent.height * 0.18; width: parent.height * 0.55; height: width; radius: width / 2
            color: root.cloudColor
        }
        Rectangle { // big bump
            x: parent.width * 0.34; y: 0; width: parent.height * 0.78; height: width; radius: width / 2
            color: root.cloudColor
        }
        Rectangle { // cover the seam border between base and bumps
            x: parent.width * 0.2; y: parent.height * 0.42; width: parent.width * 0.6; height: parent.height * 0.18
            color: root.cloudColor
        }
    }

    // ---- precipitation --------------------------------------------------------------
    Repeater {
        model: (root.condition === "rain" || root.condition === "drizzle") ? 3 : 0
        Rectangle {
            required property int index
            x: root.size * (0.28 + index * 0.17)
            y: root.size * (0.66 + (index % 2) * 0.06)
            width: Math.max(2, root.size * 0.055)
            height: root.size * (root.condition === "drizzle" ? 0.12 : 0.2)
            radius: width / 2
            rotation: 18
            color: Theme.blue
        }
    }
    Repeater {
        model: root.condition === "snow" ? 3 : 0
        Rectangle {
            required property int index
            x: root.size * (0.26 + index * 0.2)
            y: root.size * (0.68 + (index % 2) * 0.08)
            width: root.size * 0.11; height: width; radius: width / 2
            color: ShellState.darkMode ? "#FFFFFF" : "#8FB8F0"
        }
    }
    BoltGlyph {
        visible: root.condition === "thunder"
        size: root.size * 0.42
        color: Theme.yellow
        x: root.size * 0.42
        y: root.size * 0.56
    }
    // fog: stacked bars
    Repeater {
        model: root.condition === "fog" ? 4 : 0
        Rectangle {
            required property int index
            x: root.size * (index % 2 === 0 ? 0.12 : 0.24)
            y: root.size * (0.2 + index * 0.17)
            width: root.size * (index % 2 === 0 ? 0.7 : 0.62)
            height: Math.max(2, root.size * 0.07)
            radius: height / 2
            color: Theme.secondaryLabel
        }
    }
}
