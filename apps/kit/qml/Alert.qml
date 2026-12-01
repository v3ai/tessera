// Alert - centred dialog with a title, message and one to three buttons.
//
//   Alert { id: alert; anchors.fill: parent; title: "Empty trash?"; message: "This cannot be undone."
//           actions: [{ text: "Cancel" }, { text: "Empty", destructive: true, bold: true }]
//           onTriggered: (index) => ... }
//   alert.present()
//
// Last child of the window. Buttons are "alertAction<i>". Two buttons sit side by side,
// more are stacked; at accessibility text sizes two are stacked as well (they would truncate).
// Text follows the text size fully. Presentation plays no haptic; with reduce motion it fades.
import QtQuick

Overlay {
    id: root
    property string title
    property string message
    property var actions: [{ text: "OK", bold: true }]
    readonly property bool presented: _shown
    signal triggered(int index)

    property bool _shown: false
    visible: _shown || spring.running || spring.value > 0.001

    readonly property bool stacked: actions.length !== 2 || KitTheme.isAccessibilitySize

    // A tap-initiated presentation: brisk, barely any bounce (motion spec 10.3: 0.35 / 0.9).
    KitSpring {
        id: spring
        value: 0
        epsilon: 0.0005
        response: 0.35
        dampingFraction: 0.9
    }

    function present() {
        _attach()
        _shown = true
        spring.snapTo(0)
        spring.animateTo(1, 0)
    }
    function dismiss() {
        _shown = false
        spring.animateTo(0, 0)
    }
    function _pick(i) {
        dismiss()
        triggered(i)
    }

    Rectangle {
        anchors.fill: parent
        objectName: "alertDim"
        color: KitTheme.dim.modal
        opacity: KitMotion.clamp(spring.value, 0, 1)
        MouseArea { anchors.fill: parent; enabled: root._shown }   // swallow touches
    }

    Rectangle {
        id: card
        objectName: "alertCard"
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * KitTheme.spacing.xxl, KitTheme.isAccessibilitySize ? 340 : 270)
        height: Math.min(content.height, parent.height - 2 * KitTheme.spacing.xxl)
        radius: KitTheme.radius.alert
        color: KitTheme.bg("secondaryGrouped", root.Elevation.elevated)
        clip: true
        opacity: KitMotion.clamp(spring.value * 1.5, 0, 1)
        // Reduce motion: fade only, no scale bloom.
        scale: KitMotion.reduced ? 1 : 1.15 - 0.15 * Math.min(spring.value, 1.1)

        Column {
            id: content
            width: parent.width
            Item {
                width: parent.width
                height: texts.implicitHeight + 40
                Column {
                    id: texts
                    anchors.centerIn: parent
                    width: parent.width - 32
                    spacing: 4
                    KitText {
                        objectName: "alertTitle"
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.title
                        textStyle: "headline"
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                    KitText {
                        width: parent.width
                        visible: root.message !== ""
                        horizontalAlignment: Text.AlignHCenter
                        objectName: "alertMessage"
                        text: root.message
                        textStyle: "footnote"
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                }
            }
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
            Grid {
                width: parent.width
                columns: root.stacked ? 1 : 2
                Repeater {
                    model: root.actions
                    delegate: Item {
                        id: btn
                        required property int index
                        required property var modelData
                        objectName: "alertAction" + index
                        width: root.stacked ? content.width : content.width / 2
                        height: Math.max(44, actionLabel.implicitHeight + 2 * KitTheme.spacing.m)
                        Rectangle {
                            anchors.fill: parent
                            color: KitTheme.pressedFill
                            opacity: tap.pressed ? 1 : 0
                        }
                        Rectangle {
                            visible: !root.stacked && btn.index === 0
                            anchors.right: parent.right
                            width: KitTheme.hairline
                            height: parent.height
                            color: KitTheme.separator
                        }
                        Rectangle {
                            visible: root.stacked && btn.index > 0
                            width: parent.width
                            height: KitTheme.hairline
                            color: KitTheme.separator
                        }
                        KitText {
                            id: actionLabel
                            objectName: "alertActionLabel"
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 2 * KitTheme.spacing.l)
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.text
                            textStyle: "body"
                            emphasized: modelData.bold === true
                            color: modelData.destructive ? KitTheme.red : KitTheme.accent
                            wrapMode: Text.WordWrap
                            elide: Text.ElideNone
                        }
                        MouseArea { id: tap; anchors.fill: parent; onClicked: root._pick(btn.index) }
                    }
                }
            }
        }
    }
}
