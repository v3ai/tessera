// MenuPanel - the rows of a menu (context menus and button menus); it draws no background.
//
//   MenuPanel { rows: [{ text: "Copy", icon: "copy" },
//                      { inline: true, children: [{ text: "Pin", checked: true }, { text: "Mute" }] },
//                      { text: "Delete", icon: "trash", destructive: true }]
//               onPicked: (index) => ... }
//
// Row fields: text, subtitle, icon (trailing), destructive, disabled, checked (a leading
// checkmark column appears when any row is checkable), children + inline: true (a section,
// separated by a thick group separator). Rows are numbered depth-first in declaration order;
// that number is the row's objectName suffix ("menuItem<i>") and what picked() reports, whatever
// the display order (`destructiveLast`, `reversed`). Text wraps to two lines, then elides.
// Width fits the widest row (180-280 pt, never more than maxWidth); taller than maxHeight it
// scrolls. highlightAt(x, y) / indexAt(x, y) (panel coordinates) drive scrub selection.
import QtQuick

Item {
    id: panel
    property var rows: []
    property string title
    property bool hideDisabled: false
    property bool destructiveLast: false
    property bool reversed: false
    property real maxWidth: 280
    property real maxHeight: 100000
    property int highlighted: -1
    property string rowPrefix: "menuItem"             // row objectNames: <rowPrefix><index>
    readonly property real contentHeight: header.height + list.height
    readonly property bool scrollable: flick.interactive
    readonly property var entries: _entries
    signal picked(int index)

    implicitWidth: Math.min(maxWidth, Math.max(180, Math.min(280, _widest)))
    implicitHeight: Math.min(contentHeight, maxHeight)
    width: implicitWidth
    height: implicitHeight
    Accessible.role: Accessible.PopupMenu

    // ---- flattening: [{ kind: "row", index, item } | { kind: "group" }]
    readonly property var _entries: {
        const out = []
        let flat = 0
        const top = []
        for (const r of rows) {
            if (r && r.inline && r.children) {
                const kids = []
                for (const c of r.children)
                    kids.push({ index: flat++, item: c })
                top.push({ section: kids })
            } else {
                top.push({ index: flat++, item: r || {} })
            }
        }
        let ordered = top
        if (destructiveLast) {
            const plain = top.filter((t) => t.section || !t.item.destructive)
            const bad = top.filter((t) => !t.section && t.item.destructive)
            ordered = plain.concat(bad)
        }
        const visibleRow = (e) => !(hideDisabled && e.item.disabled)
        for (const t of ordered) {
            if (t.section) {
                const kids = t.section.filter(visibleRow)
                if (kids.length === 0)
                    continue
                if (out.length > 0 && out[out.length - 1].kind !== "group")
                    out.push({ kind: "group" })
                for (const k of kids)
                    out.push({ kind: "row", index: k.index, item: k.item })
                out.push({ kind: "group" })
            } else if (visibleRow(t)) {
                out.push({ kind: "row", index: t.index, item: t.item })
            }
        }
        while (out.length && out[out.length - 1].kind === "group")
            out.pop()
        return reversed ? out.slice().reverse() : out
    }
    readonly property bool _checkable: {
        for (const e of _entries)
            if (e.kind === "row" && e.item.checked !== undefined)
                return true
        return false
    }
    FontMetrics { id: fm; font: KitTheme.body }
    readonly property real _widest: {
        let w = title !== "" ? fm.advanceWidth(title) * 0.8 + 32 : 0
        for (const e of _entries) {
            if (e.kind !== "row")
                continue
            let rw = fm.advanceWidth(String(e.item.text || "")) + 32
            if (e.item.icon)
                rw += 20 + 12
            if (_checkable)
                rw += 26
            w = Math.max(w, rw)
        }
        return Math.ceil(w)
    }

    function indexAt(x, y) {
        for (let i = 0; i < rep.count; ++i) {
            const it = rep.itemAt(i)
            if (!it || !it.isRow)
                continue
            const p = it.mapFromItem(panel, x, y)
            if (p.x >= 0 && p.x <= it.width && p.y >= 0 && p.y <= it.height)
                return it.disabled ? -1 : it.flatIndex
        }
        return -1
    }
    // Highlight the row under (x, y); returns true when the highlight changed.
    function highlightAt(x, y) {
        const i = (x >= 0 && x <= width && y >= 0 && y <= height) ? indexAt(x, y) : -1
        if (i === highlighted)
            return false
        highlighted = i
        return true
    }
    function rowItem(index) {
        for (let i = 0; i < rep.count; ++i) {
            const it = rep.itemAt(i)
            if (it && it.isRow && it.flatIndex === index)
                return it
        }
        return null
    }

    // ---- title header
    Item {
        id: header
        width: parent.width
        height: panel.title !== "" ? titleText.implicitHeight + 8 + 6 : 0
        visible: panel.title !== ""
        KitText {
            id: titleText
            objectName: "menuTitle"
            x: 16
            y: 8
            width: parent.width - 32
            text: panel.title
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
    }

    Flickable {
        id: flick
        y: header.height
        width: parent.width
        height: Math.max(0, panel.height - header.height)
        contentHeight: list.height
        interactive: contentHeight > height + 0.5
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column {
            id: list
            width: flick.width
            Repeater {
                id: rep
                model: panel._entries
                delegate: Item {
                    id: entry
                    required property var modelData
                    required property int index
                    readonly property bool isRow: modelData.kind === "row"
                    readonly property int flatIndex: isRow ? modelData.index : -1
                    readonly property var item: isRow ? modelData.item : ({})
                    readonly property bool disabled: !!item.disabled
                    readonly property bool previousIsRow: index > 0 && panel._entries[index - 1].kind === "row"
                    objectName: isRow ? panel.rowPrefix + flatIndex : "menuGroupSeparator"
                    width: list.width
                    height: isRow ? Math.max(44, textCol.implicitHeight + 22) : 8
                    Accessible.role: isRow ? Accessible.MenuItem : Accessible.Separator
                    Accessible.name: isRow ? String(item.text || "") : ""
                    Accessible.checkable: isRow && item.checked !== undefined
                    Accessible.checked: !!item.checked

                    // group separator: a thick band
                    Rectangle {
                        visible: !entry.isRow
                        anchors.fill: parent
                        color: KitTheme.separator
                        opacity: 0.5
                    }
                    // hairline between rows
                    Rectangle {
                        visible: entry.isRow && entry.previousIsRow
                        width: parent.width
                        height: KitTheme.hairline
                        color: KitTheme.separator
                    }
                    Rectangle {
                        visible: entry.isRow
                        anchors.fill: parent
                        color: KitTheme.pressedFill
                        opacity: panel.highlighted === entry.flatIndex || (tap.pressed && tap.containsMouse) ? 1 : 0
                    }
                    KitIcon {
                        visible: entry.isRow && !!entry.item.checked
                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: 15
                        strokeWidth: 3
                        color: KitTheme.label
                    }
                    Column {
                        id: textCol
                        visible: entry.isRow
                        x: 16 + (panel._checkable ? 26 : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - 16 - (entry.item.icon ? 20 + 12 : 0)
                        spacing: 1
                        KitText {
                            width: parent.width
                            text: String(entry.item.text || "")
                            font: KitTheme.body
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: entry.disabled ? KitTheme.tertiaryLabel
                                 : entry.item.destructive ? KitTheme.red : KitTheme.label
                        }
                        KitText {
                            visible: !!entry.item.subtitle
                            width: parent.width
                            text: String(entry.item.subtitle || "")
                            font: KitTheme.footnote
                            color: KitTheme.secondaryLabel
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }
                    KitIcon {
                        visible: entry.isRow && !!entry.item.icon
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        name: entry.item.icon ? entry.item.icon : "info"
                        size: 20
                        color: entry.disabled ? KitTheme.tertiaryLabel
                             : entry.item.destructive ? KitTheme.red : KitTheme.label
                    }
                    KitIcon {
                        visible: entry.isRow && !!entry.item.children && !entry.item.icon
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron-right"
                        size: 14
                        strokeWidth: 2.6
                        color: KitTheme.tertiaryLabel
                    }
                    MouseArea {
                        id: tap
                        anchors.fill: parent
                        enabled: entry.isRow && !entry.disabled
                        onClicked: {
                            KitHaptics.selection(panel)
                            panel.picked(entry.flatIndex)
                        }
                    }
                }
            }
        }
    }
}
