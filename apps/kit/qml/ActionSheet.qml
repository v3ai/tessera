// ActionSheet - confirmation choices for something the person just did (discard, delete, sign out).
//
//   ActionSheet { id: confirm; anchors.fill: parent; title: "Delete note?"
//       actions: [{ text: "Delete", destructive: true }, { text: "Archive" }]
//       onTriggered: (index) => ...; onCancelled: ... }
//   confirm.present()             // bottom panel with a separate Cancel
//   confirm.present(someButton)   // anchored panel growing out of the button; tap outside cancels
//
// actions: { text, destructive, role: "cancel" }. Destructive actions are listed first, then the
// others in declared order; `triggered(index)` always reports the declared index. A "cancel" role
// action is not listed (bottom mode uses its text for the Cancel button). Rows are "action<i>"
// (declared index), the bottom Cancel button "cancel". When the choices do not fit, they scroll
// inside the panel; the title and Cancel stay put. Escape cancels.
import QtQuick

Overlay {
    id: root
    property string title
    property string message
    property var actions: []
    property string cancelText: "Cancel"
    readonly property bool presented: _shown
    readonly property bool anchored: _source !== null
    signal triggered(int index)
    signal cancelled()

    property bool _shown: false
    property Item _source: null
    // The panels, rows and material are built at the first present() and kept: an app declares
    // several sheets on its first screen and shows few of them, so an unpresented one costs
    // only this item.
    property bool _built: false
    visible: _shown || spring.running || spring.value > 0.001 || (chrome.item !== null && chrome.item.pop.visible)

    readonly property real _btnH: 48
    readonly property real _gap: 8
    readonly property real _pad: 10

    function _isCancel(a) { return a && (a.role === "cancel") }
    readonly property string _cancelLabel: {
        for (const a of actions)
            if (_isCancel(a))
                return String(a.text)
        return cancelText
    }
    // Display order: destructive first, then the rest; cancel-role actions are left out.
    readonly property var _order: {
        const d = [], o = []
        for (let i = 0; i < actions.length; ++i) {
            const a = actions[i]
            if (_isCancel(a))
                continue
            if (a && a.destructive)
                d.push(i)
            else
                o.push(i)
        }
        return d.concat(o)
    }

    KitSpring {
        id: spring
        value: 0
        epsilon: 0.0005
        preset: KitMotion.present
    }

    function present(sourceItem) {
        _attach()
        if (_shown)
            return
        _built = true
        _shown = true
        if (sourceItem) {
            _source = sourceItem
            chrome.item.pop.open(sourceItem)
        } else {
            _source = null
            spring.preset = KitMotion.present
            spring.animateTo(1, 0)
            chrome.item.flick.contentY = 0
            keys.forceActiveFocus()
        }
    }
    function dismiss() {
        if (!_shown)
            return
        _shown = false
        if (_source)
            chrome.item.pop.close()
        else {
            spring.preset = KitMotion.popOut
            spring.animateTo(0, 0)
        }
    }
    function _pick(i) {
        if (!_shown)
            return
        dismiss()
        triggered(i)
    }
    function _cancel() {
        if (!_shown)
            return
        dismiss()
        cancelled()
    }

    Item {
        id: keys
        focus: true
        Keys.onEscapePressed: root._cancel()
    }

    // ------------------------------------------------------------ shared pieces
    component Header: Column {
        id: head
        visible: root.title !== "" || root.message !== ""
        spacing: 2
        bottomPadding: visible ? 8 : 0
        topPadding: visible ? 6 : 0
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
    // A stack of capsule buttons with one touch tracker: highlight on touch-down, the highlight
    // follows the finger from button to button, release triggers the one under it.
    component ButtonStack: Item {
        id: stackRoot
        implicitHeight: col.implicitHeight
        property int current: -1
        property bool active: true          // only the visible presentation creates rows
        Column {
            id: col
            width: parent.width
            spacing: root._gap
            Repeater {
                model: stackRoot.active ? root._order : []
                delegate: Rectangle {
                    id: act
                    required property var modelData
                    readonly property int actionIndex: modelData
                    readonly property var action: root.actions[actionIndex] || ({})
                    objectName: "action" + actionIndex
                    width: col.width
                    height: Math.max(root._btnH, label.implicitHeight + 20)
                    radius: Math.min(height / 2, 24)
                    color: KitTheme.controlFill
                    Accessible.role: Accessible.Button
                    Accessible.name: String(action.text)
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: KitTheme.pressedFill
                        opacity: stackRoot.current === act.actionIndex ? 1 : 0
                    }
                    KitText {
                        id: label
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 32)
                        horizontalAlignment: Text.AlignHCenter
                        text: String(act.action.text)
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        font: KitTheme.body
                        color: act.action.destructive ? KitTheme.red : KitTheme.label
                    }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            function hit(m) {
                const c = col.childAt(m.x, m.y)
                return c && c.actionIndex !== undefined ? c.actionIndex : -1
            }
            onPressed: (m) => stackRoot.current = hit(m)
            onPositionChanged: (m) => stackRoot.current = hit(m)
            onReleased: (m) => {
                const i = hit(m)
                stackRoot.current = -1
                if (i >= 0)
                    root._pick(i)
            }
            onCanceled: stackRoot.current = -1
        }
    }

    Loader {
        id: chrome
        anchors.fill: parent
        active: root._built
        sourceComponent: Item {
            property alias pop: pop
            property alias flick: bottomFlick

            // ------------------------------------------------------------ bottom presentation
            Rectangle {
                anchors.fill: parent
                visible: !root.anchored
                color: KitTheme.dimSheet
                opacity: KitMotion.clamp(spring.value, 0, 1)
                MouseArea {
                    anchors.fill: parent
                    enabled: root._shown && !root.anchored
                    onClicked: root._cancel()
                }
            }

            Column {
                id: stack
                objectName: "actionSheetStack"
                visible: !root.anchored
                width: parent.width - 2 * root._gap
                x: root._gap
                // Reduce motion: the sheet sits at its place and fades in instead of sliding up.
                y: KitMotion.reduced ? root.height - (height + KitTheme.safeBottom + root._gap)
                                     : root.height - (height + KitTheme.safeBottom + root._gap) * spring.value
                opacity: KitMotion.reduced ? KitMotion.clamp(spring.value, 0, 1) : 1
                spacing: root._gap

                Item {
                    id: panel
                    width: parent.width
                    // The panel never runs off the top: 16 pt margin above, the Cancel button below.
                    readonly property real maxH: root.height - 2 * 16 - KitTheme.safeBottom - cancelBtn.height - root._gap
                    height: Math.min(bottomHead.height + bottomButtons.implicitHeight + 2 * root._pad, maxH)
                    KitShadow { anchors.fill: parent; radius: KitTheme.actionPanelRadius; kind: "panel" }
                    KitMaterial {
                        anchors.fill: parent
                        radius: KitTheme.actionPanelRadius
                        source: root.windowContent
                        syncKey: spring.value
                    }
                    Header {
                        id: bottomHead
                        x: root._pad + 6
                        y: root._pad
                        width: parent.width - 2 * x
                    }
                    Flickable {
                        id: bottomFlick
                        objectName: "actionSheetScroll"
                        x: root._pad
                        y: root._pad + bottomHead.height
                        width: parent.width - 2 * root._pad
                        height: parent.height - y - root._pad
                        contentHeight: bottomButtons.implicitHeight
                        interactive: contentHeight > height + 0.5
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        ButtonStack {
                            id: bottomButtons
                            active: !root.anchored
                            width: bottomFlick.width
                            height: implicitHeight
                        }
                    }
                }
                Rectangle {
                    id: cancelBtn
                    objectName: "cancel"
                    width: parent.width
                    height: Math.max(56, cancelLabel.implicitHeight + 2 * KitTheme.spacing.m)
                    radius: height / 2
                    color: KitTheme.dark ? KitTheme.materialFallback : KitTheme.groupedRowBackground
                    Accessible.role: Accessible.Button
                    Accessible.name: root._cancelLabel
                    KitText {
                        id: cancelLabel
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 2 * KitTheme.spacing.l)
                        horizontalAlignment: Text.AlignHCenter
                        text: root._cancelLabel
                        font: KitTheme.headline
                        color: KitTheme.label
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: KitTheme.pressedFill
                        opacity: cancelTap.pressed && cancelTap.containsMouse ? 1 : 0
                    }
                    MouseArea { id: cancelTap; anchors.fill: parent; onClicked: root._cancel() }
                }
            }

            // ------------------------------------------------------------ anchored presentation
            Popover {
                id: pop
                anchors.fill: parent
                hosted: false
                radius: KitTheme.actionPanelRadius
                preferredWidth: Math.max(220, Math.min(root.width - 32, anchoredMeasure.widest + 2 * 24 + 2 * root._pad))
                onDismissedOutside: { if (root._shown) { root._shown = false; root.cancelled() } }
                Column {
                    width: pop.cardWidth
                    topPadding: root._pad
                    bottomPadding: root._pad
                    Header {
                        x: root._pad + 6
                        width: parent.width - 2 * x
                    }
                    ButtonStack {
                        active: root.anchored
                        x: root._pad
                        width: parent.width - 2 * root._pad
                        height: implicitHeight
                    }
                }
            }
            FontMetrics { id: anchoredFm; font: KitTheme.body }
            QtObject {
                id: anchoredMeasure
                readonly property real widest: {
                    let w = 0
                    for (const i of root._order)
                        w = Math.max(w, anchoredFm.advanceWidth(String(root.actions[i].text)))
                    return w
                }
            }
        }
    }
}
