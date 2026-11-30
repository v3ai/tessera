// ActionSheet - choices that slide up from the bottom, with a separate Cancel button.
//
//   ActionSheet { id: sheet; anchors.fill: parent; title: "Delete note?"
//       actions: [{ text: "Delete", destructive: true }, { text: "Archive" }]
//       onTriggered: (index) => ... }
//   sheet.present()
//
// Place it as the last child of the window (above the content). Action rows are
// "action<i>", the cancel row "cancel".
import QtQuick

Item {
    id: root
    property string title
    property string message
    property var actions: []
    property string cancelText: "Cancel"
    readonly property bool presented: _shown
    signal triggered(int index)
    signal cancelled()

    property bool _shown: false
    visible: _shown || spring.running || spring.value > 0.001

    // 0 = hidden, 1 = shown
    KitSpring {
        id: spring
        value: 0
        preset: KitMotion.snappy
    }

    function present() {
        _shown = true
        KitHaptics.impact(KitHaptics.Light)
        if (KitMotion.reduced)
            spring.snapTo(1)
        else
            spring.animateTo(1, 0)
    }
    function dismiss() {
        if (!_shown)
            return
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
        opacity: spring.value * (KitTheme.dark ? 0.55 : 0.35)
        MouseArea {
            anchors.fill: parent
            enabled: root._shown
            onClicked: { root.dismiss(); root.cancelled() }
        }
    }

    Column {
        id: stack
        objectName: "actionSheetStack"
        width: parent.width - 2 * KitTheme.spacing.s
        x: KitTheme.spacing.s
        y: root.height - (height + KitTheme.safeBottom + KitTheme.spacing.s) * spring.value
        spacing: KitTheme.spacing.s

        Rectangle {
            width: parent.width
            height: group.height
            radius: 14
            color: KitTheme.dark ? "#2C2C2E" : "#F6F6F8"
            clip: true
            Column {
                id: group
                width: parent.width
                Item {
                    visible: root.title !== "" || root.message !== ""
                    width: parent.width
                    height: visible ? head.implicitHeight + 24 : 0
                    Column {
                        id: head
                        anchors.centerIn: parent
                        width: parent.width - 32
                        spacing: 2
                        KitText {
                            width: parent.width
                            visible: root.title !== ""
                            horizontalAlignment: Text.AlignHCenter
                            text: root.title
                            font.family: KitTheme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: KitTheme.secondaryLabel
                            wrapMode: Text.WordWrap
                            elide: Text.ElideNone
                        }
                        KitText {
                            width: parent.width
                            visible: root.message !== ""
                            horizontalAlignment: Text.AlignHCenter
                            text: root.message
                            font: KitTheme.footnote
                            color: KitTheme.secondaryLabel
                            wrapMode: Text.WordWrap
                            elide: Text.ElideNone
                        }
                    }
                }
                Repeater {
                    model: root.actions
                    delegate: Item {
                        id: act
                        required property int index
                        required property var modelData
                        objectName: "action" + index
                        width: group.width
                        height: 56
                        Rectangle {
                            width: parent.width
                            height: KitTheme.hairline
                            color: KitTheme.separator
                            visible: act.index > 0 || root.title !== "" || root.message !== ""
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: KitTheme.pressedFill
                            opacity: tap.pressed ? 1 : 0
                        }
                        KitText {
                            anchors.centerIn: parent
                            text: modelData.text
                            font.family: KitTheme.fontFamily
                            font.pixelSize: 20
                            color: modelData.destructive ? KitTheme.red : KitTheme.accent
                            elide: Text.ElideNone
                        }
                        MouseArea { id: tap; anchors.fill: parent; onClicked: root._pick(act.index) }
                    }
                }
            }
        }
        Rectangle {
            objectName: "cancel"
            width: parent.width
            height: 56
            radius: 14
            color: KitTheme.dark ? "#2C2C2E" : "#FFFFFF"
            KitText {
                anchors.centerIn: parent
                text: root.cancelText
                font.family: KitTheme.fontFamily
                font.pixelSize: 20
                font.weight: Font.DemiBold
                color: KitTheme.accent
                elide: Text.ElideNone
            }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: KitTheme.pressedFill
                opacity: cancelTap.pressed ? 1 : 0
            }
            MouseArea { id: cancelTap; anchors.fill: parent; onClicked: { root.dismiss(); root.cancelled() } }
        }
    }
}
