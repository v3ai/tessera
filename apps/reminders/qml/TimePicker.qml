import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// Hour / minute picker: big readout with two steppers (minutes in steps of 5).
Item {
    id: root
    property int hour: 9
    property int minute: 0
    signal modified()

    implicitWidth: 340
    implicitHeight: 76

    Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: KitTheme.spacing.s
        KitText {
            objectName: "timeReadout"
            anchors.verticalCenter: parent.verticalCenter
            text: Dates.clock(root.hour, root.minute, false)
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 34
            font.weight: Font.DemiBold
            elide: Text.ElideNone
        }
    }
    Column {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        Row {
            spacing: KitTheme.spacing.s
            anchors.right: parent.right
            KitText {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Hour")
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
            Stepper {
                id: hourStepper
                objectName: "hourStepper"
                from: 0; to: 23
                onValueModified: { root.hour = value; root.modified() }
                Binding { target: hourStepper; property: "value"; value: root.hour }
            }
        }
        Row {
            spacing: KitTheme.spacing.s
            anchors.right: parent.right
            KitText {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Min")
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
            Stepper {
                id: minuteStepper
                objectName: "minuteStepper"
                from: 0; to: 59; step: 5
                onValueModified: { root.minute = value; root.modified() }
                Binding { target: minuteStepper; property: "value"; value: root.minute }
            }
        }
    }
}
