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

    // Text of the first Text child (labels inside zoom buttons).
    function findText(item) {
        for (let i = 0; i < item.children.length; ++i) {
            const c = item.children[i]
            if (c.text !== undefined && c.font !== undefined)
                return c.text
            const r = findText(c)
            if (r !== null)
                return r
        }
        return null
    }

    // Aspect, timer and grid live in the options strip: open it first.
    function tapOption(s, name) {
        if (!s.optionsOpen) {
            s.setOptionsOpen(true)
            tryVerify(function () { return find(s, "optionsStrip").opacity > 0.99 }, 2000)
        }
        mouseClick(find(s, name))
    }

    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 12)
        mouseRelease(item, x1, y1)
    }

    MediaStore { id: settingsStore }
    // Settings persist per process: every test starts from the defaults.
    function init() {
        settingsStore.clearSettings()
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
        tryVerify(function () { return Math.abs(frame.height - 524) < 1 && Math.abs(frame.y - 60) < 1 }, 3000)
        // Video sits left of Photo: swipe right from Photo.
        drag(s, 100, 300, 300, 300)
        tryCompare(s, "mode", "video", 3000)
        tryVerify(function () { return Math.abs(frame.height - 699) < 1 }, 3000)
        tryCompare(frame, "y", 0, 3000)
        // Past the first mode: it stays.
        drag(s, 100, 300, 300, 300)
        wait(300)
        compare(s.mode, "video")
        drag(s, 300, 300, 100, 300)
        tryCompare(s, "mode", "photo", 3000)
        tryVerify(function () { return Math.abs(frame.height - 524) < 1 }, 3000)
        // Past the last mode (Photo): it stays.
        drag(s, 300, 300, 100, 300)
        wait(300)
        compare(s.mode, "photo")
    }

    function test_modeOrderAndLabels() {
        const s = make()
        const v = find(s, "mode_video"), p = find(s, "mode_photo")
        verify(v && p)
        verify(v.x < p.x)
        verify(find(s, "mode_square") === null)
        // Content-sized: the gap between the labels' texts is the same whatever their widths.
        verify(Math.abs((p.x + 8) - (v.x + v.width - 8) - 26) < 2)
    }

    function test_tapLabelSelectsMode() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        mouseClick(find(s, "mode_photo"))
        tryCompare(s, "mode", "photo", 2000)
    }

    function test_aspectCyclesFrameHeights() {
        const s = make()
        const frame = find(s, "frame")
        compare(s.aspect, "4:3")
        tapOption(s, "aspectButton")
        compare(s.aspect, "1:1")
        tryVerify(function () { return Math.abs(frame.height - 393) < 1 && Math.abs(frame.y - 125.5) < 1 }, 3000)
        tapOption(s, "aspectButton")
        compare(s.aspect, "16:9")
        tryVerify(function () { return Math.abs(frame.height - 699) < 1 && Math.abs(frame.y) < 1 }, 3000)
        verify(find(s, "bottomScrim").visible)
        tapOption(s, "aspectButton")
        compare(s.aspect, "4:3")
        tryVerify(function () { return Math.abs(frame.height - 524) < 1 && Math.abs(frame.y - 60) < 1 }, 3000)
        // The old Square mode is an alias for Photo + 1:1.
        s.setMode("square")
        compare(s.mode, "photo")
        compare(s.aspect, "1:1")
    }

    function test_modeSwitchFreezesTheFrame() {
        const s = make()
        const freeze = find(s, "freezeFrame")
        verify(!freeze.visible)
        mouseClick(find(s, "mode_video"))
        tryVerify(function () { return freeze.visible }, 1000)
        // ... and goes back to live (150..600 ms + fade).
        tryVerify(function () { return !freeze.visible }, 2000)
    }

    function test_settingsSurviveRecreatingTheScreen() {
        let s = make()
        tapOption(s, "aspectButton")
        tapOption(s, "gridButton")
        tapOption(s, "timerButton")
        mouseClick(find(s, "flashButton"))
        s.destroy()
        wait(50)
        s = make()
        compare(s.aspect, "1:1")
        verify(s.grid)
        compare(s.timerSeconds, 3)
        compare(s.flash, "auto")
        compare(s.mode, "photo")
    }

    function test_controlsAreAccessible() {
        const s = make()
        const shutter = find(s, "shutter")
        compare(shutter.Accessible.role, Accessible.Button)
        compare(shutter.Accessible.name, "Take photo")
        const flash = find(s, "flashButton")
        compare(flash.Accessible.role, Accessible.Button)
        compare(flash.Accessible.name, "Flash")
    }

    function test_optionsCycle() {
        const s = make()
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "auto")
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "on")
        mouseClick(find(s, "flashButton"))
        compare(s.flash, "off")
        tapOption(s, "timerButton")
        compare(s.timerSeconds, 3)
        tapOption(s, "timerButton")
        compare(s.timerSeconds, 10)
        tapOption(s, "timerButton")
        compare(s.timerSeconds, 0)
        const grid = find(s, "gridOverlay")
        verify(!grid.visible)
        tapOption(s, "gridButton")
        verify(s.grid)
        tryVerify(function () { return grid.visible && grid.opacity > 0.99 }, 2000)
        tapOption(s, "gridButton")
        tryVerify(function () { return !grid.visible }, 2000)
    }

    // Swipe up on the frame opens the strip over the mode strip; the chevron toggles it; swipe
    // down and the shutter close it. Video offers only the torch and the grid.
    function test_optionsStripOpensAndCloses() {
        const s = make()
        const strip = find(s, "optionsStrip"), modes = find(s, "modeCarousel")
        verify(!strip.open && !strip.visible)
        drag(s, 196, 420, 196, 360)
        tryCompare(strip, "open", true, 1000)
        tryVerify(function () { return strip.opacity > 0.99 && modes.opacity < 0.01 }, 2000)
        verify(!modes.enabled)
        compare(find(find(s, "timerButton"), "caption").text, "Off")
        mouseClick(find(s, "timerButton"))
        compare(find(find(s, "timerButton"), "caption").text, "3s")
        verify(find(s, "timerStatus").visible)
        mouseClick(find(s, "timerButton"))
        mouseClick(find(s, "timerButton"))
        compare(s.timerSeconds, 0)
        // a swipe down closes it
        drag(s, 196, 360, 196, 430)
        tryCompare(strip, "open", false, 1000)
        tryVerify(function () { return modes.opacity > 0.99 && !strip.visible }, 2000)
        // the chevron opens it, the shutter closes it
        mouseClick(find(s, "optionsButton"))
        verify(strip.open)
        mouseClick(find(s, "shutter"))
        verify(!strip.open)
        // video: torch + grid only
        s.setMode("video")
        tryCompare(s, "mode", "video", 2000)
        mouseClick(find(s, "optionsButton"))
        tryVerify(function () { return strip.opacity > 0.99 }, 2000)
        verify(find(s, "flashOption").visible)
        verify(find(s, "gridButton").visible)
        verify(!find(s, "timerButton").visible)
        verify(!find(s, "aspectButton").visible)
        compare(find(find(s, "flashOption"), "caption").text, "Off")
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

    // Between presets the lower button shows the live value; above 2 the 2 button takes over.
    function test_zoomLabelShowsLiveValue() {
        const s = make()
        s.setZoom(1.4)
        tryVerify(function () { return Math.abs(s.zoom - 1.4) < 0.01 }, 3000)
        const b1 = find(s, "zoom1"), b2 = find(s, "zoom2")
        compare(findText(b1), "1.4\u00D7")
        compare(findText(b2), "2")
        s.setZoom(3)
        tryVerify(function () { return Math.abs(s.zoom - 3) < 0.01 }, 3000)
        compare(findText(b1), "1")
        compare(findText(b2), "3\u00D7")
    }

    // Long press on the capsule opens the dial; dragging 120 pt left doubles the zoom (log
    // mapping); the dial hides dialHoldMs after the finger lifts.
    function test_zoomDialLongPressAndDrag() {
        const s = make()
        s.dialHoldMs = 300
        const pill = find(s, "zoomPill"), dial = find(s, "zoomDial")
        verify(!dial.visible)
        const c = pill.mapToItem(tc, pill.width / 2, pill.height / 2)
        mousePress(tc, c.x, c.y)
        wait(450)
        tryVerify(function () { return dial.visible && s.dialShown }, 2000)
        for (let i = 1; i <= 12; ++i)
            mouseMove(tc, c.x - 10 * i, c.y, 16)
        tryVerify(function () { return Math.abs(s.zoom - 2) < 0.05 }, 1000, "zoom " + s.zoom)
        mouseRelease(tc, c.x - 120, c.y)
        verify(dial.visible)
        tryVerify(function () { return !dial.visible }, 3000)
        verify(Math.abs(s.zoom - 2) < 0.05)
        // a sideways drag that starts on the capsule opens it too; past the top it rubber-bands
        // and springs back to the maximum
        mousePress(tc, c.x, c.y)
        for (let i = 1; i <= 30; ++i)
            mouseMove(tc, c.x - 10 * i, c.y, 10)
        verify(s.dialShown)
        verify(s.zoom > 8 && s.zoom < 8 * Math.SQRT2 + 0.01, "zoom " + s.zoom)
        mouseRelease(tc, c.x - 300, c.y)
        tryVerify(function () { return Math.abs(s.zoom - 8) < 0.01 }, 3000)
        // a plain tap on a preset still just jumps there
        tryVerify(function () { return !dial.visible }, 3000)
        mouseClick(find(s, "zoom1"))
        tryVerify(function () { return Math.abs(s.zoom - 1) < 0.01 }, 3000)
        verify(!s.dialShown)
    }

    function test_tapToFocusShowsSquare() {
        const s = make()
        const sq = find(s, "focusSquare")
        compare(sq.opacity, 0)
        mouseClick(find(s, "frame"), 120, 200)
        tryVerify(function () { return sq.opacity > 0.9 }, 1000)
        verify(Math.abs(sq.x + sq.width / 2 - 120) < 1)
        verify(Math.abs(sq.y + sq.height / 2 - 200) < 1)
        // dims after 1.2 s, gone after 4 s
        tryVerify(() => sq.dimmed, 2000)
        tryCompare(sq, "opacity", 0, 6000)
    }

    // Tap, then a vertical drag anywhere in the frame sets the exposure: 56 pt up is +1 EV.
    function test_exposureDrag() {
        const s = make()
        const frame = find(s, "frame")
        mouseClick(frame, 120, 200)
        tryVerify(() => s.focusShown, 1000)
        compare(s.exposureBias, 0)
        const sun = find(s, "exposureSun")
        const sunY = sun.y
        mousePress(frame, 250, 400)
        for (let i = 1; i <= 8; ++i)
            mouseMove(frame, 250, 400 - 7 * i, 20)
        mouseRelease(frame, 250, 344)
        verify(Math.abs(s.exposureBias - 1.0) < 0.05, "EV " + s.exposureBias)
        compare(s.vf.exposureBias, s.exposureBias)
        verify(Math.abs(sun.y - (sunY - 28)) < 2, "the sun moved 28 pt up")
        // the square did not move
        verify(Math.abs(find(s, "focusSquare").x + 36 - 120) < 1)
        // clamped to +-2 EV
        mousePress(frame, 250, 480)
        for (let i = 1; i <= 10; ++i)
            mouseMove(frame, 250, 480 - 40 * i, 20)
        mouseRelease(frame, 250, 80)
        compare(s.exposureBias, 2)
        // a mode change resets it
        s.setMode("video")
        tryCompare(s, "mode", "video", 2000)
        compare(s.exposureBias, 0)
        compare(s.vf.exposureBias, 0)
    }

    // Long press locks focus and exposure (badge); a tap elsewhere unlocks.
    function test_longPressLocks() {
        const s = make()
        const frame = find(s, "frame")
        const badge = find(s, "lockBadge")
        verify(!badge.visible)
        mousePress(frame, 200, 300)
        wait(700)
        mouseRelease(frame, 200, 300)
        compare(s.locked, true)
        compare(s.vf.locked, true)
        tryVerify(() => badge.visible && badge.opacity > 0.9, 1000)
        // stays through a capture and after the focus timeout
        mouseClick(find(s, "shutter"))
        wait(4600)
        compare(s.locked, true)
        verify(find(s, "focusSquare").opacity > 0.4)
        mouseClick(frame, 100, 150)
        compare(s.locked, false)
        compare(s.vf.locked, false)
        tryVerify(() => !badge.visible, 1000)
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

    function test_emptyThumbnailDoesNothing() {
        const s = make()
        compare(s.store.latest.toString(), "")
        verify(!find(s, "thumbnailImage").visible)
        mouseClick(find(s, "thumbnail"))
        wait(100)
        verify(!find(s, "captureReview").open)
    }

    function takeAndOpenReview(s) {
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.latest.toString() !== "" }, 5000)
        tryCompare(find(s, "thumbnailImage"), "status", Image.Ready, 3000)
        wait(400)
        mouseClick(find(s, "thumbnail"))
        const r = find(s, "captureReview")
        tryCompare(r, "open", true, 1000)
        tryVerify(function () { return r.progress > 0.99 }, 3000)
        return r
    }

    function test_reviewOpensOnThumbnail() {
        const s = make()
        const r = takeAndOpenReview(s)
        verify(r.visible)
        compare(r.count, 1)
        compare(r.currentUrl, s.store.latest)
        // The hand-off stays inside the app: nothing is launched.
        compare(s.store.lastOpened.toString(), "")
        // Done flies it back.
        mouseClick(find(s, "reviewDone"))
        compare(r.open, false)
        tryVerify(function () { return !r.visible }, 3000)
    }

    function test_reviewSwipeDownCloses() {
        const s = make()
        const r = takeAndOpenReview(s)
        mousePress(s, 196, 360)
        for (let i = 1; i <= 8; ++i)
            mouseMove(s, 196, 360 + 25 * i, 80)
        mouseRelease(s, 196, 560)
        tryCompare(r, "open", false, 2000)
        tryVerify(function () { return !r.visible }, 3000)
        verify(find(s, "thumbnail").visible)
    }

    function test_reviewSmallDragSpringsBack() {
        const s = make()
        const r = takeAndOpenReview(s)
        mousePress(s, 196, 360)
        for (let i = 1; i <= 6; ++i)
            mouseMove(s, 196, 360 + 8 * i, 80)
        wait(200)
        mouseRelease(s, 196, 408)
        wait(800)
        verify(r.open)
        tryCompare(r, "dragging", false, 2000)
    }

    // ---- lifecycle: the sensor only runs while the app is in front (biometrics spec CA-1) ----

    // xdg-shell `suspended` / application suspended: released at once, back at once.
    function test_suspendReleasesTheSensor() {
        const s = make()
        verify(s.running)
        verify(s.vf.streaming)
        s.activity.simulate("suspended", true)
        compare(s.running, false)
        compare(s.vf.streaming, false)
        compare(s.activity.reason, "suspended")
        s.activity.simulate("suspended", false)
        verify(s.running)
        verify(s.vf.streaming)
    }

    // A window the compositor no longer shows (no frame callbacks, screen off): released after the
    // debounce, so a short hiccup does not restart the sensor.
    function test_unexposedWindowReleasesAfterDelay() {
        const s = make()
        s.activity.unexposedDelay = 300
        s.activity.simulate("exposed", false)
        verify(s.running, "a short gap keeps the camera running")
        tryCompare(s, "running", false, 2000)
        compare(s.activity.reason, "unexposed")
        compare(s.vf.streaming, false)
        s.activity.simulate("exposed", true)
        verify(s.running)
        // A gap shorter than the delay never stops it.
        s.activity.simulate("exposed", false)
        wait(100)
        s.activity.simulate("exposed", true)
        wait(400)
        verify(s.running)
    }

    // Focus moving away (home screen, lock screen) stops the camera, but only once the window was
    // active: a compositor that never activates windows must not leave it dark.
    function test_focusLossStopsOnlyAfterBeingActive() {
        const s = make()
        s.activity.inactiveDelay = 200
        s.activity.simulate("active", false)
        s.activity.forgetActivation()               // as if never active
        wait(400)
        verify(s.running)
        s.activity.simulate("active", true)
        verify(s.activity.everActive)
        s.activity.simulate("active", false)
        tryCompare(s, "running", false, 2000)
        compare(s.activity.reason, "inactive")
        s.activity.simulate("active", true)
        verify(s.running)
    }

    // System suspend and the hidden window stop it too.
    function test_sleepAndHiddenRelease() {
        const s = make()
        s.activity.simulate("sleep", true)
        compare(s.running, false)
        s.activity.simulate("sleep", false)
        verify(s.running)
        s.activity.simulate("hidden", true)
        compare(s.running, false)
        compare(s.activity.reason, "hidden")
        s.activity.simulate("hidden", false)
        verify(s.running)
    }

    // Going to the background while recording finalises the file and releases the sensor.
    function test_suspendWhileRecordingSavesTheVideo() {
        const s = make()
        s.setMode("video")
        tryCompare(s, "mode", "video", 2000)
        wait(300)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        s.activity.simulate("suspended", true)
        compare(s.recording, false)
        compare(s.vf.streaming, false)
        tryVerify(function () { return s.store.videos().length === 1 }, 3000)
        s.activity.simulate("suspended", false)
    }

    // Two-finger pinch about (cx, cy): the fingers start `d0` apart and end `d1` apart.
    function pinchTouch(item, cx, cy, d0, d1, steps) {
        const te = touchEvent(item)
        te.press(0, item, cx - d0 / 2, cy).press(1, item, cx + d0 / 2, cy).commit()
        for (let i = 1; i <= steps; ++i) {
            const d = d0 + (d1 - d0) * i / steps
            te.move(0, item, cx - d / 2, cy).move(1, item, cx + d / 2, cy).commit()
            wait(16)
        }
        te.release(0, item, cx - d1 / 2, cy).release(1, item, cx + d1 / 2, cy).commit()
    }

    // The review page zooms with a pinch (PinchHandler; the pager must not take the spread for a
    // page swipe) and rubber-bands back from below 1x.
    function test_reviewPinchZooms() {
        const s = make()
        const r = takeAndOpenReview(s)
        const pager = find(s, "reviewPager")
        const page = pager.currentItem
        verify(page)
        tryVerify(function () { return r.heroMode === false }, 3000)
        pinchTouch(s, 196, 400, 60, 240, 8)
        tryVerify(function () { return page.zoomed }, 3000)
        verify(page.zoom > 1.2, "spread zooms in, got " + page.zoom)
        compare(pager.currentIndex, 0)
        verify(r.open)
        page.resetZoom()
        tryVerify(function () { return !page.zoomed }, 2000)
        pinchTouch(s, 196, 400, 240, 60, 8)
        tryVerify(function () { return Math.abs(page.zoom - 1) < 0.02 }, 3000)
        verify(r.open)
    }

    function test_reviewPagesNewestFirst() {
        const s = make()
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.photos().length === 1 }, 5000)
        wait(1100)                                  // distinct modification times
        mouseClick(find(s, "shutter"))
        tryVerify(function () { return s.store.photos().length === 2 }, 5000)
        wait(400)
        const r = takeAndOpenReviewNoShot(s)
        compare(r.count, 2)
        compare(r.index, 0)
        compare(r.currentUrl, s.store.latest)
        const pager = find(s, "reviewPager")
        pager.currentIndex = 1
        compare(r.index, 1)
        verify(r.currentUrl !== s.store.latest)
    }
    function takeAndOpenReviewNoShot(s) {
        mouseClick(find(s, "thumbnail"))
        const r = find(s, "captureReview")
        tryCompare(r, "open", true, 1000)
        tryVerify(function () { return r.progress > 0.99 }, 3000)
        return r
    }

    function test_reviewDelete() {
        const s = make()
        const r = takeAndOpenReview(s)
        mouseClick(find(s, "reviewDelete"))
        const sheet = find(s, "reviewDeleteSheet")
        tryCompare(sheet, "presented", true, 1000)
        wait(400)
        mouseClick(find(sheet, "action0"))
        tryCompare(s.store, "latest", "", 2000)
        compare(s.store.photos().length, 0)
        // Nothing left: the review closes.
        tryCompare(r, "open", false, 1000)
        tryVerify(function () { return !r.visible }, 3000)
    }

    function test_videoCaptureGetsAPosterFrame() {
        const s = make()
        mouseClick(find(s, "mode_video"))
        tryCompare(s, "mode", "video", 2000)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", true, 2000)
        wait(300)
        mouseClick(find(s, "shutter"))
        tryCompare(s, "recording", false, 2000)
        tryVerify(function () { return s.store.latestIsVideo && s.store.latestPreview.toString() !== "" }, 3000)
        verify(s.store.latestPreview.toString().indexOf("/.posters/") > 0)
        tryCompare(find(s, "thumbnailImage"), "status", Image.Ready, 3000)
    }

    function test_selfTimerCountsDownThenCaptures() {
        const s = make()
        tapOption(s, "timerButton")     // 3 s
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
        tapOption(s, "timerButton")
        mouseClick(find(s, "shutter"))
        compare(s.countdown, 3)
        mouseClick(find(s, "shutter"))
        compare(s.countdown, 0)
        wait(1200)
        compare(s.store.latest.toString(), "")
    }

    function test_squarePhotoIsSquare() {
        const s = make()
        s.setAspect("1:1")
        compare(s.aspect, "1:1")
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

    // Photo mode: holding the shutter records a clip at the photo framing; letting go saves it.
    function test_holdRecordsInPhotoMode() {
        const s = make()
        compare(s.mode, "photo")
        const frameH = find(s, "frame").height
        const sh = find(s, "shutter")
        const p = sh.mapToItem(s, sh.width / 2, sh.height / 2)
        mousePress(s, p.x, p.y)
        wait(500)
        compare(s.recording, true)
        compare(s.holdRecording, true)
        compare(s.mode, "photo")
        compare(find(s, "frame").height, frameH)       // no aspect change
        tryVerify(() => find(s, "lockTarget").visible, 1000)
        verify(!find(s, "stillButton").visible)
        mouseRelease(s, p.x, p.y)
        tryCompare(s, "recording", false, 2000)
        verify(!s.holdRecording)
        tryVerify(() => s.store.latestIsVideo, 3000)
        // a short press is still a photo
        mouseClick(sh)
        tryVerify(() => !s.store.latestIsVideo, 3000)
        verify(!s.recording)
    }

    // Sliding to the lock target keeps the recording going after the finger lifts; the shutter
    // stops it and a still button takes photos meanwhile.
    function test_holdSlideLocks() {
        const s = make()
        const sh = find(s, "shutter")
        const lock = find(s, "lockTarget")
        const p = sh.mapToItem(s, sh.width / 2, sh.height / 2)
        const target = lock.mapToItem(s, lock.width / 2, lock.height / 2)
        mousePress(s, p.x, p.y)
        wait(500)
        compare(s.recording, true)
        for (let i = 1; i <= 8; ++i)
            mouseMove(s, p.x + (target.x - p.x) * i / 8, p.y, 30)
        verify(s.holdLocked)
        mouseRelease(s, target.x, p.y)
        wait(200)
        compare(s.recording, true)
        tryVerify(() => find(s, "stillButton").visible, 1000)
        verify(!find(s, "lockTarget").visible)
        const count = s.store.captures().length
        mouseClick(find(s, "stillButton"))
        tryVerify(() => s.store.captures().length > count, 3000)
        compare(s.recording, true)
        mouseClick(sh)                                // stop
        tryCompare(s, "recording", false, 2000)
        tryVerify(() => s.store.latestIsVideo, 3000)
        verify(!s.holdLocked && !s.holdRecording)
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
        s.setAspect("1:1")
        tryVerify(function () { return Math.abs(find(s, "frame").height - 393) < 1 }, 3000)
        s.takePhoto()                                  // square, tracked per request
        s.setAspect("4:3")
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
        tapOption(s, "timerButton")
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

    SignalSpy { id: openedSpy; signalName: "opened" }

    // A carrier's QR code in the picture: the offer appears, a tap hands the code over, it goes with the code.
    function test_esimCodeIsOffered() {
        const s = make()
        const scanner = findChild(s, "codeScanner")   // not an Item
        const pill = find(s, "esimPill")
        openedSpy.target = scanner
        openedSpy.clear()
        tryCompare(scanner, "active", true, 3000)
        compare(pill.visible, false)
        scanner.report("https://example.com")
        compare(pill.shown, false)
        scanner.report("LPA:1$smdp.example.com$ABC-123")
        tryCompare(pill, "opacity", 1, 3000)
        mouseClick(pill)
        compare(openedSpy.count, 1)
        compare(openedSpy.signalArguments[0][0], "LPA:1$smdp.example.com$ABC-123")
        s.setMode("video")                  // only looked for while taking photos
        tryCompare(scanner, "active", false, 3000)
        compare(pill.shown, false)
        openedSpy.target = null
    }
}
