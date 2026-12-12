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
    // Usable until every attempt failed (attempts that fail on the way are retried in C++).
    readonly property bool available: camera.available && camera.state !== "failed"
    // Why there is no picture, for the error screen ("" while it works or still tries).
    readonly property string errorText: camera.state === "failed" ? camera.errorString : ""
    readonly property string errorDetail: camera.state === "failed" ? camera.errorDetail : ""
    readonly property bool starting: camera.state === "starting" || camera.state === "retrying"
    // Stops for good (before another backend takes the camera).
    property bool released: false
    readonly property bool canFlip: available && sources.pipelineDeviceCount > 1
    readonly property bool flashSupported: false
    readonly property bool focusSupported: false
    readonly property real minZoom: 1
    readonly property real hwMaxZoom: 1
    readonly property real maxZoom: videoMode ? 1 : 4
    readonly property real digitalZoom: zoom
    readonly property bool recording: camera.recording
    readonly property var videoSink: output.videoSink     // what CodeScanner reads
    readonly property bool streaming: camera.streaming
    readonly property string videoExtension: camera.videoExtension
    readonly property int photoRotation: source.startsWith("test") ? 0 : sources.rotationFor(front)
    readonly property PipelineCamera camera: pipeline
    // Photos are turned, zoomed and cropped before their only JPEG encode (no second pass in
    // MediaStore.processCapture).
    readonly property bool finishesCaptures: true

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
        camera.capturePhoto(path, digitalZoom, ctl ? ctl.captureAspect : 0, photoRotation)
    }
    function startRecording(path) {
        if (!available || !ctl) {
            failed("The camera is not ready")
            return
        }
        camera.startRecording(path)
    }
    function stopRecording() { camera.stopRecording() }
    function retry() { camera.retry() }
    function release() { released = true }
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
        // libcamera then PipeWire for the camera on this side (CameraSources); a forced source
        // ("test", "test-unnegotiated", ...) alone when the sources were not probed (tests).
        candidates: root.source === "" ? []
                    : (root.sources.probed && root.sources.backend !== "none"
                       ? root.sources.pipelineCandidates(root.front)
                       : [{ source: root.source, device: "" }])
        // What the next start remembers (attempts that failed, exposure and colour seed, the
        // snapshot shown while the picture settles) is kept per camera.
        memoryKey: root.front ? "front" : "back"
        coverSink: coverOutput.videoSink
        active: root.ctl ? root.ctl.running && !root.released : false
        videoSink: output.videoSink
        onPhotoSaved: (path) => root.photoSaved(path)
        onPhotoFailed: (path, message) => root.photoFailed(path, message)
        onRecordingSaved: (path) => root.recordingSaved(path)
        onFailed: (message) => root.failed(message)
        onNotice: (message) => root.notice(message)
        onStreamFailed: (message) => root.backendFailed(message)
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

    // Until the picture has settled the live preview (dark and tinted while the automatic exposure
    // and white balance walk to the scene) is covered by the last session's snapshot of this camera,
    // dimmed, and the cover fades out once it has settled.
    QtObject {
        id: coverFade
        property real value: pipeline.coverVisible ? 1 : 0
        Behavior on value { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.0005 } }
    }
    Rectangle {
        objectName: "pipelineCover"
        anchors.fill: parent
        color: "black"
        visible: coverFade.value > 0.002
        opacity: coverFade.value
        VideoOutput {
            id: coverOutput
            objectName: "pipelineCoverImage"
            anchors.fill: parent
            fillMode: output.fillMode
            orientation: output.orientation
            scale: root.digitalZoom
            opacity: pipeline.hasSnapshot ? 0.55 : 0
            transform: Scale {
                origin.x: coverOutput.width / 2
                xScale: root.front ? -1 : 1
            }
        }
    }
}
