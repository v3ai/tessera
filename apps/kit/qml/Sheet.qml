// Sheet - modal bottom sheet with detents that follows the finger and dismisses with a downward
// drag or a tap on the dim.
//
//   Sheet { id: sheet; anchors.fill: parent; title: "New item"; detents: ["medium", "large"]
//           InsetGroupedList { anchors.fill: parent } }
//   sheet.present("medium");  sheet.dismiss()
//
// Declare it anywhere (e.g. inside the Page that opens it): inside an AppWindow it moves into the
// window's overlay layer while presented, above the pages and the nav bar (see Overlay.qml).
// `leading` / `trailing` are header slots for Cancel / Done buttons:
//   Sheet { leading: NavButton { text: "Cancel"; onClicked: sheet.dismiss() } ... }
//
// detents: "medium" (half of the large sheet), "large", "fit" (content implicit height + header),
// or { name, fraction } / { name, height } (re-evaluated when the window size changes).
// The whole sheet drags, not only the header: below its largest detent any vertical drag moves the
// sheet (an upward drag on scrolling content expands it first); at the largest detent the content
// scrolls, and a downward drag with the content at its top moves the sheet down. Release projects
// the velocity onto the detents (and "hidden"); a fast downward flick at the smallest detent
// dismisses. Tapping the grabber cycles the detents. `dismissible: false` resists and emits
// dismissAttempted() instead (answer it with an action sheet). `dismissed()` fires when the
// dismissal starts, `closed()` when the sheet is fully off-screen.
// `position` is the sheet's top edge in px, `detent` the current stop name ("" when hidden).
// Presented by a tap the sheet rises with a critically damped spring (no overshoot) and plays no
// haptic. With reduce motion a tap present/dismiss fades the sheet in/out at its detent instead
// of sliding (a finger drag still moves it); `fade` is that opacity.
import QtQuick
import QtQuick.Window

