import QtQuick
import Tessera.Kit

// A row whose value is a choice from a short list: title, the current choice in the secondary
// colour, a small up/down chevron pair. Tapping it opens a context menu anchored to the value
// listing every choice, the current one checked; picking one emits `picked(value)` with a
// selection haptic. The menu is declared here and lifts itself into the window overlay.
//   MenuRow { title: "Show Previews"; choices: [{ value: "always", text: "Always" }, ...]; current: "always"
//             onPicked: (v) => ... }
ListRow {
    id: row
    property var choices: []              // [{ value, text }]
    property string current
    signal picked(string value)

    readonly property string currentText: {
        for (let i = 0; i < choices.length; ++i)
            if (choices[i].value === current)
                return choices[i].text
        return ""
    }

    Accessible.role: Accessible.ComboBox
    Accessible.name: title
    Accessible.description: currentText

    onClicked: {
        const rows = choices.map(c => c.value === current ? { text: c.text, icon: "check" } : { text: c.text })
        menu.popupFrom(valueBox, valueBox.width / 2, valueBox.height, rows)
    }

    Row {
        id: valueBox
        objectName: "menuValue"
        spacing: KitTheme.spacing.xs
        KitText {
            objectName: "menuValueText"
            anchors.verticalCenter: parent.verticalCenter
            text: row.currentText
            color: KitTheme.secondaryLabel
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: -4
            KitIcon { name: "chevron-up"; size: 11; strokeWidth: 2.6; color: KitTheme.tertiaryLabel }
            KitIcon { name: "chevron-down"; size: 11; strokeWidth: 2.6; color: KitTheme.tertiaryLabel }
        }
    }

    ContextMenu {
        id: menu
        objectName: "choiceMenu"
        parent: row                       // not into the trailing slot (its width follows its children)
        anchors.fill: parent
        onTriggered: (i) => {
            KitHaptics.selection()
            row.picked(row.choices[i].value)
        }
    }
}
