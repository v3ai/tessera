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
    // The sensor only streams while the app is in the foreground. The compositor does not send
    // activated / suspended states yet (core request), so the window being visible counts too; the
    // shell (or a test) can also set `backgrounded` itself.
    property bool backgrounded: false
    // The software renderer cannot afford the live preview under the capture review.
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    readonly property bool running: !backgrounded
                                     && !(review.open && software)
                                     && Qt.application.state !== Qt.ApplicationSuspended
                                     && Qt.application.state !== Qt.ApplicationHidden
                                     && (!Window.window || (Window.window.visible && Window.window.visibility !== Window.Minimized && Window.window.visibility !== Window.Hidden))
    readonly property var vf: viewfinderLoader.item
    readonly property bool cameraReady: vf ? vf.available : false
    readonly property string message: toast.text

    // Frame geometry per mode / aspect (springs between them): 4:3 under the 60 pt top bar, 1:1
    // centred in the 4:3 area, 16:9 photo and video top-aligned and tall (the bottom chrome then
    // overlays the frame on a scrim).
    readonly property real controlsHeight: 222
    readonly property real topBarHeight: 60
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
    function popFocusSquare() {
        focusSquare.opacity = 1
        focusSpring.snapTo(1.4)
        focusSpring.animateTo(1)
    }
    function showMessage(text) {
        toast.text = text
        toastHide.restart()
    }

    // The shutter: photo, or start / stop of a recording; with a self-timer it counts down first.
    function shutterTap() {
        if (!cameraReady)
            return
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
        // Per request: what to do with this file once it is saved.
        pending[path] = { aspect: captureAspect, zoom: vf.digitalZoom }
        vf.capturePhoto(path)
    }
    function startVideo() {
        const path = store.newVideoPath()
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

    property var pending: ({})             // path -> { aspect, zoom } of captures in flight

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
            source: root.store.useMockCamera ? "MockViewfinder.qml" : "RealViewfinder.qml"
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

        // Tap to focus / expose.
        Item {
            id: focusSquare
            objectName: "focusSquare"
            width: 76
            height: 76
            opacity: 0
            scale: focusSpring.value
            KitSpring { id: focusSpring; preset: KitMotion.snappy; epsilon: 0.0005 }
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
            SequentialAnimation {
                id: focusAnim
                onStarted: root.popFocusSquare()

                PauseAnimation { duration: KitMotion.slow * 4 }
                NumberAnimation { target: focusSquare; property: "opacity"; to: 0; duration: KitMotion.slow }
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
            onTapped: (point) => {
                if (!root.cameraReady)
                    return
                focusSquare.x = point.position.x - focusSquare.width / 2
                focusSquare.y = point.position.y - focusSquare.height / 2
                focusAnim.restart()
                KitHaptics.selection()
                root.vf.focusAt(point.position.x, point.position.y)
            }
        }
        PinchHandler {
            id: pinch
            target: null
            property real startZoom: 1
            onActiveChanged: if (active) startZoom = root.zoom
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

    // (outside the clipped frame: vector icons ghost inside a clip on the software renderer)
    // No camera available (or permission denied): say so instead of a black rectangle.
    Item {
        id: noCamera
        objectName: "noCamera"
        x: frame.x
        y: frame.y
        width: frame.width
        height: frame.height
        visible: !root.cameraReady
        Column {
            anchors.centerIn: parent
            spacing: KitTheme.spacing.m
            width: parent.width - 64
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
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "No camera available"
                font: KitTheme.title3
                color: "white"
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.loadFailed ? "The camera service could not be started." : "Check that a camera is connected and that this app may use it."
                font: KitTheme.subheadline
                color: Qt.rgba(1, 1, 1, 0.6)
            }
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
        enabled: !pinch.active
        KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.001 }
    }

    // ---- top bar ----
    Item {
        id: topBar
        objectName: "topBar"
        x: 0
        y: 8
        width: parent.width
        height: 44

        Item {
            anchors.fill: parent
            opacity: root.recording ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

            OptionButton {
                objectName: "flashButton"
                x: 20
                iconPath: root.flash === "off" ? "M13 2 L4 14 H11 L10 22 L20 9 H13 Z M3 3 L21 21" : "M13 2 L4 14 H11 L10 22 L20 9 H13 Z"
                label: root.flash === "auto" ? "A" : ""
                active: root.flash !== "off"
                enabled: !root.cameraReady || (root.vf && root.vf.flashSupported)
                onClicked: root.cycleFlash()
            }
            // Aspect (text button) until the options strip holds it.
            Item {
                id: aspectButton
                objectName: "aspectButton"
                width: 52
                height: 44
                x: 98 - width / 2
                visible: root.mode === "photo"
                Accessible.role: Accessible.Button
                Accessible.name: "Aspect ratio, " + root.aspect
                Rectangle {
                    anchors.centerIn: parent
                    width: aspectText.implicitWidth + 14
                    height: 24
                    radius: 6
                    color: "transparent"
                    border.width: 1.5
                    border.color: aspectTouch.pressed ? Qt.rgba(1, 1, 1, 0.5) : "white"
                    Text {
                        id: aspectText
                        anchors.centerIn: parent
                        text: root.aspect
                        font.family: KitTheme.fontFamily
                        font.pixelSize: Math.min(KitTheme.caption1.pixelSize, 12 * 1.3)
                        font.weight: Font.DemiBold
                        color: "white"
                    }
                }
                MouseArea {
                    id: aspectTouch
                    anchors.fill: parent
                    onClicked: root.cycleAspect()
                    onDoubleClicked: root.cycleAspect()
                }
            }
            OptionButton {
                objectName: "timerButton"
                x: (parent.width - width) / 2
                iconName: "clock"
                label: root.timerSeconds > 0 ? root.timerSeconds + "s" : ""
                active: root.timerSeconds > 0
                onClicked: root.cycleTimer()
            }
            OptionButton {
                objectName: "gridButton"
                x: parent.width - width - 20
                iconPath: "M3 3 H21 V21 H3 Z M9 3 V21 M15 3 V21 M3 9 H21 M3 15 H21"
                active: root.grid
                onClicked: root.toggleGrid()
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

    // ---- zoom pill ----
    Rectangle {
        id: zoomPill
        objectName: "zoomPill"
        anchors.horizontalCenter: parent.horizontalCenter
        // 14 pt above the frame bottom; over a tall frame, above the mode strip instead.
        y: Math.min(frame.y + frame.height, carousel.y - 4) - height - 14
        width: zoomRow.implicitWidth + 8
        height: 42
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.42)
        visible: root.canZoom
        opacity: root.countdown > 0 ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

        function fmt(z) {
            return (Math.abs(z - Math.round(z)) < 0.05 ? String(Math.round(z)) : z.toFixed(1)) + "x"
        }
        Row {
            id: zoomRow
            anchors.centerIn: parent
            spacing: 4
            Repeater {
                model: [1, 2]
                Item {
                    id: zb
                    required property int modelData
                    readonly property bool selected: modelData === 1 ? root.zoom < 1.5 : root.zoom >= 1.5
                    objectName: "zoom" + modelData
                    width: selected ? 38 : 32
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on width { KitSpringBehavior { preset: KitMotion.snappy } }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: zb.selected ? Qt.rgba(0, 0, 0, 0.5) : "transparent"
                    }
                    Text {
                        anchors.centerIn: parent
                        text: zb.selected ? zoomPill.fmt(root.zoom) : zb.modelData + "x"
                        font.family: KitTheme.fontFamily
                        font.pixelSize: zb.selected ? KitTheme.footnote.pixelSize : KitTheme.caption1.pixelSize
                        font.weight: Font.DemiBold
                        color: zb.selected ? KitTheme.yellow : "white"
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        onClicked: { root.setZoom(zb.modelData); KitHaptics.selection() }
                        onDoubleClicked: { root.setZoom(zb.modelData); KitHaptics.selection() }
                    }
                }
            }
        }
    }

    // ---- bottom: mode carousel + shutter row ----
    ModeCarousel {
        id: carousel
        objectName: "modeCarousel"
        width: parent.width
        y: shutter.y - 14 - height
        enabled: !root.recording && root.countdown === 0
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        opacity: enabled ? 1 : 0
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
        enabled: root.cameraReady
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
            const job = root.pending[path] || { aspect: 0, zoom: 1 }
            delete root.pending[path]
            root.store.processCapture(path, false, job.zoom, job.aspect)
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
            root.store.refresh()
            // Poster frame: the last viewfinder frame, written next to the video.
            const videoPath = path
            viewfinderLoader.grabToImage(function (result) {
                root.store.savePoster(videoPath, result.image)
                root.popThumbnail()
            })
            root.showMessage("Video saved")
        }
        function onFailed(message) { root.fail(message) }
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
