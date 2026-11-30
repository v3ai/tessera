import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "generalPage"
    title: "General"

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            SRow {
                objectName: "row-about"
                glyph: "info"; tint: KitTheme.gray
                title: "About"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("AboutPage.qml"))
            }
            SRow {
                objectName: "row-update"
                glyph: "update"; tint: KitTheme.gray
                title: "Software Update"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("UpdatePage.qml"))
            }
        }
        ListSection {
            SRow {
                objectName: "row-datetime"
                glyph: "clock"; tint: KitTheme.blue
                title: "Date & Time"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("DateTimePage.qml"))
            }
            SRow {
                objectName: "row-language"
                glyph: "globe"; tint: KitTheme.indigo
                title: "Language & Region"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("LanguagePage.qml"))
            }
        }
    }
}
