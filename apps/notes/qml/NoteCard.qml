import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// One note in the gallery (grid) view: a small preview card.
Item {
    id: card
    property string title
    property string preview
    property string dateText
    property bool pinned: false
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    Rectangle {
        id: face
        anchors.fill: parent
        anchors.margins: KitTheme.spacing.s
        radius: KitTheme.radius.medium + 2
        color: KitTheme.groupedRowBackground
        scale: card.pressed ? 0.97 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        clip: true

        Column {
            x: KitTheme.spacing.m
            y: KitTheme.spacing.m
            width: parent.width - 2 * KitTheme.spacing.m
            spacing: KitTheme.spacing.xs
            KitText {
                objectName: "cardTitle"
                width: parent.width
                text: card.title
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.callout.pixelSize
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
            }
            KitText {
                objectName: "cardPreview"
                width: parent.width
                height: face.height - 2 * KitTheme.spacing.m - 22 - 2 * KitTheme.spacing.xs - 22
                text: card.preview
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                clip: true
                verticalAlignment: Text.AlignTop
            }
        }
        Row {
            x: KitTheme.spacing.m
            anchors.bottom: parent.bottom
            anchors.bottomMargin: KitTheme.spacing.m
            spacing: KitTheme.spacing.xs
            KitIcon {
                visible: card.pinned
                anchors.verticalCenter: parent.verticalCenter
                size: 12
                strokeWidth: 2.2
                color: NotesTheme.tint
                path: "M12 17v5 M8 3h8l-1 7 3 4H6l3-4z"
            }
            KitText {
                text: card.dateText
                font: KitTheme.caption1
                color: KitTheme.tertiaryLabel
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: card.clicked()
        onDoubleClicked: card.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); card.longPressed(m.x, m.y) }
    }
}
