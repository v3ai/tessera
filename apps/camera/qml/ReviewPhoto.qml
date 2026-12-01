// ReviewPhoto - one page of the capture review: a photo that fits the page, pinches up to 6x
// (anchored under the fingers), double-taps in and out with a spring and pans while zoomed.
// A local copy of the Photos viewer page until the Kit has a shared ZoomView (core request).
// Videos show their poster frame with a play glyph (inline playback is a later step).
import QtQuick
import Tessera.Kit

Item {
    id: root

    property url source
    property bool video: false
    readonly property int photoWidth: full.implicitWidth > 0 ? full.implicitWidth : 3
    readonly property int photoHeight: full.implicitHeight > 0 ? full.implicitHeight : 4
    property real maxZoom: 6
    readonly property real zoom: zs.value
    readonly property bool zoomed: zs.value > 1.03
    readonly property bool ready: full.status === Image.Ready
    readonly property real aspect: photoWidth > 0 && photoHeight > 0 ? photoWidth / photoHeight : 1
    readonly property real fitW: aspect > width / Math.max(1, height) ? width : height * aspect
    readonly property real fitH: aspect > width / Math.max(1, height) ? width / aspect : height

    signal tapped()

    function resetZoom() {
        zs.stop()
        zs.snapTo(1)
        flick.contentX = 0
        flick.contentY = 0
    }
    // Zoom to `target` keeping the photo point under (ax, ay) (page coordinates) where it is.
    function zoomTo(target, ax, ay) {
        _anchor(ax, ay)
        zs.animateTo(target, 0)
    }
    property double _lastToggle: 0
    function toggleZoom(ax, ay) {
        const now = Date.now()
        if (now - _lastToggle < 280)      // a touch double tap can also arrive as a mouse double click
            return
        _lastToggle = now
        tapTimer.stop()
        zoomTo(zs.target > 1.05 ? 1 : Math.min(maxZoom, 2.6), ax, ay)
        KitHaptics.selection()
    }

    property real _ax: width / 2
    property real _ay: height / 2
    property real _fx: 0.5
    property real _fy: 0.5
    function _anchor(ax, ay) {
        _ax = ax
        _ay = ay
        const cw = Math.max(1, flick.contentWidth), ch = Math.max(1, flick.contentHeight)
        _fx = KitMotion.clamp((flick.contentX + ax - content.x) / cw, 0, 1)
        _fy = KitMotion.clamp((flick.contentY + ay - content.y) / ch, 0, 1)
    }
    function _apply() {
        const s = zs.value
        const cw = fitW * s, ch = fitH * s
        flick.contentWidth = cw
        flick.contentHeight = ch
        const ox = Math.max(0, (width - cw) / 2), oy = Math.max(0, (height - ch) / 2)
        flick.contentX = KitMotion.clamp(ox + _fx * cw - _ax, 0, Math.max(0, cw - width))
        flick.contentY = KitMotion.clamp(oy + _fy * ch - _ay, 0, Math.max(0, ch - height))
    }
    onFitWChanged: if (!zoomed) _apply()
    onFitHChanged: if (!zoomed) _apply()

    KitSpring {
        id: zs
        value: 1
        epsilon: 0.0005
        response: 0.38
        dampingFraction: 0.86
        onValueChanged: root._apply()
    }

    // Pinch through a PinchHandler on a plain Item, not a PinchArea: QQuickPinchArea declares its
    // own `enabled`, which Qt 6.12 reports at load as overriding Item.enabled.
    Item {
        id: pinchArea
        anchors.fill: parent

        PinchHandler {
            id: pinch
            objectName: "zoomPinch"
            target: null
            // Like PinchArea: take the points as soon as two fingers move, so the views and
            // cells below never see a click or a drag, and keep them (no hand-over to a pager).
            dragThreshold: 2
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property real startZoom: 1
            onActiveChanged: {
                if (active) {
                    zs.stop()
                    startZoom = zs.value
                    root._anchor(centroid.position.x, centroid.position.y)
                } else if (zs.value < 1 || zs.value > root.maxZoom) {
                    zs.animateTo(KitMotion.clamp(zs.value, 1, root.maxZoom), 0)
                }
            }
            onActiveScaleChanged: {
                if (!active)
                    return
                root._ax = centroid.position.x
                root._ay = centroid.position.y
                // Past the limits the photo resists like a rubber band.
                let z = startZoom * activeScale
                if (z < 1)
                    z = 1 - KitMotion.rubberBand(1 - z, 1, 0.9) * 0.45
                else if (z > root.maxZoom)
                    z = root.maxZoom + KitMotion.rubberBand(z - root.maxZoom, root.maxZoom, 0.5) * 0.3
                zs.snapTo(z)
            }
        }

        Flickable {
            id: flick
            objectName: "zoomFlick"
            anchors.fill: parent
            contentWidth: root.fitW
            contentHeight: root.fitH
            interactive: root.zoomed
            boundsBehavior: Flickable.DragAndOvershootBounds
            clip: false

            Item {
                id: content
                x: Math.max(0, (flick.width - width) / 2)
                y: Math.max(0, (flick.height - height) / 2)
                width: flick.contentWidth
                height: flick.contentHeight

                // Zoomed photo: the interactive Flickable holds the press grab, so taps come from a
                // MouseArea inside its content (the Flickable still steals the press for a pan).
                MouseArea {
                    objectName: "zoomedTaps"
                    anchors.fill: parent
                    enabled: root.zoomed
                    acceptedButtons: Qt.LeftButton
                    onClicked: (m) => {
                        const p = mapToItem(root, m.x, m.y)
                        root.registerTap(p.x, p.y)
                    }
                    onDoubleClicked: (m) => {
                        const p = mapToItem(root, m.x, m.y)
                        root.toggleZoom(p.x, p.y)
                    }
                }
                Image {
                    id: full
                    objectName: "fullImage"
                    anchors.fill: parent
                    source: root.source
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: 2048
                    sourceSize.height: 2048
                    asynchronous: true
                    cache: false
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
                }
                // Video: poster frame + play glyph.
                Rectangle {
                    anchors.centerIn: parent
                    visible: root.video
                    width: 64
                    height: 64
                    radius: 32
                    color: Qt.rgba(0, 0, 0, 0.45)
                    KitIcon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 3
                        path: "M8 5 L19 12 L8 19 Z"
                        filled: true
                        size: 28
                        color: "white"
                    }
                }
            }
        }
    }

    // One tap toggles the bars (after a short wait, so a double tap does not flicker them);
    // the second tap of a pair zooms.
    Timer {
        id: tapTimer
        interval: 300
        onTriggered: root.tapped()
    }
    property double _lastTapMs: 0
    property point _lastTapPos: Qt.point(-100, -100)
    // Own double-tap detection on the wall clock (TapHandler.tapCount depends on event timestamps).
    function registerTap(x, y) {
        const now = Date.now()
        const close = Math.abs(x - _lastTapPos.x) < 40 && Math.abs(y - _lastTapPos.y) < 40
        if (now - _lastTapMs < 380 && close) {
            _lastTapMs = 0
            toggleZoom(x, y)
        } else {
            _lastTapMs = now
            _lastTapPos = Qt.point(x, y)
            tapTimer.restart()
        }
    }

    // Fitted photo: nothing holds a grab, a plain tap handler sees every touch.
    TapHandler {
        id: taps
        objectName: "zoomTaps"
        enabled: !root.zoomed
        gesturePolicy: TapHandler.DragThreshold
        onTapped: (point) => root.registerTap(point.position.x, point.position.y)
    }
}
