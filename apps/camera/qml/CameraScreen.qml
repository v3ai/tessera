// CameraScreen - the whole app: viewfinder, top options, zoom pill, mode carousel, shutter row,
// and the in-app capture review behind the last-capture thumbnail.
//
// The camera chrome is black in light and dark alike (the viewfinder is the content); only the
// accents (yellow = on, red = recording) come from KitTheme.
import QtQuick
import QtQuick.Shapes
import Tessera.Kit
import TesseraApp.Camera

Item {
    id: root
    objectName: "cameraScreen"

    readonly property MediaStore store: mediaStore
    readonly property string mode: carousel.modes[carousel.currentIndex].id
    // Photo frame shape: "4:3" (default), "1:1", "16:9". Video is always 9:16. Persisted.
    property string aspect: "4:3"
    readonly property var aspects: ["4:3", "1:1", "16:9"]
    property bool front: false
    property string flash: "off"           // "off" | "auto" | "on"
    property int timerSeconds: 0           // 0 | 3 | 10
    property bool grid: false
    property real zoom: 1
    property int countdown: 0              // > 0 while the self-timer runs
    readonly property bool recording: vf ? vf.recording : false
    property int recSeconds: 0
    // Hold-to-record in Photo mode (a press on the shutter held >= 350 ms): records at the photo
    // framing; sliding to the lock target keeps recording after the finger lifts.
    property bool holdRecording: false
    property bool holdLocked: false
    property real holdProgress: 0          // 0..1 of the way to the lock target
    // The sensor only streams while the app is really in front (AppActivity: suspended, hidden,
    // unexposed, focus gone for good, system sleep); otherwise it is released, so face unlock and
    // other apps can have it and the software ISP stops burning a core. The shell (or a test) can
    // also set `backgrounded` itself.
    property bool backgrounded: false
    // The software renderer cannot afford the live preview under the capture review.
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    readonly property bool running: !backgrounded
                                     && !(review.open && software)
                                     && activityObj.foreground
    readonly property AppActivity activity: activityObj
    // Which camera path is in use: "mock", "qt" (Qt Multimedia), "libcamera" / "pipewire" (own
    // GStreamer pipeline), "test" (own pipeline on a test source) or "none".
    property string backend: ""
    readonly property CameraSources sources: cameraSources
    readonly property var vf: viewfinderLoader.item
    readonly property bool cameraReady: vf ? vf.available : false
    readonly property string message: toast.text

    // Frame geometry per mode / aspect (springs between them): 4:3 under the 60 pt top bar, 1:1
    // centred in the 4:3 area, 16:9 photo and video top-aligned and tall (the bottom chrome then
    // overlays the frame on a scrim).
    readonly property real controlsHeight: 222
    readonly property real topBarHeight: KitTheme.safeTop + 60   // the bar sits below the status bar
    readonly property real photoHeight: Math.min(width * 4 / 3, height - controlsHeight - topBarHeight)
    readonly property real tallHeight: Math.min(width * 16 / 9, height)
    readonly property bool tallFrame: mode === "video" || aspect === "16:9"
    readonly property real frameTargetY: tallFrame ? 0 : (aspect === "1:1" ? topBarHeight + (photoHeight - width) / 2 : topBarHeight)
    readonly property real frameTargetH: tallFrame ? tallHeight : (aspect === "1:1" ? width : photoHeight)
    // Portrait h / w of what is saved: the crop applied to photos after capture.
    readonly property real captureAspect: aspect === "1:1" ? 1 : (aspect === "16:9" ? 16 / 9 : 0)
    readonly property real shutterCenterY: height - KitTheme.safeBottom - 18 - shutter.height / 2

    // Index (0 = Video, 1 = Photo) or id. "square" is the old Square mode: Photo with the 1:1
    // aspect (kept for one release so older scripts keep working).
    function setMode(m) {
        if (m === "square") {
            carousel.select(carousel.indexOf("photo"))
            setAspect("1:1")
            return
        }
        carousel.select(typeof m === "string" ? carousel.indexOf(m) : m)
    }
    function setAspect(a) {
        if (aspects.indexOf(a) < 0 || a === aspect)
            return
        freezeFrame()
        aspect = a
        store.setSetting("aspect", a)
    }
    function cycleAspect() {
        setAspect(aspects[(aspects.indexOf(aspect) + 1) % aspects.length])
        KitHaptics.selection()
    }
    function setZoom(z) {
        const hi = vf ? vf.maxZoom : 1
        const lo = vf ? vf.minZoom : 1
        zoom = Math.max(lo, Math.min(hi, z))
    }
    // Zoom is only offered when the backend can do at least 2x (hardware, or digital for stills).
    readonly property bool canZoom: cameraReady && vf.maxZoom >= 2
    // ---- zoom dial ----
    // Presets offered in the capsule: 1 always, 2 when the backend reaches it.
    readonly property var zoomPresets: canZoom ? [1, 2] : [1]
    property int dialHoldMs: 1500           // how long the dial stays after the last touch
    readonly property real dialPtPerStop: 120   // drag distance that doubles / halves the zoom
    readonly property bool dialShown: _dialOpen
    readonly property bool zoomDialing: _dialDragging
    readonly property real dialMin: vf ? vf.minZoom : 1
    readonly property int dialTickCount: vf ? Math.min(400, Math.round((vf.maxZoom - vf.minZoom) / 0.1) + 1) : 1
    // Bottom edge of the zoom controls: the frame bottom, or above the mode strip over a tall frame.
    readonly property real zoomBaseline: Math.min(frame.y + frame.height, carousel.y - 4)
    property bool _dialOpen: false
    property bool _dialDragging: false
    property real _dialStartLog: 0
    function presetIndex(z) {
        let best = 0
        for (let i = 0; i < zoomPresets.length; ++i)
            if (z >= zoomPresets[i] - 0.05)
                best = i
        return best
    }
    function showZoomDial() {
        if (!canZoom)
            return
        _dialOpen = true
        dialHide.stop()
        dialSpring.animateTo(1, 0)
    }
    function hideZoomDial() {
        dialHide.stop()
        _dialOpen = false
        _dialDragging = false
        dialSpring.animateTo(0, 0)
    }
    function beginZoomDial() {
        if (!canZoom)
            return
        showZoomDial()
        _dialDragging = true
        _dialStartLog = Math.log(zoom) / Math.LN2
    }
    // dx: horizontal travel since the drag started; left zooms in.
    function moveZoomDial(dx) {
        if (!_dialDragging)
            return
        const lo = Math.log(vf.minZoom) / Math.LN2
        const hi = Math.log(vf.maxZoom) / Math.LN2
        let l = _dialStartLog - dx / dialPtPerStop
        if (l > hi)
            l = hi + KitMotion.rubberBand(l - hi, 0.5)
        else if (l < lo)
            l = lo + KitMotion.rubberBand(l - lo, 0.5)
        const before = zoom
        const after = Math.pow(2, l)
        for (const p of zoomPresets)
            if ((before - p) * (after - p) < 0 || (after === p && before !== p))
                KitHaptics.selection()
        zoom = after
    }
    function endZoomDial() {
        if (!_dialDragging && !_dialOpen)
            return
        _dialDragging = false
        setZoom(zoom)                       // springs back from the rubber band
        dialHide.restart()
    }

    // Video has no digital zoom: when the limit drops, pull back into range.
    Connections {
        target: root.vf
        function onMaxZoomChanged() { root.setZoom(root.zoom) }
    }
    onRunningChanged: if (!running) enterBackground()
    // Leaving the foreground: cancel the self-timer and finalise a running recording, so the file
    // is playable and the sensor is released.
    function enterBackground() {
        cancelCountdown()
        if (recording)
            stopVideo()
    }
    // Quit / destroy: stop the recorder and give it a moment to write the container index.
    function finalizeRecording() {
        cancelCountdown()
        if (!vf || !recording)
            return
        stopVideo()
        const t = Date.now()
        while (vf.recording && Date.now() - t < 1500)
            store.pump(20)
    }
    Connections {
        target: Qt.application
        function onAboutToQuit() { root.finalizeRecording() }
    }
    Component.onDestruction: finalizeRecording()
    function cycleFlash() {
        flash = flash === "off" ? "auto" : (flash === "auto" ? "on" : "off")
        store.setSetting("flash", flash)
        KitHaptics.selection()
    }
    function cycleTimer() {
        timerSeconds = timerSeconds === 0 ? 3 : (timerSeconds === 3 ? 10 : 0)
        store.setSetting("timer", timerSeconds)
        KitHaptics.selection()
    }
    // Options strip (flash, aspect, timer, grid) over the mode strip.
    property bool optionsOpen: false
    function setOptionsOpen(on) {
        if (on && (recording || countdown > 0))
            return
        if (optionsOpen === on)
            return
        optionsOpen = on
        optionsSpring.animateTo(on ? 1 : 0, 0)
        KitHaptics.selection()
    }
    function toggleGrid() {
        grid = !grid
        store.setSetting("grid", grid)
        KitHaptics.selection()
    }
    function flip() {
        if (flipping || recording)
            return
        KitHaptics.impact()
        flipSign = 1
        flipping = true
        flipSpring.animateTo(0)
    }
    function tick() { recSeconds += 1 }
    // Keeps the current frame up (dimmed) while the backend switches to a new configuration.
    function freezeFrame() {
        if (!cameraReady || !settled || !viewfinderLoader.item)
            return
        viewfinderLoader.grabToImage(function (result) {
            freezeImage.source = result.url
            freezeS.snapTo(1)
            thaw.restart()
        })
    }
    // Pop the thumbnail in with the new capture.
    function openReview() {
        if (review.open || root.store.latest.toString() === "")
            return
        KitHaptics.selection()
        review.show()
    }
    function popThumbnail() {
        thumbPop.snapTo(0)
        thumbPop.animateTo(1, 0)
    }
    // ---- focus / exposure ----
    property real exposureBias: 0          // EV, -2 .. +2
    property bool locked: false            // focus + exposure lock (long press)
    readonly property bool focusShown: focusSquare.opacity > 0.01
    function setExposure(ev) {
        const c = KitMotion.clamp(ev, -2, 2)
        if ((exposureBias < 0 && c >= 0) || (exposureBias > 0 && c <= 0))
            KitHaptics.selection()
        exposureBias = c
        if (vf && vf.setExposureBias)
            vf.setExposureBias(c)
    }
    function setLocked(on) {
        if (locked === on)
            return
        locked = on
        if (vf && vf.setLocked)
            vf.setLocked(on)
    }
    // Tap: focus + metering at (x, y) in frame coordinates; a new point resets EV and the lock.
    function focusAtPoint(x, y) {
        placeFocusSquare(x, y)
        setLocked(false)
        setExposure(0)
        focusSpring.snapTo(1.4)
        focusSpring.animateTo(1, 0)
        KitHaptics.selection()
        if (vf)
            vf.focusAt(x, y)
    }
    function lockAtPoint(x, y) {
        placeFocusSquare(x, y)
        setExposure(0)
        if (vf)
            vf.focusAt(x, y)
        setLocked(true)
        // larger, then pulses back (bouncy overshoot)
        focusSpring.snapTo(1.25)
        focusSpring.animateTo(1, 3)
        KitHaptics.impact()
    }
    function placeFocusSquare(x, y) {
        focusSquare.x = KitMotion.clamp(x, 0, frame.width) - focusSquare.width / 2
        focusSquare.y = KitMotion.clamp(y, 0, frame.height) - focusSquare.height / 2
        focusSquare.opacity = 1
        focusSquare.dimmed = false
        focusDim.restart()
        focusHide.restart()
    }
    // Interaction keeps the square up.
    function touchFocus() {
        focusSquare.dimmed = false
        focusDim.restart()
        focusHide.restart()
    }
    Timer { id: focusDim; interval: 1200; onTriggered: focusSquare.dimmed = true }
    Timer {
        id: focusHide
        interval: 4000
        onTriggered: if (!root.locked && !exposureDrag.active) focusSquare.opacity = 0
    }
    onModeChanged: { setExposure(0); setLocked(false); hideZoomDial(); setOptionsOpen(false) }
    onFrontChanged: { setExposure(0); setLocked(false); hideZoomDial() }
    function showMessage(text) {
        toast.text = text
        toastHide.restart()
    }

    // The shutter: photo, or start / stop of a recording; with a self-timer it counts down first.
    function shutterTap() {
        if (!cameraReady)
            return
        setOptionsOpen(false)
        if (countdown > 0) {
            cancelCountdown()
            return
        }
        if (recording) {
            stopVideo()
            return
        }
        if (timerSeconds > 0) {
            countdown = timerSeconds
            KitHaptics.selection()
            countTimer.restart()
            return
        }
        commit()
    }
    function cancelCountdown() {
        countTimer.stop()
        countdown = 0
    }
    function commit() {
        if (mode === "video")
            startVideo()
        else
            takePhoto()
    }
    function takePhoto() {
        const path = store.newPhotoPath()
        if (path === "") {
            showMessage("Cannot save to the Pictures folder")
            return
        }
        KitHaptics.impact()
        blinkS.snapTo(0.85)
        blinkS.animateTo(0, 0)
        // Per request: what to do with this file once it is saved (nothing when the backend
        // already wrote the finished photo: every extra pass is another JPEG generation).
        pending[path] = vf.finishesCaptures ? { aspect: 0, zoom: 1, rotation: 0 }
                                            : { aspect: captureAspect, zoom: vf.digitalZoom, rotation: vf.photoRotation || 0 }
        vf.capturePhoto(path)
    }
    function startVideo() {
        const path = store.newVideoPath(vf.videoExtension || "mp4")
        _recReserved = path
        if (path === "") {
            showMessage("Cannot save to the Videos folder")
            return
        }
        KitHaptics.impact(KitHaptics.Heavy)
        recSeconds = 0
        vf.startRecording(path)
        recTick.restart()
    }
    function stopVideo() {
        recTick.stop()
        KitHaptics.impact()
        vf.stopRecording()
    }

    property var pending: ({})             // path -> { aspect, zoom, rotation } of captures in flight
    property string _recReserved           // the name reserved for the recording in flight

    AppActivity {
        id: activityObj
        window: root.Window.window
    }
    CameraSources { id: cameraSources }

    property var _tried: []                // backends tried since the start / the last Retry
    function _loadViewfinder(kind) {
        // The one in use lets go of the camera before the next one opens it.
        if (vf && vf.release)
            vf.release()
        backend = kind
        _tried = _tried.concat([kind])
        if (kind === "mock")
            viewfinderLoader.setSource("MockViewfinder.qml", { ctl: root })
        else if (kind === "qt")
            viewfinderLoader.setSource("RealViewfinder.qml", { ctl: root })
        else
            viewfinderLoader.setSource("PipelineViewfinder.qml", { ctl: root, source: kind === "none" ? "" : kind })
    }
    // Tests: start on this backend instead of probing ("mock", "test", ...); set at creation.
    property string backendOverride: ""
    // Where the shareable camera log is written ("" = not written: mock mode, tests).
    property string logFile: ""
    function _startViewfinder(probeNow) {
        if (backendOverride !== "") {
            _loadViewfinder(backendOverride)
            return
        }
        if (store.useMockCamera) {
            _loadViewfinder("mock")
            return
        }
        // The probe blocks (the device monitor opens every camera): let the screen paint first.
        if (!probeNow) {
            probeStart.start()
            return
        }
        // Only now does anything look at the real cameras (never in mock mode).
        logFile = sources.enableLogFile()
        sources.probe()
        _loadViewfinder(sources.backend)
        // No camera yet: the PipeWire node / libcamera device may come up a moment after login.
        if (sources.backend === "none" && sources.cameraMayAppear())
            probeRetry.start()
    }
    Timer {
        id: probeStart
        objectName: "probeStart"
        interval: 50
        onTriggered: root._startViewfinder(true)
    }
    Timer {
        id: probeRetry
        objectName: "probeRetry"
        interval: 1500
        repeat: true
        property int left: 4
        onTriggered: {
            root.sources.reprobe()
            if (root.sources.backend !== "none") {
                stop()
                root.sources.log("camera: found a camera on probe retry, backend " + root.sources.backend)
                root._loadViewfinder(root.sources.backend)
            } else if (--left <= 0) {
                stop()
            }
        }
    }
    // The backend in use does not work here (every attempt of the own pipeline failed, or Qt
    // Multimedia errored / gave no frame): the next one that was not tried yet, else the error screen.
    Connections {
        target: root.vf
        function onBackendFailed(message) {
            const next = root.sources.fallback
            if (next !== "" && root._tried.indexOf(next) < 0 && !root.recording && root.backendOverride === "") {
                root.sources.log("camera: backend " + root.backend + " failed (" + message + "), trying " + next)
                root._loadViewfinder(next)
            } else {
                root.sources.log("camera: backend " + root.backend + " failed (" + message + "), nothing left to try")
            }
        }
    }
    // Retry on the error screen: look for cameras again and start over from the first backend.
    function retryCamera() {
        if (backendOverride !== "" || store.useMockCamera) {
            _tried = [backend]
            if (vf)
                vf.retry()
            return
        }
        sources.log("camera: retry asked")
        _tried = []
        sources.reprobe()
        if (sources.backend !== backend || !vf)
            _loadViewfinder(sources.backend)
        else {
            _tried = [backend]
            vf.retry()
        }
    }
    readonly property string cameraError: vf && vf.errorText !== undefined ? vf.errorText : ""
    readonly property bool cameraStarting: probeStart.running || probeRetry.running || (!!vf && vf.starting === true)

    clip: true

    MediaStore { id: mediaStore }

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    // ---- viewfinder frame ----
    Item {
        id: frame
        objectName: "frame"
        width: parent.width
        y: root.frameTargetY
        height: root.frameTargetH
        clip: true
        Behavior on y { enabled: root.settled; KitSpringBehavior { preset: KitMotion.smooth } }
        Behavior on height { enabled: root.settled; KitSpringBehavior { preset: KitMotion.smooth } }

        Loader {
            id: viewfinderLoader
            objectName: "viewfinder"
            anchors.fill: parent
            transform: Rotation {
                origin.x: viewfinderLoader.width / 2
                origin.y: viewfinderLoader.height / 2
                axis { x: 0; y: 1; z: 0 }
                angle: root.flipSign * (1 - root.flipX) * 90
            }
            onLoaded: item.ctl = root
            onStatusChanged: if (status === Loader.Error) root.loadFailed = true
        }

        // Mode / aspect switch: the last frame stays up, dimmed (the software renderer has no blur),
        // while the frame springs to its new shape; it cross-fades back to live once the backend
        // runs the new configuration (150..600 ms).
        Item {
            id: freeze
            objectName: "freezeFrame"
            anchors.fill: parent
            opacity: freezeS.value
            visible: opacity > 0.01
            readonly property bool active: freezeS.target > 0.5
            Image {
                id: freezeImage
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                cache: false
            }
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: 0.6
            }
            KitSpring { id: freezeS; value: 0; preset: KitMotion.smooth; epsilon: 0.0005 }
            Timer {
                id: thaw
                interval: 350        // est.: the mock backend is ready at once, a real one in 150..600 ms
                onTriggered: freezeS.animateTo(0, 0)
            }
        }

        // Stands in for the blur of a built-in camera's flip.
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: (1 - root.flipX) * 0.7
            visible: opacity > 0.01
        }

        // Grid: rule of thirds.
        Item {
            id: gridOverlay
            objectName: "gridOverlay"
            anchors.fill: parent
            opacity: root.grid ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    x: frame.width * (index + 1) / 3
                    width: KitTheme.hairline * 2
                    height: frame.height
                    color: Qt.rgba(1, 1, 1, 0.45)
                }
            }
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    y: frame.height * (index + 1) / 3
                    height: KitTheme.hairline * 2
                    width: frame.width
                    color: Qt.rgba(1, 1, 1, 0.45)
                }
            }
        }

        // Tall frames (video, 16:9): the bottom chrome overlays the frame on a 60 % scrim.
        Rectangle {
            objectName: "bottomScrim"
            y: root.topBarHeight + root.photoHeight - frame.y
            width: parent.width
            height: Math.max(0, frame.height - y)
            color: "black"
            opacity: root.tallFrame ? 0.6 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
        }

        // Top scrim keeps the option icons readable over a bright full-screen frame.
        Rectangle {
            width: parent.width
            height: 110
            opacity: root.tallFrame ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0) }
            }
        }

        // Tap to focus / expose: the square dims after 1.2 s and goes after 4 s (stays while locked).
        Item {
            id: focusSquare
            objectName: "focusSquare"
            width: 72
            height: 72
            opacity: 0
            property bool dimmed: false
            Behavior on opacity { NumberAnimation { duration: KitMotion.slow } }
            scale: focusSpring.value
            KitSpring { id: focusSpring; response: 0.30; dampingFraction: 0.75; epsilon: 0.0005 }
            // the square itself dims; the exposure handle beside it stays bright
            Item {
                anchors.fill: parent
                opacity: focusSquare.dimmed ? 0.5 : 1
                Behavior on opacity { NumberAnimation { duration: KitMotion.slow } }
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: 1.5
                border.color: KitTheme.yellow
            }
            // Mid-edge ticks.
            Rectangle { color: KitTheme.yellow; width: 1.5; height: 7; anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top }
            Rectangle { color: KitTheme.yellow; width: 1.5; height: 7; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom }
            Rectangle { color: KitTheme.yellow; width: 7; height: 1.5; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left }
            Rectangle { color: KitTheme.yellow; width: 7; height: 1.5; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right }
            }
            // Exposure handle: a sun on a 112 pt line, 10 pt beside the square (left near the right
            // edge); 28 pt per EV. The line shows only while dragging.
            Item {
                id: exposureHandle
                objectName: "exposureHandle"
                readonly property bool leftSide: focusSquare.x + focusSquare.width + 10 + 24 > frame.width - 60
                x: leftSide ? -10 - width : focusSquare.width + 10
                y: (focusSquare.height - height) / 2
                width: 24
                height: 112
                readonly property real sunY: height / 2 - root.exposureBias * 28
                Rectangle {
                    x: (parent.width - width) / 2
                    width: 1
                    height: Math.max(0, exposureHandle.sunY - 14)
                    color: KitTheme.yellow
                    visible: exposureDrag.active
                }
                Rectangle {
                    x: (parent.width - width) / 2
                    y: exposureHandle.sunY + 14
                    width: 1
                    height: Math.max(0, exposureHandle.height - y)
                    color: KitTheme.yellow
                    visible: exposureDrag.active
                }
                KitIcon {
                    objectName: "exposureSun"
                    x: (parent.width - width) / 2
                    y: exposureHandle.sunY - height / 2
                    name: "sun"
                    size: 20
                    strokeWidth: 2
                    color: KitTheme.yellow
                }
            }
        }

        // Shutter blink: the frame goes black (85 %) at once and springs back. (A white flash reads
        // as a flash firing.)
        Rectangle {
            id: blink
            objectName: "shutterBlink"
            anchors.fill: parent
            color: "black"
            opacity: blinkS.value
            visible: opacity > 0.005
            KitSpring { id: blinkS; value: 0; preset: KitMotion.snappy; epsilon: 0.0005 }
        }

        // Self-timer countdown.
        Text {
            id: countText
            objectName: "countdownText"
            anchors.centerIn: parent
            visible: root.countdown > 0
            text: root.countdown
            font.family: KitTheme.displayFontFamily
            font.pixelSize: KitTheme.title3.pixelSize * 6
            font.weight: Font.Bold
            color: "white"
            style: Text.Outline
            styleColor: Qt.rgba(0, 0, 0, 0.35)
            scale: countSpring.value
            opacity: Math.min(1, 1.6 - countSpring.value * 0.6)
            KitSpring { id: countSpring; preset: KitMotion.bouncy; epsilon: 0.0005 }
        }

        // Gestures: tap focus, pinch zoom, horizontal swipe changes the mode.
        TapHandler {
            id: tapHandler
            longPressThreshold: 0.6
            onTapped: (point) => {
                if (root.cameraReady)
                    root.focusAtPoint(point.position.x, point.position.y)
            }
            onLongPressed: {
                if (root.cameraReady)
                    root.lockAtPoint(point.position.x, point.position.y)
            }
        }
        // Vertical drag anywhere in the frame while the square is up: exposure, 56 pt per EV.
        DragHandler {
            id: exposureDrag
            objectName: "exposureDrag"
            target: null
            xAxis.enabled: false
            yAxis.enabled: true
            maximumPointCount: 1
            enabled: root.focusShown && root.cameraReady
            property real startEV: 0
            onActiveChanged: {
                if (active)
                    startEV = root.exposureBias
                root.touchFocus()
            }
            onTranslationChanged: {
                if (!active)
                    return
                root.setExposure(startEV - translation.y / 56)
                root.touchFocus()
            }
        }
        // Vertical swipe when no focus square is up: up > 40 pt opens the options, down closes them.
        DragHandler {
            id: optionsSwipe
            objectName: "optionsSwipe"
            target: null
            xAxis.enabled: false
            yAxis.enabled: true
            maximumPointCount: 1
            enabled: !root.focusShown && root.cameraReady && !root.recording && root.countdown === 0
            property bool fired: false
            onActiveChanged: fired = false
            onTranslationChanged: {
                if (!active || fired)
                    return
                if (translation.y < -40 && !root.optionsOpen) {
                    fired = true
                    root.setOptionsOpen(true)
                } else if (translation.y > 40 && root.optionsOpen) {
                    fired = true
                    root.setOptionsOpen(false)
                }
            }
        }
        PinchHandler {
            id: pinch
            target: null
            property real startZoom: 1
            // The dial shows while pinching and lingers after.
            onActiveChanged: {
                if (active) {
                    startZoom = root.zoom
                    root.showZoomDial()
                } else if (root.dialShown) {
                    dialHide.restart()
                }
            }
            onActiveScaleChanged: if (active) root.setZoom(startZoom * activeScale)
        }
        DragHandler {
            id: swipe
            objectName: "modeSwipe"
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            maximumPointCount: 1
            enabled: !root.recording && root.countdown === 0
            property real lastX: 0
            property real lastT: 0
            property real vx: 0
            onActiveChanged: {
                if (active) {
                    carousel.beginDrag()
                    lastX = 0
                    lastT = Date.now()
                    vx = 0
                } else {
                    carousel.endDrag(vx)
                }
            }
            onTranslationChanged: {
                if (!active)
                    return
                const now = Date.now()
                const dt = now - lastT
                if (dt > 0) {
                    vx = vx * 0.5 + 0.5 * (translation.x - lastX) / dt * 1000
                    lastX = translation.x
                    lastT = now
                }
                carousel.dragBy(translation.x)
            }
        }
    }

    // Focus / exposure lock: a yellow capsule 12 pt below the frame top.
    Rectangle {
        id: lockBadge
        objectName: "lockBadge"
        anchors.horizontalCenter: frame.horizontalCenter
        y: frame.y + 12
        z: 3
        width: lockText.implicitWidth + 16
        height: 22
        radius: 6
        color: KitTheme.yellow
        opacity: root.locked ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        Text {
            id: lockText
            anchors.centerIn: parent
            text: "LOCKED"
            font.family: KitTheme.fontFamily
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.letterSpacing: 0.4
            color: "black"
        }
    }

    // (outside the clipped frame: vector icons ghost inside a clip on the software renderer)
    // No camera available (or permission denied): say so instead of a black rectangle.
    Item {
        id: noCamera
        objectName: "noCamera"
        x: frame.x
        y: frame.y
        width: frame.width
        height: frame.height
        visible: !root.cameraReady || (root.cameraStarting && !!root.vf && !root.vf.streaming)
        Column {
            anchors.centerIn: parent
            spacing: KitTheme.spacing.m
            width: parent.width - 64
            visible: !root.cameraStarting || root.cameraError !== ""
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 44
                height: 44
                KitIcon {
                    anchors.centerIn: parent
                    name: "camera"
                    size: 44
                    color: Qt.rgba(1, 1, 1, 0.4)
                }
            }
            Text {
                objectName: "noCameraTitle"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.cameraError !== "" ? "Camera unavailable"
                      : KitDevice.hasCamera ? "No camera available" : "Not available on this phone"
                font: KitTheme.title3
                color: "white"
            }
            // The GStreamer / libcamera / Qt Multimedia message itself: what to report.
            Text {
                objectName: "cameraErrorText"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.cameraError !== "" ? root.sources.friendlyError(root.cameraError, root.vf ? root.vf.errorDetail : "")
                      : root.loadFailed ? "The camera service could not be started."
                      : root.sources.diagnosis !== "" ? root.sources.diagnosis
                      : !KitDevice.hasCamera ? "This phone has no camera Vera can use."
                      : "Check that a camera is connected and that this app may use it."
                font: KitTheme.subheadline
                color: Qt.rgba(1, 1, 1, 0.6)
            }
            Text {
                objectName: "cameraErrorDetail"
                width: parent.width
                visible: root.cameraError !== "" && text !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 6
                elide: Text.ElideRight
                // The raw message first (what to report), then where it came from.
                text: root.cameraError === "" ? ""
                      : root.vf && root.vf.errorDetail ? root.cameraError + " (" + root.vf.errorDetail + ")"
                      : root.cameraError
                font: KitTheme.caption2
                color: Qt.rgba(1, 1, 1, 0.4)
            }
            Text {
                objectName: "cameraErrorLog"
                width: parent.width
                visible: root.cameraError !== "" && root.logFile !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WrapAnywhere
                text: "Details are saved in " + root.logFile
                font: KitTheme.caption2
                color: Qt.rgba(1, 1, 1, 0.4)
            }
            KitButton {
                id: retryButton
                objectName: "cameraRetry"
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.cameraError !== "" || (root.backend === "none" && !root.loadFailed)
                text: "Retry"
                style: "gray"
                size: "small"
                onClicked: {
                    KitHaptics.selection()
                    root.retryCamera()
                }
            }
        }
        // Still trying (another size, another source, the camera was busy): a spinner, no verdict yet.
        Spinner {
            objectName: "cameraStarting"
            anchors.centerIn: parent
            size: 28
            color: Qt.rgba(1, 1, 1, 0.6)
            running: root.cameraStarting && root.cameraError === ""
        }
    }


    property bool loadFailed: false
    // Geometry springs only after the first frame, so the screen does not grow in at launch.
    property bool settled: false

    // Camera flip: the preview turns edge-on and darkens (spring), swaps cameras, then turns back.
    property bool flipping: false
    property int flipSign: 1
    readonly property real flipX: Math.max(0, Math.min(1, flipSpring.value))
    KitSpring { id: flipSpring; preset: KitMotion.smooth; epsilon: 0.0005 }
    Component.onCompleted: {
        _startViewfinder()
        // Persisted settings (mode is not: the camera always launches in Photo).
        const a = store.setting("aspect", "4:3")
        aspect = aspects.indexOf(a) >= 0 ? a : "4:3"
        grid = String(store.setting("grid", false)) === "true"
        timerSeconds = Number(store.setting("timer", 0)) || 0
        const f = String(store.setting("flash", "off"))
        flash = ["off", "auto", "on"].indexOf(f) >= 0 ? f : "off"
        root.settled = true
        flipSpring.snapTo(1)
    }
    Connections {
        target: flipSpring
        function onValueChanged() {
            if (!root.flipping)
                return
            if (flipSpring.target === 0 && flipSpring.value < 0.05) {
                root.front = !root.front
                root.flipSign = -1
                flipSpring.animateTo(1)
            } else if (flipSpring.target === 1 && flipSpring.value > 0.995 && !flipSpring.running) {
                root.flipping = false
            }
        }
        function onRunningChanged() {
            if (root.flipping && flipSpring.target === 1 && !flipSpring.running)
                root.flipping = false
        }
    }
    Behavior on zoom {
        enabled: !pinch.active && !root._dialDragging
        KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.001 }
    }

    // ---- top bar ----
    Item {
        id: topBar
        objectName: "topBar"
        x: 0
        y: KitTheme.safeTop + 8
        width: parent.width
        height: 44

        Item {
            anchors.fill: parent
            opacity: root.recording ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

            OptionButton {
                objectName: "flashButton"
                accessibleName: qsTr("Flash")
                x: 42 - width / 2
                iconPath: root.flash === "off" ? "M13 2 L4 14 H11 L10 22 L20 9 H13 Z M3 3 L21 21" : "M13 2 L4 14 H11 L10 22 L20 9 H13 Z"
                label: root.flash === "auto" ? "A" : ""
                active: root.flash !== "off"
                enabled: !root.cameraReady || (root.vf && root.vf.flashSupported)
                onClicked: root.cycleFlash()
            }
            // Chevron that opens / closes the options strip.
            Item {
                id: optionsButton
                objectName: "optionsButton"
                width: 44
                height: 44
                x: (parent.width - width) / 2
                Accessible.role: Accessible.Button
                Accessible.name: root.optionsOpen ? "Hide options" : "Show options"
                Rectangle {
                    anchors.centerIn: parent
                    width: 30
                    height: 30
                    radius: 15
                    color: Qt.rgba(1, 1, 1, root.optionsOpen ? 0.22 : 0.12)
                }
                KitIcon {
                    anchors.centerIn: parent
                    path: "M6 15 L12 9 L18 15"
                    size: 18
                    strokeWidth: 2.4
                    color: root.optionsOpen ? KitTheme.yellow : "white"
                    rotation: 180 * optionsSpring.value
                }
                scale: optionsTouch.pressed ? 0.88 : 1
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                MouseArea {
                    id: optionsTouch
                    anchors.fill: parent
                    onClicked: root.setOptionsOpen(!root.optionsOpen)
                    onDoubleClicked: root.setOptionsOpen(!root.optionsOpen)
                }
            }
            // Status: the self-timer when it is set (the switch itself lives in the strip).
            OptionButton {
                objectName: "timerStatus"
                accessibleName: qsTr("Timer")
                x: 351 / 393 * parent.width - width / 2
                visible: root.timerSeconds > 0 && root.mode === "photo"
                iconName: "clock"
                label: root.timerSeconds + "s"
                active: true
                onClicked: root.setOptionsOpen(true)
            }
        }

        // Recording time pill.
        Rectangle {
            id: recPill
            objectName: "recPill"
            anchors.centerIn: parent
            width: recRow.implicitWidth + 24
            height: 30
            radius: height / 2
            color: KitTheme.red
            opacity: root.recording ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
            Row {
                id: recRow
                anchors.centerIn: parent
                spacing: 6
                Rectangle {
                    id: recDot
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: 4
                    color: "white"
                    SequentialAnimation on opacity {
                        running: root.recording
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.25; duration: KitMotion.slow * 2 }
                        NumberAnimation { to: 1; duration: KitMotion.slow * 2 }
                    }
                }
                Text {
                    objectName: "recTimer"
                    text: root.store.formatDuration(root.recSeconds)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.subheadline.pixelSize
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                    color: "white"
                }
            }
        }
    }

    // Short messages ("Photo saved", errors).
    Rectangle {
        id: toastPill
        anchors.horizontalCenter: parent.horizontalCenter
        y: carousel.y - height - 10
        width: toast.implicitWidth + 28
        height: 30
        radius: 15
        color: Qt.rgba(0, 0, 0, 0.6)
        opacity: toast.text !== "" ? 1 : 0
        visible: opacity > 0.01
        z: 101
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        Text {
            id: toast
            objectName: "toast"
            anchors.centerIn: parent
            font: KitTheme.footnote
            color: "white"
        }
        Timer { id: toastHide; interval: KitMotion.slow * 7; onTriggered: toast.text = "" }
    }

    // ---- eSIM codes ----
    // A carrier's QR code in the picture: an offer at the top of the frame, which hands it to Settings.
    CodeScanner {
        id: codeScanner
        objectName: "codeScanner"
        active: root.running && root.cameraReady && root.mode === "photo" && !root.recording && root.countdown === 0 && !review.open
        videoSink: root.vf && root.vf.videoSink ? root.vf.videoSink : null
        onEsimCodeChanged: if (esimCode !== "") KitHaptics.notification(KitHaptics.Success)
    }
    Rectangle {
        id: esimPill
        objectName: "esimPill"
        readonly property bool shown: codeScanner.esimCode !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.topBarHeight + 12
        width: esimLabel.implicitWidth + 40
        height: 44
        radius: height / 2
        color: KitTheme.yellow
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        scale: esimTap.pressed ? 0.96 : 1
        z: 4
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        Accessible.role: Accessible.Button
        Accessible.name: esimLabel.text
        Text {
            id: esimLabel
            anchors.centerIn: parent
            text: "Add eSIM"
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.headline.pixelSize
            font.weight: Font.DemiBold
            color: "black"
        }
        MouseArea {
            id: esimTap
            anchors.fill: parent
            enabled: esimPill.shown
            onClicked: {
                KitHaptics.selection()
                if (!codeScanner.openEsim())
                    root.showMessage("Settings could not be opened")
            }
        }
    }

    // ---- zoom pill ----
    // Presets 1 and 2 in a capsule. Tap a preset to spring there; long press (300 ms) or a sideways
    // drag that starts on the capsule opens the zoom dial and drives it.
    Rectangle {
        id: zoomPill
        objectName: "zoomPill"
        anchors.horizontalCenter: parent.horizontalCenter
        // 14 pt above the frame bottom; over a tall frame, above the mode strip instead.
        y: root.zoomBaseline - height - 14
        width: zoomRow.implicitWidth + 8
        height: 40
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.35)
        visible: root.canZoom
        opacity: root.countdown > 0 ? 0 : 1 - dialSpring.value
        Behavior on opacity { enabled: !dialSpring.running; NumberAnimation { duration: KitMotion.fast } }

        function fmt(z) {
            return (Math.abs(z - Math.round(z)) < 0.05 ? String(Math.round(z)) : z.toFixed(1)) + "×"
        }
        Row {
            id: zoomRow
            anchors.centerIn: parent
            spacing: 6
            Repeater {
                model: root.zoomPresets
                Item {
                    id: zb
                    required property int index
                    required property real modelData
                    // The nearest preset at or below the zoom is selected and shows the live value.
                    readonly property bool selected: index === root.presetIndex(root.zoom)
                    objectName: "zoom" + modelData
                    width: selected ? 36 : 28
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on width { KitSpringBehavior { preset: KitMotion.snappy } }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Qt.rgba(0, 0, 0, 0.5)
                    }
                    Text {
                        anchors.centerIn: parent
                        text: zb.selected ? zoomPill.fmt(root.zoom) : String(zb.modelData)
                        font.family: KitTheme.fontFamily
                        font.pixelSize: zb.selected ? 12 : 11
                        font.weight: Font.DemiBold
                        color: zb.selected ? KitTheme.yellow : "white"
                    }
                }
            }
        }
        MouseArea {
            id: pillArea
            objectName: "zoomPillArea"
            anchors.fill: parent
            anchors.margins: -6
            pressAndHoldInterval: 300
            preventStealing: true
            property real startX: 0
            property bool dialing: false
            onPressed: (mouse) => { startX = mouse.x; dialing = false }
            onPressAndHold: {
                dialing = true
                root.beginZoomDial()
            }
            onPositionChanged: (mouse) => {
                if (!dialing && Math.abs(mouse.x - startX) > 10) {
                    dialing = true
                    startX = mouse.x
                    root.beginZoomDial()
                }
                if (dialing)
                    root.moveZoomDial(mouse.x - startX)
            }
            onReleased: {
                if (dialing)
                    root.endZoomDial()
            }
            onClicked: (mouse) => {
                if (dialing)
                    return
                const p = mapToItem(zoomRow, mouse.x, mouse.y)
                const b = zoomRow.childAt(p.x, zoomRow.height / 2)
                if (!b || b.modelData === undefined)
                    return
                root.setZoom(b.modelData)
                KitHaptics.selection()
            }
        }
    }

    // ---- zoom dial ----
    // An arc of ticks rising from the bottom of the frame: 0.1x ticks, long ticks and labels at the
    // presets, a fixed yellow needle and the value above it. Sideways drags change log2(zoom) by
    // -dx / 120 pt. Stays dialHoldMs after the last touch, then fades and folds down.
    Item {
        id: zoomDial
        objectName: "zoomDial"
        width: parent.width
        height: 96
        y: root.zoomBaseline - height
        visible: dialSpring.value > 0.01
        opacity: dialSpring.value
        transform: Scale { origin.x: zoomDial.width / 2; origin.y: zoomDial.height; yScale: 0.6 + 0.4 * dialSpring.value }

        readonly property real centre: width / 2
        readonly property real logZoom: Math.log(Math.max(0.01, root.zoom)) / Math.LN2
        function xFor(z) { return centre + (Math.log(z) / Math.LN2 - logZoom) * root.dialPtPerStop }
        // Bend the ruler into a shallow arc: the farther from the needle, the lower.
        function dropFor(x) { const d = (x - centre) / (width / 2); return 18 * d * d }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.5) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.5) }
            }
        }
        Item {
            id: ticks
            anchors.fill: parent
            clip: true
            Repeater {
                model: root.dialTickCount
                Item {
                    id: tick
                    required property int index
                    readonly property real level: root.dialMin + index * 0.1
                    readonly property bool major: root.zoomPresets.some((p) => Math.abs(p - level) < 0.001)
                    readonly property real tx: zoomDial.xFor(level)
                    visible: tx > -20 && tx < zoomDial.width + 20
                    x: tx
                    y: 46 + zoomDial.dropFor(tx)
                    rotation: (tx - zoomDial.centre) / (zoomDial.width / 2) * 14
                    Rectangle {
                        x: -width / 2
                        y: tick.major ? -14 : -8
                        width: tick.major ? 2 : 1
                        height: tick.major ? 14 : 8
                        radius: width / 2
                        color: "white"
                        opacity: tick.major ? 1 : 0.7
                    }
                    Text {
                        visible: tick.major
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 6
                        text: (Math.round(tick.level * 10) / 10) + "×"
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: "white"
                    }
                }
            }
        }
        Rectangle {
            objectName: "zoomNeedle"
            x: zoomDial.centre - 1
            y: 26
            width: 2
            height: 24
            radius: 1
            color: KitTheme.yellow
        }
        Text {
            objectName: "zoomDialValue"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4
            text: zoomPill.fmt(root.zoom)
            font.family: KitTheme.fontFamily
            font.pixelSize: 15
            font.weight: Font.DemiBold
            color: KitTheme.yellow
        }
        MouseArea {
            objectName: "zoomDialArea"
            anchors.fill: parent
            enabled: root.dialShown
            preventStealing: true
            property real startX: 0
            onPressed: (mouse) => { startX = mouse.x; root.beginZoomDial() }
            onPositionChanged: (mouse) => root.moveZoomDial(mouse.x - startX)
            onReleased: root.endZoomDial()
            onCanceled: root.endZoomDial()
        }
    }
    KitSpring { id: dialSpring; value: 0; preset: KitMotion.smooth; epsilon: 0.002 }
    Timer {
        id: dialHide
        interval: root.dialHoldMs
        onTriggered: root.hideZoomDial()
    }

    component StripItem: Item {
        id: si
        property string caption
        property bool active: false
        default property alias glyph: glyphSlot.data
        signal clicked()
        width: 64
        height: parent.height
        Item {
            id: glyphSlot
            width: 44
            height: 32
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4
            scale: siTouch.pressed ? 0.88 : 1
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        }
        Text {
            objectName: "caption"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 38
            text: si.caption
            font.family: KitTheme.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: si.active ? KitTheme.yellow : "white"
        }
        MouseArea {
            id: siTouch
            anchors.fill: parent
            enabled: si.enabled
            onClicked: si.clicked()
            onDoubleClicked: si.clicked()
        }
    }

    // ---- options strip ----
    // Opened by the chevron or a swipe up on the frame; slides over the mode strip. Photo: flash,
    // aspect, timer, grid. Video: torch, grid. Each: 44 pt target, 24 pt glyph, 11 pt caption.
    Item {
        id: optionsStrip
        objectName: "optionsStrip"
        readonly property bool open: root.optionsOpen
        width: parent.width
        height: 60
        y: carousel.y + carousel.height / 2 - height / 2 + 16 * (1 - optionsSpring.value)
        opacity: optionsSpring.value
        visible: opacity > 0.01
        enabled: root.optionsOpen

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            height: parent.height
            spacing: root.mode === "photo" ? 28 : 56

            StripItem {
                objectName: "flashOption"
                caption: root.mode === "video" ? (root.flash === "off" ? "Off" : "On")
                                               : (root.flash === "auto" ? "Auto" : (root.flash === "on" ? "On" : "Off"))
                active: root.flash !== "off"
                enabled: !root.cameraReady || (root.vf && root.vf.flashSupported)
                opacity: enabled ? 1 : 0.35
                onClicked: root.cycleFlash()
                KitIcon {
                    anchors.centerIn: parent
                    path: root.flash === "off" ? "M13 2 L4 14 H11 L10 22 L20 9 H13 Z M3 3 L21 21" : "M13 2 L4 14 H11 L10 22 L20 9 H13 Z"
                    size: 24
                    strokeWidth: 2
                    color: root.flash !== "off" ? KitTheme.yellow : "white"
                }
            }
            StripItem {
                id: aspectButton
                objectName: "aspectButton"
                visible: root.mode === "photo"
                caption: "Aspect"
                Accessible.role: Accessible.Button
                Accessible.name: "Aspect ratio, " + root.aspect
                onClicked: root.cycleAspect()
                Rectangle {
                    anchors.centerIn: parent
                    width: aspectText.implicitWidth + 14
                    height: 24
                    radius: 6
                    color: "transparent"
                    border.width: 1.5
                    border.color: "white"
                    Text {
                        id: aspectText
                        anchors.centerIn: parent
                        text: root.aspect
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: "white"
                    }
                }
            }
            StripItem {
                objectName: "timerButton"
                visible: root.mode === "photo"
                caption: root.timerSeconds > 0 ? root.timerSeconds + "s" : "Off"
                active: root.timerSeconds > 0
                onClicked: root.cycleTimer()
                KitIcon {
                    anchors.centerIn: parent
                    name: "clock"
                    size: 24
                    strokeWidth: 2
                    color: root.timerSeconds > 0 ? KitTheme.yellow : "white"
                }
            }
            StripItem {
                objectName: "gridButton"
                caption: root.grid ? "On" : "Off"
                active: root.grid
                onClicked: root.toggleGrid()
                KitIcon {
                    anchors.centerIn: parent
                    path: "M3 3 H21 V21 H3 Z M9 3 V21 M15 3 V21 M3 9 H21 M3 15 H21"
                    size: 24
                    strokeWidth: 2
                    color: root.grid ? KitTheme.yellow : "white"
                }
            }
        }
    }
    KitSpring { id: optionsSpring; value: 0; preset: KitMotion.snappy; epsilon: 0.002 }

    // ---- bottom: mode carousel + shutter row ----
    ModeCarousel {
        id: carousel
        objectName: "modeCarousel"
        width: parent.width
        y: shutter.y - 14 - height
        enabled: !root.recording && root.countdown === 0 && !root.optionsOpen
        Behavior on opacity { enabled: !optionsSpring.running; NumberAnimation { duration: KitMotion.fast } }
        opacity: (!root.recording && root.countdown === 0 ? 1 : 0) * (1 - optionsSpring.value)
        onSelected: root.freezeFrame()
    }

    ShutterButton {
        id: shutter
        objectName: "shutter"
        x: (parent.width - width) / 2
        y: root.height - KitTheme.safeBottom - 18 - height
        video: root.mode === "video" || root.holdRecording
        // a hold that is not locked yet keeps the round (smaller, red) disc
        recording: root.recording && (!root.holdRecording || root.holdLocked)
        holding: root.holdRecording && !root.holdLocked
        holdEnabled: root.mode === "photo" && !root.recording && root.countdown === 0 && root.cameraReady
        counting: root.countdown > 0
        enabled: root.cameraReady && !root.cameraStarting
        onClicked: root.shutterTap()
        onHoldStarted: root.beginHold()
        onHoldMoved: (dx) => root.moveHold(dx)
        onHoldReleased: root.endHold()
    }

    // Hold-to-record: the lock target fades in where the flip button is.
    readonly property real lockDistance: (flipButton.x + flipButton.width / 2) - (shutter.x + shutter.width / 2)
    function beginHold() {
        if (recording)
            return
        holdLocked = false
        holdProgress = 0
        holdRecording = true
        startVideo()
        if (!recording)
            holdRecording = false          // could not start (storage)
    }
    function moveHold(dx) {
        if (!holdRecording || holdLocked)
            return
        holdProgress = KitMotion.clamp(dx / lockDistance, 0, 1)
        if (holdProgress >= 0.7) {
            holdLocked = true
            KitHaptics.impact()
        }
    }
    function endHold() {
        if (!holdRecording)
            return
        if (!holdLocked) {
            holdRecording = false
            holdProgress = 0
            stopVideo()
        }
        // locked: keeps recording; the shutter is the stop button now
    }
    Item {
        id: lockTarget
        objectName: "lockTarget"
        width: 44
        height: 44
        x: flipButton.x + (flipButton.width - width) / 2
        y: root.shutterCenterY - height / 2
        opacity: root.holdRecording && !root.holdLocked ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        scale: 1 + 0.15 * root.holdProgress
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.12 + 0.25 * root.holdProgress)
            border.width: 1.5
            border.color: "white"
        }
        KitIcon {
            anchors.centerIn: parent
            name: "lock"
            size: 18
            color: "white"
        }
    }
    // While a locked hold records: take stills where the thumbnail was.
    Item {
        id: stillButton
        objectName: "stillButton"
        width: 44
        height: 44
        x: 56 - width / 2
        y: root.shutterCenterY - height / 2
        opacity: root.holdLocked && root.recording ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        scale: stillTouch.pressed ? 0.88 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Accessible.role: Accessible.Button
        Accessible.name: "Take photo"
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: "white"
        }
        Rectangle {
            anchors.centerIn: parent
            width: 34
            height: 34
            radius: 17
            color: "white"
        }
        MouseArea {
            id: stillTouch
            anchors.fill: parent
            anchors.margins: -6
            onClicked: root.takePhoto()
        }
    }

    // Last capture: opens the capture review. Shows the newest photo or a video's poster frame;
    // empty library: a dark rounded square.
    Item {
        id: thumb
        objectName: "thumbnail"
        width: 50
        height: 50
        x: 56 - width / 2
        y: root.shutterCenterY - height / 2
        readonly property url preview: root.store.latestPreview
        scale: (thumbTouch.pressed ? 0.9 : 1) * (0.6 + 0.4 * thumbPop.value)
        opacity: root.recording || root.holdRecording ? 0.0 : 1
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        KitSpring { id: thumbPop; value: 1; preset: KitMotion.bouncy; epsilon: 0.0005 }
        Accessible.role: Accessible.Button
        Accessible.name: root.store.latestIsVideo ? "Last video" : "Last photo"

        Rectangle {
            anchors.fill: parent
            radius: 10
            color: Qt.rgba(1, 1, 1, 0.12)
        }
        Image {
            id: thumbImage
            objectName: "thumbnailImage"
            anchors.fill: parent
            source: thumb.preview
            sourceSize.width: 150
            sourceSize.height: 150
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            visible: thumb.preview.toString() !== ""
            opacity: KitMotion.clamp(thumbPop.value, 0, 1)
        }
        // Corner mask: the black outside of a rounded rect (even-odd) keeps the image rounded on
        // any renderer, without layer effects.
        Shape {
            anchors.fill: parent
            visible: thumbImage.visible
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "black"
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                PathSvg { path: "M-1 -1 H51 V51 H-1 Z M10 0 H40 A10 10 0 0 1 50 10 V40 A10 10 0 0 1 40 50 H10 A10 10 0 0 1 0 40 V10 A10 10 0 0 1 10 0 Z" }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.35)
            visible: thumbImage.visible
        }
        MouseArea {
            id: thumbTouch
            anchors.fill: parent
            anchors.margins: -6
            enabled: root.store.latest.toString() !== ""
            onClicked: root.openReview()
            onDoubleClicked: root.openReview()
        }
    }

    // Front / back.
    Item {
        id: flipButton
        objectName: "flipButton"
        width: 52
        height: 52
        x: parent.width - 28 - width
        y: root.shutterCenterY - height / 2
        opacity: root.recording ? 0.0 : (root.cameraReady && root.vf.canFlip ? 1 : 0.35)
        visible: opacity > 0.01
        scale: flipTouch.pressed ? 0.9 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        property real turns: 0
        Behavior on turns { KitSpringBehavior { preset: KitMotion.bouncy; epsilon: 0.001 } }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.16)
        }
        KitIcon {
            anchors.centerIn: parent
            path: "M20 7 H8 A4 4 0 0 0 4 11 M20 7 L17 4 M20 7 L17 10 M4 17 H16 A4 4 0 0 0 20 13 M4 17 L7 14 M4 17 L7 20"
            size: 26
            color: "white"
            rotation: flipButton.turns * 180
        }
        MouseArea {
            id: flipTouch
            anchors.fill: parent
            anchors.margins: -4
            enabled: root.cameraReady && root.vf.canFlip
            onClicked: { flipButton.turns += 1; root.flip() }
            onDoubleClicked: { flipButton.turns += 1; root.flip() }
        }
    }

    // ---- wiring ----
    Connections {
        target: root.vf
        function onPhotoSaved(path) {
            const job = root.pending[path] || { aspect: 0, zoom: 1, rotation: 0 }
            delete root.pending[path]
            root.store.processCapture(path, false, job.zoom, job.aspect, job.rotation)
        }
        function onPhotoFailed(path, message) {
            if (path !== "") {
                delete root.pending[path]
                root.store.release(path)
            }
            root.fail(message)
        }
        function onRecordingSaved(path) {
            if (root.store.useMockCamera)
                root.store.writePlaceholder(path)
            root.store.release(path)
            if (root._recReserved !== path)
                root.store.release(root._recReserved)
            root._recReserved = ""
            root.store.refresh()
            // Poster frame: the last viewfinder frame, written next to the video.
            const videoPath = path
            viewfinderLoader.grabToImage(function (result) {
                root.store.savePoster(videoPath, result.image)
                root.popThumbnail()
            })
            root.showMessage("Video saved")
        }
        function onFailed(message) {
            if (root._recReserved !== "" && !root.recording) {
                root.store.release(root._recReserved)
                root._recReserved = ""
            }
            root.fail(message)
        }
        function onNotice(message) { root.showMessage(message) }
    }
    function fail(message) {
        showMessage(message)
        KitHaptics.notification(KitHaptics.Error)
    }
    // A capture is finished once the worker thread has rotated / cropped it.
    Connections {
        target: root.store
        function onCaptureProcessed(path, ok) {
            if (!ok)
                root.showMessage("The photo could not be processed")
            root.store.refresh()
            root.popThumbnail()
        }
    }

    Timer {
        id: countTimer
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown--
            if (root.countdown <= 0) {
                countTimer.stop()
                root.countdown = 0
                root.commit()
            } else {
                KitHaptics.selection()
            }
        }
    }
    onCountdownChanged: {
        if (root.countdown > 0) {
            countSpring.snapTo(1.5)
            countSpring.animateTo(1)
        }
    }

    Timer {
        id: recTick
        interval: 1000
        repeat: true
        onTriggered: root.tick()
    }
    // A recording that ends by itself (error, storage full) must stop the clock too.
    onRecordingChanged: {
        if (!recording) {
            recTick.stop()
            holdRecording = false
            holdLocked = false
            holdProgress = 0
        }
    }

    // ---- capture review (above everything) ----
    CaptureReview {
        id: review
        anchors.fill: parent
        z: 100
        store: root.store
        thumbnail: thumb
        onMessage: (text) => root.showMessage(text)
    }
}
