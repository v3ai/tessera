import QtQuick
import Tessera.Kit

// Message input: a rounded field that grows with the text (up to 5 lines, then scrolls)
// and a send button that appears once there is something to send.
Rectangle {
    id: bar
    property alias text: edit.text
    property bool enabledSend: true
    readonly property bool canSend: edit.text.trim().length > 0 && enabledSend
    readonly property real maxFieldHeight: 22 * 5 + 16
    signal sendRequested(string text)

    function clear() { edit.text = "" }
    function focusField() { edit.forceActiveFocus() }

    color: KitTheme.chromeFill
    height: field.height + 16 + KitTheme.safeBottom
    implicitHeight: height

    Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    Rectangle {
        id: field
        objectName: "inputField"
        x: KitTheme.margin - 4
        y: 8
        width: parent.width - x - sendButton.width - 16 - KitTheme.spacing.s
        height: Math.min(bar.maxFieldHeight, Math.max(36, edit.contentHeight + 14))
        radius: Math.min(18, height / 2)
        color: "transparent"
        border.width: 1
        border.color: KitTheme.quaternaryLabel
        Behavior on height { KitSpringBehavior { preset: KitMotion.snappy } }

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 10
            anchors.topMargin: 7
            anchors.bottomMargin: 7
            contentWidth: width
            contentHeight: edit.contentHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            function ensureVisible(r) {
                if (contentY >= r.y)
                    contentY = r.y
                else if (contentY + height <= r.y + r.height)
                    contentY = r.y + r.height - height
            }

            TextEdit {
                id: edit
                objectName: "messageInput"
                width: flick.width
                wrapMode: TextEdit.Wrap
                font: KitTheme.body
                color: KitTheme.label
                selectionColor: KitTheme.accent
                inputMethodHints: Qt.ImhMultiLine
                onCursorRectangleChanged: flick.ensureVisible(cursorRectangle)
                Keys.onPressed: (e) => {
                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) {
                        e.accepted = true
                        bar.submit()
                    }
                }
            }
        }
        KitText {
            visible: edit.text.length === 0 && !edit.preeditText
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Message")
            color: KitTheme.tertiaryLabel
        }
    }

    function submit() {
        if (!canSend)
            return
        const t = edit.text.trim()
        edit.text = ""
        bar.sendRequested(t)
    }

    Rectangle {
        id: sendButton
        objectName: "sendButton"
        width: 34
        height: 34
        radius: 17
        x: bar.width - width - 12
        y: field.y + field.height - height - 1
        color: bar.canSend ? KitTheme.accent : KitTheme.fill
        scale: sendArea.pressed ? 0.9 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }
        KitIcon {
            anchors.centerIn: parent
            name: "arrow-up"
            size: 20
            strokeWidth: 2.6
            color: bar.canSend ? "#FFFFFF" : KitTheme.tertiaryLabel
        }
        MouseArea {
            id: sendArea
            anchors.fill: parent
            anchors.margins: -6
            onClicked: bar.submit()
            onDoubleClicked: bar.submit()
        }
    }
}
