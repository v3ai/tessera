// AppSurfaceView — renders one AppWindowModel entry: the live Wayland surface
// (ShellSurfaceItem, popups included) or, for mock windows, a placeholder.
//
//   AppSurfaceView { window: AppWindowModel.get(0); width: ...; height: ... }
//
// Several views of one window may exist at once (app layer + switcher card);
// set `interactive: false` on all but the one that should receive input.
// takeFocus() gives the live surface Qt focus, the seat's keyboard focus and
// text-input focus (needed for the on-screen keyboard); only call it on the
// view that holds the input (`focusable`, by default the interactive one).
//
// A client wider than the view (a desktop app that draws at its own minimum size
// although it was configured to the app area) is scaled down to the view's width,
// keeping its aspect, top-left aligned; input maps back through the transform.
// Height alone never scales (the keyboard shortens app views on purpose).
//
// Keyboard inset: the app layer shortens the focused app by ShellState.keyboardHeight the
// moment the keyboard starts to slide in, and the client needs a few frames to draw at the
// new size. So the app layer's view of a top-level window (interactive, no parent window)
// draws past its bottom edge, down to the screen edge under the keyboard (`bottomOverhang`):
// the client's last, still tall buffer until the short one arrives (the keyboard slides up
// over app content, never over a black gap), and below a buffer that ends early, that
// buffer's bottom row stretched down (the edge fill). The keyboard's rounded corners and its
// translucent panel then show the app's own bottom colour instead of the black backdrop
// behind the app layer. When the keyboard goes away, the edge fill covers the strip the
// client has not drawn yet at its grown size for a moment (`edgeHold`).
//
// Frame (`frame: true`: app windows on screen, switcher cards, zooms): the view covers the
// window's whole screen frame. Edge-to-edge (Kit) windows and fullscreen clients fill it; any
// other app window sits below the status bar (`contentTop`) and the strip above it is filled
// with the colour of the client's top edge (`stripColor`: the window's sampled `topColor`, the
// theme background until the first sample), never black. The view on screen samples that
// colour (`sampleTopEdge`, EdgeColorSampler) into AppWindowModel, so every view of the window
// (cards, zooms) shows the same strip.
import QtQuick
import QtWayland.Compositor

