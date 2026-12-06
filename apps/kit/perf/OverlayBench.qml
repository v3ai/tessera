// Creation cost of the Kit overlays an app declares but has not presented yet (tessera-kit-bench,
// see apps/kit/perf/README.md). Every app's first screen holds two to four of them; until
// present() they should cost next to nothing. Labels are stable so before / after runs can be
// diffed.
import QtQuick
import Tessera.Kit

Item {
    width: 393
    height: 851

    readonly property var benches: [
        ["ActionSheet (3 actions)", actionSheet],
        ["ContextMenu (3 rows)", contextMenu],
        ["Alert (2 actions)", alert],
        ["Alert (2 actions, 1 field)", alertField],
        ["Sheet (closed)", sheet],
        ["Popover (closed)", popover]
    ]

    Component {
        id: actionSheet
        ActionSheet {
            width: 393; height: 851
            title: "Delete note?"
            actions: [{ text: "Delete", destructive: true }, { text: "Archive" }, { text: "Cancel", role: "cancel" }]
        }
    }
    Component {
        id: contextMenu
        ContextMenu {
            width: 393; height: 851
            items: [{ text: "Copy", icon: "copy" }, { text: "Share", icon: "share" }, { text: "Delete", icon: "trash", destructive: true }]
        }
    }
    Component {
        id: alert
        Alert {
            width: 393; height: 851
            title: "Empty trash?"; message: "This cannot be undone."
            actions: [{ text: "Cancel", role: "cancel" }, { text: "Empty", destructive: true }]
        }
    }
    Component {
        id: alertField
        Alert {
            width: 393; height: 851
            title: "New folder"
            textFields: [{ placeholder: "Name" }]
            actions: [{ text: "Cancel", role: "cancel" }, { text: "Save", role: "primary" }]
        }
    }
    Component { id: sheet; Sheet { width: 393; height: 851 } }
    Component { id: popover; Popover { width: 393; height: 851 } }
}
