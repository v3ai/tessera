import QtQuick
import Tessera.Kit

// Message input: a rounded field that grows with the text (up to 5 lines, then scrolls)
// and a send button that appears once there is something to send.
Rectangle {
    id: bar
    property alias text: edit.text
    property bool enabledSend: true
    property string note                 // shown instead of the field when sending is impossible
    property int segments: 0             // SMS parts the current text needs (hint when > 1)
    readonly property color onAccent: "white"
    readonly property bool canSend: edit.text.trim().length > 0 && enabledSend
    readonly property real maxFieldHeight: Math.max(edit.cursorRectangle.height, KitTheme.rowHeight / 2) * 5 + KitTheme.spacing.l
    readonly property real bottomInset: Qt.inputMethod.visible ? 0 : KitTheme.safeBottom   // the keyboard covers the home indicator
    property var service: null
    onTextChanged: segments = service ? service.smsSegments(text) : 0
    signal sendRequested(string text)

    function clear() { edit.text = "" }
    function focusField() { edit.forceActiveFocus() }

    color: KitTheme.chromeFill
    height: (note !== "" ? KitTheme.rowHeight : field.height + KitTheme.spacing.l + (segments > 1 ? hint.implicitHeight : 0)) + bottomInset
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
        y: KitTheme.spacing.s + (segments > 1 ? hint.implicitHeight : 0)
        visible: bar.note === ""
        width: parent.width - x - sendButton.width - KitTheme.spacing.l - KitTheme.spacing.s
        height: Math.min(bar.maxFieldHeight, Math.max(KitTheme.rowHeight - KitTheme.spacing.s, edit.contentHeight + 2 * KitTheme.spacing.s - 2))
        radius: Math.min(KitTheme.radius.large - 2, height / 2)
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

    KitText {
        id: hint
        objectName: "segmentHint"
        visible: bar.segments > 1 && bar.note === ""
        x: KitTheme.margin
        y: 2
        text: qsTr("Long message: sent as %1 texts").arg(bar.segments)
        font: KitTheme.caption1
        color: KitTheme.secondaryLabel
    }

    KitText {
        objectName: "inputNote"
        visible: bar.note !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: (KitTheme.rowHeight - implicitHeight) / 2
        text: bar.note
        font: KitTheme.footnote
        color: KitTheme.secondaryLabel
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
        visible: bar.note === ""
        width: KitTheme.rowHeight - KitTheme.spacing.s - 2
        height: width
        radius: width / 2
        x: bar.width - width - KitTheme.spacing.m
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
            color: bar.canSend ? bar.onAccent : KitTheme.tertiaryLabel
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
