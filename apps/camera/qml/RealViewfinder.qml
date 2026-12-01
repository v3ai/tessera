// RealViewfinder - QtMultimedia camera (libcamera through GStreamer / PipeWire on the phone).
// Loaded lazily by CameraScreen, so a missing QtMultimedia plugin only means "no camera".
// Same interface as MockViewfinder.
import QtQuick
import QtMultimedia
import Tessera.Kit

Item {
    id: root

    clip: true
    property var ctl                       // the CameraScreen (front, zoom, flash, mode, running)
    readonly property bool front: ctl ? ctl.front : false
    readonly property real zoom: ctl ? ctl.zoom : 1
    readonly property bool videoMode: ctl ? ctl.mode === "video" : false
    readonly property bool available: devices.videoInputs.length > 0 && cam.error === Camera.NoError
    readonly property bool canFlip: devices.videoInputs.length > 1
    readonly property bool flashSupported: available && (cam.isFlashModeSupported(Camera.FlashOn) || cam.isTorchModeSupported(Camera.TorchOn))
    readonly property bool focusSupported: available && (cam.supportedFeatures & Camera.Feature.CustomFocusPoint) !== 0
    readonly property real minZoom: 1
    // Hardware (optical / ISP) zoom of the backend; libcamera through GStreamer often has none.
    readonly property real hwMaxZoom: Math.max(1, Math.min(8, cam.maximumZoomFactor))
    // Stills fall back to digital zoom (preview scaled, saved photo cropped); video has none.
    readonly property real maxZoom: videoMode ? hwMaxZoom : Math.max(hwMaxZoom, 4)
    readonly property real digitalZoom: zoom / Math.min(zoom, hwMaxZoom)
    readonly property bool recording: recorder.recorderState === MediaRecorder.RecordingState

    signal photoSaved(string path)
    signal photoFailed(string path, string message)
    signal recordingSaved(string path)
    signal failed(string message)
    signal notice(string message)

    property var _captures: ({})           // capture id -> path
    property bool _recError: false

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
        if (devices.audioInputs.length === 0)
            notice("No microphone found: recording without sound")
        recorder.outputLocation = ctl.store.fileUrl(path)
        recorder.record()
    }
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

    property string _recPath

    function _pickDevice() {
        const list = devices.videoInputs
        const want = front ? CameraDevice.FrontFace : CameraDevice.BackFace
        for (let i = 0; i < list.length; ++i) {
            if (list[i].position === want)
                return list[i]
        }
        // GStreamer / V4L2 often report no position: the default device is the back camera, any other
        // one stands in for the front camera, so flipping still switches.
        const def = devices.defaultVideoInput
        if (front) {
            for (let i = 0; i < list.length; ++i) {
                if (list[i].id !== def.id && list[i].position !== CameraDevice.BackFace)
                    return list[i]
            }
        }
        return def
    }

    MediaDevices { id: devices }

    CaptureSession {
        id: session
        camera: Camera {
            id: cam
            active: root.ctl ? root.ctl.running && devices.videoInputs.length > 0 : false
            cameraDevice: root._pickDevice()
            zoomFactor: Math.max(root.minZoom, Math.min(root.hwMaxZoom, root.zoom))
            flashMode: !root.videoMode && root.ctl && root.ctl.flash === "on" && isFlashModeSupported(Camera.FlashOn) ? Camera.FlashOn
                       : (!root.videoMode && root.ctl && root.ctl.flash === "auto" && isFlashModeSupported(Camera.FlashAuto) ? Camera.FlashAuto : Camera.FlashOff)
            torchMode: root.videoMode && root.ctl && root.ctl.flash === "on" && isTorchModeSupported(Camera.TorchOn) ? Camera.TorchOn : Camera.TorchOff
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
        audioInput: AudioInput { }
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
                root._recPath = ""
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
                root._recError = true
                root.failed(errorString)
            }
        }
        videoOutput: output
    }

    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        scale: root.digitalZoom
        // The front camera previews mirrored, like a mirror.
        transform: Scale {
            origin.x: output.width / 2
            xScale: root.front ? -1 : 1
        }
    }
}
