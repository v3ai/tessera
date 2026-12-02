import QtQuick
import Tessera.Kit

// One text row of the edit form (spec 4.4). Optionally starts with a red minus button and an
// 80 pt label button (the field's type: mobile, home, ...) followed by a hairline.
// The minus does not delete at once: it turns 90 degrees and slides in a red Delete button at the
// trailing edge; Delete emits removeClicked(), a tap anywhere else on the row cancels.
// Return emits accepted() (the sheet moves to the next field).
//   FormField { placeholder: "Phone"; contentType: "phone"; text: model.value; removable: true
//               typeText: "mobile"; onEdited: (t) => ...; onRemoveClicked: ...; onTypeClicked: ... }
Item {
    id: root
    property string text
    property string placeholder
    property string label                  // fixed caption on the left ("Year")
    property bool removable: false
    property string typeText               // label button after the remove button
    // Keyboard spec 2.15: "text", "name", "email", "url", "phone", "digits". Names get capitals,
    // everything else keeps predictions unless the type says otherwise.
    property string contentType: "text"
    property int inputHints: _hintsFor(contentType)
    property bool deleting: false          // the Delete button is showing
    property bool isLast: false            // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property alias input: field
    readonly property bool active: field.activeFocus
    signal edited(string text)
    signal removeClicked()
    signal typeClicked()
    signal accepted()

    function _hintsFor(t) {
        switch (t) {
        case "name": return Qt.ImhPreferUppercase
        case "email": return Qt.ImhEmailCharactersOnly
        case "url": return Qt.ImhUrlCharactersOnly
        case "phone": return Qt.ImhDialableCharactersOnly
        case "digits": return Qt.ImhDigitsOnly
        default: return Qt.ImhNone
        }
    }

    width: parent ? parent.width : 320
    height: KitTheme.rowHeight

    readonly property real _textLeft: KitTheme.margin
        + (removable ? 22 + KitTheme.spacing.m : 0)
        + (typeText !== "" ? ContactsTokens.formLabelWidth + KitTheme.spacing.m : 0)
        + (label !== "" ? labelText.width + KitTheme.spacing.m : 0)

    function focusField() { field.forceActiveFocus() }
    onActiveChanged: if (active) deleting = false
    function ensureVisible() {
        let f = parent
        while (f && f.contentY === undefined)
            f = f.parent
        if (!f)
            return
        // Keep the row at least 16 pt clear of the list edges; the window above the keyboard is
        // the list's height (the compositor shrinks the app while the keyboard is up).
        const gap = ContactsTokens.keyboardGap
        const p = mapToItem(f.contentItem, 0, 0)
        const top = f.originY - f.topMargin
        if (p.y < f.contentY + gap)
            f.contentY = Math.max(top, p.y - gap)
        else if (p.y + height > f.contentY + f.height - gap)
            f.contentY = p.y + height - f.height + gap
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
            width: ContactsTokens.formDisc
            height: width
            radius: width / 2
            color: KitTheme.red
            rotation: root.deleting ? 90 : 0
            Behavior on rotation { KitSpringBehavior { preset: KitMotion.snappy } }
            FormGlyph { anchors.centerIn: parent; name: "minus"; size: 14; strokeWidth: 3; color: ContactsTokens.onAccent }
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -KitTheme.spacing.s
            onClicked: { KitHaptics.selection(); root.deleting = !root.deleting }
        }
    }
    Item {
        id: typeBtn
        objectName: "typeButton"
        visible: root.typeText !== ""
        x: KitTheme.margin + (root.removable ? 22 + KitTheme.spacing.m : 0)
        width: ContactsTokens.formLabelWidth
        height: parent.height
        Row {
            id: typeRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            KitText {
                width: Math.min(implicitWidth, ContactsTokens.formLabelWidth - 14)
                text: root.typeText
                color: KitTheme.accent
                elide: Text.ElideRight
            }
            FormGlyph { anchors.verticalCenter: parent.verticalCenter; name: "chevron-down"; size: 12; strokeWidth: 2.8; color: KitTheme.accent }
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -KitTheme.spacing.xs
            onClicked: root.typeClicked()
        }
    }
    Rectangle {
        objectName: "typeDivider"
        visible: typeBtn.visible
        x: typeBtn.x + typeBtn.width + KitTheme.spacing.m / 2
        anchors.verticalCenter: parent.verticalCenter
        width: KitTheme.hairline
        height: parent.height - 2 * KitTheme.spacing.s
        color: KitTheme.separator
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
        activeFocusOnTab: true
        autoScroll: activeFocus             // unfocused long values show their start
        inputMethodHints: root.inputHints
        onTextEdited: { root.text = text; root.edited(text) }
        onAccepted: root.accepted()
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
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Clear")
        Accessible.onPressAction: { field.text = ""; root.text = ""; root.edited("") }
        MouseArea {
            anchors.fill: parent
            onClicked: { field.text = ""; root.text = ""; root.edited("") }
        }
    }
    // While deleting: a tap anywhere on the row (but the Delete button) cancels.
    MouseArea {
        anchors.fill: parent
        enabled: root.deleting
        onClicked: root.deleting = false
    }
    Item {
        anchors.fill: parent
        clip: true
        Rectangle {
            id: deleteBtn
            objectName: "deleteButton"
            width: ContactsTokens.deleteRevealWidth
            height: parent.height
            x: parent.width - width * reveal.value
            visible: reveal.value > 0.01
            color: KitTheme.red
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Delete")
            QtObject {
                id: reveal
                property real value: root.deleting ? 1 : 0
                Behavior on value { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
            }
            KitText {
                anchors.centerIn: parent
                text: "Delete"
                color: ContactsTokens.onAccent
            }
            MouseArea {
                anchors.fill: parent
                enabled: root.deleting
                onClicked: { KitHaptics.impact(KitHaptics.Medium); root.deleting = false; root.removeClicked() }
            }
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
