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
    readonly property real _edge: 22              // width of the back-swipe start strip

    clip: true

    KitSpring {
        id: slide
        value: 1
        response: 0.42
        dampingFraction: 1.0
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
        if (_popping)
            return null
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
            slide.snapTo(0)
            _layout()
            if (KitMotion.reduced) {
                slide.snapTo(1)
                _finish()
            } else {
                slide.animateTo(1, 0)
            }
        }
        pushed(item)
        return item
    }

    function pop() {
        if (_pages.length < 2 || _popping)
            return
        _popping = true
        if (KitMotion.reduced) {
            slide.snapTo(0)
            _finish()
        } else {
            slide.animateTo(0, 0)
        }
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
                page.x = Math.max(0, (1 - p) * nav.width)
            } else if (i === n - 2) {
                page.visible = p < 1
                page.x = -parallax * nav.width * p
            } else {
                page.visible = false
                page.x = 0
            }
        }
        const below = n >= 2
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
                    slide.snapTo(1)
                    return
                }
                nav._dragging = false
                if (nav.depth < 2)
                    return
                const w = nav.width
                const vx = centroid.velocity.x
                const dx = translation.x
                // Where the page would come to rest if flung: past half way pops.
                if (KitMotion.project(dx, vx) > w * 0.5 || dx > w * 0.5) {
                    nav._popping = true
                    KitHaptics.impact(KitHaptics.Light)
                    slide.animateTo(0, -vx / w)
                } else {
                    slide.animateTo(1, -vx / w)
                }
            }
            onTranslationChanged: {
                if (active)
                    slide.snapTo(1 - KitMotion.clamp(translation.x / nav.width, 0, 1))
            }
        }
    }
}
