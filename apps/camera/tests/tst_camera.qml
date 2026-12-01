import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Camera

// Behaviour tests of the camera UI against the mock viewfinder (test pattern): touches in,
// state and files out. Warnings fail the test.
TestCase {
    id: tc
    name: "Camera"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: screenComp
        CameraScreen {
            width: 393
            height: 807
        }
    }

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 12)
        mouseRelease(item, x1, y1)
    }

    function make() {
        const s = createTemporaryObject(screenComp, tc)
        verify(s)
        s.store.useTemporaryRoot()          // removed together with the screen
        wait(200)               // first polish pass
        return s
    }

    function test_startsInPhotoModeWithMockCamera() {
        const s = make()
        compare(s.mode, "photo")
        verify(s.cameraReady)
        verify(!find(s, "noCamera").visible)
        compare(s.zoom, 1)
        compare(s.flash, "off")
        compare(s.timerSeconds, 0)
        verify(!s.grid)
    }

    function test_swipeChangesModeAndResizesFrame() {
        const s = make()
        const frame = find(s, "frame")
        const photoH = frame.height
        drag(s, 300, 300, 100, 300)
        tryCompare(s, "mode", "video", 3000)
        tryVerify(function () { return frame.height > photoH + 40 }, 3000)
        tryCompare(frame, "y", 0, 3000)
        drag(s, 300, 300, 100, 300)
        tryCompare(s, "mode", "square", 3000)
        tryVerify(function () { return Math.abs(frame.height - 393) < 1 }, 3000)
        // Past the last mode: it stays.
        drag(s, 300, 300, 100, 300)
        wait(300)
        compare(s.mode, "square")
        drag(s, 100, 300, 300, 300)
        tryCompare(s, "mode", "video", 3000)
    }

    function test_tapLabelSelectsMode() {
        const s = make()
        mouseClick(find(s, "mode_square"))
        tryCompare(s, "mode", "square", 2000)
        mouseClick(find(s, "mode_photo"))
        tryCompare(s, "mode", "photo", 2000)
    }

    function test_optionsCycle() {
        const s = make()
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "auto")
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "on")
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "off")
        mouseClick(find(s, "timerButton"))
        compare(s.timerSeconds, 3)
        mouseClick(find(s, "timerButton"))
        compare(s.timerSeconds, 10)
        mouseClick(find(s, "timerButton"))
        compare(s.timerSeconds, 0)
        const grid = find(s, "gridOverlay")
        verify(!grid.visible)
        mouseClick(find(s, "gridButton"))
        verify(s.grid)
        tryVerify(function () { return grid.visible && grid.opacity > 0.99 }, 2000)
        mouseClick(find(s, "gridButton"))
        tryVerify(function () { return !grid.visible }, 2000)
    }

    function test_zoomPillAndSetZoomClamp() {
        const s = make()
        mouseClick(find(s, "zoom2"))
        tryVerify(function () { return Math.abs(s.zoom - 2) < 0.01 }, 3000)
        mouseClick(find(s, "zoom1"))
        tryVerify(function () { return Math.abs(s.zoom - 1) < 0.01 }, 3000)
        s.setZoom(100)
        tryVerify(function () { return Math.abs(s.zoom - 8) < 0.01 }, 3000)
        s.setZoom(0.1)
        tryVerify(function () { return Math.abs(s.zoom - 1) < 0.01 }, 3000)
    }

    function test_tapToFocusShowsSquare() {
        const s = make()
        const sq = find(s, "focusSquare")
        compare(sq.opacity, 0)
        mouseClick(find(s, "frame"), 120, 200)
        tryVerify(function () { return sq.opacity > 0.9 }, 1000)
        verify(Math.abs(sq.x + sq.width / 2 - 120) < 1)
        verify(Math.abs(sq.y + sq.height / 2 - 200) < 1)
        tryCompare(sq, "opacity", 0, 4000)
    }

    function test_flipSwitchesCamera() {
        const s = make()
        verify(!s.front)
        mouseClick(find(s, "flipButton"))
        tryCompare(s, "front", true, 2000)
        tryCompare(s, "flipX", 1, 2000)
        mouseClick(find(s, "flipButton"))
        tryCompare(s, "front", false, 2000)
    }

    function test_photoIsSavedAndThumbnailShowsIt() {
        const s = make()
        compare(s.store.latest.toString(), "")
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.latest.toString() !== "" }, 5000)
        verify(!s.store.latestIsVideo)
        verify(s.store.latest.toString().indexOf("/Pictures/Camera/IMG_") > 0)
        tryCompare(find(s, "thumbnailImage"), "status", Image.Ready, 3000)
    }

    function test_thumbnailOpensPhotos() {
        const s = make()
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.latest.toString() !== "" }, 5000)
        mouseClick(find(s, "thumbnail"))
        compare(s.store.lastOpened, s.store.latest)
    }

    function test_selfTimerCountsDownThenCaptures() {
        const s = make()
        mouseClick(find(s, "timerButton"))     // 3 s
        mouseClick(find(s, "shutter"))
        compare(s.countdown, 3)
        verify(find(s, "countdownText").visible)
        wait(1100)
        compare(s.countdown, 2)
        compare(s.store.latest.toString(), "")
        tryCompare(s, "countdown", 0, 4000)
        tryVerify(function () { return s.store.latest.toString() !== "" }, 5000)
    }

    function test_tapShutterAgainCancelsTimer() {
        const s = make()
        mouseClick(find(s, "timerButton"))
        mouseClick(find(s, "shutter"))
        compare(s.countdown, 3)
        mouseClick(find(s, "shutter"))
        compare(s.countdown, 0)
        wait(1200)
        compare(s.store.latest.toString(), "")
    }

    function test_squarePhotoIsSquare() {
        const s = make()
        mouseClick(find(s, "mode_square"))
        tryCompare(s, "mode", "square", 2000)
        tryVerify(function () { return Math.abs(find(s, "frame").height - 393) < 1 }, 3000)
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.latest.toString() !== "" }, 5000)
        const img = find(s, "thumbnailImage")
        tryCompare(img, "status", Image.Ready, 3000)
        verify(img.implicitWidth > 0)
        compare(img.implicitWidth, img.implicitHeight)
    }

    function test_videoRecordingShowsTimerAndSavesVideo() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        const pill = find(s, "recPill")
        verify(!pill.visible)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        tryVerify(function () { return pill.visible && pill.opacity > 0.99 }, 2000)
        compare(find(s, "recTimer").text, "0:00")
        // The mode carousel and the thumbnail get out of the way while recording.
        verify(!find(s, "thumbnail").visible || find(s, "thumbnail").opacity < 0.5)
        tryCompare(find(s, "recTimer"), "text", "0:01", 3000)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", false, 2000)
        tryVerify(function () { return s.store.latestIsVideo }, 3000)
        verify(s.store.latest.toString().indexOf("/Videos/Camera/VID_") > 0)
        tryVerify(function () { return !pill.visible }, 2000)
    }

    function test_modeSwipeIsLockedWhileRecording() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        drag(s, 300, 300, 100, 300)
        wait(400)
        compare(s.mode, "video")
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", false, 2000)
    }

    function test_hapticsFireOnShutter() {
        const s = make()
        KitHaptics.reset()
        const before = KitHaptics.eventCount
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return KitHaptics.eventCount > before }, 2000)
    }

    // ---- data integrity ----

    function test_twoQuickShuttersGiveTwoFiles() {
        const s = make()
        mouseClick(find(s, "shutter"))
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.photos().length === 2 }, 5000)
        const names = s.store.photos()
        verify(names[0] !== names[1])
    }

    function test_squareThenPhotoKeepsEachModesCrop() {
        const s = make()
        mouseClick(find(s, "mode_square"))
        tryCompare(s, "mode", "square", 2000)
        tryVerify(function () { return Math.abs(find(s, "frame").height - 393) < 1 }, 3000)
        s.takePhoto()                                  // square, tracked per request
        s.setMode(0)
        compare(s.mode, "photo")
        s.takePhoto()                                  // 3:4, right behind it: must not turn the crop off
        tryVerify(function () { return s.store.photos().length === 2 }, 5000)
        wait(600)
        const dir = s.store.photoDir
        let squares = 0, others = 0
        const names = s.store.photos()
        for (let i = 0; i < names.length; ++i) {
            const im = imageProbe.createObject(tc, { source: "file://" + dir + "/" + names[i] })
            tryCompare(im, "status", Image.Ready, 3000)
            if (im.implicitWidth === im.implicitHeight) squares++; else others++
            im.destroy()
        }
        compare(squares, 1)
        compare(others, 1)
    }
    Component { id: imageProbe; Image { asynchronous: false; cache: false } }

    function test_failedCaptureDoesNotTouchOthersAndShowsError() {
        const s = make()
        s.vf.failCapture = true
        mouseClick(find(s, "shutter"))
        tryCompare(s, "message", "The camera is not ready", 2000)
        compare(s.store.photos().length, 0)
        verify(Object.keys(s.pending).length === 0)
        s.vf.failCapture = false
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.photos().length === 1 }, 5000)
    }

    // ---- video ----

    function test_failedRecordingShowsErrorNotSaved() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        s.vf.failStart = true
        mouseClick(find(s, "shutter"))
        tryCompare(s, "message", "Could not start the recording", 2000)
        verify(!s.recording)
        s.vf.failStart = false
        s.vf.failRecording = true
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", false, 2000)
        tryCompare(s, "message", "The video could not be saved", 2000)
        compare(s.store.videos().length, 0)
    }

    function test_backgroundFinalizesRecordingAndCancelsTimer() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        s.backgrounded = true
        tryCompare(s, "recording", false, 2000)
        verify(!s.running)
        tryVerify(function () { return s.store.videos().length === 1 }, 3000)
        s.backgrounded = false
        mouseClick(find(s, "mode_photo"))
        tryCompare(s, "mode", "photo", 2000)
        mouseClick(find(s, "timerButton"))
        mouseClick(find(s, "shutter"))
        compare(s.countdown, 3)
        s.backgrounded = true
        compare(s.countdown, 0)
    }

    function test_destroyWhileRecordingSavesTheVideo() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        s.finalizeRecording()
        verify(!s.recording)
        compare(s.store.videos().length, 1)
    }

    // ---- degraded devices ----

    function test_noHardwareZoomUsesDigitalZoomAndCropsStills() {
        const s = make()
        s.vf.hwMaxZoom = 1
        s.vf.digitalCapable = true
        verify(s.canZoom)
        compare(s.vf.maxZoom, 4)
        s.setZoom(2)
        tryCompare(s, "zoom", 2, 3000)
        compare(s.vf.digitalZoom, 2)
        s.takePhoto()
        tryVerify(function () { return s.store.photos().length === 1 }, 5000)
        wait(500)
        const im = imageProbe.createObject(tc, { source: "file://" + s.store.photoDir + "/" + s.store.photos()[0] })
        tryCompare(im, "status", Image.Ready, 3000)
        compare(im.implicitWidth, 240)     // 480 x 640 sensor image, centred half
        // Video has no digital zoom: the pill goes away and the zoom falls back to 1.
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        verify(!s.canZoom)
        tryVerify(function () { return Math.abs(s.zoom - 1) < 0.01 }, 3000)
        im.destroy()
    }

    function test_noZoomAtAllHidesThePill() {
        const s = make()
        s.vf.hwMaxZoom = 1
        verify(!s.canZoom)
        verify(!find(s, "zoomPill").visible)
        s.setZoom(3)
        tryVerify(function () { return Math.abs(s.zoom - 1) < 0.01 }, 3000)
    }

    function test_singleCameraNoFlashDimsControls() {
        const s = make()
        s.vf.canFlip = false
        s.vf.flashSupported = false
        tryCompare(find(s, "flipButton"), "opacity", 0.35, 1000)
        tryCompare(find(s, "flashButton"), "opacity", 0.35, 1000)
        mouseClick(find(s, "flipButton"))
        wait(300)
        verify(!s.front)
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "off")
    }
}
