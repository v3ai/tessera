// PopUpButton - shows the current option with an up/down chevron pair; its menu marks the
// current option with a checkmark and choosing one updates the label (the width springs).
//   PopUpButton { options: ["Daily", "Weekly", "Monthly"]; currentIndex: 1
//                 onActivated: (index) => repeat = index }
// options: strings or { text, icon, subtitle, disabled }. Same styles and sizes as KitButton
// (default plain / medium). The menu is `popUpMenu` (objectName "popUpMenu").
import QtQuick

KitButton {
    id: root
    property var options: []
    property int currentIndex: 0
    readonly property alias popUpMenu: popMenu
    signal activated(int index)

    style: "plain"
    size: "medium"
    trailingIndicator: "updown"
    menu: popMenu
    text: {
        const o = options[currentIndex]
        return o === undefined ? "" : (typeof o === "string" ? o : String(o.text || ""))
    }
    Accessible.role: Accessible.ComboBox

    Menu {
        id: popMenu
        objectName: "popUpMenu"
        items: root.options.map((o, i) => {
            const base = typeof o === "string" ? { text: o } : o
            return Object.assign({}, base, { checked: i === root.currentIndex })
        })
        onTriggered: (item, index) => {
            if (index === root.currentIndex)
                return
            root.currentIndex = index
            root.activated(index)
        }
    }
}
