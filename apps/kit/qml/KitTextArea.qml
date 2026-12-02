// KitTextArea - multi-line text with the touch text interaction (spec 2.15-2.19).
//
//   KitTextArea { anchors.fill: parent; placeholder: "Note" }                  // scrolls itself
//   KitTextArea { width: parent.width; scrollable: false }                      // grows; the page scrolls
//   KitTextArea { readOnly: true; selectable: true; text: message }             // read-only selection
//
// Same traits as KitTextField (contentType, autocapitalization, autocorrection, tint, style),
// plus ImhMultiLine; return inserts a new line. Keeps the caret 8 pt inside the visible area
// when it moves or the window shrinks (keyboard). objectNames: "textEdit", "textFlickable",
// "placeholder" (+ KitTextInteraction's).
import QtQuick

// The root is a FocusScope around the editor: forceActiveFocus() (Item's own) focuses the editor
// and shows the keyboard; clearing the editor's focus leaves the scope too.
FocusScope {
    id: root
    property alias text: edit.text
    property string placeholder
    property string contentType: "text"
    property string returnKey: "default"
    property string autocapitalization: contentType === "text" ? "sentences" : (contentType === "name" ? "words" : "none")
    property bool autocorrection: ["text", "name", "search"].indexOf(contentType) >= 0
    property bool readOnly: false
    property bool selectable: true
    // true: scrolls inside its own Flickable; false: grows with the text (put it in a page).
    property bool scrollable: true
    property string style: "plain"
    property color tint: KitTheme.accent
    property color textColor: KitTheme.label
    property real padding: style === "rounded" ? metrics.roundedPadding : 0
    property alias font: edit.font
    property alias cursorPosition: edit.cursorPosition
    property alias textFormat: edit.textFormat
    readonly property alias selectionStart: edit.selectionStart
    readonly property alias selectionEnd: edit.selectionEnd
    readonly property alias selectedText: edit.selectedText
    readonly property alias editing: edit.activeFocus
    readonly property alias editor: edit
    readonly property alias contentFlickable: flick
    readonly property alias interaction: interaction
    readonly property int inputMethodHints: edit.inputMethodHints
    // Scroller kept around the caret when not `scrollable`. null = the nearest enclosing Flickable.
    property Flickable flickable: null
    property bool shareEnabled: false
    property var extraActions: []
    property real menuSafeTop: KitTheme.safeTop
    signal editingFinished()
    signal shareRequested(string text)
    signal actionTriggered(string id)

    function selectAll() { edit.selectAll() }
    function select(start, end) { edit.select(start, end) }
    function clear() { edit.clear() }

    implicitWidth: 320
    implicitHeight: scrollable ? metrics.defaultHeight : edit.implicitHeight + 2 * padding

    readonly property QtObject metrics: QtObject {
        readonly property real defaultHeight: 120
        readonly property real roundedPadding: 8
        readonly property real roundedRadius: 10
    }

    function _hints() {
        var h = Qt.ImhMultiLine
        switch (contentType) {
        case "name": h |= Qt.ImhPreferUppercase; break
        case "email": h |= Qt.ImhEmailCharactersOnly; break
        case "url": h |= Qt.ImhUrlCharactersOnly; break
        }
        if (autocapitalization === "none")
            h |= Qt.ImhNoAutoUppercase
        else if (autocapitalization === "words")
            h |= Qt.ImhPreferUppercase
        else if (autocapitalization === "all")
            h |= Qt.ImhUppercaseOnly
        if (!autocorrection)
            h |= Qt.ImhNoPredictiveText
        return h
    }
    function _findFlickable() {
        for (var p = root.parent; p; p = p.parent) {
            if (p.contentItem !== undefined && p.contentY !== undefined && p.flicking !== undefined)
                return p
        }
        return null
    }
    property Flickable _autoFlickable: null

    Rectangle {
        anchors.fill: parent
        visible: root.style === "rounded"
        radius: root.metrics.roundedRadius
        color: KitTheme.tertiaryFill
    }

    Flickable {
        id: flick
        objectName: "textFlickable"
        anchors.fill: parent
        clip: root.scrollable
        interactive: root.scrollable
        contentWidth: width
        contentHeight: edit.height + 2 * root.padding
        boundsBehavior: Flickable.DragOverBounds
        flickableDirection: Flickable.VerticalFlick

        TextEdit {
            id: edit
            objectName: "textEdit"
            readonly property bool kitEditor: true
            x: root.padding
            y: root.padding
            width: flick.width - 2 * root.padding
            height: Math.max(implicitHeight, root.scrollable ? flick.height - 2 * root.padding : 0)
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            color: root.textColor
            font: KitTheme.body
            selectByMouse: false
            persistentSelection: root.readOnly
            readOnly: root.readOnly
            activeFocusOnTab: !root.readOnly
            focus: true                                // the scope's focus item
            onFocusChanged: if (!focus) { root.focus = false; focus = true }
            selectionColor: interaction.selectionColor
            selectedTextColor: root.textColor        // highlight never changes the text colour
            inputMethodHints: root._hints()
            cursorDelegate: Component { Item { } }    // KitTextInteraction draws the caret
            Accessible.role: Accessible.EditableText
            Accessible.name: root.placeholder
            onEditingFinished: root.editingFinished()
            onActiveFocusChanged: {
                if (!activeFocus)
                    return
                if (!root.flickable)
                    root._autoFlickable = root._findFlickable()
                if (!root.readOnly)
                    Qt.inputMethod.show()
            }
            Keys.onEscapePressed: (event) => {
                if (interaction.menu.shown)
                    interaction.closeMenu()
                else
                    event.accepted = false
            }

            KitTextInteraction {
                id: interaction
                editor: edit
                multiLine: true
                readOnly: root.readOnly
                selectable: root.selectable
                tint: root.tint
                backgroundColor: root.style === "rounded" ? KitTheme.secondaryBackground : KitTheme.background
                flickable: root.scrollable ? flick : (root.flickable ? root.flickable : root._autoFlickable)
                shareEnabled: root.shareEnabled
                extraActions: root.extraActions
                menuSafeTop: root.menuSafeTop
                onShareRequested: (t) => root.shareRequested(t)
                onActionTriggered: (id) => root.actionTriggered(id)
            }
        }
    }

    Text {
        objectName: "placeholder"
        x: root.padding
        y: root.padding
        width: parent.width - 2 * root.padding
        visible: edit.text.length === 0 && edit.preeditText.length === 0
        text: root.placeholder
        font: edit.font
        color: KitTheme.tertiaryLabel
        wrapMode: Text.Wrap
    }
}