Overlay {
    id: root
    property string title
    property var detents: ["medium", "large"]
    property real mediumFraction: 0.5
    property real largeInset: 12            // gap above the large detent (below the top safe area)
    property bool dismissOnDimTap: true
    property bool dismissible: true
    property bool showHeader: true
    property bool showGrabber: detents.length > 1
    property string largestUndimmedDetent: ""   // detents up to this one do not dim
    property Item leading: null             // header slot, left (e.g. a Cancel button)
    property Item trailing: null            // header slot, right (e.g. a Done button)
    property Item scrollView: null          // content Flickable (auto-detected when null)
    property bool scrollExpands: true
    property color backgroundColor: KitTheme.bg("grouped", root.Elevation.elevated)
    default property alias content: body.data
    readonly property bool presented: _target !== ""
    readonly property string detent: _target
    property alias selectedDetent: root._selected
    readonly property real position: spring.value
    readonly property real mediumY: largeY + (height - largeY) * (1 - mediumFraction)
    // Below the status bar of an edge-to-edge window (KitSafeArea.top of the window it covers).
    readonly property real largeY: root.KitSafeArea.top + largeInset
    readonly property real hiddenY: height
    readonly property real headerHeight: header.height
    signal dismissed()
    signal closed()
    signal dismissAttempted()

    property string _target: ""
    property string _selected: ""
    on_SelectedChanged: if (_selected !== _target && presented) setDetent(_selected)

    visible: presented || spring.running || fader.running || spring.value < hiddenY - 0.5
    // A sheet animating away no longer takes input: taps go to the page underneath
    // straight away (an interactive drag keeps `presented` true until release).
    enabled: presented

    Accessible.role: Accessible.Dialog
    Accessible.name: title

    // No binding on `value`: a declarative binding would snap an open sheet to hiddenY
    // whenever the window resizes. onHeightChanged keeps it on its detent instead.
    onHeightChanged: {
        spring.snapTo(presented ? _y(_target) : hiddenY)
        _keyboardResize()
    }
    Component.onCompleted: spring.snapTo(hiddenY)
    onLeadingChanged: if (leading) leading.parent = leadingSlot
    onTrailingChanged: if (trailing) trailing.parent = trailingSlot

    KitSpring {
        id: spring
        preset: KitMotion.present
        onSettled: if (!root.presented && value >= root.hiddenY - 0.5) root.closed()
    }
    // Opacity of the sheet (reduce motion: fade in/out at the detent instead of sliding).
    KitSpring {
        id: fader
        value: 1
        preset: KitMotion.fade
        epsilon: 0.0005
        onSettled: {
            if (!root.presented && value < 0.5) {
                spring.snapTo(root.hiddenY)
                value = 1
                root.closed()
            }
        }
    }
    readonly property real fade: fader.value

    // ---- detents
    function _name(d) { return typeof d === "string" ? d : (d && d.name !== undefined ? d.name : "") }
    function _find(name) {
        for (const d of detents)
            if (_name(d) === name)
                return d
        return undefined
    }
    readonly property real _fitY: Math.max(largeY, height - (header.height + _contentImplicit))
    readonly property real _contentImplicit: {
        let h = 0
        for (let i = 0; i < body.children.length; ++i) {
            const c = body.children[i]
            h = Math.max(h, c.implicitHeight > 0 ? c.implicitHeight : c.height)
        }
        return h + KitTheme.safeBottom
    }
    function _y(nameOrDetent) {
        const d = typeof nameOrDetent === "string" ? (_find(nameOrDetent) !== undefined ? _find(nameOrDetent) : nameOrDetent) : nameOrDetent
        const n = _name(d)
        if (n === "large")
            return largeY
        if (n === "medium")
            return mediumY
        if (n === "fit")
            return _fitY
        if (d && d.fraction !== undefined)
            return Math.max(largeY, largeY + (height - largeY) * (1 - d.fraction))
        if (d && d.height !== undefined)
            return Math.max(largeY, height - d.height)
        return mediumY
    }
    function _snapDetents() {
        const out = []
        for (const d of detents)
            out.push({ name: _name(d), y: _y(d) })
        return out
    }
    readonly property real _largestY: {
        let y = hiddenY
        for (const d of detents)
            y = Math.min(y, _y(d))
        return y
    }
    readonly property real _smallestY: {
        let y = largeY
        for (const d of detents)
            y = Math.max(y, _y(d))
        return y
    }
    function _detentNames() {
        const s = _snapDetents()
        s.sort((a, b) => b.y - a.y)       // smallest (lowest on screen) first
        return s.map((e) => e.name)
    }

    function present(detent) {
        _attach()
        const names = _detentNames()
        let d = detent !== undefined ? detent : (names.indexOf("medium") >= 0 ? "medium" : names[0])
        if (names.indexOf(d) < 0)
            d = names[0]
        const wasPresented = presented
        _target = d
        _selected = d
        if (KitMotion.reduced) {
            // Fade in at the detent: no slide.
            if (!wasPresented || spring.value > hiddenY - 1)
                fader.snapTo(0)
            spring.stop()
            spring.snapTo(_y(d))
            fader.animateTo(1, 0)
            return
        }
        fader.snapTo(1)
        if (!wasPresented || spring.value > hiddenY - 1)
            spring.snapTo(hiddenY)
        spring.preset = KitMotion.present
        spring.animateTo(_y(d), 0)
    }
    function dismiss() {
        if (!presented)
            return
        _target = ""
        _selected = ""
        if (KitMotion.reduced) {
            fader.animateTo(0, 0)
        } else {
            spring.preset = KitMotion.present
            spring.animateTo(hiddenY, 0)
        }
        dismissed()
    }
    function setDetent(d) {
        if (!presented || _detentNames().indexOf(d) < 0)
            return
        _target = d
        _selected = d
        spring.preset = KitMotion.present
        spring.animateTo(_y(d), 0)
    }
    // Grabber tap: next larger detent, wrapping from the largest to the smallest.
    function cycleDetent() {
        const names = _detentNames()
        if (!presented || names.length < 2)
            return
        const i = names.indexOf(_target)
        setDetent(names[(i + 1) % names.length])
        KitHaptics.impact(KitHaptics.Light)
    }
    // ---- keyboard: the window shrinks while it is up. A sheet below large with a focused text
    // input grows to large (or fit) and returns to its detent when the window grows back.
    property real _lastHeight: -1
    property string _keyboardFrom: ""
    function _inputFocused() {
        let f = Window.activeFocusItem
        if (!f || f.cursorPosition === undefined)
            return false
        for (; f; f = f.parent)
            if (f === root)
                return true
        return false
    }
    function _keyboardResize() {
        const last = _lastHeight
        _lastHeight = height
        if (!presented || last < 0) {
            _keyboardFrom = ""
            return
        }
        if (height < last - 100 && _keyboardFrom === "" && _target !== "large" && _target !== "fit"
                && _inputFocused()) {
            const names = _detentNames()
            const to = names.indexOf("fit") >= 0 ? "fit" : (names.indexOf("large") >= 0 ? "large" : "")
            if (to !== "") {
                _keyboardFrom = _target
                setDetent(to)
            }
        } else if (height > last + 100 && _keyboardFrom !== "") {
            const back = _keyboardFrom
            _keyboardFrom = ""
            setDetent(back)
        }
    }
    onPresentedChanged: {
        _lastHeight = height
        _keyboardFrom = ""
    }

    // ---- appearance by height: floating (inset, round corners, shadow) below large,
    // edge-attached at large, interpolated in between.
    readonly property real _floatY: {
        let y = hiddenY
        for (const d of detents) {
            const dy = _y(d)
            if (dy > largeY + 0.5)
                y = Math.min(y, dy)
        }
        return y
    }
    readonly property bool _hasLarge: {
        for (const d of detents)
            if (Math.abs(_y(d) - largeY) < 0.5)
                return true
        return false
    }
    readonly property real floatProgress: _floatY < hiddenY - 0.5 && _floatY > largeY + 0.5
        ? KitMotion.clamp((position - largeY) / (_floatY - largeY), 0, 1) : 0
    // Page recession while the sheet approaches large: 0 = none, 1 = fully receded.
    readonly property real recession: {
        if (!_hasLarge || (!presented && !spring.running))
            return 0
        const from = _floatY < hiddenY - 0.5 ? _floatY : hiddenY
        return from - largeY < 1 ? 0 : KitMotion.clamp((from - position) / (from - largeY), 0, 1)
    }
    readonly property QtObject _appWindow: Window.window && Window.window.contentRoot !== undefined
                                       && Window.window.recession !== undefined ? Window.window : null
    Binding {
        target: root._appWindow
        property: "recession"
        value: root.recession
        when: root._appWindow !== null && (root.presented || spring.running)
        restoreMode: Binding.RestoreValue
    }

    function _attemptDismiss() {
        KitHaptics.notification(KitHaptics.Warning)
        dismissAttempted()
    }

    // ---- dim: fades in from the largest undimmed detent (or from hidden) to the next one
    readonly property real _undimmedY: largestUndimmedDetent !== "" ? _y(largestUndimmedDetent) : hiddenY
    readonly property real _dimFullY: {
        let y = largeY
        for (const d of detents) {
            const dy = _y(d)
            if (dy < _undimmedY - 0.5)
                y = Math.max(y, dy)
        }
        return largestUndimmedDetent !== "" ? y : _smallestY
    }
    readonly property bool _dimmed: position < _undimmedY - 0.5
    Rectangle {
        id: dim
        anchors.fill: parent
        color: KitTheme.dimSheet
        opacity: KitMotion.map(root.position, root._undimmedY, root._dimFullY, 0, 1) * root.fade
        visible: opacity > 0.001
        MouseArea {
            anchors.fill: parent
            enabled: root.presented && root._dimmed
            onClicked: {
                if (!root.dismissOnDimTap)
                    return
                if (root.dismissible)
                    root.dismiss()
                else
                    root._attemptDismiss()
            }
        }
    }
    // Non-modal sheet: while the sheet sits on an undimmed detent the dim takes no touches, so
    // the page underneath stays interactive.

    // ---- content scroller (auto-detected like Page.flickable)
    readonly property Item _scroller: {
        if (scrollView)
            return scrollView
        for (let i = 0; i < body.children.length; ++i) {
            const c = body.children[i]
            if (c && c.contentY !== undefined && c.flick !== undefined)
                return c
        }
        return null
    }

    KitShadow {
        x: card.x
        y: card.y
        width: card.width
        height: card.height
        radius: card.radius
        kind: "panel"
        hollow: card.opacity >= 1 && card.color.a >= 1      // the card covers the middle
        opacity: root.floatProgress * root.fade
        visible: opacity > 0.01
    }
    Rectangle {
        id: card
        objectName: "sheetCard"
        // The card starts below the window's safe area: nothing inside it needs the top inset.
        KitSafeArea.top: 0
        readonly property real inset: 8 * root.floatProgress
        x: inset
        y: root.position >= root._largestY ? root.position : root._largestY - KitMotion.rubberBand(root._largestY - root.position, 120)
        width: parent.width - 2 * inset
        // attached: the large height plus 40 pt so overshoot never shows a gap (content is laid
        // out for it); floating: ends 8 pt above the window bottom
        height: KitMotion.mix(root.height - root.largeY + 40, Math.max(0, root.height - 8 - y), root.floatProgress)
        radius: KitMotion.mix(KitTheme.sheetRadiusLarge, KitTheme.sheetRadius, root.floatProgress)
        color: root.backgroundColor
        clip: true
        opacity: root.fade

        // One drag for the whole card. It takes the gesture when the sheet should move: below
        // the largest detent (any vertical direction), when no scrolling content is under the
        // finger, or when the content is at its top and the finger moves down. Otherwise the
        // gesture stays with the content (scrolling, taps).
        KitDragFilter {
            id: drag
            objectName: "sheetDrag"
            anchors.fill: parent
            // Presses on empty parts of the body fall through, as they always did (apps rely on
            // it); the header takes its own presses (below) so it always drags.
            takesEmptyPresses: false
            property real start
            property string startDetent
            wants: function(dx, dy, px, py) {
                const s = root._scroller
                if (!s || !s.visible)
                    return true
                const p = drag.mapToItem(s, px, py)
                if (p.x < 0 || p.y < 0 || p.x > s.width || p.y > s.height)
                    return true
                // Heading for (or resting on) a smaller detent: the sheet moves first.
                if (Math.abs(root._y(root._target) - root._largestY) > 0.5 || root.position > root._largestY + 20)
                    return root.scrollExpands || dy > 0
                return dy > 0 && s.contentY <= s.originY - s.topMargin + 0.5
            }
            onStarted: {
                spring.stop()
                fader.snapTo(1)
                start = spring.value
                startDetent = root._target
            }
            onTranslationChanged: {
                if (!active)
                    return
                let y = drag.start + translation
                if (!root.dismissible && y > root._smallestY)
                    y = root._smallestY + KitMotion.rubberBand(y - root._smallestY, 60)
                spring.snapTo(y)
            }
            onFinished: (v) => root._release(v, startDetent)

        Item {
            id: header
            objectName: "sheetHeader"
            width: parent.width
            height: root.showHeader ? (root.title !== "" || root.leading || root.trailing ? 56 : 28) : 0
            visible: root.showHeader
            // Title and the leading / trailing slots share one centre line below the grabber.
            readonly property real centerY: height > 30 ? 32 : height / 2
            MouseArea { anchors.fill: parent }      // the header is a drag surface, never see-through
            Rectangle {
                id: grabberBar
                objectName: "sheetGrabber"
                visible: root.showGrabber
                y: 5
                anchors.horizontalCenter: parent.horizontalCenter
                width: 36
                height: 5
                radius: height / 2
                color: KitTheme.grabber
            }
            MouseArea {
                objectName: "sheetGrabberArea"
                enabled: root.showGrabber
                anchors.horizontalCenter: parent.horizontalCenter
                width: 44
                height: 24
                Accessible.role: Accessible.Button
                Accessible.name: "Resize sheet"
                onClicked: root.cycleDetent()
            }
            Item {
                id: leadingSlot
                objectName: "sheetLeading"
                x: KitTheme.spacing.m
                y: header.centerY - height / 2
                width: childrenRect.width
                height: 44
            }
            Item {
                id: trailingSlot
                objectName: "sheetTrailing"
                x: parent.width - width - KitTheme.spacing.m
                y: header.centerY - height / 2
                width: childrenRect.width
                height: 44
            }
            KitText {
                objectName: "sheetTitle"
                visible: root.title !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                y: header.centerY - height / 2
                width: parent.width - 2 * Math.max(leadingSlot.width, trailingSlot.width, 60) - 2 * KitTheme.spacing.m
                horizontalAlignment: Text.AlignHCenter
                text: root.title
                font: KitTheme.headline
            }
        }
        Item {
            id: body
            y: header.height
            width: parent.width
            height: root.height - root.largeY - header.height
        }
        }

    }

    function _release(v, startDetent) {
        const pos = spring.value
        const projected = KitMotion.project(pos, v, KitMotion.decelerationFast)
        const stops = _snapDetents()
        let best = stops[0]
        for (const s of stops)
            if (Math.abs(s.y - projected) < Math.abs(best.y - projected))
                best = s
        const hiddenWins = Math.abs(hiddenY - projected) < Math.abs(best.y - projected)
        // A decisive downward fling from the smallest detent always dismisses.
        const flickDown = v > 1000 && pos >= _smallestY - 1
        if (hiddenWins || flickDown) {
            if (!dismissible) {
                spring.preset = KitMotion.sheetRelease
                spring.animateTo(_y(_target), v)
                _attemptDismiss()
                return
            }
            _target = ""
            _selected = ""
            spring.preset = KitMotion.sheetRelease
            spring.animateTo(hiddenY, v)
            dismissed()
            return
        }
        _target = best.name
        _selected = best.name
        if (best.name !== startDetent)
            KitHaptics.impact(KitHaptics.Light)
        spring.preset = KitMotion.sheetRelease
        spring.animateTo(best.y, v)
    }
}
