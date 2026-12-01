import QtQuick
import QtQuick.Shapes
import Tessera.Kit
import "Glyphs.js" as Glyphs

// One message (spec 5.3): optional centred time header ("Today" semibold + time), the bubble
// (outgoing carrier-green on the right, incoming gray on the left, tail on the last bubble of a
// run), the delivery status under the newest outgoing message, a red exclamation button beside
// a failed one. `reveal` (0.. ~64 pt) slides the bubble left and fades in its time.
Item {
    id: root
    property string msgId
    property string text
    property bool outgoing: false
    property int status: 0
    property string header
    property string headerDay
    property string headerClock
    property string timeLabel
    property bool startsRun: true
    property bool endsRun: true
    property string statusLabel
    property bool animateIn: false
    property real reveal: 0
    property int index: 0
    readonly property bool failed: outgoing && status === 3
    readonly property Item bubble: bubbleRect
    readonly property bool emojiOnly: _isEmojiOnly(text)
    readonly property real sideMargin: MessagesTokens.bubbleSideMargin + MessagesTokens.tailWidth
    readonly property real maxBubbleWidth: width * MessagesTokens.bubbleMaxWidthRatio - (failed ? 30 : 0)
    signal tapped()
    signal failedTapped()
    signal linkTapped(string url)
    signal longPressed(real x, real y)

    // 1-3 emoji and nothing else: drawn large without a bubble.
    function _isEmojiOnly(t) {
        const s = String(t).trim()
        if (s === "" || s.length > 24)
            return false
        let bases = 0, joined = false
        for (let i = 0; i < s.length; ++i) {
            let cp = s.charCodeAt(i)
            if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < s.length)
                cp = (cp - 0xD800) * 0x400 + (s.charCodeAt(++i) - 0xDC00) + 0x10000
            if (cp === 0x200D) { joined = true; continue }
            if (cp === 0xFE0F || cp === 0x20 || (cp >= 0x1F3FB && cp <= 0x1F3FF))
                continue
            const pictograph = (cp >= 0x1F000 && cp <= 0x1FAFF) || (cp >= 0x2600 && cp <= 0x27BF)
                               || (cp >= 0x2B00 && cp <= 0x2BFF)
            if (!pictograph)
                return false
            if (!joined)
                ++bases
            joined = false
        }
        return bases >= 1 && bases <= 3
    }
    // Plain text with web addresses, e-mail addresses and phone numbers turned into links.
    function linkify(t) {
        const esc = t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br/>")
        return esc.replace(/((?:https?:\/\/|www\.)[^\s<]+[^\s<.,;:!?)])|([\w.+-]+@[\w-]+\.[\w.-]+\w)|(\+?\d[\d ()\-]{6,}\d)/g, (m, url, mail, tel) => {
            if (url)
                return "<a href=\"" + (url.indexOf("www.") === 0 ? "https://" + url : url) + "\">" + url + "</a>"
            if (mail)
                return "<a href=\"mailto:" + mail + "\">" + mail + "</a>"
            return "<a href=\"tel:" + tel.replace(/[^\d+]/g, "") + "\">" + tel + "</a>"
        })
    }
    // Briefly highlight the bubble (search result target).
    function flash() { flashFade.restart() }

    width: parent ? parent.width : 393
    height: headerItem.height + topGap + bubbleRect.height + statusItem.height
    readonly property real topGap: header !== "" ? 0 : (startsRun ? MessagesTokens.runSpacing : MessagesTokens.runGap)

    KitSpring {
        id: appear
        value: root.animateIn ? 0 : 1
        epsilon: 0.0005
        preset: KitMotion.standard
    }
    Component.onCompleted: if (animateIn) appear.animateTo(1, 0)

    Item {
        id: headerItem
        width: parent.width
        height: root.header !== "" ? headerText.implicitHeight + 16 + 8 : 0
        visible: root.header !== ""
        KitText {
            id: headerText
            objectName: "timeHeader"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 16
            textFormat: Text.StyledText
            text: "<b>" + root.headerDay + "</b> " + root.headerClock
            font: KitTheme.caption1
            color: KitTheme.secondaryLabel
        }
    }

    // The message time, revealed at the trailing side by the horizontal drag.
    KitText {
        objectName: "timeLabel" + root.index
        anchors.right: parent.right
        anchors.rightMargin: MessagesTokens.bubbleSideMargin
        anchors.verticalCenter: bubbleRect.verticalCenter
        text: root.timeLabel
        font: KitTheme.caption1
        color: KitTheme.secondaryLabel
        opacity: KitMotion.clamp(root.reveal / MessagesTokens.revealDistance, 0, 1)
        visible: opacity > 0.01
    }

    Item {
        id: bubbleRect
        objectName: "bubble"
        readonly property real naturalX: root.outgoing ? root.width - width - root.sideMargin : root.sideMargin
        readonly property color fill: root.outgoing ? MessagesTokens.outgoingBubble : MessagesTokens.incomingBubble
        readonly property bool showTail: root.endsRun && !root.emojiOnly
        y: headerItem.height + root.topGap
        x: naturalX - root.reveal
        width: root.emojiOnly ? emoji.implicitWidth
                              : Math.min(label.implicitWidth + 2 * MessagesTokens.bubblePadH, root.maxBubbleWidth)
        height: root.emojiOnly ? emoji.implicitHeight : label.implicitHeight + 2 * MessagesTokens.bubblePadV
        opacity: (root.outgoing && root.status === 0 ? 0.7 : 1) * appear.value
        scale: 0.86 + 0.14 * appear.value
        transformOrigin: root.outgoing ? Item.BottomRight : Item.BottomLeft

        Rectangle {
            id: shape
            objectName: "bubbleFill"
            anchors.fill: parent
            visible: !root.emojiOnly
            color: bubbleRect.fill
            radius: Math.min(MessagesTokens.bubbleRadius, height / 2)
            bottomRightRadius: root.outgoing && bubbleRect.showTail ? MessagesTokens.tailJoinRadius : radius
            bottomLeftRadius: !root.outgoing && bubbleRect.showTail ? MessagesTokens.tailJoinRadius : radius
        }
        // Tail: a curved hook at the bottom outer corner of the last bubble of a run.
        Shape {
            id: tail
            objectName: "bubbleTail"
            visible: bubbleRect.showTail
            width: MessagesTokens.tailWidth + 8
            height: MessagesTokens.tailHeight
            x: root.outgoing ? parent.width - 8 : -MessagesTokens.tailWidth
            y: parent.height - height
            preferredRendererType: Shape.GeometryRenderer
            transform: Scale { origin.x: tail.width / 2; xScale: root.outgoing ? 1 : -1 }
            ShapePath {
                strokeWidth: -1
                fillColor: bubbleRect.fill
                startX: 0; startY: 0
                PathLine { x: 8; y: 0 }
                PathQuad { controlX: 8; controlY: 8; x: tail.width; y: tail.height }
                PathQuad { controlX: 6; controlY: tail.height + 1; x: 0; y: tail.height - 4 }
                PathLine { x: 0; y: 0 }
            }
        }
        Text {
            id: label
            objectName: "bubbleText"
            visible: !root.emojiOnly
            x: MessagesTokens.bubblePadH
            y: MessagesTokens.bubblePadV
            width: Math.min(implicitWidth, root.maxBubbleWidth - 2 * MessagesTokens.bubblePadH)
            text: root.linkify(root.text)
            textFormat: Text.RichText
            linkColor: root.outgoing ? MessagesTokens.onAccent : KitTheme.label
            onLinkActivated: (url) => root.linkTapped(url)
            wrapMode: Text.Wrap
            font: KitTheme.body
            color: root.outgoing ? MessagesTokens.onAccent : KitTheme.label
        }
        Text {
            id: emoji
            objectName: "emojiText"
            visible: root.emojiOnly
            text: root.text.trim()
            font.family: KitTheme.body.family
            font.pixelSize: MessagesTokens.emojiSize
        }
        Rectangle {
            id: flashOverlay
            anchors.fill: parent
            radius: shape.radius
            color: KitTheme.pressedFill
            opacity: 0
            // A colour fade, not motion: a duration is fine here.
            NumberAnimation on opacity { id: flashFade; running: false; from: 1; to: 0; duration: MessagesTokens.flashDuration }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: root.failed ? root.failedTapped() : root.tapped()
            onDoubleClicked: root.failed ? root.failedTapped() : root.tapped()
            onPressAndHold: (m) => root.longPressed(m.x, m.y)
        }
    }

    // A failed send: red exclamation circle left of the bubble; tapping it offers Try Again.
    Rectangle {
        objectName: "failedBadge"
        visible: root.failed
        width: 22
        height: width
        radius: width / 2
        color: KitTheme.red
        x: bubbleRect.x - width - KitTheme.spacing.s
        anchors.verticalCenter: bubbleRect.verticalCenter
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Not Delivered")
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.exclamation
            size: 18
            strokeWidth: 2.8
            color: MessagesTokens.onAccent
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -11
            onClicked: root.failedTapped()
        }
    }

    Item {
        id: statusItem
        y: bubbleRect.y + bubbleRect.height
        width: parent.width
        height: root.statusLabel !== "" ? statusText.implicitHeight + 3 : 0
        visible: root.statusLabel !== ""
        KitText {
            id: statusText
            objectName: "statusLabel"
            x: bubbleRect.x + bubbleRect.width - width
            anchors.top: parent.top
            anchors.topMargin: 3
            text: root.statusLabel
            font.family: KitTheme.caption2.family
            font.pixelSize: KitTheme.caption2.pixelSize
            font.weight: Font.DemiBold
            color: root.failed ? KitTheme.red : KitTheme.secondaryLabel
            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                enabled: root.failed
                onClicked: root.failedTapped()
            }
        }
    }
}
