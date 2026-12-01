// Creation cost of the Kit building blocks a list pays per row (tessera-kit-bench, see
// apps/kit/perf/README.md). Labels are stable so before / after runs can be diffed.
import QtQuick
import Tessera.Kit

Item {
    width: 393
    height: 807

    readonly property var benches: [
        ["Text (Qt)", text],
        ["KitText body", kitText],
        ["KitText footnote", kitFootnote],
        ["KitIcon chevron", icon],
        ["ContinuousRect square", flatRect],
        ["ContinuousRect rounded", roundRect],
        ["Toggle", toggle],
        ["ListRow title+value+chevron", plainRow],
        ["ListRow + icon tile", iconRow],
        ["ListRow + subtitle", subtitleRow],
        ["ListRow switch", switchRow],
        ["ListRow checkmark", checkRow],
        ["SwipeActions + ListRow (2 actions)", swipeRow],
        ["GroupedListView with 3 rows", listOf3]
    ]

    Component { id: text; Text { text: "Contact" } }
    Component { id: kitText; KitText { text: "Contact" } }
    Component { id: kitFootnote; KitText { text: "Mobile"; textStyle: "footnote" } }
    Component { id: icon; KitIcon { name: "chevron-right"; size: 16 } }
    Component { id: flatRect; ContinuousRect { width: 361; height: 44; color: KitTheme.bg("secondaryGrouped") } }
    Component { id: roundRect; ContinuousRect { width: 361; height: 44; radius: KitTheme.radius.groupedCard; bottomLeftRadius: 0; bottomRightRadius: 0 } }
    Component { id: toggle; Toggle {} }
    Component { id: plainRow; ListRow { width: 361; title: "Contact 12"; value: "Entry 12"; chevron: true } }
    Component { id: iconRow; ListRow { width: 361; title: "Wi-Fi"; value: "Home"; chevron: true; iconName: "wifi" } }
    Component { id: subtitleRow; ListRow { width: 361; title: "Storage"; subtitle: "12 GB of 64 GB used"; chevron: true } }
    Component { id: switchRow; ListRow { width: 361; title: "Airplane mode"; showSwitch: true } }
    Component {
        id: swipeRow
        SwipeActions {
            width: 361
            actions: [{ name: "delete", text: "Delete", style: "destructive" }, { name: "flag", text: "Flag", color: KitTheme.orange }]
            ListRow { title: "Meeting notes"; value: "Mon"; chevron: true }
        }
    }
    Component { id: checkRow; ListRow { width: 361; title: "Daily"; checkmark: true } }

    // A whole GroupedListView with three rows (first, middle, last cell).
    ListModel {
        id: threeRows
        ListElement { name: "Contact 1"; initial: "A" }
        ListElement { name: "Contact 2"; initial: "A" }
        ListElement { name: "Contact 3"; initial: "A" }
    }
    Component {
        id: listOf3
        GroupedListView {
            width: 393
            height: 200
            model: threeRows
            sectionProperty: "initial"
            rowDelegate: Component {
                ListRow { required property var model; required property int index; title: model.name; value: "Entry"; chevron: true }
            }
        }
    }
}
