// RealViewfinder - QtMultimedia camera (libcamera through GStreamer / PipeWire on the phone).
// Loaded lazily by CameraScreen, so a missing QtMultimedia plugin only means "no camera".
// Same interface as MockViewfinder.
import QtQuick
import QtMultimedia
import Tessera.Kit

Item {
    id: root

    property var ctl                       // the CameraScreen (front, zoom, flash, mode, running)
    readonly property bool front: ctl ? ctl.front : false
    readonly property real zoom: ctl ? ctl.zoom : 1
    readonly property bool videoMode: ctl ? ctl.mode === "video" : false
    readonly property bool available: devices.videoInputs.length > 0 && cam.error === Camera.NoError
    readonly property bool canFlip: devices.videoInputs.length > 1
    readonly property bool flashSupported: available && (cam.isFlashModeSupported(Camera.FlashOn) || cam.isTorchModeSupported(Camera.TorchOn))
    readonly property bool focusSupported: available && (cam.supportedFeatures & Camera.Feature.CustomFocusPoint) !== 0
    readonly property real minZoom: Math.max(1, cam.minimumZoomFactor)
    readonly property real maxZoom: Math.max(1, Math.min(8, cam.maximumZoomFactor))
    readonly property bool recording: recorder.recorderState === MediaRecorder.RecordingState

    signal photoSaved(string path)
    signal recordingSaved(string path)
    signal failed(string message)

    function capturePhoto(path) {
        if (!available || !capture.readyForCapture) {
            failed("The camera is not ready")
            return
        }
        capture.captureToFile(path)
    }
    function startRecording(path) {
        if (!available) {
            failed("The camera is not ready")
            return
        }
        _recPath = path
        recorder.outputLocation = "file://" + path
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

    property string _recPath

    function _pickDevice() {
        const list = devices.videoInputs
        const want = front ? CameraDevice.FrontFace : CameraDevice.BackFace
        for (let i = 0; i < list.length; ++i) {
            if (list[i].position === want)
                return list[i]
        }
        return devices.defaultVideoInput
    }

    MediaDevices { id: devices }

    CaptureSession {
        id: session
        camera: Camera {
            id: cam
            active: root.ctl ? root.ctl.running && devices.videoInputs.length > 0 : false
            cameraDevice: root._pickDevice()
            zoomFactor: Math.max(root.minZoom, Math.min(root.maxZoom, root.zoom))
            flashMode: !root.videoMode && root.ctl && root.ctl.flash === "on" && isFlashModeSupported(Camera.FlashOn) ? Camera.FlashOn
                       : (!root.videoMode && root.ctl && root.ctl.flash === "auto" && isFlashModeSupported(Camera.FlashAuto) ? Camera.FlashAuto : Camera.FlashOff)
            torchMode: root.videoMode && root.ctl && root.ctl.flash === "on" && isTorchModeSupported(Camera.TorchOn) ? Camera.TorchOn : Camera.TorchOff
        }
        imageCapture: ImageCapture {
            id: capture
            onImageSaved: (id, fileName) => root.photoSaved(fileName)
            onErrorOccurred: (id, error, errorString) => root.failed(errorString)
        }
        recorder: MediaRecorder {
            id: recorder
            quality: MediaRecorder.HighQuality
            onRecorderStateChanged: {
                if (recorderState === MediaRecorder.StoppedState && root._recPath !== "") {
                    const p = root._recPath
                    root._recPath = ""
                    root.recordingSaved(p)
                }
            }
            onErrorOccurred: (error, errorString) => root.failed(errorString)
        }
        videoOutput: output
    }

    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        // The front camera previews mirrored, like a mirror.
        transform: Scale {
            origin.x: output.width / 2
            xScale: root.front ? -1 : 1
        }
    }
}
