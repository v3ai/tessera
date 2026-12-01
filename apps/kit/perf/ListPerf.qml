// Kit performance scene (apps/tools/app-perf.sh kit): a 2000-row sectioned GroupedListView of
// typical rows (title + value + chevron, every 5th with an icon tile, every 7th with a subtitle,
// every 11th with a switch), a detail page to push / pop, a sheet and a second tab.
// Loaded into the kitgallery binary through TESSERA_APP_SHOT_QML; not part of the Kit module.
import QtQuick
import Tessera.Kit

AppWindow {
    id: win
    width: 393
    height: 807
    visible: true

    property int rows: 2000

    ListModel { id: people }
    Component.onCompleted: {
        const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        const per = Math.ceil(rows / letters.length)
        for (let i = 0; i < rows; ++i) {
            const l = letters[Math.min(letters.length - 1, Math.floor(i / per))]
            people.append({ "initial": l, "name": l + "ontact " + (i % per + 1), "detail": "Entry " + i,
                            "icon": i % 5 === 0, "sub": i % 7 === 0, "sw": i % 11 === 0 })
        }
    }

    TabView {
        id: tabs
        objectName: "perfTabs"
        anchors.fill: parent
        Tab {
            title: "List"
            icon: "list"
            NavigationStack {
                id: nav
                objectName: "perfStack"
                initialItem: Page {
                    id: listPage
                    objectName: "perfListPage"
                    title: "Contacts"
                    trailing: NavButton { iconName: "plus"; accessibleName: "Add" }
                    function openDetail() { nav.push(detailPage, { title: "Detail" }) }
                    function openSheet() { sheet.present() }
                    GroupedListView {
                        id: list
                        objectName: "perfList"
                        anchors.fill: parent
                        model: people
                        sectionProperty: "initial"
                        rowDelegate: Component {
                            ListRow {
                                required property var model
                                required property int index
                                title: model.name
                                value: model.sw ? "" : model.detail
                                subtitle: model.sub ? "Mobile 555 0100" : ""
                                iconName: model.icon ? "person" : ""
                                iconColor: KitTheme.green
                                showSwitch: model.sw
                                chevron: !model.sw
                                onClicked: nav.push(detailPage, { title: model.name })
                            }
                        }
                    }
                    Sheet {
                        id: sheet
                        objectName: "perfSheet"
                        title: "New Contact"
                        InsetGroupedList {
                            anchors.fill: parent
                            ListSection {
                                ListRow { title: "First name"; value: "Ada" }
                                ListRow { title: "Last name"; value: "Lovelace" }
                                ListRow { title: "Company"; value: "Engines" }
                            }
                            ListSection {
                                header: "Phone"
                                ListRow { title: "mobile"; value: "555 0100" }
                                ListRow { title: "Favourite"; showSwitch: true }
                            }
                        }
                    }
                }
            }
        }
        Tab {
            title: "Settings"
            icon: "settings"
            NavigationStack {
                initialItem: Page {
                    title: "Settings"
                    InsetGroupedList {
                        anchors.fill: parent
                        Repeater {
                            model: 8
                            ListSection {
                                required property int index
                                header: "Group " + (index + 1)
                                ListRow { title: "Wi-Fi"; value: "Home"; chevron: true; iconName: "wifi"; iconColor: KitTheme.blue }
                                ListRow { title: "Airplane mode"; showSwitch: true; iconName: "globe"; iconColor: KitTheme.orange }
                                ListRow { title: "Storage"; subtitle: "12 GB of 64 GB used"; chevron: true }
                                ListRow { title: "About"; chevron: true }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: detailPage
        Page {
            objectName: "perfDetail"
            InsetGroupedList {
                anchors.fill: parent
                ListSection {
                    header: "Contact"
                    ListRow { title: "mobile"; value: "555 0100"; chevron: true }
                    ListRow { title: "home"; value: "555 0199"; chevron: true }
                    ListRow { title: "email"; value: "someone@example.org"; chevron: true }
                }
                ListSection {
                    ListRow { title: "Share Contact"; chevron: true }
                    ListRow { title: "Add to Favourites"; chevron: true }
                    ListRow { title: "Block"; destructive: true }
                }
            }
        }
    }
}
