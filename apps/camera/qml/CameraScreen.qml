// CameraScreen - the whole app: viewfinder, top options, zoom pill, mode carousel, shutter row.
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
    readonly property var modeIds: ["photo", "video", "square"]
    readonly property string mode: modeIds[carousel.currentIndex]
    property bool front: false
    property string flash: "off"           // "off" | "auto" | "on"
    property int timerSeconds: 0           // 0 | 3 | 10
    property bool grid: false
    property real zoom: 1
    property int countdown: 0              // > 0 while the self-timer runs
    readonly property bool recording: vf ? vf.recording : false
    property int recSeconds: 0
    // The sensor only streams while the app is in the foreground. The compositor does not send
    // activated / suspended states yet (core request), so the window being visible counts too; the
    // shell (or a test) can also set `backgrounded` itself.
    property bool backgrounded: false
    readonly property bool running: !backgrounded
                                     && Qt.application.state !== Qt.ApplicationSuspended
                                     && Qt.application.state !== Qt.ApplicationHidden
                                     && (!Window.window || (Window.window.visible && Window.window.visibility !== Window.Minimized && Window.window.visibility !== Window.Hidden))
    readonly property var vf: viewfinderLoader.item
    readonly property bool cameraReady: vf ? vf.available : false
    readonly property string message: toast.text

    // Frame geometry per mode (springs between them).
    readonly property real controlsHeight: 222
    readonly property real photoHeight: Math.min(width * 4 / 3, height - controlsHeight - 60)
    readonly property real frameTargetY: mode === "video" ? 0 : (mode === "square" ? 60 + (photoHeight - width) / 2 : 60)
    readonly property real frameTargetH: mode === "video" ? height - controlsHeight + 17 : (mode === "square" ? width : photoHeight)
    readonly property real shutterCenterY: height - KitTheme.safeBottom - 18 - shutter.height / 2

    function setMode(i) { carousel.select(i) }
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
        KitHaptics.selection()
    }
    function cycleTimer() {
        timerSeconds = timerSeconds === 0 ? 3 : (timerSeconds === 3 ? 10 : 0)
        KitHaptics.selection()
    }
    function toggleGrid() {
        grid = !grid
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
        shutterFeedback.restart()
        // Per request: what to do with this file once it is saved.
        pending[path] = { square: mode === "square", zoom: vf.digitalZoom }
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

    property var pending: ({})             // path -> { square, zoom } of captures in flight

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

        // Top scrim keeps the option icons readable over a bright full-screen video frame.
        Rectangle {
            width: parent.width
            height: 110
            opacity: root.mode === "video" ? 1 : 0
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

        // Flash-white feedback and shutter blink.
        Rectangle {
            id: whiteout
            objectName: "whiteout"
            anchors.fill: parent
            color: "white"
            opacity: 0
        }
        SequentialAnimation {
            id: shutterFeedback
            NumberAnimation { target: whiteout; property: "opacity"; to: root.flash === "on" ? 1.0 : 0.85; duration: Math.round(KitMotion.fast / 4) }
            NumberAnimation { target: whiteout; property: "opacity"; to: 0; duration: KitMotion.slow }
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
    Component.onCompleted: { root.settled = true; flipSpring.snapTo(1) }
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
        y: topBar.y + topBar.height + 8
        width: toast.implicitWidth + 28
        height: 32
        radius: 16
        color: Qt.rgba(0.12, 0.12, 0.13, 0.9)
        opacity: toast.text !== "" ? 1 : 0
        visible: opacity > 0.01
        z: 5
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
        y: frame.y + frame.height - height - 14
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
    }

    ShutterButton {
        id: shutter
        objectName: "shutter"
        x: (parent.width - width) / 2
        y: root.height - KitTheme.safeBottom - 18 - height
        video: root.mode === "video"
        recording: root.recording
        counting: root.countdown > 0
        enabled: root.cameraReady
        onClicked: root.shutterTap()
    }

    // Last capture: opens Photos.
    Item {
        id: thumb
        objectName: "thumbnail"
        width: 56
        height: 56
        x: 28
        y: root.shutterCenterY - height / 2
        scale: (thumbTouch.pressed ? 0.9 : 1) * thumbBump.value
        opacity: root.recording ? 0.0 : 1
        visible: opacity > 0.01
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        KitSpring { id: thumbBump; preset: KitMotion.bouncy; epsilon: 0.0005 }
        Component.onCompleted: { thumbBump.snapTo(1) }

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: Qt.rgba(1, 1, 1, 0.14)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.25)
            KitIcon {
                anchors.centerIn: parent
                visible: root.store.latest.toString() === ""
                name: "tray"
                size: 22
                color: Qt.rgba(1, 1, 1, 0.5)
            }
        }
        Item {
            id: thumbClip
            anchors.fill: parent
            visible: root.store.latest.toString() !== ""
            // Rounded clip without layer effects: a mask-free approach, the image sits in an
            // item whose corners are covered by the surrounding border below.
            Image {
                id: thumbImage
                objectName: "thumbnailImage"
                anchors.fill: parent
                visible: !root.store.latestIsVideo
                source: root.store.latestIsVideo ? "" : root.store.latest
                sourceSize.width: 168
                sourceSize.height: 168
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }
            Rectangle {
                anchors.fill: parent
                visible: root.store.latestIsVideo
                color: Qt.rgba(0.16, 0.16, 0.18, 1)
                KitIcon {
                    anchors.centerIn: parent
                    path: "M8 5 L19 12 L8 19 Z"
                    filled: true
                    size: 22
                    color: "white"
                }
            }
        }
        // Corner mask: the black outside of a rounded rect (even-odd) keeps the image rounded on
        // any renderer, without layer effects.
        Shape {
            anchors.fill: parent
            visible: thumbClip.visible
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "black"
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                PathSvg { path: "M-1 -1 H57 V57 H-1 Z M12 0 H44 A12 12 0 0 1 56 12 V44 A12 12 0 0 1 44 56 H12 A12 12 0 0 1 0 44 V12 A12 12 0 0 1 12 0 Z" }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.35)
            visible: thumbClip.visible
        }
        MouseArea {
            id: thumbTouch
            anchors.fill: parent
            anchors.margins: -6
            onClicked: { KitHaptics.selection(); root.store.openInPhotos() }
            onDoubleClicked: { KitHaptics.selection(); root.store.openInPhotos() }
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
            const job = root.pending[path] || { square: false, zoom: 1 }
            delete root.pending[path]
            root.store.processCapture(path, job.square, job.zoom)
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
            root.showMessage("Video saved")
            thumbBump.snapTo(1.3)
            thumbBump.animateTo(1)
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
            thumbBump.snapTo(1.3)
            thumbBump.animateTo(1)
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
    onRecordingChanged: { if (!recording) recTick.stop() }
}
