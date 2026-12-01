// SwitcherCard (private) - one app window as a transformable card plus its
// icon/name label. The card item keeps the window's own size and is only
// scaled/translated (no relayout of the client while it animates).
//
// Where it sits depends on its role (see AppSwitcher):
//   hero      - the app being dragged / zoomed: follows AppSwitcher's hero springs
//   neighbor  - the app sliding in during a quick switch
//   layout    - a card of the switcher row, positioned from the scroll offset
import QtQuick
import QtQuick.Effects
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
    readonly property real cardW: fullscreenWindow ? Theme.screenWidth : Theme.appArea.width
    readonly property real cardH: fullscreenWindow ? Theme.screenHeight : Theme.appArea.height
    // The client has put its first buffer on screen (mock windows always are).
    readonly property bool ready: !sw.neverMapForTest && (surfaceView.isMock || surfaceView.surfaceWidth > 0)
    readonly property string label: win.name || win.title || ""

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
    readonly property bool isNeighbor: sw.mode === "quick" && sw.quickNeighborId === windowId
    readonly property real t: visIndex - sw.scrollPos / sw.step
    readonly property real absT: Math.abs(t)

    // ---- transform (scene coordinates of the card centre) -------------------
    readonly property real cx: isHero ? sw.heroCx : isNeighbor ? sw.neighborCx : sw.layoutX(t)
    readonly property real cy: (isHero ? sw.heroCy : isNeighbor ? sw.heroCy : sw.layoutY(t)) + dyValue.value
    readonly property real s: isHero ? sw.heroS : isNeighbor ? sw.neighborS : sw.layoutS(t)
    readonly property real r: isHero ? sw.heroR : isNeighbor ? sw.neighborR : Theme.radius.card
    readonly property real a: isHero ? sw.heroAlpha
                              : isNeighbor ? 1
                              : sw.cardsAlpha * (1 - Motion.clamp(-dyValue.value / (cardH * 0.7), 0, 1) * 0.6)

    readonly property bool shown: !dismissed && (isHero || isNeighbor || (sw.cardsShown && absT < 2.6))
    visible: shown && a > 0.001
    width: parent ? parent.width : 0      // container only; the body carries the pixels
    height: parent ? parent.height : 0
    // Newer cards (right) are drawn over older ones (left).
    z: isHero ? 50 : (isNeighbor ? 40 : -t)
    enabled: false

    Item {
        id: body
        objectName: "cardBody"
        width: card.cardW
        height: card.cardH
        x: card.cx - width / 2
        y: card.cy - height / 2
        scale: card.s
        opacity: card.a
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
                                        && (card.isHero || card.isNeighbor || card.absT < 1.5)
                                        && GraphicsInfo.api !== GraphicsInfo.Software
        // Texture at on-screen resolution, bucketed so it is not reallocated per frame.
        readonly property real texScale: Math.min(1, Math.ceil(card.s * 8) / 8)
        readonly property size texSize: Qt.size(Math.max(16, Math.round(card.cardW * texScale * Screen.devicePixelRatio)),
                                                Math.max(16, Math.round(card.cardH * texScale * Screen.devicePixelRatio)))

        // The window pixels, clipped to rounded corners with a mask while the
        // card is small enough for corners to show.
        Item {
            id: content
            anchors.fill: parent
            layer.enabled: body.rounded
            layer.smooth: true
            layer.textureSize: body.texSize
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: maskItem
            }
            AppSurfaceView {
                id: surfaceView
                anchors.fill: parent
                window: card.win
                interactive: false
            }
        }
        Item {
            id: maskItem
            anchors.fill: parent
            visible: false
            layer.enabled: body.rounded
            layer.textureSize: body.texSize
            Rectangle {
                width: parent.width
                height: body.visH
                anchors.verticalCenter: parent.verticalCenter
                radius: body.localRadius
                color: "black"
            }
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

    // App icon + name above the card (not scaled with it).
    Item {
        id: label
        objectName: "cardLabel"
        readonly property real cardVisW: card.cardW * card.s
        readonly property real cardVisH: card.cardH * card.s
        x: card.cx - cardVisW / 2
        y: card.cy - cardVisH / 2 - height - Theme.spacing.s
        width: cardVisW
        height: 30
        opacity: sw.cardsShown && !card.isNeighbor ? sw.cardsAlpha : 0
        visible: opacity > 0.01 && !card.isNeighbor
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }

        AppIcon {
            id: labelIcon
            appId: card.win.appId || ""
            size: 28
            anchors.verticalCenter: parent.verticalCenter
        }
        ShellText {
            anchors.left: labelIcon.right
            anchors.leftMargin: Theme.spacing.s
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: card.label
            font: Theme.subheadline
            color: Theme.onWallpaper
        }
    }

    // Flicked away: once fully above the screen the card is dismissed for good.
    readonly property bool offTop: cy + cardH * s / 2 < -8
    onOffTopChanged: if (offTop && closing) sw.cardGone(card)

    function refresh() {
        const w = AppWindowModel.window(windowId)
        if (w.windowId === undefined)
            return
        if (w.fullscreen !== win.fullscreen || w.appId !== win.appId || w.name !== win.name
                || w.title !== win.title || w.shellSurface !== win.shellSurface)
            win = w
    }
    Connections {
        target: AppWindowModel
        function onDataChanged() { card.refresh() }
    }
}
