// NavigationStack - push / pop navigation between Pages.
//
//   NavigationStack { id: nav; anchors.fill: parent; initialItem: rootPage }
//   nav.push(detailComponent, { title: "Details" })       // Component or url
//   nav.pop();  nav.popToRoot()
//
// Pushed pages slide in from the right while the page below moves back at a
// third of the speed and dims (parallax). Dragging from the left edge pops
// interactively: the finger drives the transition 1:1 and the release velocity
// hands over to a spring. Pages get `stack` set to this NavigationStack.
// With reduce motion a push or pop by tap cross-fades the pages instead (no slide, no dim);
// the finger-driven back swipe still slides.
import QtQuick

Item {
    id: nav

    property Component initialItem: null
    property bool backGesture: true
    readonly property int depth: _pages.length
    readonly property Item currentPage: _pages.length > 0 ? _pages[_pages.length - 1] : null
    readonly property bool busy: slide.running || _dragging
    // 1 = top page fully shown, 0 = top page fully off screen to the right.
    readonly property real progress: slide.value
    property real parallax: 0.3
    signal pushed(Item page)
    signal popped()

    property var _pages: []
    property bool _popping: false
    property bool _dragging: false
    // The running transition is a reduce-motion cross-fade (top page opacity = progress, x = 0).
    property bool _fade: false
    readonly property real _edge: 22              // width of the back-swipe start strip

    clip: true

    KitSpring {
        id: slide
        value: 1
        preset: nav._fade ? KitMotion.fade : KitMotion.push
        epsilon: 0.0005
        onSettled: nav._finish()
    }

    function previousTitle(page) {
        const i = _pages.indexOf(page)
        return i > 0 ? _pages[i - 1].title : ""
    }

    function _create(source, props) {
        let comp = source
        if (source && !source.createObject)
            comp = Qt.createComponent(source)
        if (!comp || comp.status === Component.Error) {
            console.warn("NavigationStack: cannot create page", comp ? comp.errorString() : source)
            return null
        }
        const initial = Object.assign({ "stack": nav, "width": nav.width, "height": nav.height }, props || {})
        const item = comp.createObject(nav, initial)
        if (!item)
            console.warn("NavigationStack: page creation failed", comp.errorString())
        return item
    }

    function push(source, props) {
        // A pop is still animating: complete it now so the tap is not lost.
        if (_popping) {
            slide.snapTo(0)
            _finish()
        }
        const item = _create(source, props)
        if (!item)
            return null
        const pages = _pages.slice()
        pages.push(item)
        _pages = pages
        _layout()
        if (pages.length === 1) {
            slide.snapTo(1)
            _layout()
        } else {
            _fade = KitMotion.reduced
            slide.snapTo(0)
            _layout()
            slide.animateTo(1, 0)
        }
        pushed(item)
        return item
    }

    function pop() {
        if (_pages.length < 2 || _popping)
            return
        _popping = true
        if (!_dragging)
            _fade = KitMotion.reduced
        slide.animateTo(0, 0)
    }

    function popToRoot() {
        if (_pages.length < 2 || _popping)
            return
        // Drop everything between root and the top page, then animate the top page away.
        const keep = [_pages[0], _pages[_pages.length - 1]]
        for (let i = 1; i < _pages.length - 1; ++i)
            _pages[i].destroy()
        _pages = keep
        pop()
    }

    function _finish() {
        if (_popping) {
            const pages = _pages.slice()
            const gone = pages.pop()
            _pages = pages
            gone.destroy()
            _popping = false
            slide.snapTo(1)
            popped()
        }
        _fade = false
        _layout()
    }

    // Positions: top page x = (1 - p) * width; the one below moves left by parallax * p * width.
    function _layout() {
        const n = _pages.length
        const p = slide.value
        for (let i = 0; i < n; ++i) {
            const page = _pages[i]
            page.width = nav.width
            page.height = nav.height
            page.z = i * 2
            if (i === n - 1) {
                page.visible = true
                page.x = _fade ? 0 : Math.max(0, (1 - p) * nav.width)
                page.opacity = _fade ? KitMotion.clamp(p, 0, 1) : 1
            } else if (i === n - 2) {
                page.visible = p < 1
                page.x = _fade ? 0 : -parallax * nav.width * p
                page.opacity = 1
            } else {
                page.visible = false
                page.x = 0
                page.opacity = 1
            }
        }
        const below = n >= 2 && !_fade
        dim.visible = below && p < 1
        dim.z = (n - 1) * 2 - 1
        dim.opacity = p * 0.14
        edgeShadow.visible = below && p < 1
        edgeShadow.z = (n - 1) * 2 - 0.5
        edgeShadow.x = (n > 0 ? _pages[n - 1].x : 0) - edgeShadow.width
    }
    onWidthChanged: _layout()
    onHeightChanged: _layout()
    Connections {
        target: slide
        function onValueChanged() { nav._layout() }
    }

    Component.onCompleted: {
        if (initialItem)
            push(initialItem)
    }

    Rectangle {
        id: dim
        anchors.fill: parent
        color: "#000000"
        visible: false
    }
    Rectangle {
        id: edgeShadow
        width: 10
        height: parent.height
        visible: false
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.5 : 0.16) }
        }
    }

    // Interactive back swipe from the left edge.
    Item {
        id: edgeStrip
        objectName: "backSwipe"
        z: 1000
        width: nav._edge
        height: parent.height
        enabled: nav.backGesture && nav.depth > 1 && !nav._popping
        DragHandler {
            id: backDrag
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: {
                if (active) {
                    nav._dragging = true
                    nav._fade = false
                    slide.snapTo(1)
                    return
                }
                nav._dragging = false
                if (nav.depth < 2)
                    return
                const w = nav.width
                // Finger velocity tracked by the spring (progress/s; 0 if the finger rested
                // 80 ms before lifting), converted to pt/s to the right.
                const vx = -slide.releaseVelocity() * w
                const dx = (1 - slide.value) * w
                // Pop when the projected resting point is past half way, unless the finger is
                // moving back left (motion spec 4.4). No haptic.
                if (vx >= -100 && KitMotion.project(dx, vx) > w * 0.5) {
                    nav._popping = true
                    slide.animateTo(0)
                } else {
                    slide.animateTo(1)
                }
            }
            onTranslationChanged: {
                if (active)
                    slide.snapTo(1 - KitMotion.clamp(translation.x / nav.width, 0, 1))
            }
        }
    }
}
