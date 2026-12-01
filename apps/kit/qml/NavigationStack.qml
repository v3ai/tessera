// NavigationStack - push / pop navigation between Pages.
//
//   NavigationStack { id: nav; anchors.fill: parent; initialItem: rootPage }
//   nav.push(detailComponent, { title: "Details" })       // Component or url
//   nav.pop();  nav.popToRoot();  nav.popTo(page)
//
// Pushed pages slide in from the right while the page below moves back at 30% and dims
// (parallax). Bar items do not slide: each page's bar stays in place and cross-fades with the
// transition progress. Dragging from the left edge (or rightwards across the content, see
// `contentBackGesture`) pops interactively: the finger drives the transition 1:1 and the release
// velocity hands over to a spring. Everything is interruptible: back taps during a pop pop one
// more level, a back swipe can grab a transition that is still settling.
// Pages get `stack` set to this NavigationStack.
// With reduce motion a push or pop by tap cross-fades the pages instead (no slide, no dim);
// the finger-driven back swipe still slides.
import QtQuick

Item {
    id: nav

    property Component initialItem: null
    property bool backGesture: true
    // Rightward swipes that start in the page content (not only the edge strip) also go back.
    property bool contentBackGesture: true
    readonly property int depth: _pages.length
    readonly property Item currentPage: _pages.length > 0 ? _pages[_pages.length - 1] : null
    readonly property var pages: _pages
    readonly property bool busy: slide.running || _dragging
    // 1 = top page fully shown, 0 = top page fully off screen to the right.
    readonly property real progress: slide.value
    property real parallax: 0.3
    signal pushed(Item page)
    signal popped()
    // Every change of the transition progress (app chrome that must follow, e.g. a bottom bar).
    signal transitionProgress(real p)

    property var _pages: []
    property bool _popping: false
    property bool _dragging: false
    // The running transition is a reduce-motion cross-fade (top page opacity = progress, x = 0).
    property bool _fade: false
    readonly property real _edge: KitTheme.backSwipeEdge + 2   // start strip of the edge swipe
    property var _lastPush: null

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

    function _propsKey(props) {
        try {
            return JSON.stringify(props || {})
        } catch (e) {
            return String(Math.random())
        }
    }

    function push(source, props) {
        // A double tap on a button that pushes must not push the same page twice.
        const now = Date.now()
        const key = _propsKey(props)
        if (_lastPush && _lastPush.source === source && _lastPush.key === key && now - _lastPush.time < 300
                && _lastPush.page && currentPage === _lastPush.page && _pages.length > 1)
            return _lastPush.page
        // A pop is still animating: complete it now so the tap is not lost.
        if (_popping) {
            slide.snapTo(0)
            _finish()
        }
        const item = _create(source, props)
        if (!item)
            return null
        _lastPush = { source: source, key: key, time: now, page: item }
        const pages = _pages.slice()
        pages.push(item)
        _pages = pages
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
        if (_pages.length < 2)
            return
        if (_popping) {
            // Back tapped again while a pop runs: drop the page in flight, the next one takes its
            // place and the same animation (p, velocity) carries on one level further down.
            if (_pages.length < 3)
                return
            const pages = _pages.slice()
            const gone = pages.pop()
            _pages = pages
            gone.destroy()
            _layout()
            popped()
            return
        }
        _popping = true
        if (!_dragging)
            _fade = KitMotion.reduced
        // From wherever the transition is (a push may still be settling), with its velocity.
        slide.animateTo(0, slide.running ? slide.velocity : 0)
    }

    // Pops back to `page` (which stays), destroying the pages between it and the top at once.
    function popTo(page) {
        const i = _pages.indexOf(page)
        if (i < 0 || i >= _pages.length - 1)
            return
        if (_popping) {
            slide.snapTo(0)
            _finish()
            if (_pages.indexOf(page) >= _pages.length - 1)
                return
        }
        const top = _pages[_pages.length - 1]
        const keep = _pages.slice(0, i + 1)
        for (let k = i + 1; k < _pages.length - 1; ++k)
            _pages[k].destroy()
        keep.push(top)
        _pages = keep
        _layout()
        pop()
    }

    function popToRoot() {
        if (_pages.length < 2)
            return
        popTo(_pages[0])
    }

    function _finish() {
        if (_popping && slide.value <= 0.0005) {
            const pages = _pages.slice()
            const gone = pages.pop()
            _pages = pages
            gone.destroy()
            _popping = false
            slide.snapTo(1)
            popped()
        } else if (_popping && slide.value >= 0.9995) {
            _popping = false
        }
        _fade = false
        _layout()
    }

    // Positions: top page x = (1 - p) * width; the one below moves left by parallax * p * width.
    // Bar items of both pages stay in place and cross-fade (Page reads the _bar* values).
    function _layout() {
        const n = _pages.length
        const p = slide.value
        const w = nav.width
        for (let i = 0; i < n; ++i) {
            const page = _pages[i]
            page.width = nav.width
            page.height = nav.height
            page.z = i * 2
            const isPage = page._barOpacity !== undefined
            if (i === n - 1) {
                page.visible = true
                page.x = _fade ? 0 : Math.max(0, (1 - p) * w)
                page.opacity = _fade ? KitMotion.clamp(p, 0, 1) : 1
                if (isPage) {
                    const below = n >= 2 ? _pages[n - 2] : null
                    const moving = n >= 2 && p < 1
                    page._barOpacity = moving ? KitMotion.clamp(2 * p - 1, 0, 1) : 1
                    page._titleShift = moving ? 0.25 * w * (1 - p) : 0
                    // Both pages have a back button: it stays put. First push from the root:
                    // it fades in and grows from 0.8.
                    const peerBack = below && below.canGoBack === true
                    page._backOpacity = !moving || peerBack ? 1 : p
                    page._backScale = !moving || peerBack ? 1 : 0.8 + 0.2 * p
                    page._transition = moving ? p : 1
                }
            } else if (i === n - 2) {
                page.visible = p < 1
                page.x = _fade ? 0 : -parallax * w * p
                page.opacity = 1
                if (isPage) {
                    page._barOpacity = KitMotion.clamp(1 - 2 * p, 0, 1)
                    page._titleShift = -0.15 * w * p
                    page._backOpacity = 1
                    page._backScale = 1
                    page._transition = 1 - p
                }
            } else {
                page.visible = false
                page.x = 0
                page.opacity = 1
            }
        }
        const below = n >= 2 && !_fade
        dim.visible = below && p < 1
        dim.z = (n - 1) * 2 - 1
        dim.opacity = p * (KitTheme.dark ? 0.25 : 0.10)
        edgeShadow.visible = below && p < 1
        edgeShadow.z = (n - 1) * 2 - 0.5
        edgeShadow.x = (n > 0 ? _pages[n - 1].x : 0) - edgeShadow.width
        transitionProgress(p)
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
    Component.onDestruction: slide.stop()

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
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.35 : 0.12) }
        }
    }

    // ------------------------------------------------------------------ back swipe
    readonly property bool _swipeAllowed: backGesture && depth > 1
                                          && !(currentPage && currentPage.backGesture === false)

    function _beginSwipe() {
        _dragging = true
        _popping = false
        _fade = false                      // the finger-driven back swipe always slides
        _swipeStart = slide.value
        slide.snapTo(slide.value)          // grab the transition where it is
    }
    function _trackSwipe(dx) {
        slide.snapTo(KitMotion.clamp(_swipeStart - dx / nav.width, 0, 1))
    }
    function _endSwipe(vx) {
        _dragging = false
        if (nav.depth < 2) {
            slide.animateTo(1, 0)
            return
        }
        const w = nav.width
        const x = (1 - slide.value) * w            // where the page is now
        // Finger velocity tracked by the spring from the snapTo() samples (progress/s; 0 if the
        // finger rested 80 ms before lifting), converted to pt/s to the right. The handler's
        // centroid velocity (`vx`) has no rest rule, so it is not used for the decision.
        const v = -slide.releaseVelocity() * w
        // Pop when the projected resting point is past half way, unless the finger is moving back
        // left (motion spec 4.4). No haptic.
        const commit = v >= -100 && KitMotion.project(x, v) > 0.5 * w
        if (commit) {
            _popping = true
            Qt.inputMethod.hide()
            slide.animateTo(0, -v / w)
        } else {
            slide.animateTo(1, -v / w)
        }
    }
    property real _swipeStart: 1

    // Edge strip: always starts a back swipe (wins over everything in the page).
    Item {
        id: edgeStrip
        objectName: "backSwipe"
        z: 1000
        width: nav._edge
        height: parent.height
        enabled: nav._swipeAllowed
        DragHandler {
            id: backDrag
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            dragThreshold: KitTheme.touchSlop
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: {
                if (active)
                    nav._beginSwipe()
                else
                    nav._endSwipe(centroid.velocity.x)
            }
            onTranslationChanged: {
                if (active)
                    nav._trackSwipe(translation.x)
            }
        }
    }

    // Content swipe: a rightward drag within 30 degrees of horizontal anywhere in the page.
    // Items that move horizontally themselves (swipe rows, sliders, toggles, segmented controls,
    // horizontal flickables that can still scroll left, focused text fields, anything with
    // `KitGesture.claimsHorizontal: true`) keep the touch, and a list that is already scrolling
    // wins. The handler only watches (passive grab) until the first `touchSlop` of movement has
    // decided; a touch that is not a back swipe raises its threshold out of reach until the next
    // press, so it never steals it from the page.
    property bool _contentDecided: false
    property bool _contentBlocked: false
    DragHandler {
        id: contentDrag
        objectName: "contentBackSwipe"
        target: null
        xAxis.enabled: true
        yAxis.enabled: false
        dragThreshold: nav._contentBlocked ? 30000 : KitTheme.touchSlop + 6
        enabled: nav._swipeAllowed && nav.contentBackGesture
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onGrabChanged: (transition, point) => {
            if (transition !== PointerDevice.GrabPassive || active)
                return
            // A new touch: decide what we may do with it.
            const pt = point.pressPosition
            const page = nav.currentPage
            const f = page ? page.flickable : null
            const blocked = pt.x <= nav._edge || !page || (f !== null && f.moving)
                    || KitGesture.claimsAt(page, pt.x - page.x, pt.y - page.y)
            nav._contentDecided = blocked
            nav._contentBlocked = blocked
        }
        onCentroidChanged: {
            if (active || nav._contentDecided || centroid.pressedButtons === Qt.NoButton)
                return
            const dx = centroid.position.x - centroid.pressPosition.x
            const dy = centroid.position.y - centroid.pressPosition.y
            if (Math.abs(dx) < KitTheme.touchSlop && Math.abs(dy) < KitTheme.touchSlop)
                return
            nav._contentDecided = true
            if (!(dx >= KitTheme.touchSlop && dx >= 1.73 * Math.abs(dy)))
                nav._contentBlocked = true         // leave this touch to the page
        }
        onActiveChanged: {
            if (active) {
                nav._beginSwipe()
                nav._trackSwipe(translation.x)
            } else {
                nav._endSwipe(centroid.velocity.x)
            }
        }
        onTranslationChanged: {
            if (active)
                nav._trackSwipe(translation.x)
        }
    }
}
