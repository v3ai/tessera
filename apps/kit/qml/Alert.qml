// Alert - centred dialog with a title, message and one to three buttons.
//
//   Alert { id: alert; anchors.fill: parent; title: "Empty trash?"; message: "This cannot be undone."
//           actions: [{ text: "Cancel" }, { text: "Empty", destructive: true, bold: true }]
//           onTriggered: (index) => ... }
//   alert.present()
//
// Last child of the window. Buttons are "alertAction<i>". Two buttons sit side by side,
// more are stacked.
import QtQuick

Item {
    id: root
    property string title
    property string message
    property var actions: [{ text: "OK", bold: true }]
    readonly property bool presented: _shown
    signal triggered(int index)

    property bool _shown: false
    visible: _shown || spring.running || spring.value > 0.001

    KitSpring {
        id: spring
        value: 0
        response: 0.38
        dampingFraction: 0.78
    }

    function present() {
        _shown = true
        KitHaptics.notification(KitHaptics.Warning)
        spring.snapTo(0)
        if (KitMotion.reduced)
            spring.snapTo(1)
        else
            spring.animateTo(1, 0)
    }
    function dismiss() {
        _shown = false
        if (KitMotion.reduced)
            spring.snapTo(0)
        else
            spring.animateTo(0, 0)
    }
    function _pick(i) {
        dismiss()
        triggered(i)
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: KitMotion.clamp(spring.value, 0, 1) * (KitTheme.dark ? 0.6 : 0.4)
        MouseArea { anchors.fill: parent; enabled: root._shown }   // swallow touches
    }

    Rectangle {
        id: card
        objectName: "alertCard"
        anchors.centerIn: parent
        width: 270
        height: content.height
        radius: 14
        color: KitTheme.dark ? "#2C2C2E" : "#F6F6F8"
        clip: true
        opacity: KitMotion.clamp(spring.value * 1.5, 0, 1)
        scale: 1.15 - 0.15 * Math.min(spring.value, 1.1)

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
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.title
                        font: KitTheme.headline
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                    KitText {
                        width: parent.width
                        visible: root.message !== ""
                        horizontalAlignment: Text.AlignHCenter
                        text: root.message
                        font: KitTheme.footnote
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                }
            }
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
            Grid {
                width: parent.width
                columns: root.actions.length === 2 ? 2 : 1
                Repeater {
                    model: root.actions
                    delegate: Item {
                        id: btn
                        required property int index
                        required property var modelData
                        objectName: "alertAction" + index
                        width: root.actions.length === 2 ? content.width / 2 : content.width
                        height: 44
                        Rectangle {
                            anchors.fill: parent
                            color: KitTheme.pressedFill
                            opacity: tap.pressed ? 1 : 0
                        }
                        Rectangle {
                            visible: root.actions.length === 2 ? btn.index === 0 : false
                            anchors.right: parent.right
                            width: KitTheme.hairline
                            height: parent.height
                            color: KitTheme.separator
                        }
                        Rectangle {
                            visible: root.actions.length !== 2 && btn.index > 0
                            width: parent.width
                            height: KitTheme.hairline
                            color: KitTheme.separator
                        }
                        KitText {
                            anchors.centerIn: parent
                            text: modelData.text
                            font.family: KitTheme.fontFamily
                            font.pixelSize: 17
                            font.weight: modelData.bold ? Font.DemiBold : Font.Normal
                            color: modelData.destructive ? KitTheme.red : KitTheme.accent
                            elide: Text.ElideNone
                        }
                        MouseArea { id: tap; anchors.fill: parent; onClicked: root._pick(btn.index) }
                    }
                }
            }
        }
    }
}
