import QtQuick
import Tessera.Kit

// Message input (spec 5.3): a rounded field that grows with the text (up to 6 lines, then
// scrolls) with the send button inside it. The send button only exists while there is something
// to send. The whole bar band focuses the field. Return inserts a newline, Ctrl+Return sends.
Rectangle {
    id: bar
    property alias text: edit.text
    property bool enabledSend: true
    property string note                 // shown instead of the field when sending is impossible
    property int segments: 0             // SMS parts the current text needs (hint when > 1)
    property string placeholder: qsTr("Text Message")
    readonly property bool hasText: edit.text.trim().length > 0
    readonly property bool canSend: hasText && enabledSend
    readonly property alias field: field
    readonly property real lineHeight: Math.max(1, fontMetrics.lineSpacing)
    readonly property real maxFieldHeight: lineHeight * MessagesTokens.fieldMaxLines + 2 * MessagesTokens.bubblePadV + 2
    readonly property real bottomInset: Qt.inputMethod.visible ? 0 : KitTheme.safeBottom   // the keyboard covers the home indicator
    readonly property real pad: KitTheme.spacing.s - 2
    property var service: null
    onTextChanged: segments = service ? service.smsSegments(text) : 0
    signal sendRequested(string text)

    function clear() { edit.text = "" }
    function focusField() { edit.forceActiveFocus(); edit.cursorPosition = edit.length }

    color: KitTheme.chromeFill
    height: (note !== "" ? KitTheme.rowHeight : field.height + 2 * pad + (hint.visible ? hint.implicitHeight + KitTheme.spacing.xs : 0)) + bottomInset
    implicitHeight: height

    FontMetrics {
        id: fontMetrics
        font: KitTheme.body
    }

    // Taps anywhere in the band (also the padding around the field) focus the field (B9).
    MouseArea {
        objectName: "inputBand"
        anchors.fill: parent
        enabled: bar.note === ""
        onClicked: bar.focusField()
    }

    Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    KitText {
        id: hint
        objectName: "segmentHint"
        visible: bar.segments > 1 && bar.note === ""
        anchors.right: parent.right
        anchors.rightMargin: KitTheme.margin
        y: bar.pad
        text: qsTr("%1 texts").arg(bar.segments)
        font: KitTheme.caption2
        color: KitTheme.secondaryLabel
    }

    Rectangle {
        id: field
        objectName: "inputField"
        x: MessagesTokens.bubbleSideMargin
        y: bar.pad + (hint.visible ? hint.implicitHeight + KitTheme.spacing.xs : 0)
        visible: bar.note === ""
        width: parent.width - 2 * x
        height: Math.min(bar.maxFieldHeight, Math.max(MessagesTokens.fieldMinHeight, edit.contentHeight + 2 * MessagesTokens.bubblePadV + 2))
        radius: MessagesTokens.fieldMinHeight / 2
        color: "transparent"
        border.width: 1
        border.color: KitTheme.separator
        Behavior on height { KitSpringBehavior { preset: KitMotion.snappy } }

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.leftMargin: MessagesTokens.bubblePadH
            anchors.rightMargin: MessagesTokens.fieldTextRightPad
            anchors.topMargin: MessagesTokens.bubblePadV + 1
            anchors.bottomMargin: MessagesTokens.bubblePadV + 1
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
                selectedTextColor: MessagesTokens.onAccent
                inputMethodHints: Qt.ImhMultiLine
                Accessible.role: Accessible.EditableText
                Accessible.name: bar.placeholder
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
            objectName: "inputPlaceholder"
            visible: edit.text.length === 0 && !edit.preeditText
            x: MessagesTokens.bubblePadH
            anchors.verticalCenter: parent.verticalCenter
            text: bar.placeholder
            color: KitTheme.tertiaryLabel
        }

        // Send: inside the field, 4 pt from its trailing and bottom edges; only while there is text.
        Rectangle {
            id: sendButton
            objectName: "sendButton"
            readonly property real inset: (MessagesTokens.fieldMinHeight - MessagesTokens.sendButton) / 2
            width: MessagesTokens.sendButton
            height: width
            radius: width / 2
            x: parent.width - width - inset
            y: parent.height - height - inset
            color: bar.enabledSend ? MessagesTokens.outgoingBubble : KitTheme.fill
            opacity: bar.hasText ? 1 : 0
            visible: opacity > 0.01
            scale: (bar.hasText ? 1 : 0.5) * (sendArea.pressed ? 0.9 : 1)
            Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Send")
            KitIcon {
                anchors.centerIn: parent
                name: "arrow-up"
                size: 16
                strokeWidth: 3
                color: MessagesTokens.onAccent
            }
            MouseArea {
                id: sendArea
                anchors.fill: parent
                anchors.margins: -KitTheme.spacing.s
                enabled: sendButton.visible
                onClicked: bar.submit()
                onDoubleClicked: bar.submit()
            }
        }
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
        KitHaptics.selection()
        bar.sendRequested(t)
    }
}
