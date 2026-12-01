import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// New list / edit list sheet: name, colour and icon with a live preview.
Sheet {
    id: sheet
    objectName: "listEditor"
    property string listId: ""
    readonly property bool editing: listId !== ""
    property string color: "blue"
    property string icon: "list"
    signal saved(string id)

    title: editing ? qsTr("List Info") : qsTr("New List")
    detents: ["large"]
    leading: NavButton {
        objectName: "listCancel"
        text: qsTr("Cancel")
        onClicked: sheet.dismiss()
    }
    trailing: NavButton {
        objectName: "listDone"
        text: sheet.editing ? qsTr("Done") : qsTr("Add")
        bold: true
        enabled: nameField.text.trim() !== ""
        onClicked: sheet.commit()
    }

    function open(id) {
        listId = id || ""
        if (editing) {
            const l = Reminders.list(id)
            nameField.text = l.name
            color = l.color
            icon = l.icon
        } else {
            nameField.text = ""
            color = "blue"
            icon = "list"
        }
        present("large")
    }
    function commit() {
        const name = nameField.text.trim()
        if (name === "")
            return
        let id = listId
        if (editing)
            Reminders.updateList(id, { name: name, color: color, icon: icon })
        else
            id = Reminders.addList(name, color, icon)
        KitHaptics.notification(KitHaptics.Success)
        dismiss()
        saved(id)
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.s

        Item {
            width: parent.width
            height: 100
            Rectangle {
                anchors.centerIn: parent
                width: 76
                height: 76
                radius: 38
                color: KitTheme[sheet.color]
                Behavior on color { ColorAnimation { duration: KitMotion.fast } }
                KitIcon { anchors.centerIn: parent; name: sheet.icon; size: 38; strokeWidth: 2; color: Qt.color("white") }
            }
        }
        ListSection {
            FormRow {
                LineInput {
                    id: nameField
                    objectName: "listNameField"
                    width: parent.width
                    placeholder: qsTr("List Name")
                    onAccepted: input.focus = false
                }
            }
        }
        ListSection {
            header: qsTr("Colour")
            FormRow {
                inset: KitTheme.spacing.m
                Flow {
                    width: parent.width
                    topPadding: 12
                    bottomPadding: 12
                    spacing: 12
                    Repeater {
                        model: Dates.listColors
                        delegate: Item {
                            required property string modelData
                            objectName: "color_" + modelData
                            width: 44; height: 44
                            Rectangle {
                                anchors.centerIn: parent
                                width: 34; height: 34; radius: 17
                                color: KitTheme[parent.modelData]
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 44; height: 44; radius: 22
                                color: "transparent"
                                border.width: 2.5
                                border.color: KitTheme.tertiaryLabel
                                opacity: sheet.color === parent.modelData ? 1 : 0
                                scale: sheet.color === parent.modelData ? 1 : 0.8
                                Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
                                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { sheet.color = parent.modelData; KitHaptics.selection() }
                            }
                        }
                    }
                }
            }
        }
        ListSection {
            header: qsTr("Icon")
            FormRow {
                inset: KitTheme.spacing.m
                Flow {
                    width: parent.width
                    topPadding: 12
                    bottomPadding: 12
                    spacing: 12
                    Repeater {
                        model: Dates.listIcons
                        delegate: Item {
                            required property string modelData
                            objectName: "icon_" + modelData
                            width: 44; height: 44
                            Rectangle {
                                anchors.centerIn: parent
                                width: 44; height: 44; radius: 22
                                color: sheet.icon === parent.modelData ? KitTheme[sheet.color] : KitTheme.tertiaryFill
                                Behavior on color { ColorAnimation { duration: KitMotion.fast } }
                                KitIcon {
                                    anchors.centerIn: parent
                                    name: parent.parent.modelData
                                    size: 22
                                    color: sheet.icon === parent.parent.modelData ? Qt.color("white") : KitTheme.secondaryLabel
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { sheet.icon = parent.modelData; KitHaptics.selection() }
                            }
                        }
                    }
                }
            }
        }
    }
}
