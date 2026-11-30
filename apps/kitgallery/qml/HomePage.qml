import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Components"
    property Item gallery: null

    function open(name) {
        page.stack.push(Qt.resolvedUrl(page.gallery.routes[name]), { "gallery": page.gallery })
    }

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            header: "Components"
            ListRow { objectName: "open_navigation"; iconName: "chevron-right"; iconColor: KitTheme.blue; title: "Navigation"; subtitle: "Large title, back swipe, toolbar"; chevron: true; onClicked: page.open("navigation") }
            ListRow { objectName: "open_lists"; iconName: "list"; iconColor: KitTheme.green; title: "Lists"; subtitle: "Rows, swipe actions, pull to refresh"; chevron: true; onClicked: page.open("lists") }
            ListRow { objectName: "open_controls"; iconName: "settings"; iconColor: KitTheme.orange; title: "Controls"; subtitle: "Toggle, slider, stepper, search"; chevron: true; onClicked: page.open("controls") }
            ListRow { objectName: "open_presentation"; iconName: "tray"; iconColor: KitTheme.purple; title: "Presentation"; subtitle: "Sheet, alert, action sheet, menu"; chevron: true; onClicked: page.open("presentation") }
            ListRow { objectName: "open_content"; iconName: "person"; iconColor: KitTheme.pink; title: "Content"; subtitle: "Avatar, badge, empty state, icons"; chevron: true; onClicked: page.open("content") }
            ListRow { objectName: "open_tabs"; iconName: "home"; iconColor: KitTheme.teal; title: "Tab bar"; chevron: true; onClicked: page.open("tabs") }
            ListRow { objectName: "open_biglist"; iconName: "list"; iconColor: KitTheme.green; title: "Big list"; subtitle: "1000 rows, sections, virtualized"; chevron: true; onClicked: page.open("biglist") }
            ListRow { objectName: "open_motion"; iconName: "refresh"; iconColor: KitTheme.indigo; title: "Motion"; subtitle: "Spring presets"; chevron: true; onClicked: page.open("motion") }
        }
        ListSection {
            header: "Appearance"
            footer: "Apps follow the shell's light/dark setting; this switch overrides it for the gallery."
            ListRow {
                objectName: "darkRow"
                iconName: "moon"
                iconColor: KitTheme.indigo
                title: "Dark"
                showSwitch: true
                checked: KitSettings.dark
                onToggled: (on) => KitSettings.darkOverride = on ? 1 : 0
            }
        }
    }
}
