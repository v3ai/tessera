// PipelineViewfinder - the app's own GStreamer pipeline (PipelineCamera): libcamerasrc or pipewiresrc
// into a VideoOutput, for devices where Qt Multimedia only offers raw camera-subsystem nodes.
// `source: "test"` (TESSERA_CAMERA_PIPELINE=test) runs it on videotestsrc for tests and screenshots.
// Same interface as MockViewfinder and RealViewfinder. No hardware zoom, flash or focus control:
// stills use digital zoom, like the Qt Multimedia path without hardware zoom.
import QtQuick
import QtMultimedia
import Tessera.Kit
import TesseraApp.Camera

Item {
    id: root

    clip: true
    property var ctl                       // the CameraScreen (front, zoom, mode, running, sources)
    readonly property CameraSources sources: ctl ? ctl.sources : noSources
    // "libcamera", "pipewire" or "test"; CameraScreen sets it when it loads this file.
    property string source: ""
    readonly property bool front: ctl ? ctl.front : false
    readonly property real zoom: ctl ? ctl.zoom : 1
    readonly property bool videoMode: ctl ? ctl.mode === "video" : false
    readonly property bool available: camera.available && camera.errorString === ""
    readonly property bool canFlip: available && sources.pipelineDeviceCount > 1
    readonly property bool flashSupported: false
    readonly property bool focusSupported: false
    readonly property real minZoom: 1
    readonly property real hwMaxZoom: 1
    readonly property real maxZoom: videoMode ? 1 : 4
    readonly property real digitalZoom: zoom
    readonly property bool recording: camera.recording
    readonly property bool streaming: camera.streaming
    readonly property string videoExtension: camera.videoExtension
    readonly property int photoRotation: source === "test" ? 0 : sources.rotationFor(front)
    readonly property PipelineCamera camera: pipeline

    signal photoSaved(string path)
    signal photoFailed(string path, string message)
    signal recordingSaved(string path)
    signal failed(string message)
    signal notice(string message)
    signal backendFailed(string message)

    function capturePhoto(path) {
        if (!available || !camera.streaming) {
            photoFailed(path, "The camera is not ready")
            return
        }
        camera.capturePhoto(path)
    }
    function startRecording(path) {
        if (!available || !ctl) {
            failed("The camera is not ready")
            return
        }
        camera.startRecording(path)
    }
    function stopRecording() { camera.stopRecording() }
    function focusAt(x, y) { }
    // Exposure bias and lock: recorded only (libcamerasrc controls are not wired up yet).
    property real exposureBias: 0
    property bool locked: false
    function setExposureBias(ev) { exposureBias = ev }
    function setLocked(on) { locked = on }

    CameraSources { id: noSources }

    PipelineCamera {
        id: pipeline
        objectName: "pipelineCamera"
        source: root.source
        device: root.source === "test" ? "" : root.sources.pipelineDevice(root.front)
        active: root.ctl ? root.ctl.running : false
        videoSink: output.videoSink
        onPhotoSaved: (path) => root.photoSaved(path)
        onPhotoFailed: (path, message) => root.photoFailed(path, message)
        onRecordingSaved: (path) => root.recordingSaved(path)
        onFailed: (message) => root.failed(message)
        onNotice: (message) => root.notice(message)
    }

    VideoOutput {
        id: output
        objectName: "pipelineOutput"
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        orientation: root.photoRotation
        scale: root.digitalZoom
        // The front camera previews mirrored, like a mirror.
        transform: Scale {
            origin.x: output.width / 2
            xScale: root.front ? -1 : 1
        }
    }
}
