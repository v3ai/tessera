import QtQuick
import Tessera.Kit

// One message: optional centred time header, bubble (sent right in accent, received left in
// gray), and the delivery status under the newest sent message.
Item {
    id: root
    property string msgId
    property string text
    property bool outgoing: false
    property int status: 0
    property string header
    property bool startsRun: true
    property bool endsRun: true
    property string statusLabel
    property bool animateIn: false
    readonly property color onAccent: "white"
    readonly property bool failed: outgoing && status === 3
    readonly property Item bubble: bubbleRect
    signal tapped()
    signal linkTapped(string url)

    // Plain text with web addresses and phone numbers turned into links (escaped first).
    function linkify(t) {
        const esc = t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br/>")
        return esc.replace(/((?:https?:\/\/|www\.)[^\s<]+[^\s<.,;:!?)])|(\+?\d[\d ()\-]{6,}\d)/g, (m, url, tel) => {
            if (url)
                return "<a href=\"" + (url.indexOf("www.") === 0 ? "https://" + url : url) + "\">" + url + "</a>"
            return "<a href=\"tel:" + tel.replace(/[^\d+]/g, "") + "\">" + tel + "</a>"
        })
    }
    signal longPressed(real x, real y)

    width: parent ? parent.width : 393
    height: headerItem.height + bubbleRect.height + statusItem.height + (startsRun ? 7 : 2)

    KitSpring {
        id: appear
        value: root.animateIn ? 0 : 1
        epsilon: 0.0005
        response: 0.38
        dampingFraction: 0.78
    }
    Component.onCompleted: if (animateIn) appear.animateTo(1, 0)

    Item {
        id: headerItem
        width: parent.width
        height: root.header !== "" ? headerText.implicitHeight + 16 : 0
        visible: root.header !== ""
        KitText {
            id: headerText
            objectName: "timeHeader"
            anchors.centerIn: parent
            text: root.header
            font: KitTheme.caption1
            color: KitTheme.secondaryLabel
        }
    }

    Rectangle {
        id: bubbleRect
        objectName: "bubble"
        y: headerItem.height + (root.startsRun ? 7 : 2)
        x: root.outgoing ? root.width - width - 12 : 12
        width: Math.min(label.implicitWidth + 28, root.width * 0.76)
        height: label.implicitHeight + 18
        radius: KitTheme.radius.large - 2
        bottomRightRadius: root.outgoing && root.endsRun ? KitTheme.spacing.xs + 1 : radius
        bottomLeftRadius: !root.outgoing && root.endsRun ? KitTheme.spacing.xs + 1 : radius
        color: root.outgoing ? KitTheme.accent : KitTheme.secondaryFill
        opacity: (root.outgoing && root.status === 0 ? 0.65 : 1) * appear.value
        scale: 0.86 + 0.14 * appear.value
        transformOrigin: root.outgoing ? Item.BottomRight : Item.BottomLeft

        Text {
            id: label
            objectName: "bubbleText"
            x: 14
            y: 9
            width: Math.min(implicitWidth, root.width * 0.76 - 28)
            text: root.linkify(root.text)
            textFormat: Text.RichText
            linkColor: root.outgoing ? root.onAccent : KitTheme.accent
            onLinkActivated: (url) => root.linkTapped(url)
            wrapMode: Text.Wrap
            font: KitTheme.body
            color: root.outgoing ? root.onAccent : KitTheme.label
        }
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }
    }

    // A failed send keeps its bubble and gets a small red badge beside it.
    Rectangle {
        objectName: "failedBadge"
        visible: root.failed
        width: KitTheme.spacing.xl + 2
        height: width
        radius: width / 2
        color: KitTheme.red
        x: bubbleRect.x - width - KitTheme.spacing.s
        y: bubbleRect.y + bubbleRect.height - height - 2
        KitText {
            anchors.centerIn: parent
            text: "!"
            font: KitTheme.headline
            color: root.onAccent
        }
    }

    Item {
        id: statusItem
        y: bubbleRect.y + bubbleRect.height
        width: parent.width
        height: root.statusLabel !== "" ? statusText.implicitHeight + 5 : 0
        visible: root.statusLabel !== ""
        KitText {
            id: statusText
            objectName: "statusLabel"
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.top: parent.top
            anchors.topMargin: 3
            text: root.statusLabel
            font: KitTheme.caption1
            color: root.failed ? KitTheme.red : KitTheme.secondaryLabel
        }
    }

    MouseArea {
        anchors.fill: bubbleRect
        onClicked: root.tapped()
        onDoubleClicked: root.tapped()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); root.longPressed(m.x, m.y) }
    }
}
