// Alert - centred card with a title, message, optional text fields and capsule buttons.
//
//   Alert { id: alert; anchors.fill: parent; title: "Empty trash?"; message: "This cannot be undone."
//           actions: [{ text: "Cancel", role: "cancel" }, { text: "Empty", destructive: true }]
//           onTriggered: (index) => ... }
//   alert.present()
//
// actions: { text, role: "cancel" | "primary" | "normal", destructive, bold }. `bold` (legacy) marks
// the primary action unless it is destructive (destructive is never primary); a "Cancel" text
// without a role counts as the cancel action. Indexes are always the declared ones; buttons are
// "alertAction<i>".
// Layout: exactly two buttons whose labels fit side by side sit in one row (cancel leading,
// primary trailing); otherwise they stack full width (primary on top, cancel at the bottom) and
// long labels wrap instead of overlapping. Text that does not fit scrolls; the buttons stay.
// At accessibility text sizes buttons always stack and text follows the text size fully.
// Return triggers the primary action, Escape the cancel action. No haptic unless `haptic` is set.
// textFields: [{ placeholder, text, secure }] adds up to two fields; read them with fieldText(i).
import QtQuick

Overlay {
    id: root
    property string title
    property string message
    property var actions: [{ text: "OK", bold: true }]
    property string haptic: ""                 // "" | "warning" | "error" | "success"
    property var textFields: []
    property bool requiresText: false          // Return / primary need every field filled
    readonly property bool presented: _shown
    signal triggered(int index)
    signal cancelled()

    property bool _shown: false
    // The dim, card, texts and buttons are built at the first present() and kept: most alerts an
    // app declares are never shown, and until then each costs only this item.
    property bool _built: false
    readonly property Repeater _fields: chrome.item ? chrome.item.fields : null
    property real _fade: 0                     // overall opacity: 1 while shown, fades out on dismiss
    visible: _shown || _fade > 0.001
    enabled: _shown                            // no input while fading out

    Accessible.role: Accessible.AlertMessage
    Accessible.name: title
    Accessible.description: message

    // ---- roles
    function _role(i) {
        const a = actions[i]
        if (!a)
            return "normal"
        if (a.role === "cancel" || a.role === "primary")
            return a.destructive && a.role === "primary" ? "normal" : a.role
        if (a.role === undefined && String(a.text).toLowerCase() === "cancel")
            return "cancel"
        if (a.bold && !a.destructive)
            return "primary"
        return "normal"
    }
    function _indexOfRole(r) {
        for (let i = 0; i < actions.length; ++i)
            if (_role(i) === r)
                return i
        return -1
    }
    readonly property real cardWidth: Math.min(KitTheme.isAccessibilitySize ? 340 : 300, width - 32)
    readonly property real _btnInset: 14
    readonly property real _btnGap: 8
    FontMetrics { id: fmPrimary; font: KitTheme.styleFont("body", Font.DemiBold) }
    // Two buttons side by side only when both labels fit on one line (never at accessibility sizes).
    readonly property bool sideBySide: {
        if (actions.length !== 2 || KitTheme.isAccessibilitySize)
            return false
        const avail = (cardWidth - 2 * _btnInset - _btnGap) / 2 - 2 * 12
        for (let i = 0; i < 2; ++i)
            if (fmPrimary.advanceWidth(String(actions[i].text)) > avail)
                return false
        return true
    }
    readonly property bool stacked: !sideBySide
    // Display order (declared indexes).
    readonly property var _order: {
        const n = actions.length
        const out = []
        const cancel = _indexOfRole("cancel")
        const primary = _indexOfRole("primary")
        if (sideBySide) {
            if (cancel >= 0)
                return [cancel, 1 - cancel]
            if (primary >= 0)
                return [1 - primary, primary]
            return [0, 1]
        }
        if (primary >= 0)
            out.push(primary)
        for (let i = 0; i < n; ++i)
            if (i !== primary && i !== cancel)
                out.push(i)
        if (cancel >= 0)
            out.push(cancel)
        return out
    }

    // ---- presentation
    KitSpring {
        id: spring
        value: 0
        epsilon: 0.0005
        preset: KitMotion.alertIn
    }
    NumberAnimation {
        id: fadeOut
        target: root
        property: "_fade"
        to: 0
        duration: KitMotion.reduced ? KitMotion.crossFade : 200
    }
    NumberAnimation {
        id: fadeIn                              // reduce motion: opacity only, no scale
        target: root
        property: "_fade"
        from: 0
        to: 1
        duration: KitMotion.crossFade
    }

    function present() {
        _attach()
        if (_shown)
            return
        _built = true
        _shown = true
        fadeOut.stop()
        if (KitMotion.reduced) {
            spring.snapTo(1)
            fadeIn.restart()
        } else {
            _fade = 1
            spring.snapTo(0)
            spring.animateTo(1, 0)
        }
        for (let i = 0; i < _fields.count; ++i) {
            const f = _fields.itemAt(i)
            if (f)
                f.text = textFields[i] && textFields[i].text !== undefined ? textFields[i].text : ""
        }
        if (_fields.count > 0 && _fields.itemAt(0))
            _fields.itemAt(0).input.forceActiveFocus()
        else
            keys.forceActiveFocus()
        if (haptic === "warning")
            KitHaptics.notification(KitHaptics.Warning)
        else if (haptic === "error")
            KitHaptics.notification(KitHaptics.Error)
        else if (haptic === "success")
            KitHaptics.notification(KitHaptics.Success)
    }
    function dismiss() {
        if (!_shown)
            return
        _shown = false
        fadeIn.stop()
        fadeOut.from = _fade
        fadeOut.restart()
    }
    function fieldText(i) {
        const f = _fields ? _fields.itemAt(i) : null
        return f ? f.text : ""
    }
    function _fieldsFilled() {
        for (let i = 0; _fields && i < _fields.count; ++i)
            if (fieldText(i) === "")
                return false
        return true
    }
    function _pick(i) {
        if (!_shown || i < 0 || i >= actions.length)
            return
        if (requiresText && _role(i) === "primary" && !_fieldsFilled())
            return
        dismiss()
        if (_role(i) === "cancel")
            cancelled()
        triggered(i)
    }
    function _accept() {
        const p = _indexOfRole("primary")
        if (p >= 0)
            _pick(p)
        else if (actions.length === 1)
            _pick(0)
    }
    function _escape() {
        const c = _indexOfRole("cancel")
        if (c >= 0)
            _pick(c)
    }

    Item {
        id: keys
        focus: true
        Keys.onReturnPressed: root._accept()
        Keys.onEnterPressed: root._accept()
        Keys.onEscapePressed: root._escape()
    }

    Loader {
        id: chrome
        anchors.fill: parent
        active: root._built
        sourceComponent: Item {
            property alias fields: fieldRepeater

            Rectangle {
                objectName: "alertDim"
                anchors.fill: parent
                color: KitTheme.dimAlert
                opacity: root._fade * KitMotion.clamp(spring.value, 0, 1)
                MouseArea { anchors.fill: parent; enabled: root._shown }   // swallows touches, never dismisses
            }

            Item {
                id: card
                objectName: "alertCard"
                width: root.cardWidth
                height: Math.min(content.height, root.height - 64)
                x: (root.width - width) / 2
                y: (root.height - height) / 2
                Behavior on y { enabled: root._shown && !spring.running; KitSpringBehavior { preset: KitMotion.present } }
                opacity: root._fade * KitMotion.clamp(spring.value * 1.5, 0, 1)
                scale: KitMotion.reduced ? 1 : 1.12 - 0.12 * spring.value

                KitShadow { anchors.fill: parent; radius: KitTheme.alertRadius; kind: "panel" }
                KitMaterial {
                    anchors.fill: parent
                    radius: KitTheme.alertRadius
                    source: root.windowContent
                    syncKey: spring.value + card.y
                }

                readonly property real _maxH: root.height - 64
                Column {
                    id: content
                    width: parent.width

                    Flickable {
                        id: textFlick
                        objectName: "alertText"
                        width: parent.width
                        readonly property real natural: texts.implicitHeight + 20 + 18
                        height: Math.min(natural, Math.max(80, card._maxH - Math.min(buttons.implicitHeight + root._btnInset, card._maxH / 2)))
                        contentHeight: natural
                        clip: true
                        interactive: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: texts
                            x: 22
                            y: 20
                            width: parent.width - 44
                            spacing: 0
                            KitText {
                                objectName: "alertTitle"
                                width: parent.width
                                visible: root.title !== ""
                                text: root.title
                                textStyle: "headline"
                                wrapMode: Text.WordWrap
                                elide: Text.ElideNone
                            }
                            Item { width: 1; height: root.title !== "" && root.message !== "" ? 6 : 0 }
                            KitText {
                                objectName: "alertMessage"
                                width: parent.width
                                visible: root.message !== ""
                                text: root.message
                                textStyle: "subheadline"
                                color: KitTheme.secondaryLabel
                                wrapMode: Text.WordWrap
                                elide: Text.ElideNone
                            }
                            Item { width: 1; height: fieldRepeater.count > 0 ? 12 : 0 }
                            Column {
                                width: parent.width
                                spacing: 8
                                Repeater {
                                    id: fieldRepeater
                                    model: root.textFields ? Math.min(2, root.textFields.length) : 0
                                    delegate: Rectangle {
                                        id: field
                                        required property int index
                                        property alias text: inputItem.text
                                        property alias input: inputItem
                                        objectName: "alertField" + index
                                        width: texts.width
                                        height: 40
                                        radius: height / 2
                                        color: KitTheme.controlFill
                                        TextInput {
                                            id: inputItem
                                            x: 14
                                            width: parent.width - 28
                                            anchors.verticalCenter: parent.verticalCenter
                                            font: KitTheme.body
                                            color: KitTheme.label
                                            clip: true
                                            echoMode: root.textFields[field.index] && root.textFields[field.index].secure ? TextInput.Password : TextInput.Normal
                                            Keys.onReturnPressed: root._accept()
                                            Keys.onEnterPressed: root._accept()
                                            Keys.onEscapePressed: root._escape()
                                            KitText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: inputItem.text === ""
                                                text: root.textFields[field.index] && root.textFields[field.index].placeholder ? root.textFields[field.index].placeholder : ""
                                                color: KitTheme.tertiaryLabel
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Flickable {
                        id: buttonsFlick
                        width: parent.width
                        height: Math.min(buttons.implicitHeight + root._btnInset, card._maxH - textFlick.height)
                        contentHeight: buttons.implicitHeight + root._btnInset
                        clip: true
                        interactive: contentHeight > height + 0.5
                        boundsBehavior: Flickable.StopAtBounds

                        Item {
                            id: buttons
                            x: root._btnInset
                            width: parent.width - 2 * root._btnInset
                            implicitHeight: layout.implicitHeight
                            height: implicitHeight

                            Grid {
                                id: layout
                                width: parent.width
                                columns: root.sideBySide ? 2 : 1
                                columnSpacing: root._btnGap
                                rowSpacing: root._btnGap
                                Repeater {
                                    model: root._order
                                    delegate: Rectangle {
                                        id: btn
                                        required property var modelData        // declared index
                                        readonly property int actionIndex: modelData
                                        readonly property var action: root.actions[actionIndex] || ({})
                                        readonly property string role: root._role(actionIndex)
                                        readonly property bool down: tracker.current === actionIndex
                                        objectName: "alertAction" + actionIndex
                                        width: root.sideBySide ? (buttons.width - root._btnGap) / 2 : buttons.width
                                        height: Math.max(48, label.implicitHeight + 24)
                                        radius: Math.min(height / 2, 24)
                                        color: {
                                            if (role === "primary")
                                                return down ? Qt.tint(KitTheme.accent, KitTheme.dark ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(0, 0, 0, 0.15)) : KitTheme.accent
                                            return KitTheme.controlFill
                                        }
                                        Accessible.role: Accessible.Button
                                        Accessible.name: String(action.text)
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: parent.radius
                                            visible: btn.role !== "primary"
                                            color: KitTheme.pressedFill
                                            opacity: btn.down ? 1 : 0
                                        }
                                        KitText {
                                            id: label
                                            objectName: "alertActionLabel"
                                            anchors.centerIn: parent
                                            width: Math.min(implicitWidth, parent.width - 24)
                                            horizontalAlignment: Text.AlignHCenter
                                            text: String(btn.action.text)
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            // Body size at every text size; Bold Text is applied by the style.
                                            font: KitTheme.styleFont("body", btn.role === "primary" ? Font.DemiBold : Font.Medium)
                                            color: btn.role === "primary" ? KitTheme.foregroundOn(KitTheme.accent)
                                                                          : (btn.action.destructive ? KitTheme.red : KitTheme.label)
                                        }
                                    }
                                }
                            }

                            // One tracker for all buttons: highlight on touch-down, the highlight follows
                            // the finger from button to button, release triggers the one under it.
                            MouseArea {
                                id: tracker
                                anchors.fill: parent
                                property int current: -1
                                function hit(m) {
                                    const c = layout.childAt(m.x, m.y)
                                    return c && c.actionIndex !== undefined ? c.actionIndex : -1
                                }
                                onPressed: (m) => current = hit(m)
                                onPositionChanged: (m) => current = hit(m)
                                onReleased: (m) => {
                                    const i = hit(m)
                                    current = -1
                                    if (i >= 0)
                                        root._pick(i)
                                }
                                onCanceled: current = -1
                            }
                        }
                    }
                }
            }
        }
    }
}
