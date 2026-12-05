// Tessera.ControlCenter / ControlCenter. See ../README.md for the contract.
//
// Pull down from the right part of the top edge: a blurred veil fades in with
// the finger, the modules scale up from the top-right corner. Everything runs
// off one interruptible spring (`anim`, 0..1, > 1 while rubber-banding):
//   * opening drag: EdgeSwipeArea feeds anim 1:1, release projects velocity
//   * closing drag: swipe up on empty space; tap on empty space closes too
//   * ShellState.ccOpen changes from elsewhere animate the same spring
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    // A finger is on one of the sliders (grid or expanded): it owns the drag.
    readonly property bool sliderHeld: brightnessSlider.pressed || volumeSlider.pressed || sliderExpanded.sliderPressed

    // 0..1 visibility (what the other modules would read as "progress").
    readonly property real shown: Motion.clamp(anim.value, 0, 1)
    // > 0 while rubber-banding past fully open.
    readonly property real overshoot: Math.max(0, anim.value - 1)
    // True while the panel or the zoom spring is still moving.
    readonly property bool animating: anim.running || zoom.running
    // True while a module is blown up (long press on connectivity or a slider).
    readonly property bool expanded: _expanded || _sliderKind !== ""
    // "" | "brightness" | "volume": the slider blown up by a long press.
    readonly property string expandedSlider: _sliderKind

    // ---------------------------------------------------------------- geometry
    readonly property real travel: 300          // px of finger travel for progress 1
    // 4-column grid (spec 4.3): unit 68, gap 16, centred; narrower screens shrink
    // the unit so the side margin stays >= 20.
    readonly property real _gap: CCStyle.gridGap
    readonly property real _u: Math.min(CCStyle.gridUnit, (width - 2 * CCStyle.minMargin - 3 * _gap) / 4)
    readonly property real _w: 4 * _u + 3 * _gap
    readonly property real _x0: (width - _w) / 2
    readonly property real _y0: CCStyle.gridTop
    readonly property real _half: 2 * _u + _gap
    function cellX(c: real): real { return _x0 + c * (_u + _gap) }
    function rowY(r: real): real { return _y0 + r * (_u + _gap) }


    // ---------------------------------------------------------------- state
    property bool _expanded: false
    property string _sliderKind: ""
    property string _sliderShown: "brightness"     // kept while the platter zooms out
    property bool _dragging: false
    property real _base: 0
    property real _closeDy: 0

    SpringValue {
        id: anim
        preset: Motion.snappy
        Component.onCompleted: snapTo(ShellState.ccOpen ? 1 : 0)
    }
    SpringValue {
        id: zoom
        preset: Motion.snappy
    }
    SpringValue {
        id: sliderZoom
        preset: Motion.snappy
    }
    readonly property real _dim: Math.max(zoom.value, sliderZoom.value)

    Connections {
        target: ShellState
        function onCcOpenChanged() {
            if (!ShellState.ccOpen)
                root.collapse()
            if (!root._dragging)
                anim.animateTo(ShellState.ccOpen ? 1 : 0)
        }
    }

    function expand(): void {
        if (_expanded)
            return
        expandedView.reset()
        _expanded = true
        zoom.animateTo(1)
    }
    function expandSlider(kind: var): void {
        if (_expanded || _sliderKind !== "")
            return
        _sliderShown = kind
        _sliderKind = kind
        sliderZoom.animateTo(1)
    }
    // Power button in the chrome row (spec 4.3). ControlCenter may not write
    // ShellState.powerMenuOpen yet (core-request), so the button stays hidden
    // unless the shell enables it and handles `powerRequested`.
    property bool powerButtonEnabled: false

    // ---- opening choreography (spec 4.2): everything is a function of p.
    // Row r (0 = top) reveals with a stagger; Reduce Motion cross-fades only.
    readonly property real _p: anim.value
    function rowP(r: real): real {
        return Motion.clamp((_p - CCStyle.rowStagger * r) / (1 - CCStyle.rowStagger * r), 0, 1)
    }
    function rowOpacity(r: real): real { return Motion.map(rowP(r), 0, 0.6, 0, 1) }
    function rowScale(r: real): real {
        return ShellState.reduceMotion ? 1 : CCStyle.rowScaleFrom + (1 - CCStyle.rowScaleFrom) * rowP(r)
    }
    function rowShift(r: real): real { return ShellState.reduceMotion ? 0 : -(1 - rowP(r)) * CCStyle.rowRise }
    readonly property real chromeOpacity: Motion.map(_p, 0.3, 0.8, 0, 1)
    signal powerRequested()
    // Alarm indicator in the status row; no alarm service exists yet.
    property bool alarmSet: false

    function collapse(): void {
        if (_sliderKind !== "") {
            _sliderKind = ""
            sliderZoom.animateTo(0)
        }
        if (!_expanded)
            return
        _expanded = false
        zoom.animateTo(0)
    }

    // Finger progress -> visual progress, with a rubber band past fully open.
    function _visual(p: real): real {
        if (p <= 0)
            return 0
        if (p <= 1)
            return p
        return 1 + Motion.rubberBand((p - 1) * travel, 160, 0.55) / travel
    }

    function _beginDrag(): void {
        _dragging = true
        _base = anim.value
        anim.stop()
    }
    function _track(p: real): void {
        anim.snapTo(_visual(p))
        ShellState.ccProgress = Motion.clamp(p, 0, 1)
    }
    // pxPerSec: finger velocity in the direction of opening (down is positive).
    function _endDrag(p: real, pxPerSec: real, threshold: real): void {
        var open = Motion.project(Motion.clamp(p, 0, 1.5) * travel, pxPerSec, 0.998) > threshold * travel
        ShellState.ccOpen = open
        anim.animateTo(open ? 1 : 0, pxPerSec / travel)
        _dragging = false
        ShellState.ccProgress = 0
    }

    // ---------------------------------------------------------------- open gesture
    EdgeSwipeArea {
        id: pull
        objectName: "ccGesture"
        name: "controlcenter"
        edge: EdgeSwipeArea.TopEdge
        rangeStart: 0.55
        rangeEnd: 1.0
        travel: root.travel
        enabled: !ShellState.ccOpen && !ShellState.ncOpen && !ShellState.powerMenuOpen && ShellState.setupComplete
        onStarted: root._beginDrag()
        onMoved: root._track(root._base + distance / root.travel)
        onReleased: (v) => root._endDrag(root._base + distance / root.travel, v, 0.5)
        onCanceled: root._endDrag(0, 0, 2)
    }

    // ---------------------------------------------------------------- overlay
    Item {
        id: overlay
        objectName: "ccOverlay"
        anchors.fill: parent
        visible: ShellState.ccOpen || root.shown > 0.001

        Material {
            id: veil
            anchors.fill: parent
            kind: "overlay"
            occlude: true
            // Blur and dim ramp together with the finger so the home screen
            // visibly softens under the sheet instead of cross-fading.
            strength: Motion.map(root.shown, 0, 0.45, 0, 1)
            blur: spec.blur * Motion.map(root.shown, 0, 0.5, 0.55, 1)
        }

        // Swallow every press so the sequence never reaches the home screen or
        // app below (its own handlers close and drag).
        MouseArea {
            objectName: "ccInputShield"
            anchors.fill: parent
            enabled: ShellState.ccOpen || root.shown > 0.001
            acceptedButtons: Qt.AllButtons
            hoverEnabled: false
            onWheel: (w) => w.accepted = true

            // Close by tapping empty space...
            TapHandler {
                id: outsideTap
                // A press that outlasts this is a long press (it may have just expanded a module), not a tap.
                longPressThreshold: 0.3
                onTapped: (point) => {
                    var p = overlay.mapToItem(content, point.position.x, point.position.y)
                    if (root._expanded) {
                        if (!expandedView.contains(content.mapToItem(expandedView, p.x, p.y)))
                            root.collapse()
                        return
                    }
                    if (root._sliderKind !== "") {
                        if (!sliderExpanded.contains(content.mapToItem(sliderExpanded, p.x, p.y)))
                            root.collapse()
                        return
                    }
                    var modules = [connectivity].concat(Array.from(others.children))
                    for (var i = 0; i < modules.length; ++i) {
                        if (modules[i].visible && modules[i].contains(content.mapToItem(modules[i], p.x, p.y)))
                            return
                    }
                    ShellState.ccOpen = false
                }
            }

            // ...or by swiping up (anywhere not owned by a slider or button).
            DragHandler {
                id: closeDrag
                target: null
                // Both axes: a sideways drag must be claimed here too, or the home
                // screen underneath pages (only the vertical part moves the sheet).
                // Off while a finger is on a slider (its press handler reports that on touch-down):
                // the slider owns that drag. Inside the shield's grab this handler sees each move
                // first, so a first touch update past 6 pt used to claim the drag before the
                // slider's 4 pt threshold, and it approves no take-over (the home screen below must
                // never get one): with a finger, sliders often did not move.
                enabled: ShellState.ccOpen && !ShellState.powerMenuOpen && !root.sliderHeld
                dragThreshold: Theme.edge.dragThreshold
                grabPermissions: PointerHandler.CanTakeOverFromItems
                property real vel: 0
                property real lastY: 0
                property real lastT: 0
                onActiveChanged: {
                    if (active) {
                        root._beginDrag()
                        vel = 0; lastY = 0; lastT = Date.now()
                    } else {
                        var rest = Date.now() - lastT > 80
                        root._endDrag(root._base + root._closeDy / root.travel, rest ? 0 : vel, 0.62)
                    }
                }
                onActiveTranslationChanged: {
                    if (!active)
                        return
                    root._closeDy = activeTranslation.y
                    var now = Date.now()
                    var dt = (now - lastT) / 1000
                    if (dt > 0.002) {
                        var v = (activeTranslation.y - lastY) / dt
                        vel = dt > 0.1 ? v : 0.6 * v + 0.4 * vel
                        lastY = activeTranslation.y
                        lastT = now
                    }
                    root._track(root._base + activeTranslation.y / root.travel)
                }
            }
        }

        // ------------------------------------------------------------ content
        Item {
            id: content
            objectName: "ccContent"
            width: parent.width
            height: parent.height
            transformOrigin: Item.Top
            readonly property real p: root.shown
            readonly property real over: Math.max(0, anim.value - 1) * root.travel
            // No layer: each module fades with its own opacity either way, and
            // drawing the sheet straight onto the screen gives the same pixels
            // (premultiplied "over" is associative) without a full-screen offscreen
            // pass every frame of the gesture; the overshoot scale is drawn natively.
            // Overshoot: the sheet follows the rubber band down and grows a little
            // from the top (spec 4.2).
            scale: ShellState.reduceMotion ? 1 : 1 + CCStyle.overshootScale * Math.max(0, anim.value - 1)
            y: ShellState.reduceMotion ? 0 : over

            CCStatusRow {
                id: statusRow
                width: parent.width
                y: 0
                alarmSet: root.alarmSet
                // Stays fully legible while a module or slider is expanded (the bar does not dim).
                opacity: root.chromeOpacity
            }

            // Chrome row: edit (hidden until edit mode exists) and power.
            Rectangle {
                objectName: "ccPowerButton"
                visible: root.powerButtonEnabled
                x: parent.width - CCStyle.statusRowInset - width
                y: CCStyle.chromeRowY
                width: CCStyle.chromeButton
                height: width
                radius: width / 2
                color: Theme.tileOff
                opacity: (powerTap.pressed ? 0.6 : 1) * root.chromeOpacity * (1 - 0.9 * root._dim)
                CCGlyph {
                    anchors.centerIn: parent
                    name: "system-shutdown-symbolic"
                    size: CCStyle.statusGlyph + 2
                    color: Theme.tileGlyphOff
                }
                TapHandler {
                    id: powerTap
                    onTapped: { Haptics.selection(); root.powerRequested() }
                }
            }

            // Everything except the connectivity module: dims while it is expanded.
            Item {
                id: others
                width: parent.width
                height: parent.height
                opacity: 1 - 0.9 * root._dim
                scale: 1 - 0.04 * root._dim
                enabled: !root.expanded

                // Page-1 arrangement (spec 4.3). Columns 0..3, rows of one unit;
                // a module in row r reveals with root.rowOpacity(r) etc.
                CCMedia {
                    id: mediaModule
                    objectName: "ccMedia"
                    opacity: root.rowOpacity(0)
                    transform: [
                        Scale { origin.x: mediaModule.width / 2; xScale: root.rowScale(0); yScale: root.rowScale(0) },
                        Translate { y: root.rowShift(0) }
                    ]
                    x: root.cellX(2); y: root.rowY(0)
                    width: root._half; height: root._half
                    radius: CCStyle.squareRadius
                }

                // row 2: rotation lock, ringer (1x1 circles)
                CCTile {
                    id: rotationTile
                    objectName: "rotationTile"
                    reveal: root.rowOpacity(2)
                    transform: [
                        Scale { origin.x: rotationTile.width / 2; xScale: root.rowScale(2); yScale: root.rowScale(2) },
                        Translate { y: root.rowShift(2) }
                    ]
                    x: root.cellX(0); y: root.rowY(2)
                    width: root._u; height: width
                    circle: true
                    visible: DeviceCapabilities.hasAccelerometer // no sensor, nothing to lock
                    icon: ShellState.rotationLocked ? "rotation-locked-symbolic" : "rotation-allowed-symbolic"
                    active: ShellState.rotationLocked
                    activeGlyph: Theme.red
                    onClicked: ShellState.rotationLocked = !ShellState.rotationLocked
                }
                CCTile {
                    id: ringerTile
                    objectName: "ringerTile"
                    reveal: root.rowOpacity(2)
                    transform: [
                        Scale { origin.x: ringerTile.width / 2; xScale: root.rowScale(2); yScale: root.rowScale(2) },
                        Translate { y: root.rowShift(2) }
                    ]
                    // Without a rotation lock the ringer centres over the two columns
                    // (the Do Not Disturb capsule below) instead of leaving a hole.
                    x: root.cellX(rotationTile.visible ? 1 : 0.5); y: root.rowY(2)
                    width: root._u; height: width
                    circle: true
                    icon: "bell"
                    active: Audio.silentMode
                    activeGlyph: Theme.red
                    onClicked: Audio.silentMode = !Audio.silentMode
                    // Silent: a slash through the bell, cut out of it by a gap in the
                    // white on-fill (the slash only shows on the white fill).
                    Item {
                        objectName: "ringerSlash"
                        anchors.centerIn: parent
                        width: Theme.iconSize.tileGlyph * 1.2
                        height: 1
                        rotation: 45
                        visible: Audio.silentMode
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width; height: 2 + 2 * CCStyle.slashGap
                            color: Theme.tileOn
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width; height: 2
                            radius: 1
                            color: Theme.red
                        }
                    }
                }

                // rows 2-3, columns 2 and 3: brightness and volume (1x2 capsules)
                CCSlider {
                    id: brightnessSlider
                    objectName: "brightnessSlider"
                    opacity: root.rowOpacity(2)
                    transform: [
                        Scale { origin.x: brightnessSlider.width / 2; xScale: root.rowScale(2); yScale: root.rowScale(2) },
                        Translate { y: root.rowShift(2) }
                    ]
                    x: root.cellX(2); y: root.rowY(2)
                    width: root._u; height: root._half
                    radius: root._u / 2
                    value: Display.brightness
                    icon: "sun"
                    onMoved: (v) => Display.brightness = Math.max(0.01, v)
                    onExpandRequested: root.expandSlider("brightness")
                }
                CCSlider {
                    id: volumeSlider
                    objectName: "volumeSlider"
                    opacity: root.rowOpacity(2)
                    transform: [
                        Scale { origin.x: volumeSlider.width / 2; xScale: root.rowScale(2); yScale: root.rowScale(2) },
                        Translate { y: root.rowShift(2) }
                    ]
                    x: root.cellX(3); y: root.rowY(2)
                    width: root._u; height: root._half
                    radius: root._u / 2
                    value: Audio.muted ? 0 : Audio.volume
                    icon: value <= 0 ? "audio-volume-muted-symbolic"
                        : value < 0.33 ? "audio-volume-low-symbolic"
                        : value < 0.66 ? "audio-volume-medium-symbolic"
                        : "audio-volume-high-symbolic"
                    onMoved: (v) => {
                        if (v > 0 && Audio.muted)
                            Audio.muted = false
                        Audio.volume = v
                    }
                    onExpandRequested: root.expandSlider("volume")
                }

                // row 3: Do Not Disturb (2x1 capsule with title and value)
                CCWideToggle {
                    id: dndTile
                    objectName: "dndTile"
                    reveal: root.rowOpacity(3)
                    transform: [
                        Scale { origin.x: dndTile.width / 2; xScale: root.rowScale(3); yScale: root.rowScale(3) },
                        Translate { y: root.rowShift(3) }
                    ]
                    x: root.cellX(0); y: root.rowY(3)
                    width: root._half; height: root._u
                    icon: "moon"
                    title: qsTr("Do Not Disturb")
                    value: active ? qsTr("On") : qsTr("Off")
                    active: ShellState.doNotDisturb
                    tint: Theme.indigo
                    onClicked: ShellState.doNotDisturb = !ShellState.doNotDisturb
                }

                // row 4: flashlight, timer, calculator, camera. App controls hide
                // on the lock screen but keep their cell (no reflow). An app that is
                // not installed has no cell: the ones after it close up.
                CCTile {
                    id: flashlightTile
                    objectName: "flashlightTile"
                    reveal: root.rowOpacity(4)
                    transform: [
                        Scale { origin.x: flashlightTile.width / 2; xScale: root.rowScale(4); yScale: root.rowScale(4) },
                        Translate { y: root.rowShift(4) }
                    ]
                    x: root.cellX(0); y: root.rowY(4)
                    width: root._u; height: width
                    circle: true
                    icon: "flashlight"
                    active: Flashlight.on
                    activeGlyph: CCStyle.blackGlyph
                    dimmed: !Flashlight.available
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Flashlight")
                    Accessible.description: Flashlight.available ? "" : qsTr("Not available on this phone")
                    onClicked: Flashlight.on = !Flashlight.on
                }
                CCTile {
                    id: timerTile
                    objectName: "timerTile"
                    reveal: root.rowOpacity(4)
                    transform: [
                        Scale { origin.x: timerTile.width / 2; xScale: root.rowScale(4); yScale: root.rowScale(4) },
                        Translate { y: root.rowShift(4) }
                    ]
                    x: root.cellX(root._timerSlot); y: root.rowY(4)
                    width: root._u; height: width
                    circle: true
                    momentary: true
                    icon: "timer"
                    visible: !ShellState.locked && root._clockId !== ""
                    onClicked: root._launch(root._clockId, timerTile)
                }
                CCTile {
                    id: calculatorTile
                    objectName: "calculatorTile"
                    reveal: root.rowOpacity(4)
                    transform: [
                        Scale { origin.x: calculatorTile.width / 2; xScale: root.rowScale(4); yScale: root.rowScale(4) },
                        Translate { y: root.rowShift(4) }
                    ]
                    x: root.cellX(root._calculatorSlot); y: root.rowY(4)
                    width: root._u; height: width
                    circle: true
                    momentary: true
                    icon: "accessories-calculator-symbolic"
                    visible: !ShellState.locked && root._calculatorId !== ""
                    onClicked: root._launch(root._calculatorId, calculatorTile)
                }
                CCTile {
                    id: cameraTile
                    objectName: "cameraTile"
                    reveal: root.rowOpacity(4)
                    transform: [
                        Scale { origin.x: cameraTile.width / 2; xScale: root.rowScale(4); yScale: root.rowScale(4) },
                        Translate { y: root.rowShift(4) }
                    ]
                    x: root.cellX(root._cameraSlot); y: root.rowY(4)
                    width: root._u; height: width
                    circle: true
                    momentary: true
                    icon: "camera-photo-symbolic"
                    visible: !ShellState.locked && root._cameraId !== ""
                    onClicked: root._launch(root._cameraId, cameraTile)
                }

                // row 5: appearance, night light, battery saver (column 3: screen
                // recording, P2, left empty)
                CCTile {
                    id: appearanceTile
                    objectName: "appearanceTile"
                    reveal: root.rowOpacity(5)
                    transform: [
                        Scale { origin.x: appearanceTile.width / 2; xScale: root.rowScale(5); yScale: root.rowScale(5) },
                        Translate { y: root.rowShift(5) }
                    ]
                    x: root.cellX(0); y: root.rowY(5)
                    width: root._u; height: width
                    circle: true
                    icon: "appearance"
                    active: ShellState.darkMode
                    activeGlyph: CCStyle.blackGlyph
                    onClicked: ShellState.darkMode = !ShellState.darkMode
                }
                CCTile {
                    id: nightShiftTile
                    objectName: "nightShiftTile"
                    reveal: root.rowOpacity(5)
                    transform: [
                        Scale { origin.x: nightShiftTile.width / 2; xScale: root.rowScale(5); yScale: root.rowScale(5) },
                        Translate { y: root.rowShift(5) }
                    ]
                    x: root.cellX(1); y: root.rowY(5)
                    width: root._u; height: width
                    circle: true
                    icon: "night-light-symbolic"
                    active: Display.nightShift
                    activeGlyph: Theme.orange
                    onClicked: Display.nightShift = !Display.nightShift
                }
                CCTile {
                    id: lowPowerTile
                    objectName: "lowPowerTile"
                    reveal: root.rowOpacity(5)
                    transform: [
                        Scale { origin.x: lowPowerTile.width / 2; xScale: root.rowScale(5); yScale: root.rowScale(5) },
                        Translate { y: root.rowShift(5) }
                    ]
                    x: root.cellX(2); y: root.rowY(5)
                    width: root._u; height: width
                    circle: true
                    icon: "battery-level-50-symbolic"
                    active: ShellState.lowPowerMode
                    activeGlyph: CCStyle.batterySaverGlyph
                    onClicked: ShellState.lowPowerMode = !ShellState.lowPowerMode
                }
            }

            // Collapsed connectivity module (fades out as the zoom runs).
            CCConnectivity {
                id: connectivity
                objectName: "ccConnectivity"
                x: root.cellX(0); y: root.rowY(0)
                width: root._half; height: root._half
                radius: CCStyle.squareRadius
                opacity: root.rowOpacity(0) * (1 - Motion.clamp(zoom.value * 3, 0, 1)) * (1 - 0.9 * sliderZoom.value)
                transform: [
                    Scale { origin.x: connectivity.width / 2; xScale: root.rowScale(0); yScale: root.rowScale(0) },
                    Translate { y: root.rowShift(0) }
                ]
                enabled: !root.expanded
                onExpandRequested: root.expand()
            }

            // Zoomed module: laid out at its final size, scaled up from the small one.
            CCExpanded {
                id: expandedView
                objectName: "ccExpanded"
                readonly property real e: zoom.value
                readonly property real tw: root._w
                readonly property real th: Math.min(root.height - root._y0 - Theme.safeArea.bottom - Theme.spacing.xl, 320)
                width: tw; height: th
                visible: e > 0.001
                enabled: root._expanded
                x: Motion.mix(connectivity.x, root._x0, e)
                y: Motion.mix(connectivity.y, root._y0, e)
                transform: Scale {
                    xScale: Motion.mix(connectivity.width / expandedView.tw, 1, expandedView.e)
                    yScale: Motion.mix(connectivity.height / expandedView.th, 1, expandedView.e)
                }
                contentOpacity: Motion.map(e, 0.3, 0.8, 0, 1)
                opacity: Motion.map(e, 0, 0.15, 0, 1)
            }

            // Zoomed slider: a 320 x 440 platter centred on screen, grown from the slider.
            CCSliderExpanded {
                id: sliderExpanded
                objectName: "ccSliderExpanded"
                readonly property real e: sliderZoom.value
                readonly property Item from: root._sliderShown === "volume" ? volumeSlider : brightnessSlider
                readonly property real tx: (root.width - CCStyle.platterWidth) / 2
                readonly property real ty: Math.max(root._y0, (root.height - CCStyle.platterHeight) / 2)
                kind: root._sliderShown
                width: CCStyle.platterWidth; height: CCStyle.platterHeight
                visible: e > 0.001
                enabled: root._sliderKind !== ""
                x: Motion.mix(from.x, tx, e)
                y: Motion.mix(from.y, ty, e)
                transform: Scale {
                    xScale: Motion.mix(sliderExpanded.from.width / CCStyle.platterWidth, 1, sliderExpanded.e)
                    yScale: Motion.mix(sliderExpanded.from.height / CCStyle.platterHeight, 1, sliderExpanded.e)
                }
                contentOpacity: Motion.map(e, 0.3, 0.8, 0, 1)
                opacity: Motion.map(e, 0, 0.15, 0, 1)
            }
        }
    }

    // ---------------------------------------------------------------- apps
    function _resolve(mockId: var, query: var): var {
        var id = "org.tessera.mock." + mockId
        if (AppModel.indexOf(id) >= 0)
            return id
        var r = AppModel.search(query, 1)
        return r.length > 0 ? r[0].appId : ""
    }
    readonly property int _timerSlot: 1
    readonly property int _calculatorSlot: _timerSlot + (_clockId !== "" ? 1 : 0)
    readonly property int _cameraSlot: _calculatorSlot + (_calculatorId !== "" ? 1 : 0)
    readonly property string _clockId: { AppModel.count; return _resolve("clock", "clock") }
    readonly property string _calculatorId: { AppModel.count; return _resolve("calculator", "calculator") }
    readonly property string _cameraId: { AppModel.count; return _resolve("camera", "camera") }

    function _launch(appId: var, tile: var): void {
        ShellState.launchOrigin = tile.mapToItem(null, 0, 0, tile.width, tile.height)
        ShellState.launchingAppId = appId
        ShellState.ccOpen = false
        AppModel.launch(appId)
    }
}
