import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Formatting toolbar that sits right above the keyboard (the compositor shrinks the window
// for the keyboard, so docking to the bottom of the page is enough).
Item {
    id: bar
    property var formats: ({})
    readonly property real stripHeight: 46
    signal heading()
    signal bold()
    signal italic()
    signal bullet()
    signal checklist()
    signal done()

    width: parent ? parent.width : 393
    height: stripHeight + (Qt.inputMethod.visible ? 0 : KitTheme.safeBottom)

    Rectangle {
        anchors.fill: parent
        color: KitTheme.chromeFill
    }
    Rectangle {
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    component FormatButton: Item {
        id: fb
        property bool active: false
        property string path
        property string label
        property int labelStyle: Font.Bold          // Font.Bold or -1 for italic
        property string accessibleName
        signal clicked()
        Accessible.role: Accessible.Button
        Accessible.name: accessibleName
        Accessible.checked: active
        Accessible.onPressAction: clicked()
        width: 52
        height: bar.stripHeight

        Rectangle {
            anchors.centerIn: parent
            width: 44
            height: 34
            radius: 9
            color: fb.active ? NotesTheme.tint : "transparent"
            opacity: fb.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
        }
        KitIcon {
            visible: fb.path !== ""
            anchors.centerIn: parent
            path: fb.path
            size: 22
            color: fb.active ? NotesTheme.tintLabel : KitTheme.label
        }
        KitText {
            visible: fb.label !== ""
            anchors.centerIn: parent
            text: fb.label
            elide: Text.ElideNone
            color: fb.active ? NotesTheme.tintLabel : KitTheme.label
            font.family: fb.labelStyle === -1 ? "serif" : KitTheme.fontFamily
            font.pixelSize: KitTheme.title3.pixelSize - 1
            font.weight: fb.labelStyle === -1 ? Font.Normal : Font.Bold
            font.italic: fb.labelStyle === -1
        }
        MouseArea {
            anchors.fill: parent
            onClicked: { KitHaptics.selection(); fb.clicked() }
            onDoubleClicked: { KitHaptics.selection(); fb.clicked() }
        }
    }

    Row {
        x: KitTheme.spacing.s
        height: bar.stripHeight
        spacing: 2
        FormatButton {
            objectName: "fmtHeading"
            accessibleName: qsTr("Heading")
            label: "Aa"
            active: bar.formats.heading === true
            onClicked: bar.heading()
        }
        FormatButton {
            objectName: "fmtBold"
            accessibleName: qsTr("Bold")
            label: "B"
            active: bar.formats.bold === true
            onClicked: bar.bold()
        }
        FormatButton {
            objectName: "fmtItalic"
            accessibleName: qsTr("Italic")
            label: "I"
            labelStyle: -1
            active: bar.formats.italic === true
            onClicked: bar.italic()
        }
        FormatButton {
            objectName: "fmtBullet"
            accessibleName: qsTr("Bulleted list")
            path: "M8 6h13 M8 12h13 M8 18h13 M3.5 6h.01 M3.5 12h.01 M3.5 18h.01"
            active: bar.formats.bullet === true
            onClicked: bar.bullet()
        }
        FormatButton {
            objectName: "fmtChecklist"
            accessibleName: qsTr("Checklist")
            path: "M3.5 6.5a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0 -5 0 M12 6.5h9 M3.5 17.5a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0 -5 0 M12 17.5h9"
            active: bar.formats.check === true
            onClicked: bar.checklist()
        }
    }
    Item {
        objectName: "fmtDone"
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Done")
        anchors.right: parent.right
        width: 52
        height: bar.stripHeight
        KitIcon {
            anchors.centerIn: parent
            name: "chevron-down"
            size: 22
            color: NotesTheme.barTint
        }
        MouseArea {
            anchors.fill: parent
            onClicked: bar.done()
        }
    }
}
