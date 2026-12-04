// SwitcherCard (private) - one app window as a transformable card plus its
// icon/name label. The card item keeps the window's own size and is only
// scaled/translated (no relayout of the client while it animates).
//
// Where it sits depends on its role (see AppSwitcher):
//   hero      - the app being dragged / zoomed: follows AppSwitcher's hero springs
//   neighbor  - the app sliding in during a quick switch
//   layout    - a card of the switcher row, positioned from the scroll offset
import QtQuick
import QtQuick.Effects  // RectangularShadow
import Tessera.Core

Item {
    id: card
    objectName: "switcherCard"

    required property int index
    required property int windowId
    required property bool dismissed
    required property var sw          // the AppSwitcher

    // Window data (name, appId, colour, size) - refreshed when the model says so.
    property var win: AppWindowModel.window(windowId)
    readonly property bool fullscreenWindow: !!win.fullscreen
    // The window's screen frame (an app-area client plus its status bar strip, see AppSurfaceView).
    readonly property real cardW: Theme.screenWidth
    readonly property real cardH: Theme.screenHeight
    // The client has put its first buffer on screen (mock windows always are).
    readonly property bool ready: !sw.neverMapForTest && (surfaceView.isMock || surfaceView.surfaceWidth > 0)
    readonly property string label: win.name || win.title || ""
    // The item showing the window's pixels (launch snapshots are grabbed from it).
    readonly property Item surfaceItem: surfaceView

    // Vertical offset while the card is dragged up/down to close it.
    property bool closing: false
    readonly property alias dy: dyValue
    SpringValue { id: dyValue; preset: Motion.standard; epsilon: 0.05 }

    // Slot in the row (fractional while neighbours close and the row re-flows).
    property real visIndex: sw.slots[index] !== undefined ? sw.slots[index] : index
    Behavior on visIndex {
        enabled: sw.mode === "switcher" && !Motion.reduced
        SpringBehavior { preset: Motion.standard }
    }

    readonly property bool isHero: sw.heroId === windowId
    readonly property bool isNeighbor: (sw.mode === "quick" || sw.mode === "drag") && sw.quickNeighborId === windowId
    // Relative position in the row: 0 = focus, > 0 newer (right), < 0 older (left).
    readonly property real q: sw.focusIndex - visIndex
    readonly property real absT: Math.abs(q)

    // Rising in from below when the switcher opens from the home screen.
    readonly property alias rise: riseValue
    SpringValue { id: riseValue; preset: Motion.snappy; epsilon: 0.05 }
    Timer {
        id: riseTimer
        onTriggered: riseValue.animateTo(0)
    }
    function riseIn(offset: var, delayMs: var): void {
        riseValue.snapTo(offset)
        riseTimer.interval = Math.max(1, delayMs)
        riseTimer.restart()
    }

    // ---- transform (scene coordinates of the card centre) -------------------
    readonly property real cx: isHero ? sw.heroCx : isNeighbor ? sw.neighborCx : sw.layoutX(q)
    readonly property real cy: (isHero ? sw.heroCy : isNeighbor ? sw.heroCy : sw.layoutY(q)) + dyValue.value + riseValue.value
    readonly property real s: isHero ? sw.heroS : isNeighbor ? sw.neighborS : sw.layoutS(q)
    readonly property real r: isHero ? sw.heroR : isNeighbor ? sw.neighborR : sw.cardRadius
    // Black overlay on older cards so the pile reads as depth.
    readonly property real depthDim: isHero || isNeighbor ? 0 : 0.12 * Math.min(2, Math.max(0, -q))
    readonly property real a: isHero ? sw.heroAlpha
                              : isNeighbor ? sw.neighborAlpha
                              : sw.cardsAlpha * (1 - Motion.clamp(-dyValue.value / (cardH * 0.7), 0, 1) * 0.6)

    readonly property bool shown: !dismissed && (isHero || isNeighbor
                                                 || (sw.cardsShown && q >= -sw.maxDepth && cx - cardW * s / 2 < sw.width))
    // Pre-allocate the clip layer of the newest cards before a gesture needs it.
    readonly property bool warm: sw.warm && index < 4 && !dismissed && GraphicsInfo.api !== GraphicsInfo.Software
    visible: (shown && a > 0.001) || warm
    width: parent ? parent.width : 0      // container only; the body carries the pixels
    height: parent ? parent.height : 0
    // Newer cards (right) are drawn over older ones (left).
    z: isHero ? 50 : (isNeighbor ? 40 : q)
    enabled: false

    Item {
        id: body
        objectName: "cardBody"
        width: card.cardW
        height: card.cardH
        x: card.cx - width / 2
        y: card.cy - height / 2
        scale: card.s
        opacity: shown || !warm ? card.a : 0.001   // not zero: Qt skips the layer at 0
        transformOrigin: Item.Center

        // Radius in card space, quantised so the mask only re-renders when it
        // really changes (not on every scroll frame).
        readonly property real localRadius: Math.round(card.r / Math.max(card.s, 0.05) / 2) * 2
        // While the hero shrinks into / grows out of an icon the visible area
        // morphs from the tall window into the icon's square.
        readonly property real morph: card.isHero && sw.heroIconSize > 0
                                      ? Motion.clamp((0.45 - card.s) / Math.max(0.45 - sw.iconS0, 0.05), 0, 1) : 0
        readonly property real visH: Motion.mix(card.cardH, card.cardW, morph)
        // Offscreen layers only where corners can show and the card is near
        // the middle of the row (or it is the hero).
        readonly property bool rounded: (localRadius > 0.5 || morph > 0)
                                        && (card.isHero || card.isNeighbor || (card.q > -1.6 && card.q < 1.6))
                                        && GraphicsInfo.api !== GraphicsInfo.Software
        // Texture at on-screen resolution, bucketed so it is not reallocated per frame.
        // The hero (and quick-switch neighbour) keep the full-size texture while the card is
        // big, so the zoom does not re-allocate and re-render it at every bucket step.
        readonly property real texScale: (card.isHero || card.isNeighbor) && card.s > 0.45
                                         ? 1 : Math.min(1, Math.ceil(card.s * 8) / 8)
        readonly property size texSize: Qt.size(Math.max(16, Math.round(card.cardW * texScale * Screen.devicePixelRatio)),
                                                Math.max(16, Math.round(card.cardH * texScale * Screen.devicePixelRatio)))

        // Soft shadow cast onto the older card to the left (GL only; the
        // software renderer has no shader effects).
        RectangularShadow {
            objectName: "cardShadow"
            visible: GraphicsInfo.api !== GraphicsInfo.Software && card.s < 0.9 && !card.isNeighbor
            width: parent.width
            height: body.visH
            anchors.verticalCenter: parent.verticalCenter
            x: -4 / Math.max(card.s, 0.05)
            radius: body.localRadius
            blur: 24 / Math.max(card.s, 0.05)
            color: Qt.rgba(0, 0, 0, 0.3)
            opacity: Motion.clamp((0.9 - card.s) / 0.15, 0, 1)
        }

        // The window pixels, clipped to rounded corners while the card is small
        // enough for corners to show. The corners are computed in the layer's
        // shader (shaders/roundedclip.frag), so radius and morph changes cost no
        // second offscreen mask pass.
        Item {
            id: content
            anchors.fill: parent
            layer.enabled: body.rounded || card.warm
            layer.smooth: true
            layer.textureSize: body.texSize
            layer.effect: ShaderEffect {
                objectName: "cardClip"
                property size size: Qt.size(body.width, body.height)
                property real visH: body.visH
                property real radius: body.localRadius
                property real pixel: 1 / Math.max(card.s * Screen.devicePixelRatio, 0.01)
                fragmentShader: Qt.resolvedUrl("shaders/roundedclip.frag.qsb")
            }
            AppSurfaceView {
                id: surfaceView
                anchors.fill: parent
                window: card.win
                frame: true
                interactive: false
            }
        }
        Rectangle {
            objectName: "cardDim"
            width: parent.width
            height: body.visH
            anchors.verticalCenter: parent.verticalCenter
            radius: body.localRadius
            color: "black"
            opacity: card.depthDim
            visible: opacity > 0.001
        }
        // Hairline edge so cards read against each other and the veil.
        Rectangle {
            width: parent.width
            height: body.visH
            anchors.verticalCenter: parent.verticalCenter
            radius: body.localRadius
            color: "transparent"
            visible: card.s >= 0.3
            border.width: card.s < 0.98 ? 1 / Math.max(card.s, 0.2) : 0
            border.color: Qt.rgba(1, 1, 1, Theme.dark ? 0.16 : 0.28)
        }
    }

    // App icon + name above the card's top-left (never scaled); labels of
    // piled-up older cards fade out.
    Item {
        id: label
        objectName: "cardLabel"
        readonly property real cardVisW: card.cardW * card.s
        readonly property real cardVisH: card.cardH * card.s
        readonly property real pileFade: card.isHero ? 1 : Motion.map(card.q, -1, -1.5, 1, 0)
        x: card.cx - cardVisW / 2
        // name baseline 10 pt above the card
        y: card.cy - cardVisH / 2 - 10 - (labelText.y + labelText.baselineOffset)
        // only as wide as the strip of the card the newer card leaves visible
        readonly property real nextLeft: card.isHero ? sw.width
                                         : sw.layoutX(card.q + 1) - card.cardW * sw.layoutS(card.q + 1) / 2
        width: Math.max(labelIcon.width, Math.min(cardVisW, nextLeft - x - 8))
        height: 28
        opacity: sw.cardsShown && !card.isNeighbor ? sw.cardsAlpha * pileFade : 0
        visible: opacity > 0.01 && !card.isNeighbor
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }

        AppIcon {
            id: labelIcon
            appId: card.win.appId || ""
            size: 28
            anchors.verticalCenter: parent.verticalCenter
        }
        ShellText {
            id: labelText
            anchors.left: labelIcon.right
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: card.label
            font.family: Theme.subheadline.family
            font.pixelSize: Theme.subheadline.pixelSize
            font.letterSpacing: Theme.subheadline.letterSpacing
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            maximumLineCount: 1
            // a name squeezed to a few letters is noise: the icon says enough
            visible: width >= 40
            color: Theme.onWallpaper
        }
    }

    // Flicked away: once fully above the screen the card is dismissed for good.
    readonly property bool offTop: cy + cardH * s / 2 < -8
    onOffTopChanged: if (offTop && closing) sw.cardGone(card)

    function refresh(): void {
        const w = AppWindowModel.window(windowId)
        if (w.windowId === undefined)
            return
        if (w.fullscreen !== win.fullscreen || w.appId !== win.appId || w.name !== win.name
                || w.title !== win.title || w.shellSurface !== win.shellSurface
                || w.edgeToEdge !== win.edgeToEdge || !Qt.colorEqual(w.topColor, win.topColor))
            win = w
    }
    Connections {
        target: AppWindowModel
        function onDataChanged() { card.refresh() }
    }
}
