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
    readonly property string errorText: ""
    readonly property string errorDetail: ""
    readonly property bool starting: false
    function retry() { }
    function release() { }
    readonly property real minZoom: 1
    readonly property real maxZoom: videoMode ? hwMaxZoom : (hwMaxZoom >= 2 ? hwMaxZoom : (digitalCapable ? 4 : hwMaxZoom))
    readonly property real digitalZoom: digitalCapable ? zoom / Math.min(zoom, hwMaxZoom) : 1
    readonly property bool focusSupported: true
    readonly property bool videoMode: ctl ? ctl.mode === "video" : false
    property bool recording: false
    // The pattern only moves while the app is in front (like the real sensor, which is released).
    readonly property bool streaming: ctl ? ctl.running : false
    readonly property string videoExtension: "mp4"
    readonly property int photoRotation: 0

    // Degraded-device knobs for tests: no flash, one camera, no hardware zoom, failing captures.
    property bool flashSupported: true
    property bool canFlip: true
    property real hwMaxZoom: 8
    property bool digitalCapable: false      // emulate a backend without zoom: preview scaled, stills cropped
    property bool failCapture: false
    property bool failRecording: false       // the recording fails when it is stopped (or at start, see failStart)
    property bool failStart: false

    signal photoSaved(string path)
    signal photoFailed(string path, string message)
    signal recordingSaved(string path)
    signal failed(string message)
    signal notice(string message)
    signal backendFailed(string message)

    function capturePhoto(path) {
        if (failCapture) {
            photoFailed(path, "The camera is not ready")
            return
        }
        pattern.grabToImage(function (result) {
            if (result && result.saveToFile(path))
                root.photoSaved(path)
            else
                root.photoFailed(path, "Could not save the photo")
        }, Qt.size(480, 640))          // a fixed 3:4 "sensor" image, whatever the frame shape
    }
    function startRecording(path) {
        if (failStart) {
            failed("Could not start the recording")
            return
        }
        _recPath = path
        recording = true
    }
    function stopRecording() {
        if (!recording)
            return
        recording = false
        if (failRecording)
            root.failed("The video could not be saved")
        else
            root.recordingSaved(_recPath)
    }
    function focusAt(x, y) { }
    // Exposure bias (EV) and the focus / exposure lock: recorded for tests.
    property real exposureBias: 0
    property bool locked: false
    function setExposureBias(ev) { exposureBias = ev }
    function setLocked(on) { locked = on }

    property string _recPath

    clip: true

    Item {
        id: pattern
        anchors.fill: parent
        scale: root.digitalCapable ? root.digitalZoom : root.zoom
        transformOrigin: Item.Center

        property real phase: 0
        NumberAnimation on phase {
            from: 0
            to: 1
            duration: 6000
            loops: Animation.Infinite
            running: root.streaming || !root.ctl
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
            font.pixelSize: KitTheme.footnote.pixelSize
            font.weight: Font.DemiBold
            font.letterSpacing: 1.5
            color: "white"
            opacity: 0.9
        }
    }
}
