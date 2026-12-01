import QtQuick
import Tessera.Kit

// One row of the contact list (spec 4.2): 44 pt, "First <b>Last</b>" at x = 16, separator from
// x = 16. Swipe left: Delete (a full swipe asks first). Call is not a swipe action.
// Used as the rowDelegate of GroupedListView (which hands in `model` and `index`).
SwipeRow {
    id: swipe
    required property var model
    required property int index
    signal clicked()
    signal longPressed(real x, real y)
    signal action(string name)

    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
    background: KitTheme.background
    onTriggered: (name) => swipe.action(name)

    function _esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }

    Item {
        id: face
        objectName: "contactRow"
        property bool isFirst: false        // set by SwipeActions
        property bool isLast: false
        property real cornerRadius: 0
        readonly property bool pressed: area.pressed
        width: swipe.width
        height: KitTheme.rowHeight

        Rectangle {
            anchors.fill: parent
            topLeftRadius: face.isFirst ? face.cornerRadius : 0
            topRightRadius: face.isFirst ? face.cornerRadius : 0
            bottomLeftRadius: face.isLast ? face.cornerRadius : 0
            bottomRightRadius: face.isLast ? face.cornerRadius : 0
            color: KitTheme.pressedFill
            opacity: face.pressed ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: face.pressed ? 0 : KitMotion.normal } }
        }
        KitText {
            objectName: "contactName"
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 2 * KitTheme.margin - ContactsTokens.indexWidth
            elide: Text.ElideRight
            textFormat: Text.StyledText
            text: (swipe.model.lead !== "" ? swipe._esc(swipe.model.lead) + " " : "") + "<b>" + swipe._esc(swipe.model.bold) + "</b>"
        }
        Rectangle {
            visible: !face.isLast
            anchors.bottom: parent.bottom
            x: KitTheme.margin
            width: parent.width - x
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        MouseArea {
            id: area
            anchors.fill: parent
            onClicked: swipe.clicked()
            onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); swipe.longPressed(m.x, m.y) }
        }
    }
}
