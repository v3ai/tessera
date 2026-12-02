// SearchField - rounded search box; a Cancel button slides in while it is active.
//   SearchField { placeholder: "Search"; onTextEdited: filter(text); onCancelled: ... }
import QtQuick

// The root is a FocusScope around the editor: forceActiveFocus() (Item's own) focuses the editor
// and shows the keyboard; clearing the editor's focus leaves the scope too.
FocusScope {
    id: root
    property string text
    property string placeholder: "Search"
    property string cancelText: "Cancel"
    property bool active: field.activeFocus
    signal textEdited(string text)
    signal accepted()
    signal cancelled()

    implicitWidth: 320
    implicitHeight: 36

    function cancel() {
        field.text = ""
        root.text = ""
        root.focus = false
        root.textEdited("")
        root.cancelled()
    }

    // Keep the field above the on-screen keyboard: while focused, scroll the page's Flickable (the
    // window shrinks when the keyboard opens) minimally so the whole field plus a margin is visible.
    property Flickable flickable: null
    property Flickable _autoFlickable: null
    readonly property Flickable _flick: flickable ? flickable : _autoFlickable
    function _findFlickable() {
        for (var p = root.parent; p; p = p.parent) {
            if (p.contentItem !== undefined && p.contentY !== undefined && p.flicking !== undefined)
                return p
        }
        return null
    }
    function ensureVisible() {
        var f = root._flick
        if (!f || !root.active || f.dragging || f.flicking)
            return
        var p = root.mapToItem(f.contentItem, 0, 0)
        var margin = KitTheme.spacing.s
        var top = p.y - margin
        var bottom = p.y + root.height + margin
        var cy = scrollSpring.running ? scrollSpring.to : f.contentY
        var target = cy
        if (top < cy)
            target = top
        else if (bottom > cy + f.height)
            target = bottom - f.height
        var minY = f.originY - f.topMargin
        var maxY = Math.max(minY, f.originY + f.contentHeight + f.bottomMargin - f.height)
        target = Math.max(minY, Math.min(maxY, target))
        if (Math.abs(target - f.contentY) < 0.5)
            return
        if (KitMotion.reduced) {
            scrollSpring.stop()
            f.contentY = target
            return
        }
        scrollSpring.target = f
        scrollSpring.to = target
        scrollSpring.restart()
    }
    onActiveChanged: if (active) {
        if (!flickable) _autoFlickable = _findFlickable()
        ensureTimer.restart()
    }
    Connections {
        target: root._flick
        function onHeightChanged() { if (root.active) ensureTimer.restart() }
    }
    Timer { id: ensureTimer; interval: 0; onTriggered: root.ensureVisible() }
    SpringAnimation {
        id: scrollSpring
        property: "contentY"
        readonly property var _p: KitMotion.qtSpring(KitMotion.smooth)
        spring: _p.spring
        damping: _p.damping
        epsilon: 0.25
    }

    readonly property real _cancelWidth: cancelLabel.implicitWidth + KitTheme.spacing.m
    property real _reveal: active ? 1 : 0
    Behavior on _reveal { KitSpringBehavior { preset: KitMotion.snappy } }

    Rectangle {
        id: box
        objectName: "searchBox"
        width: root.width - root._cancelWidth * root._reveal
        height: parent.height
        radius: height / 2
        color: KitTheme.tertiaryFill

        KitIcon {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            name: "search"
            size: 18
            strokeWidth: 2.2
            color: KitTheme.secondaryLabel
        }
        TextInput {
            id: field
            objectName: "searchInput"
            anchors.verticalCenter: parent.verticalCenter
            x: 32
            width: parent.width - 32 - (clear.visible ? 30 : 10)
            color: KitTheme.label
            font: KitTheme.body
            selectionColor: KitTheme.accent
            clip: true
            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            EnterKey.type: Qt.EnterKeySearch
            onTextEdited: { root.text = text; root.textEdited(text) }
            onAccepted: { root.accepted(); root.focus = false }
            focus: true                                  // the scope's focus item
            onFocusChanged: if (!focus) { root.focus = false; focus = true }
            Binding { target: field; property: "text"; value: root.text }
        }
        KitText {
            x: 32
            anchors.verticalCenter: parent.verticalCenter
            visible: field.text === ""
            text: root.placeholder
            color: KitTheme.secondaryLabel
        }
        Item {
            id: clear
            objectName: "searchClear"
            visible: field.text !== ""
            width: 30
            height: parent.height
            anchors.right: parent.right
            Rectangle {
                anchors.centerIn: parent
                width: 16
                height: 16
                radius: width / 2
                color: KitTheme.secondaryLabel
                KitIcon { anchors.centerIn: parent; name: "xmark"; size: 10; strokeWidth: 3; color: KitTheme.background }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: { field.text = ""; root.text = ""; root.textEdited(""); field.forceActiveFocus() }
            }
        }
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: field.forceActiveFocus()
        }
    }
    Item {
        objectName: "searchCancel"
        x: box.width
        width: root._cancelWidth
        height: parent.height
        opacity: root._reveal
        visible: opacity > 0.01
        KitText {
            id: cancelLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.cancelText
            color: KitTheme.accent
            elide: Text.ElideNone
        }
        MouseArea { anchors.fill: parent; onClicked: root.cancel() }
    }
}
