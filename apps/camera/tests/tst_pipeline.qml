import QtQuick
import QtTest
import QtMultimedia
import TesseraApp.Camera

// The app's own GStreamer pipeline (PipelineCamera) on videotestsrc: frames reach a VideoOutput,
// the sensor is released when inactive, photos and recordings are written, a broken microphone
// falls back to a video-only recording. Skipped where GStreamer (or videotestsrc) is not installed.
TestCase {
    id: tc
    name: "Pipeline"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: camComp
        Item {
            width: 393
            height: 807
            property alias camera: cam
            property alias output: out
            VideoOutput {
                id: out
                anchors.fill: parent
            }
            PipelineCamera {
                id: cam
                source: "test"
                maxSize: 640
                videoSink: out.videoSink
            }
        }
    }
    MediaStore { id: store }

    function make() {
        if (!PipelineCameraProbe.available("test"))
            skip("GStreamer with videotestsrc is not installed")
        const host = createTemporaryObject(camComp, tc)
        verify(host)
        return host
    }

    function init() {
        store.useTemporaryRoot()
    }

    function test_streamsOnlyWhileActive() {
        const host = make()
        const cam = host.camera
        verify(cam.available)
        compare(cam.streaming, false)
        cam.active = true
        tryVerify(() => cam.streaming, 10000, "no frames: " + cam.errorString)
        tryVerify(() => cam.frameCount > 5, 5000)
        verify(cam.frameSize.width > 0)
        // Inactive: the pipeline (and with it the sensor) is gone, no more frames.
        cam.active = false
        compare(cam.streaming, false)
        const n = cam.frameCount
        wait(300)
        compare(cam.frameCount, n)
        // And it comes back.
        cam.active = true
        tryVerify(() => cam.frameCount > n + 3, 10000)
    }

    function test_photoIsSaved() {
        const host = make()
        const cam = host.camera
        cam.active = true
        tryVerify(() => cam.streaming, 10000, cam.errorString)
        const spy = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"photoSaved\" }", tc)
        spy.target = cam
        const path = store.newPhotoPath()
        cam.capturePhoto(path)
        spy.wait(5000)
        compare(spy.signalArguments[0][0], path)
        verify(store.fileSize(path) > 1000)
    }

    function test_photoWithoutFramesFails() {
        const host = make()
        const cam = host.camera
        const spy = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"photoFailed\" }", tc)
        spy.target = cam
        cam.capturePhoto(store.newPhotoPath())
        compare(spy.count, 1)
    }

    function test_recordingIsSaved() {
        const host = make()
        const cam = host.camera
        if (PipelineCameraProbe.encoder() === "")
            skip("no video encoder installed")
        cam.audioSource = "audiotestsrc is-live=true"
        cam.active = true
        tryVerify(() => cam.streaming, 10000, cam.errorString)
        const saved = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"recordingSaved\" }", tc)
        saved.target = cam
        const path = store.newVideoPath(cam.videoExtension)
        cam.startRecording(path)
        verify(cam.recording)
        verify(cam.recordingAudio)
        wait(1500)
        // The preview keeps running while recording.
        const n = cam.frameCount
        tryVerify(() => cam.frameCount > n, 3000)
        cam.stopRecording()
        saved.wait(8000)
        compare(saved.signalArguments[0][0], path)
        verify(store.fileSize(path) > 1000, "size " + store.fileSize(path))
        compare(cam.recording, false)
        // Back to the preview.
        tryVerify(() => cam.streaming, 10000)
    }

    // The default microphone is broken: the recording starts again without sound and says so.
    function test_brokenMicrophoneFallsBackToVideoOnly() {
        const host = make()
        const cam = host.camera
        if (PipelineCameraProbe.encoder() === "")
            skip("no video encoder installed")
        if (!PipelineCameraProbe.hasElement("pulsesrc"))
            skip("pulsesrc is not installed")
        cam.audioSource = "pulsesrc server=/nonexistent/tessera-test device=nothing"
        cam.active = true
        tryVerify(() => cam.streaming, 10000, cam.errorString)
        const notice = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"notice\" }", tc)
        notice.target = cam
        const saved = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"recordingSaved\" }", tc)
        saved.target = cam
        const path = store.newVideoPath(cam.videoExtension)
        cam.startRecording(path)
        notice.wait(8000)
        verify(String(notice.signalArguments[0][0]).indexOf("without sound") >= 0)
        verify(cam.recording)
        compare(cam.recordingAudio, false)
        wait(1200)
        cam.stopRecording()
        saved.wait(8000)
        verify(store.fileSize(saved.signalArguments[0][0]) > 1000)
    }

    // ---- the whole Camera screen on the own pipeline ----
    Component {
        id: screenComp
        CameraScreen {
            width: 393
            height: 807
            backendOverride: "test"
        }
    }
    function makeScreen() {
        if (!PipelineCameraProbe.available("test"))
            skip("GStreamer with videotestsrc is not installed")
        const s = createTemporaryObject(screenComp, tc)
        verify(s)
        s.store.useTemporaryRoot()
        wait(200)
        return s
    }

    function test_screenRunsOnThePipeline() {
        const s = makeScreen()
        compare(s.backend, "test")
        tryVerify(() => s.vf.streaming, 10000)
        verify(s.cameraReady)
        compare(s.vf.canFlip, false)
        // The shutter takes a photo from the pipeline.
        mouseClick(findChild(s, "shutter"))
        tryVerify(() => s.store.photos().length === 1, 5000)
    }

    // CA-1 on the real pipeline: suspended -> the pipeline (and the sensor) is gone; back -> frames.
    function test_screenReleasesThePipelineWhenSuspended() {
        const s = makeScreen()
        tryVerify(() => s.vf.streaming, 10000)
        const cam = s.vf.camera
        s.activity.simulate("suspended", true)
        compare(cam.active, false)
        compare(cam.streaming, false)
        const n = cam.frameCount
        wait(300)
        compare(cam.frameCount, n)
        s.activity.simulate("suspended", false)
        tryVerify(() => cam.frameCount > n + 3, 10000)
    }

    function test_unknownSourceIsUnavailable() {
        const host = make()
        const cam = host.camera
        cam.source = "nothing"
        compare(cam.available, false)
        cam.active = true
        wait(200)
        compare(cam.streaming, false)
    }
}
