import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs
import "PhoneFormat.js" as Fmt

// A person (or an unknown number): numbers to call, favorite toggle, and the recent calls with
// them. Pushed from the Contacts, Recents and Favorites tabs.
Page {
    id: page
    objectName: "detailPage"
    property var app: null
    property string name
    property string number
    property string uid
    largeTitle: false
    title: ""

    // The contact record for the numbers (all of them), or just the one number we were given.
    readonly property var contact: {
        if (!app)
            return null
        const n = app.contacts.contactFor(number)
        if (n.uid === undefined)
            return null
        for (let i = 0; i < app.contacts.count; ++i) {
            const c = app.contacts.get(i)
            if (c.uid === n.uid)
                return c
        }
        return { uid: n.uid, name: n.name, number: n.number, numbers: [{ label: n.label, number: n.number }] }
    }
    readonly property var numbers: contact ? contact.numbers : [{ label: "phone", number: number }]
    readonly property string displayName: name !== "" ? name : number
    property int revision: 0     // bumped when favorites / log change, to refresh the rows
    readonly property var history: { revision; return app ? app.callLog.forNumber(number) : [] }

    Connections {
        target: page.app ? page.app.callLog : null
        function onCountChanged() { page.revision++ }
    }
    Connections {
        target: page.app ? page.app.favorites : null
        function onCountChanged() { page.revision++ }
    }

    InsetGroupedList {
        id: list
        objectName: "detailList"
        anchors.fill: parent

        // ---- identity
        Item {
            width: list.width
            height: 176
            Column {
                anchors.centerIn: parent
                spacing: KitTheme.spacing.m
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 96
                    height: 96
                    Avatar {
                        visible: page.name !== ""
                        anchors.fill: parent
                        name: page.name
                        size: 96
                    }
                    Rectangle {
                        visible: page.name === ""
                        anchors.fill: parent
                        radius: width / 2
                        color: KitTheme.fill
                        KitIcon {
                            anchors.centerIn: parent
                            name: "person"
                            size: 44
                            color: KitTheme.secondaryLabel
                        }
                    }
                }
                KitText {
                    objectName: "detailName"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: page.displayName
                    font: KitTheme.title1
                    width: Math.min(implicitWidth, list.width - 2 * KitTheme.margin)
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // ---- the call button
        Item {
            width: list.width
            height: 76
            KitButton {
                objectName: "detailCall"
                anchors.horizontalCenter: parent.horizontalCenter
                y: 4
                width: list.width - 2 * KitTheme.insetMargin
                height: 48
                text: "Call"
                style: "filled"
                tint: KitTheme.green
                onClicked: page.app.call(page.numbers[0].number)
            }
        }

        ListSection {
            header: page.numbers.length > 1 ? "Numbers" : "Number"
            Repeater {
                model: page.numbers
                delegate: ListRow {
                    required property var modelData
                    required property int index
                    objectName: "detailNumber" + index
                    title: modelData.number
                    subtitle: Fmt.capitalize(modelData.label)
                    onClicked: page.app.call(modelData.number)
                    KitIcon {
                        path: Glyphs.phone
                        size: 22
                        color: KitTheme.green
                    }
                }
            }
        }

        ListSection {
            visible: page.history.length > 0
            header: "Recent calls"
            Repeater {
                model: page.history.slice(0, 6)
                delegate: ListRow {
                    required property var modelData
                    required property int index
                    objectName: "detailHistory" + index
                    title: modelData.direction === "missed" ? "Missed call" : (modelData.direction === "out" ? "Outgoing call" : "Incoming call")
                    subtitle: Fmt.whenLong(modelData.time, new Date(), Qt.locale())
                    value: modelData.duration > 0 ? Fmt.spoken(modelData.duration) : ""
                    selectable: false
                }
            }
        }

        ListSection {
            ListRow {
                objectName: "favoriteToggle"
                title: page.isFavorite ? "Remove from Favorites" : "Add to Favorites"
                destructive: page.isFavorite
                onClicked: {
                    if (page.isFavorite)
                        page.app.favorites.removeNumber(page.number)
                    else
                        page.app.favorites.add(page.contact ? page.contact.uid : "", page.name, page.number,
                                               page.numbers[0].label)
                    KitHaptics.notification(KitHaptics.Success)
                }
            }
            ListRow {
                objectName: "clearHistory"
                title: "Clear call history"
                destructive: true
                visible: page.history.length > 0
                onClicked: { page.app.callLog.removeNumber(page.number); KitHaptics.notification(KitHaptics.Success) }
            }
        }
    }

    readonly property bool isFavorite: { revision; return app ? app.favorites.contains(number) : false }
}
