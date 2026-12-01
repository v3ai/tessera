import QtQuick
import Tessera.Kit

// One text row of the edit form. Optionally starts with a red remove button and a label
// button (the field's type: mobile, home, ...).
//   FormField { placeholder: "Phone"; text: model.value; removable: true; typeText: "Mobile"
//               onEdited: (t) => ...; onRemoveClicked: ...; onTypeClicked: ... }
Item {
    id: root
    property string text
    property string placeholder
    property string label                  // fixed caption on the left ("Year")
    property bool removable: false
    property string typeText               // label button after the remove button
    property int inputHints: Qt.ImhNone
    property bool isLast: false            // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property alias input: field
    readonly property bool active: field.activeFocus
    signal edited(string text)
    signal removeClicked()
    signal typeClicked()

    width: parent ? parent.width : 320
    height: KitTheme.rowHeight

    readonly property real _textLeft: KitTheme.margin
        + (removable ? 22 + KitTheme.spacing.m : 0)
        + (typeText !== "" ? typeBtn.width + KitTheme.spacing.s : 0)
        + (label !== "" ? labelText.width + KitTheme.spacing.m : 0)

    function focusField() { field.forceActiveFocus() }
    function ensureVisible() {
        let f = parent
        while (f && f.contentY === undefined)
            f = f.parent
        if (!f)
            return
        const p = mapToItem(f.contentItem, 0, 0)
        if (p.y < f.contentY + KitTheme.spacing.s)
            f.contentY = Math.max(0, p.y - KitTheme.spacing.s)
        else if (p.y + height > f.contentY + f.height - KitTheme.spacing.s)
            f.contentY = p.y + height - f.height + KitTheme.spacing.s
    }

    Item {
        id: removeBtn
        objectName: "removeButton"
        visible: root.removable
        x: KitTheme.margin
        width: 22
        height: parent.height
        Rectangle {
            anchors.centerIn: parent
            width: 22
            height: 22
            radius: 11
            color: KitTheme.red
            FormGlyph { anchors.centerIn: parent; name: "minus"; size: 14; strokeWidth: 3; color: ContactsTokens.onAccent }
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -KitTheme.spacing.s
            onClicked: { KitHaptics.selection(); root.removeClicked() }
        }
    }
    Item {
        id: typeBtn
        objectName: "typeButton"
        visible: root.typeText !== ""
        x: KitTheme.margin + (root.removable ? 22 + KitTheme.spacing.m : 0)
        width: typeRow.implicitWidth
        height: parent.height
        Row {
            id: typeRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            KitText { text: root.typeText; color: KitTheme.accent; elide: Text.ElideNone }
            FormGlyph { anchors.verticalCenter: parent.verticalCenter; name: "chevron-down"; size: 12; strokeWidth: 2.8; color: KitTheme.accent }
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -KitTheme.spacing.xs
            onClicked: root.typeClicked()
        }
    }
    KitText {
        id: labelText
        visible: root.label !== ""
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        elide: Text.ElideNone
    }
    TextInput {
        id: field
        objectName: "fieldInput"
        x: root._textLeft
        width: parent.width - x - KitTheme.margin - (clearBtn.visible ? 28 : 0)
        anchors.verticalCenter: parent.verticalCenter
        color: KitTheme.label
        font: KitTheme.body
        selectionColor: KitTheme.accent
        clip: true
        inputMethodHints: root.inputHints | Qt.ImhNoPredictiveText
        onTextEdited: { root.text = text; root.edited(text) }
        onActiveFocusChanged: if (activeFocus) focusTimer.restart()
        Binding { target: field; property: "text"; value: root.text }
    }
    Timer {
        id: focusTimer
        interval: 280       // after the keyboard resized the window
        onTriggered: root.ensureVisible()
    }
    KitText {
        x: root._textLeft
        anchors.verticalCenter: parent.verticalCenter
        visible: field.text === ""
        text: root.placeholder
        color: KitTheme.tertiaryLabel
    }
    Item {
        id: clearBtn
        objectName: "fieldClear"
        visible: field.activeFocus && field.text !== ""
        anchors.right: parent.right
        anchors.rightMargin: KitTheme.spacing.s
        width: 28
        height: parent.height
        Rectangle {
            anchors.centerIn: parent
            width: 16
            height: 16
            radius: 8
            color: KitTheme.tertiaryLabel
            FormGlyph { anchors.centerIn: parent; name: "xmark"; size: 10; strokeWidth: 3; color: KitTheme.groupedRowBackground }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: { field.text = ""; root.text = ""; root.edited("") }
        }
    }
    Rectangle {
        visible: root.showSeparator
        anchors.bottom: parent.bottom
        x: KitTheme.margin
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