Item {
    id: root
    // A row from AppWindowModel (get()/window() map, or model data in a delegate).
    property var window: null
    property bool interactive: true
    // May take the focus while not interactive: the app layer's view during the launch
    // animation, so a client that focuses a text field at start has text-input focus when
    // it enables it (Qt's compositor drops text-input requests from an unfocused client).
    property bool focusable: interactive
    readonly property var shellSurface: window && window.shellSurface ? window.shellSurface : null
    readonly property bool isMock: shellSurface === null
    readonly property int windowId: window && window.windowId !== undefined ? window.windowId : -1
    // Size the client's current buffer covers, in points (0 for mock windows).
    readonly property real surfaceWidth: isMock ? 0 : surfaceItem.width
    readonly property real surfaceHeight: isMock ? 0 : surfaceItem.height
    // < 1 while the client's buffer is wider than the view (see above).
    readonly property real fitScale: !isMock && width > 0 && surfaceItem.width > width + 0.5
                                     ? width / surfaceItem.width : 1
    // Points this view draws below its bottom edge while the keyboard shortens it (header).
    readonly property bool isTopLevel: !(window && window.parentWindowId !== undefined && window.parentWindowId >= 0)
    property real bottomOverhang: interactive && isTopLevel && ShellState.keyboardVisible && !ShellState.locked
                                  ? ShellState.keyboardHeight : 0
    // Top of the edge fill in view coordinates (the clipper's bottom while there is none).
    readonly property real edgeFillTop: edgeFill.visible ? edgeFill.y : clipper.height
    // Screen frame of an app window (see above).
    property bool frame: false
    // Sample the client's top edge (only the view on screen does).
    property bool sampleTopEdge: false
    readonly property bool edgeToEdge: window !== null && window.edgeToEdge === true
    readonly property bool fullscreenWindow: window !== null && window.fullscreen === true
    // Where the client starts inside the view: below the status bar for app-area windows in a frame.
    readonly property real contentTop: frame && isTopLevel && !edgeToEdge && !fullscreenWindow ? Theme.statusBarHeight : 0
    readonly property color stripColor: window !== null && window.topColor !== undefined && window.topColor.valid
                                        ? window.topColor : Theme.background

    function takeFocus(): void {
        if (!isMock && focusable)
            surfaceItem.takeFocus()
    }

    onBottomOverhangChanged: { edgeHold.restart(); refreshEdgeFill() }

    // The edge fill is not live (a live source re-renders the whole client surface every frame),
    // so it must be told when what it shows may have changed: the client committed a buffer, the
    // buffer's size or the keyboard's inset changed, or the fill appeared. A capture taken in the
    // frame where the geometry changed can still hold the previous buffer (its new row is not
    // uploaded yet), and no commit follows to correct it, which left a stale, stretched band of
    // old content (it reads as a blurred area) around the keyboard. So every request is repeated
    // after the next frames (`edgeSettle`). `edgeFillRefreshes` counts the requests (tests).
    property int edgeFillRefreshes: 0
    function refreshEdgeFill(): void {
        ++edgeFillRefreshes
        edgeFill.scheduleUpdate()
        edgeSettle.restart()
    }
    Timer {
        id: edgeSettle
        interval: 48     // a few frames: the new buffer is on the GPU by then
        onTriggered: edgeFill.scheduleUpdate()
    }
    Timer {
        id: edgeHold
        // Long enough for a busy client to redraw at its grown size; a client that keeps a
        // shorter size than configured gets the plain backdrop back afterwards.
        interval: 1000
        onTriggered: root.refreshEdgeFill()     // the fill hides now: leave nothing stale behind
    }

    EdgeColorSampler {
        id: edgeSampler
        item: surfaceItem
        active: root.sampleTopEdge && !root.isMock && root.windowId >= 0
        onColorChanged: AppWindowModel.setTopColor(root.windowId, color)
    }

    // The view's clip, extended down by the overhang.
    Item {
        id: clipper
        width: root.width
        height: root.height + root.bottomOverhang
        clip: true

        // The status bar strip of an app-area window (frame).
        Rectangle {
            objectName: "topStrip"
            width: parent.width
            height: root.contentTop
            visible: root.contentTop > 0
            color: root.stripColor
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }

        AppShellSurfaceItem {
            id: surfaceItem
            y: root.contentTop
            visible: !root.isMock
            shellSurface: root.shellSurface
            autoCreatePopupItems: true
            // The built-in xdg integration repositions moveItem on maximize/move
            // requests; layout belongs to the shell, so give it a dummy.
            moveItem: Item {}
            inputEventsEnabled: root.interactive
            touchEventsEnabled: root.interactive
            transform: Scale { xScale: root.fitScale; yScale: root.fitScale }
        }

        // Edge fill: the buffer's bottom row, stretched over what the client's current buffer
        // does not cover of the overhang (keyboard up) or of the view (just after it went away).
        ShaderEffectSource {
            id: edgeFill
            objectName: "edgeFill"
            readonly property real bufferBottom: root.contentTop + surfaceItem.height * root.fitScale
            readonly property real fillTop: root.bottomOverhang > 0 ? Math.max(bufferBottom, root.height) : bufferBottom
            visible: !root.isMock && surfaceItem.height >= 1 && fillTop < clipper.height - 0.5
                     && (root.bottomOverhang > 0 || edgeHold.running)
            y: fillTop
            width: surfaceItem.width * root.fitScale
            height: clipper.height - fillTop
            sourceItem: visible ? surfaceItem : null
            sourceRect: Qt.rect(0, surfaceItem.height - 1, surfaceItem.width, 1)
            textureSize: Qt.size(Math.max(1, Math.ceil(surfaceItem.width)), 1)
            hideSource: false
            // Not live: a live source re-renders the whole client surface into this one row
            // on every frame it is dirty (every frame of a keyboard slide). It updates when
            // the client commits a buffer, and when its inputs change.
            live: false
            smooth: false
            onSourceItemChanged: root.refreshEdgeFill()
            onSourceRectChanged: root.refreshEdgeFill()
            onTextureSizeChanged: root.refreshEdgeFill()
            onVisibleChanged: if (visible) root.refreshEdgeFill()
        }
        Connections {
            target: root.isMock ? null : surfaceItem.surface
            function onRedraw() {
                if (edgeFill.visible)
                    edgeFill.scheduleUpdate()
            }
        }
        // The buffer's size changes before its first new row can be sampled.
        Connections {
            target: root.isMock ? null : surfaceItem
            function onHeightChanged() { root.refreshEdgeFill() }
            function onWidthChanged() { root.refreshEdgeFill() }
        }

        Loader {
            // The clipper below the strip: a mock window reaches under the keyboard too.
            y: root.contentTop
            width: parent.width
            height: Math.max(0, parent.height - root.contentTop)
            active: root.isMock && root.window !== null
            sourceComponent: Rectangle {
                readonly property color tint: root.window && root.window.color ? root.window.color : Theme.gray
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.lighter(tint, 1.35) }
                    GradientStop { position: 1.0; color: Qt.darker(tint, 1.25) }
                }
                Column {
                    // Centred in the view, not in the overhang.
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: (root.height - root.contentTop - height) / 2
                    spacing: Theme.spacing.m
                    AppIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        appId: root.window && root.window.appId ? root.window.appId : ""
                        size: 88
                    }
                    ShellText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.window ? (root.window.name || root.window.title || "") : ""
                        font: Theme.title2
                        color: "white"
                    }
                    ShellText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "mock window"
                        font: Theme.footnote
                        color: Qt.rgba(1, 1, 1, 0.7)
                    }
                }
            }
        }
    }
}
