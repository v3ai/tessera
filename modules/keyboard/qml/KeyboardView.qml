// KeyboardView - the Tessera-drawn keyboard panel: frosted panel, predictive bar, keys,
// bottom strip, previews, alternates strip, trackpad look and the emoji page.
// All touches go through one MultiPointTouchArea into KeyboardEngine (commit on lift,
// rollover, slide correction...). objectName "keyboardView".
//
// The view's own height may animate (KbMotion.present) while the content stays pinned to
// the bottom edge at the engine's target height.
import QtQuick
import Tessera.Core

Item {
    id: view
    objectName: "keyboardView"
    property KeyboardEngine engine
    property string spaceText: "space"
    // Emoji page data (EmojiData), owned by Keyboard.
    property var emojiData: null

    readonly property alias content: content
    // The engine's keys and pressed keys, read once per change for all caps (each read
    // of a C++ list property converts it to a new JS array).
    readonly property var keys: engine ? engine.keys : []
    readonly property var pressedKeys: engine ? engine.pressedKeys : []
    readonly property var noKey: ({ index: -1, id: "", type: "none", text: "", label: "", sub: "", cap: false,
                                    x: 0, y: 0, width: 0, height: 0 })
    // Caps in the pool: the most keys any layout has had (never shrinks).
    property int keyPool: 0
    onKeysChanged: {
        if (keys.length > keyPool)
            keyPool = keys.length
        _syncPressed(true)
    }
    onPressedKeysChanged: _syncPressed(false)
    // Pressed state goes to the caps that change, not through a binding in every cap.
    property var _pressedCaps: []
    function _syncPressed(all: var): void {
        var now = pressedKeys
        var i, cap
        if (all) {
            for (i = 0; i < keyRepeater.count; ++i) {
                cap = keyRepeater.itemAt(i)
                if (cap)
                    cap.pressed = now.indexOf(i) >= 0
            }
        } else {
            for (i = 0; i < _pressedCaps.length; ++i) {
                if (now.indexOf(_pressedCaps[i]) < 0) {
                    cap = keyRepeater.itemAt(_pressedCaps[i])
                    if (cap)
                        cap.pressed = false
                }
            }
            for (i = 0; i < now.length; ++i) {
                cap = keyRepeater.itemAt(now[i])
                if (cap)
                    cap.pressed = true
            }
        }
        _pressedCaps = now
    }
    Component.onCompleted: if (keys.length > keyPool) keyPool = keys.length
    readonly property real letterKeyWidth: (width - 2 * 3 - 9 * 6) / 10
    property int _balloonTurn: 0
    function _placeBalloon(): var {
        var i, b
        var key = preview.key
        if (!preview.visible || !key) {
            for (i = 0; i < balloons.count; ++i) {
                b = balloons.itemAt(i)
                if (b)
                    b.shown = false
            }
            return
        }
        var head = preview.headRect
        function r(v: var): var { return Math.round(v * 100) / 100 }
        var outline = [r(key.width), r(key.height), r(head.x - key.x), r(head.y - key.y), r(head.width), r(head.height)].join(" ")
        var use = -1
        for (i = 0; i < balloons.count; ++i)
            if (balloons.itemAt(i) && balloons.itemAt(i).outline === outline)
                use = i
        if (use < 0) {
            use = _balloonTurn % Math.max(1, balloons.count)
            _balloonTurn++
        }
        for (i = 0; i < balloons.count; ++i) {
            b = balloons.itemAt(i)
            if (!b)
                continue
            if (i === use) {
                b.keyRect = Qt.rect(key.x, key.y, key.width, key.height)
                b.headRect = head
                b.outline = outline
            }
            b.shown = i === use
        }
    }
    // Trackpad: labels, candidates and glyphs fade out, key fills fade into the panel tint.
    property real contentOpacity: engine && engine.trackpadActive ? 0 : 1

    // ---- glass: the blur is not drawn while the panel moves (slide, height change). A live
    // capture follows the panel's rect, but what is behind changes in the same frames (the app
    // makes room, the dock fades) and the blurred copy of it smeared coloured blobs under the
    // keys. In motion a flat tint (KbStyle.panelFlatTint) is drawn; once the panel rests the
    // blur fades in over it (glassMix 0 -> 1). Reduce Transparency and the software renderer
    // have no blur: the Material is flat there and always shown.
    property bool settled: true
    readonly property bool blurred: material.effectsAvailable
    readonly property real glassMix: glassSpring.value
    SpringValue {
        id: glassSpring
        preset: KbMotion.glass
        epsilon: 0.01
        Component.onCompleted: snapTo(view.settled ? 1 : 0)
    }
    onSettledChanged: {
        if (settled)
            glassSpring.animateTo(1, 0)
        else
            glassSpring.snapTo(0)       // the flat tint covers at once
    }
    // Local blur parameters (to follow a LiveSettings.blurQuality later).
    readonly property real glassBlur: material.spec.blur
    Behavior on contentOpacity { SpringBehavior { preset: KbMotion.trackpad; epsilon: 0.005 } }

    // ---- panel: rounded top corners, square bottom (the display mask rounds those)
    Item {
        id: panelClip
        anchors.fill: parent
        clip: true
        // The flat tint stays at full opacity under the Material while the glass fades in, so
        // the sharp content behind never shows through the crossfade; only the Material fades.
        Rectangle {
            objectName: "keyboardFlatGlass"
            visible: view.blurred && view.glassMix < 0.999
            width: material.width
            height: material.height
            radius: material.radius
            color: KbStyle.panelFlatTint
        }
        Material {
            id: material
            objectName: "keyboardMaterial"
            width: parent.width
            height: parent.height + KbStyle.panelRadius
            // The corner follows what sits under it: the predictive bar (or the emoji
            // page's band), or directly the first row of keys.
            radius: view.engine && view.engine.keyAreaTop > 0 ? KbStyle.panelRadius : KbStyle.panelRadiusCompact
            kind: "chrome"
            blur: view.glassBlur
            tint: effectsAvailable ? KbStyle.panelTint : KbStyle.panelFallback
            // Hidden while moving: no capture, no blur (Material drops its source when hidden).
            visible: !view.blurred || view.glassMix > 0.001
            strength: view.blurred ? view.glassMix : 1
        }
    }

    Item {
        id: content
        objectName: "keyboardContent"
        width: parent.width
        height: view.engine.totalHeight
        anchors.bottom: parent.bottom

        PredictiveBar {
            id: bar
            engine: view.engine
            width: parent.width
            height: view.engine.barHeight
            visible: view.engine.barVisible
            contentOpacity: view.contentOpacity
        }

        // A pool of caps that only grows: switching layer or layout rebinds the caps to
        // the new keys instead of destroying and creating ~35 items (texts and glyph
        // shapes) on the GUI thread. Spare caps stay hidden.
        Repeater {
            id: keyRepeater
            model: view.keyPool
            KeyCap {
                required property int index
                modelData: index < view.keys.length ? view.keys[index] : view.noKey
                visible: index < view.keys.length
                engine: view.engine
                contentOpacity: view.contentOpacity
                spaceText: view.spaceText
            }
        }

        // ---- bottom strip
        Item {
            id: strip
            y: view.engine.keyAreaTop + view.engine.keyAreaHeight
            width: parent.width
            height: view.engine.stripHeight

            Item {
                objectName: view.engine.globeVisible ? "globeButton" : "emojiButton"
                visible: view.engine.emojiButtonVisible || view.engine.globeVisible
                width: KbStyle.stripButton
                height: KbStyle.stripButton
                x: KbStyle.stripButtonCenterX - width / 2
                y: KbStyle.stripButtonCenterY - height / 2
                Accessible.role: Accessible.Button
                Accessible.name: view.engine.globeVisible ? "Next keyboard" : "Emoji"
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: KbStyle.keyFillPressed
                    visible: view.engine.stripLeftPressed
                }
                KbGlyph {
                    anchors.centerIn: parent
                    name: view.engine.globeVisible ? "globe" : "emoji"
                    size: KbStyle.stripGlyphSize
                    color: KbStyle.stripGlyph
                    opacity: view.contentOpacity
                }
            }
            // Dictation. Drawn from the engine's micButtonRect, which is also its whole touch
            // area (the engine hit-tests the circle): taps beside it do nothing.
            Item {
                id: micButton
                objectName: "micButton"
                readonly property string state: view.engine.dictation.state
                visible: view.engine.micVisible
                x: view.engine.micButtonRect.x
                y: view.engine.micButtonRect.y - strip.y
                width: view.engine.micButtonRect.width
                height: view.engine.micButtonRect.height
                Accessible.role: Accessible.Button
                Accessible.name: micButton.state === "listening" ? "Stop dictation" : "Dictate"
                Rectangle {
                    objectName: "micListening"
                    anchors.fill: parent
                    radius: width / 2
                    color: micButton.state === "listening" ? KbStyle.micListeningFill
                           : view.engine.stripRightPressed ? KbStyle.keyFillPressed : "transparent"
                }
                KbGlyph {
                    anchors.centerIn: parent
                    name: "mic"
                    size: KbStyle.stripGlyphSize
                    color: micButton.state === "listening" ? KbStyle.micListeningGlyph : KbStyle.stripGlyph
                    opacity: view.contentOpacity * (micButton.state === "unavailable" ? KbStyle.micUnavailableOpacity : 1)
                }
            }
            // Listening / words heard so far / why dictation cannot start.
            Text {
                objectName: "dictationHint"
                visible: text.length > 0
                text: view.engine.dictation.hint
                anchors.verticalCenter: micButton.verticalCenter
                x: KbStyle.stripButtonCenterX * 2
                width: micButton.x - x - KbStyle.stripButtonCenterX / 2
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                color: KbStyle.stripGlyph
                font.family: Theme.fontFamily
                font.pixelSize: KbStyle.dictationHintSize
                opacity: view.contentOpacity
            }
        }

        Loader {
            id: emojiLoader
            active: view.engine.layer === "emoji"
            width: parent.width
            height: view.engine.keyAreaTop + view.engine.keyAreaHeight
            sourceComponent: EmojiPage {
                engine: view.engine
                emojiData: view.emojiData
            }
        }

        // ---- the one touch area (not over the home-indicator zone: the home gesture owns it)
        MultiPointTouchArea {
            id: touchArea
            objectName: "keyboardTouchArea"
            readonly property bool emoji: view.engine.layer === "emoji"
            y: emoji ? strip.y : 0
            width: parent.width
            height: (emoji ? strip.height : parent.height) - view.engine.homeIndicatorHeight
            maximumTouchPoints: 5
            mouseEnabled: true
            onPressed: (points) => { for (var i = 0; i < points.length; ++i) view.engine.touchDown(points[i].pointId, points[i].x, points[i].y + y) }
            onUpdated: (points) => { for (var i = 0; i < points.length; ++i) view.engine.touchMove(points[i].pointId, points[i].x, points[i].y + y) }
            onReleased: (points) => { for (var i = 0; i < points.length; ++i) view.engine.touchUp(points[i].pointId, points[i].x, points[i].y + y) }
            onCanceled: (points) => { for (var i = 0; i < points.length; ++i) view.engine.touchCancel(points[i].pointId) }
        }

        // ---- key preview balloon (unclipped: rises above the bar and the app)
        Item {
            id: preview
            objectName: "keyPreview"
            readonly property var key: view.engine.previewKey >= 0 ? view.keys[view.engine.previewKey] || null : null
            readonly property real headWidth: key ? Math.max(key.width + 20, view.letterKeyWidth * 1.6) : 0
            readonly property rect headRect: key ? Qt.rect(Math.max(KbStyle.previewEdgeMargin,
                                                             Math.min(view.width - KbStyle.previewEdgeMargin - headWidth,
                                                                      key.x + key.width / 2 - headWidth / 2)),
                                                    key.y - KbStyle.previewNeck - KbStyle.previewHeadHeight,
                                                    headWidth, KbStyle.previewHeadHeight)
                                               : Qt.rect(0, 0, 0, 0)
            visible: key !== null && view.engine.characterPreview && !view.engine.trackpadActive
            x: headRect.x
            y: headRect.y
            width: headRect.width
            height: headRect.height
            z: 10

            // The balloon behind the text. A small pool, one per outline in use (centred,
            // pushed in at the left or right screen edge, a wider key): showing a preview
            // moves a balloon that is already built instead of rebuilding its shape and
            // shadow on every key press.
            onVisibleChanged: view._placeBalloon()
            onHeadRectChanged: view._placeBalloon()
            Text {
                objectName: "keyPreviewText"
                anchors.centerIn: parent
                text: view.engine.previewText
                color: KbStyle.keyLabel
                font.family: Theme.fontFamily
                font.weight: KbStyle.labelWeight
                font.pixelSize: KbStyle.previewSize
            }
        }

        Repeater {
            id: balloons
            model: KbStyle.previewBalloons
            KbBalloon {
                z: 9
                shown: false
            }
        }

        // ---- long-press alternates
        Item {
            id: alternates
            objectName: "alternatesStrip"
            readonly property var key: view.engine.alternatesKey >= 0 ? view.keys[view.engine.alternatesKey] || null : null
            readonly property int count: view.engine.alternates.length
            visible: key !== null
            z: 10
            x: view.engine.alternatesRect.x
            y: view.engine.alternatesRect.y
            width: view.engine.alternatesRect.width
            height: view.engine.alternatesRect.height

            KbBalloon {
                parent: content
                visible: alternates.visible
                z: 9
                headRadius: KbStyle.alternatesRadius
                keyRect: alternates.key ? Qt.rect(alternates.key.x, alternates.key.y, alternates.key.width, alternates.key.height) : Qt.rect(0, 0, 0, 0)
                headRect: view.engine.alternatesRect
            }
            Repeater {
                model: view.engine.alternates
                Item {
                    required property var modelData
                    required property int index
                    objectName: "alternate_" + index
                    readonly property bool current: view.engine.alternatesIndex === index
                    readonly property string text: modelData.text
                    x: modelData.x - alternates.x
                    width: modelData.width
                    height: modelData.height
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 3
                        radius: KbStyle.alternatesCellRadius
                        color: KbStyle.alternatesHighlight
                        visible: parent.current
                    }
                    Text {
                        anchors.centerIn: parent
                        text: parent.text
                        color: parent.current ? KbStyle.alternatesHighlightLabel : KbStyle.keyLabel
                        font.family: Theme.fontFamily
                        font.weight: KbStyle.labelWeight
                        font.pixelSize: parent.text.length > 2 ? KbStyle.functionSize : KbStyle.alternatesSize
                    }
                }
            }
        }
    }
}
