// KitTextField - single-line text field with the full touch text interaction (spec 2.15-2.19).
//
//   KitTextField { placeholder: "Email"; contentType: "email"; returnKey: "next" }
//   KitTextField { style: "rounded"; contentType: "search"; leading: KitIcon { name: "search" } }
//
// contentType: text, name, email, url, phone, number, decimal, digits, password, search,
// username, oneTimeCode (-> inputMethodHints). returnKey: default, done, go, search, send, next,
// prev, join, route, continue ("next"/"prev" move focus to the neighbouring kit field).
// clearButton: never, whileEditing, always. style: plain (in a list row) or rounded.
// objectNames: "textInput", "placeholder", "clearButton" (+ KitTextInteraction's).
import QtQuick

// The root is a FocusScope around the editor: forceActiveFocus() (Item's own) focuses the editor
// and shows the keyboard; clearing the editor's focus leaves the scope too.
FocusScope {
    id: root
    property alias text: input.text
    property string placeholder
    property string contentType: "text"
    property string returnKey: "default"
    property bool returnKeyAutoEnable: contentType === "search" || returnKey === "search" || returnKey === "send"
    property string clearButton: "whileEditing"
    property string autocapitalization: _defaultCap()
    property bool autocorrection: ["text", "name", "search"].indexOf(contentType) >= 0
    property bool secure: contentType === "password"
    property bool readOnly: false
    property Item leading: null
    property Item trailing: null
    property string style: "plain"
    property color tint: KitTheme.accent
    property color textColor: KitTheme.label
    property alias font: input.font
    property alias maximumLength: input.maximumLength
    property alias cursorPosition: input.cursorPosition
    property alias horizontalAlignment: input.horizontalAlignment
    readonly property alias selectionStart: input.selectionStart
    readonly property alias selectionEnd: input.selectionEnd
    readonly property alias selectedText: input.selectedText
    readonly property alias editing: input.activeFocus
    readonly property alias editor: input
    readonly property alias interaction: interaction
    readonly property int inputMethodHints: input.inputMethodHints
    readonly property int enterKeyType: _enterKey()
    // Scroller kept around the caret (keyboard-aware). null = the nearest enclosing Flickable.
    property Flickable flickable: null
    property bool shareEnabled: false
    property var extraActions: []
    property real menuSafeTop: KitTheme.safeTop
    signal accepted()
    signal editingFinished()
    signal textEdited()
    signal shareRequested(string text)
    signal actionTriggered(string id)

    function selectAll() { input.selectAll() }
    function clear() { input.clear() }
    function select(start, end) { input.select(start, end) }

    implicitWidth: 320
    implicitHeight: style === "rounded" ? metrics.roundedHeight : KitTheme.rowHeight

    // Local tokens (spec 2.15).
    readonly property QtObject metrics: QtObject {
        readonly property real roundedHeight: 36
        readonly property real roundedRadius: 10
        readonly property real padding: 8
        readonly property real slotGap: 6
        readonly property real clearSize: 17
        readonly property real clearHit: 30
        readonly property int maskDelay: 1000
    }

    function _defaultCap() {
        if (contentType === "name")
            return "words"
        if (contentType === "text")
            return "sentences"
        return "none"
    }
    function _hints() {
        var h = Qt.ImhNone
        switch (contentType) {
        case "name": h = Qt.ImhPreferUppercase; break
        case "email": h = Qt.ImhEmailCharactersOnly; break
        case "username": h = Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText; break
        case "url": h = Qt.ImhUrlCharactersOnly; break
        case "phone": h = Qt.ImhDialableCharactersOnly; break
        case "number":
        case "decimal": h = Qt.ImhFormattedNumbersOnly; break
        case "digits":
        case "oneTimeCode": h = Qt.ImhDigitsOnly; break
        case "search": h = Qt.ImhNoAutoUppercase; break
        }
        if (secure)
            h |= Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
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
    function _enterKey() {
        switch (returnKey) {
        case "done": return Qt.EnterKeyDone
        case "go":
        case "join":
        case "route":
        case "continue": return Qt.EnterKeyGo
        case "search": return Qt.EnterKeySearch
        case "send": return Qt.EnterKeySend
        case "next": return Qt.EnterKeyNext
        case "prev": return Qt.EnterKeyPrevious
        }
        return contentType === "search" ? Qt.EnterKeySearch : Qt.EnterKeyDefault
    }
    // Next / previous kit text editor in the focus chain.
    function _moveFocus(forward) {
        var item = input
        for (var i = 0; i < 200; ++i) {
            item = item.nextItemInFocusChain(forward)
            if (!item || item === input)
                return false
            if (item.kitEditor === true && item.visible && item.enabled && !item.readOnly) {
                item.forceActiveFocus()
                return true
            }
        }
        return false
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

    Item {
        id: leadingSlot
        x: root.style === "rounded" ? root.metrics.padding : 0
        width: root.leading ? root.leading.width : 0
        height: parent.height
    }
    onLeadingChanged: if (leading) { leading.parent = leadingSlot; leading.anchors.verticalCenter = leadingSlot.verticalCenter }
    Item {
        id: trailingSlot
        anchors.right: parent.right
        anchors.rightMargin: root.style === "rounded" ? root.metrics.padding : 0
        width: root.trailing ? root.trailing.width : 0
        height: parent.height
    }
    onTrailingChanged: if (trailing) { trailing.parent = trailingSlot; trailing.anchors.verticalCenter = trailingSlot.verticalCenter }

    readonly property real _textX: leadingSlot.x + (leading ? leadingSlot.width + metrics.slotGap : 0)
    readonly property real _textRight: width - (trailing ? trailingSlot.width + metrics.slotGap + trailingSlot.anchors.rightMargin : 0)
                                       - (clearArea.visible ? metrics.clearHit : (style === "rounded" ? metrics.padding : 0))

    TextInput {
        id: input
        objectName: "textInput"
        readonly property bool kitEditor: true
        x: root._textX
        width: Math.max(0, root._textRight - x)
        height: parent.height
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        color: root.textColor
        font: KitTheme.body
        selectByMouse: false
        persistentSelection: false
        readOnly: root.readOnly
        selectionColor: interaction.selectionColor
        selectedTextColor: root.textColor           // highlight never changes the text colour
        echoMode: root.secure ? TextInput.Password : TextInput.Normal
        passwordCharacter: "•"
        passwordMaskDelay: root.metrics.maskDelay
        inputMethodHints: root._hints()
        EnterKey.type: root.enterKeyType
        activeFocusOnTab: true
        focus: true                                   // the scope's focus item
        onFocusChanged: if (!focus) { root.focus = false; focus = true }
        cursorDelegate: Component { Item { } }       // KitTextInteraction draws the caret
        Accessible.role: Accessible.EditableText
        Accessible.name: root.placeholder
        Accessible.passwordEdit: root.secure

        onAccepted: {
            if (root.returnKeyAutoEnable && text.length === 0)
                return
            root.accepted()
            if (root.returnKey === "next")
                root._moveFocus(true)
            else if (root.returnKey === "prev")
                root._moveFocus(false)
        }
        onEditingFinished: root.editingFinished()
        onTextEdited: root.textEdited()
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
            editor: input
            multiLine: false
            readOnly: root.readOnly
            secure: root.secure
            tint: root.tint
            backgroundColor: root.style === "rounded" ? KitTheme.secondaryBackground : KitTheme.background
            flickable: root.flickable ? root.flickable : root._autoFlickable
            shareEnabled: root.shareEnabled
            extraActions: root.extraActions
            menuSafeTop: root.menuSafeTop
            onShareRequested: (t) => root.shareRequested(t)
            onActionTriggered: (id) => root.actionTriggered(id)
        }
    }

    Text {
        objectName: "placeholder"
        x: input.x
        width: input.width
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text.length === 0 && input.preeditText.length === 0
        text: root.placeholder
        font: input.font
        color: KitTheme.tertiaryLabel
        elide: Text.ElideRight
        horizontalAlignment: input.horizontalAlignment
    }

    Item {
        id: clearArea
        objectName: "clearButton"
        visible: !root.readOnly && input.text.length > 0
                 && (root.clearButton === "always" || (root.clearButton === "whileEditing" && input.activeFocus))
        x: input.x + input.width
        width: root.metrics.clearHit
        height: parent.height
        Accessible.role: Accessible.Button
        Accessible.name: "Clear text"
        Rectangle {
            anchors.centerIn: parent
            width: root.metrics.clearSize
            height: width
            radius: width / 2
            color: KitTheme.secondaryLabel
            KitIcon { anchors.centerIn: parent; name: "xmark"; size: 9; strokeWidth: 3; color: KitTheme.background }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: {
                input.remove(0, input.text.length)
                root.textEdited()
                input.forceActiveFocus()
            }
        }
    }
}
