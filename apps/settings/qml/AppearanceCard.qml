import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// A small preview of the light or dark appearance with a selection mark below it.
// The preview is illustration: it shows both looks whatever the current appearance is, so its
// colours are fixed art rather than theme tokens.
Item {
    id: card
    property bool previewDark: false
    property string label
    property bool selected: false
    property bool split: false           // automatic: left half light, right half dark
    signal clicked()

    implicitWidth: 100
    implicitHeight: 150

    component Mock: Rectangle {
        id: mock
        property bool dk: false
        radius: 11
        border.width: 1
        border.color: dk ? "#3A3A3C" : "#D8D8DE"
        color: dk ? "#1C1C1E" : "#F2F2F7"
        Rectangle { x: 10; y: 14; width: parent.width * 0.5; height: 7; radius: 3.5; color: mock.dk ? "#F5F5F7" : "#1D1D1F"; opacity: 0.9 }
        Rectangle { x: 10; y: 30; width: parent.width - 20; height: 26; radius: 6; color: mock.dk ? "#2C2C2E" : "#FFFFFF" }
        Rectangle { x: 10; y: 62; width: parent.width - 20; height: 26; radius: 6; color: mock.dk ? "#2C2C2E" : "#FFFFFF" }
        Rectangle { x: 18; y: 40; width: 8; height: 8; radius: 4; color: "#2F7BF6" }
        Rectangle { x: 18; y: 72; width: 8; height: 8; radius: 4; color: "#30C25A" }
    }

    Rectangle {
        id: frame
        objectName: "previewFrame"
        width: 84
        height: 112
        anchors.horizontalCenter: parent.horizontalCenter
        radius: 14
        color: "transparent"
        border.width: 2.5
        border.color: card.selected ? KitTheme.accent : "transparent"
        // The chosen card settles in with a small spring; the others rest slightly smaller.
        scale: card.selected ? 1.0 : 0.93
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }

        Item {
            anchors.fill: parent
            anchors.margins: 3
            Item {
                width: card.split ? parent.width / 2 : parent.width
                height: parent.height
                clip: true
                Mock { width: parent.parent.width; height: parent.height; dk: card.split ? false : card.previewDark }
            }
            Item {
                visible: card.split
                x: parent.width / 2
                width: parent.width / 2
                height: parent.height
                clip: true
                Mock { x: -parent.width; width: parent.parent.width; height: parent.height; dk: true }
            }
        }
    }

    KitText {
        id: lbl
        anchors.top: frame.bottom
        anchors.topMargin: KitTheme.spacing.s
        anchors.horizontalCenter: parent.horizontalCenter
        text: card.label
        font: KitTheme.footnote
        color: card.selected ? KitTheme.label : KitTheme.secondaryLabel
    }
    Rectangle {
        anchors.top: lbl.bottom
        anchors.topMargin: KitTheme.spacing.s
        anchors.horizontalCenter: parent.horizontalCenter
        width: 22
        height: 22
        radius: 11
        color: "transparent"
        border.width: card.selected ? 0 : 1.5
        border.color: KitTheme.tertiaryLabel
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: KitTheme.accent
            scale: card.selected ? 1 : 0
            Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy; epsilon: 0.0005 } }
        }
        KitIcon {
            scale: card.selected ? 1 : 0
            Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy; epsilon: 0.0005 } }
            anchors.centerIn: parent
            path: Glyphs.path("check")
            size: 14
            strokeWidth: 3
            color: "#FFFFFF"
        }
    }
    MouseArea {
        anchors.fill: parent
        onClicked: { KitHaptics.selection(); card.clicked() }
    }
}
