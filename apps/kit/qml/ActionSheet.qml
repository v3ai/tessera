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

Overlay {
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
        epsilon: 0.0005
        preset: KitMotion.snappy
    }

    function present() {
        _attach()
        _shown = true
        spring.animateTo(1, 0)
    }
    function dismiss() {
        if (!_shown)
            return
        _shown = false
        spring.animateTo(0, 0)
    }
    function _pick(i) {
        dismiss()
        triggered(i)
    }

    Rectangle {
        anchors.fill: parent
        color: KitTheme.dim.modal
        opacity: KitMotion.clamp(spring.value, 0, 1)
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
        // Reduce motion: the sheet sits at its place and fades in instead of sliding up.
        y: KitMotion.reduced ? root.height - (height + KitTheme.safeBottom + KitTheme.spacing.s)
                             : root.height - (height + KitTheme.safeBottom + KitTheme.spacing.s) * spring.value
        opacity: KitMotion.reduced ? KitMotion.clamp(spring.value, 0, 1) : 1
        spacing: KitTheme.spacing.s

        Rectangle {
            width: parent.width
            height: group.height
            radius: KitTheme.radius.menu
            color: KitTheme.bg("secondaryGrouped", root.Elevation.elevated)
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
                            textStyle: "footnote"
                            emphasized: true
                            color: KitTheme.secondaryLabel
                            wrapMode: Text.WordWrap
                            elide: Text.ElideNone
                        }
                        KitText {
                            width: parent.width
                            visible: root.message !== ""
                            horizontalAlignment: Text.AlignHCenter
                            text: root.message
                            textStyle: "footnote"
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
                        height: Math.max(56, actLabel.implicitHeight + 2 * KitTheme.spacing.m)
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
                            id: actLabel
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 2 * KitTheme.spacing.l)
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.text
                            textStyle: "title3"
                            color: modelData.destructive ? KitTheme.red : KitTheme.accent
                            wrapMode: Text.WordWrap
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
            height: Math.max(56, cancelLabel.implicitHeight + 2 * KitTheme.spacing.m)
            radius: KitTheme.radius.menu
            color: KitTheme.bg("secondaryGrouped", root.Elevation.elevated)
            KitText {
                id: cancelLabel
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 2 * KitTheme.spacing.l)
                horizontalAlignment: Text.AlignHCenter
                text: root.cancelText
                textStyle: "title3"
                emphasized: true
                color: KitTheme.accent
                wrapMode: Text.WordWrap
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
