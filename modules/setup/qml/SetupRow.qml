// SetupRow — one row of a grouped list: title, optional detail, optional accessories.
// Put rows in a SetupGroup; `last` hides the separator.
import QtQuick
import Tessera.Core

Item {
    id: root
    property string text
    property string detail
    property bool checked: false
    property bool last: false
    property bool showLock: false
    property real strength: -1       // 0..1 draws signal bars, <0 none
    property bool interactive: true
    default property alias accessory: accessoryHolder.data
    signal clicked()

    width: parent ? parent.width : 0
    height: 52
    Accessible.role: root.interactive ? Accessible.Button : Accessible.Grouping
    Accessible.name: root.detail.length > 0 ? root.text + ", " + root.detail : root.text
    Accessible.checked: root.checked
    Accessible.onPressAction: if (root.interactive) root.clicked()

    Rectangle {
        anchors.fill: parent
        color: Theme.fill
        opacity: tap.pressed && root.interactive ? 1 : 0
    }
    ShellText {
        id: title
        x: Theme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - right.width - Theme.margin - Theme.spacing.m
        text: root.text
        font: Theme.body
    }
    Row {
        id: right
        anchors.right: parent.right
        anchors.rightMargin: Theme.margin
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacing.m
        ShellText {
            visible: root.detail.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: root.detail
            font: Theme.body
            color: Theme.secondaryLabel
        }
        Item {
            id: accessoryHolder
            width: childrenRect.width
            height: 28
            anchors.verticalCenter: parent.verticalCenter
        }
        Item {
            visible: root.showLock
            width: 11
            height: 15
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                x: 1.5
                width: 8
                height: 9
                radius: 4
                color: "transparent"
                border.width: 1.6
                border.color: Theme.secondaryLabel
            }
            Rectangle {
                y: 6
                width: 11
                height: 9
                radius: 2
                color: Theme.secondaryLabel
            }
        }
        Row {
            visible: root.strength >= 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            height: 14
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 3
                    height: 5 + index * 3
                    anchors.bottom: parent.bottom
                    radius: 1
                    color: index < Math.ceil(root.strength * 4 - 0.01) ? Theme.label : Theme.quaternaryLabel
                }
            }
        }
        Checkmark {
            visible: root.checked
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.accent
        }
    }
    Rectangle {
        visible: !root.last
        x: Theme.margin
        anchors.bottom: parent.bottom
        width: parent.width - Theme.margin
        height: 0.5
        color: Theme.separator
    }
    TapHandler {
        id: tap
        enabled: root.interactive
        onTapped: root.clicked()
    }
}
