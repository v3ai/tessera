// RealViewfinder - Qt Multimedia camera, on the device CameraSources picked (a libcamera / PipeWire
// backed one on the phone, a UVC webcam on a laptop; never a raw camera-subsystem node).
// Loaded lazily by CameraScreen, so a missing QtMultimedia plugin only means "no camera".
// Same interface as MockViewfinder and PipelineViewfinder.
import QtQuick
import QtMultimedia
import Tessera.Kit
import TesseraApp.Camera

Item {
    id: root

    clip: true
    property var ctl                       // the CameraScreen (front, zoom, flash, mode, running, sources)
    // Never null: without a screen (yet) an unprobed instance answers "no device".
    readonly property CameraSources sources: ctl ? ctl.sources : noSources
    readonly property bool front: ctl ? ctl.front : false
    readonly property real zoom: ctl ? ctl.zoom : 1
    readonly property bool videoMode: ctl ? ctl.mode === "video" : false
    readonly property bool hasDevice: sources.qtDeviceCount > 0
    readonly property bool available: hasDevice && cam.error === Camera.NoError && errorText === ""
    // Why there is no picture ("" while it works): the Qt Multimedia error or the watchdog.
    property string errorText: ""
    readonly property string errorDetail: errorText !== "" ? "Qt Multimedia, " + cam.cameraDevice.description : ""
    readonly property bool starting: false
    // Stops for good (before another backend takes the camera).
    property bool released: false
    property bool _restarting: false
    readonly property bool canFlip: hasDevice && sources.qtDeviceCount > 1
    readonly property bool flashSupported: available && (cam.isFlashModeSupported(Camera.FlashOn) || cam.isTorchModeSupported(Camera.TorchOn))
    // QCamera::Feature::CustomFocusPoint, checked in C++: Qt 6.12 has no `Camera.Feature` in QML.
    readonly property bool focusSupported: available && sources.hasCustomFocus(cam.supportedFeatures)
    readonly property real minZoom: 1
    // Hardware (optical / ISP) zoom of the backend; libcamera through GStreamer often has none.
    readonly property real hwMaxZoom: Math.max(1, Math.min(8, cam.maximumZoomFactor))
    // Stills fall back to digital zoom (preview scaled, saved photo cropped); video has none.
    readonly property real maxZoom: videoMode ? hwMaxZoom : Math.max(hwMaxZoom, 4)
    readonly property real digitalZoom: zoom / Math.min(zoom, hwMaxZoom)
    readonly property bool recording: recorder.recorderState === MediaRecorder.RecordingState
    readonly property var videoSink: output.videoSink     // what CodeScanner reads
    readonly property bool streaming: cam.active
    readonly property string videoExtension: "mp4"
    // Sensors mounted sideways (phone cameras) are turned upright for the preview and the photo.
    readonly property int photoRotation: sources.rotationFor(front)

    signal photoSaved(string path)
    signal photoFailed(string path, string message)
    signal recordingSaved(string path)
    signal failed(string message)
    signal notice(string message)
    // The Qt Multimedia path does not work on this device (error, or no frame arrives): CameraScreen
    // switches to the app's own pipeline when there is one.
    signal backendFailed(string message)

    property var _captures: ({})           // capture id -> path
    property bool _recError: false
    property string _recPath
    // The microphone is only attached while recording (a broken audio source must not take the
    // preview down with it), and dropped for the rest of the session once it failed.
    property bool _audio: false
    property bool _micBroken: false
    property double _recStart: 0
    property int _frames: 0

    function capturePhoto(path) {
        if (!available || !capture.readyForCapture) {
            photoFailed(path, "The camera is not ready")
            return
        }
        const id = capture.captureToFile(path)
        _captures[id] = path
    }
    function startRecording(path) {
        if (!available || !ctl) {
            failed("The camera is not ready")
            return
        }
        _recPath = path
        _recError = false
        _audio = devices.audioInputs.length > 0 && !_micBroken
        if (devices.audioInputs.length === 0)
            notice("No microphone found: recording without sound")
        else if (_micBroken)
            notice("No microphone available: recording without sound")
        recorder.outputLocation = ctl.store.fileUrl(path)
        _recStart = Date.now()
        recorder.record()
    }
    function retry() {
        errorText = ""
        _restarting = true
        Qt.callLater(() => { root._restarting = false })
    }
    function release() { released = true }
    function stopRecording() {
        if (recorder.recorderState !== MediaRecorder.StoppedState)
            recorder.stop()
    }
    // x, y in item coordinates.
    function focusAt(x, y) {
        if (!focusSupported || width <= 0 || height <= 0)
            return
        cam.customFocusPoint = Qt.point(x / width, y / height)
        cam.focusMode = Camera.FocusModeAuto
    }
    // Exposure compensation in EV (-2 .. +2) and the focus / exposure lock.
    property real exposureBias: 0
    property bool locked: false
    function setExposureBias(ev) {
        exposureBias = ev
        if (available)
            cam.exposureCompensation = ev
    }
    function setLocked(on) {
        locked = on
        if (!available)
            return
        if (cam.isFocusModeSupported(Camera.FocusModeManual))
            cam.focusMode = on ? Camera.FocusModeManual : Camera.FocusModeAuto
        if (cam.isExposureModeSupported(Camera.ExposureManual))
            cam.exposureMode = on ? Camera.ExposureManual : Camera.ExposureAuto
    }

    CameraSources { id: noSources }
    MediaDevices { id: devices }
    AudioInput { id: mic }

    CaptureSession {
        id: session
        camera: Camera {
            id: cam
            active: root.ctl ? root.ctl.running && root.hasDevice && !root.released && !root._restarting
                               && root.errorText === "" : false
            // Only what CameraSources allows: never the default device, which can be a raw
            // camera-subsystem node.
            cameraDevice: root.sources.qtDevice(root.front)
            zoomFactor: Math.max(root.minZoom, Math.min(root.hwMaxZoom, root.zoom))
            flashMode: !root.videoMode && root.ctl && root.ctl.flash === "on" && isFlashModeSupported(Camera.FlashOn) ? Camera.FlashOn
                       : (!root.videoMode && root.ctl && root.ctl.flash === "auto" && isFlashModeSupported(Camera.FlashAuto) ? Camera.FlashAuto : Camera.FlashOff)
            torchMode: root.videoMode && root.ctl && root.ctl.flash === "on" && isTorchModeSupported(Camera.TorchOn) ? Camera.TorchOn : Camera.TorchOff
            // A bounded stream (<= 1920 px): Qt otherwise asks for the largest size the device lists.
            onCameraDeviceChanged: root._applyFormat()
            onErrorOccurred: (error, errorString) => {
                root.sources.log("qt camera '" + cameraDevice.description + "' error " + error + ": " + errorString)
                if (root.ctl && root.ctl.running && !root.released) {
                    root.errorText = errorString !== "" ? errorString : "The camera could not be started"
                    root.backendFailed(root.errorText)
                }
            }
            onActiveChanged: {
                root._frames = 0
                if (active)
                    watchdog.restart()
                else
                    watchdog.stop()
            }
        }
        imageCapture: ImageCapture {
            id: capture
            onImageSaved: (id, fileName) => {
                delete root._captures[id]
                root.photoSaved(fileName)
            }
            onErrorOccurred: (id, error, errorString) => {
                const p = root._captures[id] || ""
                delete root._captures[id]
                root.photoFailed(p, errorString)
            }
        }
        audioInput: root._audio ? mic : null
        recorder: MediaRecorder {
            id: recorder
            quality: MediaRecorder.HighQuality
            mediaFormat {
                fileFormat: MediaFormat.FileFormat.MPEG4
                videoCodec: MediaFormat.VideoCodec.H264
                audioCodec: MediaFormat.AudioCodec.AAC
            }
            videoResolution: Qt.size(1920, 1080)
            videoFrameRate: 30
            onRecorderStateChanged: {
                if (recorderState !== MediaRecorder.StoppedState || root._recPath === "")
                    return
                const p = root._recPath
                if (root._retrying)
                    return                  // stopped to start again without the microphone
                root._recPath = ""
                root._audio = false
                if (root._recError)
                    return                  // the error was already reported; nothing was saved
                // Report where the backend really wrote it, and only if there is something playable.
                const real = root.ctl ? root.ctl.store.localPath(actualLocation) : ""
                const file = real !== "" ? real : p
                if (root.ctl && root.ctl.store.fileSize(file) > 0)
                    root.recordingSaved(file)
                else
                    root.failed("The video could not be saved")
            }
            onErrorOccurred: (error, errorString) => {
                // A recording that fails right away with the microphone attached is tried again
                // without it (no default source, PipeWire / Pulse mismatch): video-only beats nothing.
                if (root._audio && Date.now() - root._recStart < 2500 && root._recPath !== "") {
                    root._micBroken = true
                    root._retrying = true
                    recorder.stop()
                    root._audio = false
                    retry.start()
                    return
                }
                root._recError = true
                root._audio = false
                root.failed(errorString)
            }
        }
        videoOutput: output
    }
    property bool _retrying: false
    Timer {
        id: retry
        interval: 1
        onTriggered: {
            root._retrying = false
            root._recError = false
            root.notice("No microphone available: recording without sound")
            root._recStart = Date.now()
            recorder.record()
        }
    }

    function _applyFormat() {
        sources.applyBestFormat(cam)
    }
    Component.onCompleted: _applyFormat()

    // No frame within 6 s of starting: the device does not really work through Qt Multimedia.
    Connections {
        target: output.videoSink
        function onVideoFrameChanged() { root._frames++ }
    }
    Timer {
        id: watchdog
        interval: 6000
        onTriggered: {
            if (cam.active && root._frames === 0 && root.ctl && root.ctl.running && !root.released) {
                root.sources.log("qt camera '" + cam.cameraDevice.description + "': no frame in 6 s")
                root.errorText = "No picture from the camera"
                root.backendFailed(root.errorText)
            }
        }
    }

    VideoOutput {
        id: output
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
