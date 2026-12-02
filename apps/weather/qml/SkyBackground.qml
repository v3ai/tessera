// SkyBackground - the full-bleed animated sky for one place: a gradient that follows condition and
// time of day (with a warm horizon glow at dawn and dusk), sun or moon, stars, drifting clouds, rain,
// snow, fog and lightning. All drawn with plain items; every moving part is driven by one of
// three looping clocks so a frame costs a handful of binding updates.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky

Item {
    id: sky
    property string kind: "clear"
    property real daylight: 1             // 0 night .. 1 day
    property bool running: true           // false: frozen (off screen, app in background)
    // false: paused where it is (the page is scrolled out of the pager); unlike `running` it does
    // not restart the clocks, so a neighbour sliding back in continues smoothly.
    property bool onScreen: true
    readonly property bool animated: running && !KitMotion.reduced
    readonly property var pal: Sky.colors(kind, daylight, KitTheme.dark ? 0.8 : 1.0)
    readonly property bool precipitation: kind === "rain" || kind === "heavyrain" || kind === "drizzle" || kind === "sleet" || kind === "thunder"
    readonly property real starVisibility: kind === "clear" ? 1 : (kind === "partly" ? 0.75 : (kind === "cloudy" ? 0.15 : 0))
    readonly property real sunVisibility: kind === "clear" ? 1 : (kind === "partly" ? 0.9 : (kind === "cloudy" || kind === "snow" ? 0.12 : 0))
    readonly property real darkness: Sky.cloudDarkness(kind)
    // 0..1 clocks (frozen at fixed phases when not animated)
    property real fast: 0.25              // 7 s loop: rain
    property real slow: 0.0               // 26 s loop: snow
    property real glacial: 0.3            // 300 s loop: clouds, fog, stars
    clip: true

    NumberAnimation on fast { from: 0; to: 1; duration: 7000; loops: Animation.Infinite; running: sky.animated && (sky.precipitation); paused: running && !sky.onScreen }
    NumberAnimation on slow { from: 0; to: 1; duration: 26000; loops: Animation.Infinite; running: sky.animated && sky.kind === "snow"; paused: running && !sky.onScreen }
    // The glacial clock moves clouds a few points per second and twinkles stars over 15 s: it
    // steps at 20 Hz instead of every frame, so a clear or cloudy sky (and the blurred toolbar
    // over it) redraws 20 times a second instead of continuously. Like the animation it
    // replaces, it starts again from 0 whenever the sky starts animating.
    Timer {
        id: glacialClock
        property real last: 0
        interval: 50
        repeat: true
        // Nothing reads it on a clear day sky (no clouds, fog or stars): no ticks then.
        running: sky.animated && sky.onScreen && (Sky.cloudCount(sky.kind) > 0 || sky.kind === "fog"
                                                 || sky.starVisibility * (1 - sky.daylight) > 0.02)
        onRunningChanged: if (running) last = Date.now()
        onTriggered: {
            const now = Date.now()
            sky.glacial = (sky.glacial + (now - last) / 300000) % 1
            last = now
        }
    }
    onAnimatedChanged: if (animated) glacial = 0
    Component.onCompleted: if (animated) glacial = 0

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: sky.pal.top }
            GradientStop { position: 0.55; color: sky.pal.mid }
            GradientStop { position: 1.0; color: sky.pal.bottom }
        }
    }

    // ---------------------------------------------------------------- stars
    Repeater {
        model: sky.starVisibility * (1 - sky.daylight) > 0.02 ? 44 : 0
        delegate: Rectangle {
            required property int index
            readonly property real r: Sky.rnd(index, 1)
            x: Sky.rnd(index, 2) * sky.width
            y: Math.pow(Sky.rnd(index, 3), 1.4) * sky.height * 0.55
            width: 1 + r * 1.6
            height: width
            radius: width / 2
            color: "white"
            opacity: sky.starVisibility * (1 - sky.daylight) * (0.45 + 0.55 * Math.sin((sky.glacial * (20 + index % 7) + r) * 2 * Math.PI) * Math.sin((sky.glacial * (20 + index % 7) + r) * 2 * Math.PI))
        }
    }

    // ---------------------------------------------------------------- sun and moon
    Item {
        id: sun
        objectName: "sun"
        readonly property real vis: sky.sunVisibility * sky.daylight
        x: sky.width * 0.84
        y: KitTheme.safeTop + 52 + sky.height * 0.22 * (1 - sky.daylight)
        visible: vis > 0.01
        opacity: vis
        Repeater {
            model: [300, 250, 205, 165, 130, 100]
            delegate: Rectangle {
                required property int index
                required property int modelData
                anchors.centerIn: parent
                width: modelData
                height: width
                radius: width / 2
                color: Qt.rgba(1, 0.9, 0.6, 0.035 + index * 0.012)
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 74
            height: width
            radius: width / 2
            gradient: Gradient {
                GradientStop { position: 0; color: "#FFF6C8" }
                GradientStop { position: 1; color: "#FFD76A" }
            }
        }
    }
    Item {
        id: moon
        objectName: "moon"
        readonly property real vis: sky.sunVisibility * (1 - sky.daylight)
        x: sky.width * 0.17
        y: KitTheme.safeTop + 62
        visible: vis > 0.01
        opacity: vis
        Rectangle {
            anchors.centerIn: parent
            width: 190
            height: width
            radius: width / 2
            color: Qt.rgba(0.8, 0.86, 1, 0.07)
        }
        Rectangle {
            anchors.centerIn: parent
            width: 112
            height: width
            radius: width / 2
            color: Qt.rgba(0.85, 0.9, 1, 0.12)
        }
        Rectangle {
            id: moonDisc
            anchors.centerIn: parent
            width: 54
            height: width
            radius: width / 2
            color: "#F2EFE2"
            Rectangle { x: 10; y: 12; width: 12; height: 12; radius: 6; color: "#E0DCCB" }
            Rectangle { x: 28; y: 26; width: 18; height: 18; radius: 9; color: "#E5E1D1" }
            Rectangle { x: 22; y: 7; width: 7; height: 7; radius: 3.5; color: "#E3DFCE" }
        }
    }

    // ---------------------------------------------------------------- clouds
    Repeater {
        model: Sky.cloudCount(sky.kind)
        delegate: CloudShape {
            id: cloud
            required property int index
            readonly property real w: 130 + Sky.rnd(index, 4) * 130
            readonly property int loops: 1 + index % 2
            readonly property real phase: (sky.glacial * loops + Sky.rnd(index, 5)) % 1
            width: w
            x: phase * (sky.width + w) - w
            y: sky.height * (0.03 + 0.3 * Sky.rnd(index, 6)) + (sky.kind === "fog" ? sky.height * 0.25 : 0)
            readonly property real tone: sky.darkness
            readonly property real night: 1 - sky.daylight
            color: Sky.mix(Sky.mix("#FFFFFF", "#8794A8", tone), "#3A4660", night * 0.85)
            bottomColor: Sky.mix(Sky.mix("#E6EEF8", "#5E6C82", tone), "#222B40", night * 0.85)
            opacity: (sky.kind === "partly" ? 0.6 : 0.5) * (0.7 + 0.3 * Sky.rnd(index, 7))
        }
    }

    // ---------------------------------------------------------------- fog
    Repeater {
        model: sky.kind === "fog" ? 5 : 0
        delegate: Rectangle {
            required property int index
            readonly property real phase: (sky.glacial * (index % 2 + 1) + Sky.rnd(index, 8)) % 1
            width: sky.width * 1.6
            height: 150
            x: phase * sky.width * 0.8 - sky.width * 0.6
            y: sky.height * (0.12 + index * 0.17)
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.20) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    // ---------------------------------------------------------------- rain
    Repeater {
        model: !sky.precipitation ? 0 : (sky.kind === "drizzle" ? 26 : (sky.kind === "heavyrain" || sky.kind === "thunder" ? 90 : 56))
        delegate: Rectangle {
            required property int index
            readonly property real len: sky.kind === "drizzle" ? 9 + index % 5 : 16 + (index * 7) % 14
            readonly property int cycles: sky.kind === "drizzle" ? 3 + index % 2 : 6 + index % 4
            readonly property real phase: (sky.fast * cycles + Sky.rnd(index, 9)) % 1
            width: 1.5
            height: len
            x: Sky.rnd(index, 10) * (sky.width + 160) - phase * (sky.height + 80) * 0.158
            y: phase * (sky.height + 80) - 50
            rotation: 9
            radius: 1
            color: Qt.rgba(1, 1, 1, sky.kind === "drizzle" ? 0.28 : 0.38)
            visible: sky.daylight >= 0
        }
    }

    // ---------------------------------------------------------------- snow
    Repeater {
        model: sky.kind === "snow" || sky.kind === "sleet" ? 54 : 0
        delegate: Rectangle {
            required property int index
            readonly property real sz: 2 + Sky.rnd(index, 11) * 4
            readonly property int cycles: 3 + index % 4
            readonly property real phase: (sky.slow * cycles + Sky.rnd(index, 12)) % 1
            width: sz
            height: sz
            radius: sz / 2
            x: Sky.rnd(index, 13) * sky.width + Math.sin((sky.slow * (2 + index % 3) + Sky.rnd(index, 14)) * 2 * Math.PI) * 14
            y: phase * (sky.height + 30) - 15
            color: "white"
            opacity: 0.45 + 0.5 * Sky.rnd(index, 15)
        }
    }

    // ---------------------------------------------------------------- lightning
    Rectangle {
        id: flash
        objectName: "lightning"
        anchors.fill: parent
        color: "#E8EEFF"
        opacity: 0
        visible: sky.kind === "thunder"
        SequentialAnimation on opacity {
            running: sky.animated && sky.kind === "thunder"
            paused: running && !sky.onScreen
            loops: Animation.Infinite
            PauseAnimation { duration: 3600 }
            NumberAnimation { to: 0.5; duration: 40 }
            NumberAnimation { to: 0.05; duration: 70 }
            NumberAnimation { to: 0.35; duration: 50 }
            NumberAnimation { to: 0; duration: 420; easing.type: Easing.OutQuad }
            PauseAnimation { duration: 5200 }
            NumberAnimation { to: 0.4; duration: 50 }
            NumberAnimation { to: 0; duration: 500; easing.type: Easing.OutQuad }
        }
    }
}
