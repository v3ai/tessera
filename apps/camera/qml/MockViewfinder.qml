// MockViewfinder - animated test pattern standing in for the camera (TESSERA_MOCK=1, screenshots, tests).
// Same interface as RealViewfinder; see CameraScreen for how it is driven.
import QtQuick
import Tessera.Kit

Item {
    id: root

    property var ctl                       // the CameraScreen (front, zoom, flash, running)
    readonly property bool front: ctl ? ctl.front : false
    readonly property real zoom: ctl ? ctl.zoom : 1
    readonly property bool available: true
    readonly property bool canFlip: true
    readonly property bool flashSupported: true
    readonly property bool focusSupported: true
    readonly property real minZoom: 1
    readonly property real maxZoom: 8
    property bool recording: false

    signal photoSaved(string path)
    signal recordingSaved(string path)
    signal failed(string message)

    function capturePhoto(path) {
        pattern.grabToImage(function (result) {
            if (result && result.saveToFile(path))
                root.photoSaved(path)
            else
                root.failed("Could not save the photo")
        })
    }
    function startRecording(path) {
        _recPath = path
        recording = true
    }
    function stopRecording() {
        if (!recording)
            return
        recording = false
        root.recordingSaved(_recPath)
    }
    function focusAt(x, y) { }

    property string _recPath

    clip: true

    Item {
        id: pattern
        anchors.fill: parent
        scale: root.zoom
        transformOrigin: Item.Center

        property real phase: 0
        NumberAnimation on phase {
            from: 0
            to: 1
            duration: 6000
            loops: Animation.Infinite
            running: root.ctl ? root.ctl.running : true
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.front ? "#3A2F55" : "#1E3A5F" }
                GradientStop { position: 0.55; color: root.front ? "#6B3F6E" : "#2F6F6A" }
                GradientStop { position: 1.0; color: root.front ? "#B5655A" : "#C9A24B" }
            }
        }

        // Colour bars across the top third.
        Row {
            id: bars
            width: parent.width
            height: parent.height * 0.30
            readonly property var cols: ["#C8C8C8", "#C8C800", "#00C8C8", "#00C800", "#C800C8", "#C80000", "#0000C8"]
            Repeater {
                model: bars.cols
                Rectangle {
                    required property string modelData
                    width: bars.width / bars.cols.length
                    height: bars.height
                    color: modelData
                    opacity: 0.85
                }
            }
        }

        // Thirds guides baked into the pattern so zoom is visible.
        Repeater {
            model: 9
            Rectangle {
                required property int index
                width: 1
                height: parent.height
                x: parent.width * (index + 1) / 10
                color: Qt.rgba(1, 1, 1, 0.12)
            }
        }

        // A bouncing ball and a turning square: motion for the eye and for video.
        Rectangle {
            id: ball
            width: Math.min(parent.width, parent.height) * 0.22
            height: width
            radius: width / 2
            color: "#FFF3C4"
            x: (pattern.width - width) * (0.5 + 0.5 * Math.sin(pattern.phase * 2 * Math.PI))
            y: pattern.height * 0.40 + (pattern.height * 0.30) * Math.abs(Math.sin(pattern.phase * 4 * Math.PI))
            Rectangle {
                anchors.fill: parent
                anchors.margins: parent.width * 0.18
                radius: width / 2
                color: Qt.rgba(1, 0.6, 0.2, 0.55)
            }
        }
        Rectangle {
            width: Math.min(parent.width, parent.height) * 0.30
            height: width
            anchors.horizontalCenter: parent.horizontalCenter
            y: pattern.height * 0.60
            color: "transparent"
            border.width: 3
            border.color: Qt.rgba(1, 1, 1, 0.8)
            rotation: pattern.phase * 360
        }

        // Sweeping scan line.
        Rectangle {
            width: parent.width
            height: 2
            y: pattern.height * pattern.phase
            color: Qt.rgba(1, 1, 1, 0.35)
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: pattern.height * 0.33
            text: root.front ? "TEST PATTERN  FRONT" : "TEST PATTERN  BACK"
            font.family: KitTheme.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            font.letterSpacing: 1.5
            color: "white"
            opacity: 0.9
        }
    }
}
