import QtQuick
import QtTest
import QtMultimedia
import TesseraApp.Camera
import Tessera.Kit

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
        tryVerify(() => cam.frameCount > 5, 5000 * KitSettings.timeoutScale)
        verify(cam.frameSize.width > 0)
        // Inactive: the pipeline (and with it the sensor) is gone, no more frames.
        cam.active = false
        compare(cam.streaming, false)
        const n = cam.frameCount
        wait(300)
        compare(cam.frameCount, n)
        // And it comes back.
        cam.active = true
        tryVerify(() => cam.frameCount > n + 3, 10000 * KitSettings.timeoutScale)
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

    // A sensor that can give more than the preview may be (test-sensor: up to 2592x1944, preview
    // capped at 640): the "full" attempt streams the whole frame, the preview is a scaled copy
    // of the same shape and the photo has every pixel of the sensor frame.
    function test_fullSensorPreviewAndPhoto() {
        if (!PipelineCameraProbe.available("test-sensor"))
            skip("GStreamer with videotestsrc, tee and queue is not installed")
        const host = createTemporaryObject(camComp, tc)
        const cam = host.camera
        cam.source = "test-sensor"
        cam.active = true
        tryVerify(() => cam.streaming, 10000 * KitSettings.timeoutScale,
                  "no frames: " + cam.errorString + " / " + cam.attemptLog.join(" | "))
        verify(cam.attempt.indexOf("full 2592x1944") >= 0, cam.attempt)
        compare(cam.attemptLog.length, 0)
        verify(cam.fullSizeStills)
        compare(cam.frameSize.width, 640)
        compare(cam.frameSize.height, 480)
        const spy = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"photoSaved\" }", tc)
        spy.target = cam
        const path = store.newPhotoPath()
        cam.capturePhoto(path)
        spy.wait(10000 * KitSettings.timeoutScale)
        const img = createTemporaryQmlObject("import QtQuick; Image { asynchronous: false; cache: false }", tc)
        img.source = store.fileUrl(path)
        compare(img.status, Image.Ready)
        compare(img.implicitWidth, 2592)
        compare(img.implicitHeight, 1944)
        // Turned, zoomed and cropped before the one encode: the file is finished when photoSaved
        // comes (2592x1944 turned to 1944x2592, half of each side at 2x, then the square).
        const finished = store.newPhotoPath()
        cam.capturePhoto(finished, 2, 1, 90)
        tryCompare(spy, "count", 2, 10000 * KitSettings.timeoutScale)
        compare(spy.signalArguments[1][0], finished)
        img.source = store.fileUrl(finished)
        compare(img.status, Image.Ready)
        compare(img.implicitWidth, 972)
        compare(img.implicitHeight, 972)
        // Released like any other attempt, and the same attempt comes back.
        cam.active = false
        compare(cam.streaming, false)
        compare(cam.fullSizeStills, false)
        cam.active = true
        tryVerify(() => cam.streaming, 10000 * KitSettings.timeoutScale, cam.errorString)
        verify(cam.fullSizeStills)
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
        tryVerify(() => cam.frameCount > n, 3000 * KitSettings.timeoutScale)
        cam.stopRecording()
        saved.wait(8000)
        compare(saved.signalArguments[0][0], path)
        verify(store.fileSize(path) > 1000, "size " + store.fileSize(path))
        compare(cam.recording, false)
        // Back to the preview.
        tryVerify(() => cam.streaming, 10000 * KitSettings.timeoutScale)
    }

    // Recording on a "full" attempt: the scaled preview stream is what gets encoded, the full
    // frames stay available for stills, and the attempt comes back afterwards.
    function test_recordingOnTheFullSensorAttempt() {
        if (!PipelineCameraProbe.available("test-sensor"))
            skip("GStreamer with videotestsrc, tee and queue is not installed")
        if (PipelineCameraProbe.encoder() === "")
            skip("no video encoder installed")
        const host = createTemporaryObject(camComp, tc)
        const cam = host.camera
        cam.source = "test-sensor"
        cam.audioSource = "audiotestsrc is-live=true"
        cam.active = true
        tryVerify(() => cam.streaming, 10000 * KitSettings.timeoutScale, cam.errorString)
        verify(cam.attempt.indexOf("full") >= 0, cam.attempt)
        const saved = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"recordingSaved\" }", tc)
        saved.target = cam
        const path = store.newVideoPath(cam.videoExtension)
        cam.startRecording(path)
        verify(cam.recording)
        wait(1500)
        const n = cam.frameCount
        tryVerify(() => cam.frameCount > n, 5000 * KitSettings.timeoutScale)
        verify(cam.fullSizeStills)
        compare(cam.frameSize.width, 640)
        cam.stopRecording()
        saved.wait(8000 * KitSettings.timeoutScale)
        verify(store.fileSize(saved.signalArguments[0][0]) > 1000)
        tryVerify(() => cam.streaming && !cam.recording, 10000 * KitSettings.timeoutScale)
        verify(cam.attempt.indexOf("full") >= 0, cam.attempt)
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
        tryVerify(() => s.vf.streaming, 10000 * KitSettings.timeoutScale)
        verify(s.cameraReady)
        compare(s.vf.canFlip, false)
        // The shutter takes a photo from the pipeline.
        mouseClick(findChild(s, "shutter"))
        tryVerify(() => s.store.photos().length === 1, 5000 * KitSettings.timeoutScale)
        // 1:1: the pipeline writes the square itself; the store has nothing left to do.
        verify(s.vf.finishesCaptures)
        const spy = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"captureProcessed\" }", tc)
        spy.target = s.store
        s.setAspect("1:1")
        wait(100)
        mouseClick(findChild(s, "shutter"))
        spy.wait(5000 * KitSettings.timeoutScale)
        verify(spy.signalArguments[0][1])
        const img = createTemporaryQmlObject("import QtQuick; Image { asynchronous: false; cache: false }", tc)
        img.source = s.store.fileUrl(spy.signalArguments[0][0])
        compare(img.status, Image.Ready)
        verify(img.implicitWidth > 0)
        compare(img.implicitWidth, img.implicitHeight)
    }

    // CA-1 on the real pipeline: suspended -> the pipeline (and the sensor) is gone; back -> frames.
    function test_screenReleasesThePipelineWhenSuspended() {
        const s = makeScreen()
        tryVerify(() => s.vf.streaming, 10000 * KitSettings.timeoutScale)
        const cam = s.vf.camera
        s.activity.simulate("suspended", true)
        compare(cam.active, false)
        compare(cam.streaming, false)
        const n = cam.frameCount
        wait(300)
        compare(cam.frameCount, n)
        s.activity.simulate("suspended", false)
        tryVerify(() => cam.frameCount > n + 3, 10000 * KitSettings.timeoutScale)
    }

    // ---- the attempt ladder (fake sources that misbehave like a real camera) ----

    // A source that only streams a size larger than maxSize (libcamera without a small mode): the
    // sized heads cannot link, the last one ("any") converts and scales it down.
    function test_ladderScalesWhatTheSourceGives() {
        const host = make()
        const cam = host.camera
        cam.source = "test-large"
        cam.active = true
        tryVerify(() => cam.streaming, 10000, "no frames: " + cam.errorString + " / " + cam.attemptLog.join(" | "))
        compare(cam.state, "streaming")
        verify(cam.attempt.indexOf("any") >= 0, cam.attempt)
        verify(Math.max(cam.frameSize.width, cam.frameSize.height) <= 640, "" + cam.frameSize)
        compare(cam.frameSize.width * 3, cam.frameSize.height * 4)       // 4:3 kept
        verify(cam.attemptLog.length >= 2, cam.attemptLog.join(" | "))
        verify(cam.attemptLog[0].indexOf("cannot stream") >= 0, cam.attemptLog[0])
        verify(cam.pipelineDescription.indexOf("videoscale") >= 0, cam.pipelineDescription)
    }

    // Buffers without caps: every head ends in "Internal data stream error ... not-negotiated".
    // The camera says so (message + debug string), reports it once and starts over on retry().
    function test_unnegotiableSourceFailsWithTheMessage() {
        const host = make()
        const cam = host.camera
        const failed = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"streamFailed\" }", tc)
        failed.target = cam
        cam.source = "test-unnegotiated"
        verify(cam.available)
        cam.active = true
        failed.wait(10000)
        compare(cam.state, "failed")
        compare(cam.streaming, false)
        verify(cam.errorString !== "")
        const log = cam.attemptLog.join(" | ")
        compare(cam.attemptLog.length, 3, log)                 // fit, 640x480, any
        verify(log.indexOf("not-negotiated") >= 0, log)
        verify(cam.errorDetail.indexOf("not-negotiated") >= 0, cam.errorDetail)
        verify(cam.pipelineDescription.indexOf("fakesrc") === 0, cam.pipelineDescription)
        wait(300)
        compare(failed.count, 1)                               // no retry loop on its own
        cam.retry()
        failed.wait(10000)
        compare(failed.count, 2)
        compare(cam.attemptLog.length, 3)                      // the log starts over too
        // Going away and coming back also starts over.
        cam.active = false
        cam.active = true
        failed.wait(10000)
        compare(failed.count, 3)
    }

    // libcamera fails, PipeWire works: the next candidate source is used.
    function test_candidatesFallThroughToTheNextSource() {
        const host = make()
        const cam = host.camera
        cam.candidates = [{ source: "test-unnegotiated", device: "" }, { source: "nothing", device: "" },
                          { source: "test", device: "" }]
        cam.active = true
        tryVerify(() => cam.streaming, 10000, cam.attemptLog.join(" | "))
        verify(cam.attempt.indexOf("test fit") === 0, cam.attempt)
        compare(cam.attemptLog.length, 3)
        for (let i = 0; i < 3; ++i)
            verify(cam.attemptLog[i].indexOf("test-unnegotiated") === 0, cam.attemptLog[i])
        // The working attempt is kept: inactive and back starts it straight away.
        cam.active = false
        cam.active = true
        tryVerify(() => cam.streaming, 10000 * KitSettings.timeoutScale)
        compare(cam.attemptLog.length, 3)
    }

    // The camera is held elsewhere (face unlock, a PipeWire node): the same attempt again after a
    // pause, not the next size.
    function test_busyCameraIsWaitedFor() {
        const host = make()
        const cam = host.camera
        cam.source = "test-busy"
        cam.active = true
        tryVerify(() => cam.state === "retrying", 2000 * KitSettings.timeoutScale)
        tryVerify(() => cam.streaming, 10000, cam.attemptLog.join(" | "))
        compare(cam.attemptLog.length, 2)
        verify(cam.attemptLog[1].indexOf("already in use") >= 0, cam.attemptLog[1])
        verify(cam.attempt.indexOf("fit (1/") >= 0, cam.attempt)
    }

    Component {
        id: unnegotiatedScreen
        CameraScreen {
            width: 393
            height: 807
            backendOverride: "test-unnegotiated"
        }
    }
    // The whole screen: the error, its detail and a Retry button instead of a dead viewfinder.
    function test_screenShowsTheErrorAndRetries() {
        if (!PipelineCameraProbe.available("test-unnegotiated"))
            skip("GStreamer is not installed")
        const s = createTemporaryObject(unnegotiatedScreen, tc)
        verify(s)
        s.store.useTemporaryRoot()
        tryVerify(() => s.vf !== null, 2000 * KitSettings.timeoutScale)
        const cam = s.vf.camera
        const failed = createTemporaryQmlObject("import QtTest; SignalSpy { signalName: \"streamFailed\" }", tc)
        failed.target = cam
        tryVerify(() => s.cameraError !== "", 10000 * KitSettings.timeoutScale)
        compare(s.cameraReady, false)
        verify(findChild(s, "noCamera").visible)
        compare(findChild(s, "noCameraTitle").text, "Camera unavailable")
        // In words for the user; GStreamer's own message and where it came from stay below it.
        compare(findChild(s, "cameraErrorText").text, s.sources.friendlyError(cam.errorString, cam.errorDetail))
        verify(findChild(s, "cameraErrorText").text.indexOf("Internal data") < 0, findChild(s, "cameraErrorText").text)
        verify(findChild(s, "cameraErrorDetail").text.indexOf(cam.errorString) === 0)
        // Tests never write the shareable log file.
        compare(s.logFile, "")
        verify(!findChild(s, "cameraErrorLog").visible)
        verify(findChild(s, "cameraErrorDetail").text.indexOf("not-negotiated") >= 0)
        const retry = findChild(s, "cameraRetry")
        verify(retry.visible)
        // The error column has just changed (title, message, detail, the button shown): its
        // positions are set when it is polished, before the next frame and before the click is
        // delivered. A click aimed at the stale spot misses the button (seen under QEMU).
        waitForItemPolished(retry.parent, 5000 * KitSettings.timeoutScale)
        const n = failed.count
        mouseClick(retry)
        tryVerify(() => failed.count > n, 10000 * KitSettings.timeoutScale)
        compare(s.cameraError, cam.errorString)
        // The shutter does nothing without a camera.
        mouseClick(findChild(s, "shutter"))
        wait(200)
        compare(s.store.photos().length, 0)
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

    // The cover over the live preview (PipelineViewfinder): shown while the picture is dark and
    // green, fading out once it settled.
    Component {
        id: viewfinderComp
        Item {
            width: 393
            height: 807
            property alias vf: finder
            QtObject {
                id: fakeScreen
                property bool running: true
                property bool front: false
                property real zoom: 1
                property string mode: "photo"
                property CameraSources sources: CameraSources { }
            }
            PipelineViewfinder {
                id: finder
                anchors.fill: parent
                ctl: fakeScreen
                source: "test-3a"
            }
        }
    }

    function test_coverFadesOutAfterSettling() {
        if (!PipelineCameraProbe.available("test-3a"))
            skip("GStreamer with videotestsrc is not installed")
        const host = createTemporaryObject(viewfinderComp, tc)
        tryVerify(() => host.vf.camera.streaming, 10000 * KitSettings.timeoutScale)
        const cam = host.vf.camera
        const cover = findChild(host.vf, "pipelineCover")
        verify(cover)
        // Dark green: covered (the cover is opaque), not settled.
        verify(cam.coverVisible)
        verify(cover.visible)
        wait(300)
        verify(cam.coverVisible)
        compare(cover.opacity, 1)
        // Neutral: the cover is released and fades out (a spring), then it is not drawn at all.
        verify(cam.setElementProperty("vsrc", "foreground-color", "4286611584"))
        tryVerify(() => !cam.coverVisible, 5000 * KitSettings.timeoutScale)
        tryVerify(() => cover.opacity < 1, 2000 * KitSettings.timeoutScale)
        tryVerify(() => !cover.visible, 5000 * KitSettings.timeoutScale)
        verify(cam.settled)
    }
}
