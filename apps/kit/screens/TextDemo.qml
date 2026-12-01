// Screenshot scene for the kit text components (apps/kit/screens/make-text-screens.sh).
// Not part of the Tessera.Kit module. `scene`: "fields", "selection", "editmenu", "loupe".
import QtQuick
import Tessera.Kit

Rectangle {
    id: root
    width: 393
    height: 807
    property string scene: "fields"
    property bool dark: false
    color: KitTheme.groupedBackground

    Component.onCompleted: {
        KitSettings.darkOverride = dark ? 1 : 0
        KitClipboard.text = "Copied text"
        sceneTimer.start()
    }
    Timer {
        id: sceneTimer
        interval: 50
        onTriggered: {
            if (root.scene === "selection" || root.scene === "editmenu") {
                notes.forceActiveFocus()
                // "garden" in the second line.
                var at = notes.text.indexOf("garden")
                notes.select(at, at + 6)
                if (root.scene === "editmenu")
                    notes.interaction.showMenu()
            } else if (root.scene === "loupe") {
                notes.forceActiveFocus()
                notes.cursorPosition = notes.text.indexOf("tomatoes")
            }
        }
    }

    Text {
        x: KitTheme.margin
        y: 56
        text: "Text"
        font: KitTheme.largeTitle
        color: KitTheme.label
    }

    KitTextField {
        objectName: "demoSearch"
        x: KitTheme.margin
        y: 116
        width: root.width - 2 * KitTheme.margin
        style: "rounded"
        contentType: "search"
        placeholder: "Search"
        leading: KitIcon { name: "search"; size: 18; strokeWidth: 2.2; color: KitTheme.secondaryLabel }
    }

    Rectangle {
        id: card
        x: KitTheme.insetMargin
        y: 172
        width: root.width - 2 * KitTheme.insetMargin
        height: 3 * KitTheme.rowHeight
        radius: KitTheme.radius.medium
        color: KitTheme.groupedRowBackground
        Column {
            x: KitTheme.margin
            width: parent.width - KitTheme.margin
            KitTextField {
                width: parent.width - KitTheme.margin
                text: "Robin Avery"
                contentType: "name"
                placeholder: "Name"
                clearButton: "always"
            }
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
            KitTextField {
                width: parent.width - KitTheme.margin
                contentType: "email"
                placeholder: "Email address"
            }
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
            KitTextField {
                width: parent.width - KitTheme.margin
                text: "hunter22"
                contentType: "password"
                placeholder: "Password"
            }
        }
    }

    Text {
        x: KitTheme.insetMargin + KitTheme.margin
        y: card.y + card.height + 24
        text: "NOTES"
        font: KitTheme.footnote
        color: KitTheme.secondaryLabel
    }
    KitTextArea {
        id: notes
        objectName: "demoNotes"
        x: KitTheme.insetMargin
        y: card.y + card.height + 46
        width: root.width - 2 * KitTheme.insetMargin
        height: 190
        style: "rounded"
        placeholder: "Write something"
        text: "Water the plants on the balcony before noon.\nThe garden needs new soil, two bags of compost and stakes for the tomatoes.\nAsk about the shared tools on Saturday."
    }
}
