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
    onKeysChanged: if (keys.length > keyPool) keyPool = keys.length
    Component.onCompleted: if (keys.length > keyPool) keyPool = keys.length
    readonly property real letterKeyWidth: (width - 2 * 3 - 9 * 6) / 10
    // Trackpad: labels, candidates and glyphs fade out, key fills fade into the panel tint.
    property real contentOpacity: engine && engine.trackpadActive ? 0 : 1
    Behavior on contentOpacity { SpringBehavior { preset: KbMotion.trackpad; epsilon: 0.005 } }

    // ---- panel: rounded top corners, square bottom (the display mask rounds those)
    Item {
        id: panelClip
        anchors.fill: parent
        clip: true
        Material {
            id: material
            objectName: "keyboardMaterial"
            width: parent.width
            height: parent.height + KbStyle.panelRadius
            radius: KbStyle.panelRadius
            kind: "chrome"
            tint: effectsAvailable ? KbStyle.panelTint : KbStyle.panelFallback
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
                pressedKeys: view.pressedKeys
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
            Item {
                objectName: "hideButton"
                visible: !view.engine.isPad
                width: KbStyle.stripButton
                height: KbStyle.stripButton
                x: parent.width - KbStyle.stripButtonCenterX - width / 2
                y: KbStyle.stripButtonCenterY - height / 2
                Accessible.role: Accessible.Button
                Accessible.name: "Hide keyboard"
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: KbStyle.keyFillPressed
                    visible: view.engine.stripRightPressed
                }
                KbGlyph {
                    anchors.centerIn: parent
                    name: "hide"
                    size: KbStyle.stripGlyphSize
                    color: KbStyle.stripGlyph
                    opacity: view.contentOpacity
                }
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
            readonly property var key: view.engine.previewKey >= 0 ? view.engine.keys[view.engine.previewKey] : null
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

            KbBalloon {
                parent: content
                visible: preview.visible
                z: 9
                keyRect: preview.key ? Qt.rect(preview.key.x, preview.key.y, preview.key.width, preview.key.height) : Qt.rect(0, 0, 0, 0)
                headRect: preview.headRect
            }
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

        // ---- long-press alternates
        Item {
            id: alternates
            objectName: "alternatesStrip"
            readonly property var key: view.engine.alternatesKey >= 0 ? view.engine.keys[view.engine.alternatesKey] : null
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
