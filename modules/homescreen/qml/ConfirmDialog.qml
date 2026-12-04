// ConfirmDialog - small centered alert on a dimmed home screen (remove app / folder).
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool open: false
    property string title: ""
    property string message: ""
    property string confirmText: qsTr("Remove")
    property string cancelText: qsTr("Cancel")
    // A second destructive choice above the confirm button (e.g. "Delete App"); "" = none.
    property string extraText: ""
    readonly property real shown: prog.value

    signal confirmed()
    signal extraConfirmed()
    signal canceled()
    function _choose(id: var): void {
        open = false
        if (id === "confirm") confirmed()
        else if (id === "extra") extraConfirmed()
        else canceled()
    }

    visible: prog.value > 0.002 || open
    enabled: open

    onOpenChanged: {
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
    }
    SpringValue { id: prog; preset: Motion.snappy }

    Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.32); opacity: root.shown }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point) => {
            const p = point.position
            if (p.x < card.x || p.x > card.x + card.width || p.y < card.y || p.y > card.y + card.height) {
                root.open = false
                root.canceled()
            }
        }
    }

    Item {
        id: card
        objectName: "confirmCard"
        anchors.centerIn: parent
        width: 280
        height: col.implicitHeight + 2 * Theme.spacing.xl
        opacity: Math.min(1, root.shown * 1.8)
        scale: 1.12 - 0.12 * root.shown

        Material { anchors.fill: parent; kind: "thick"; source: Backdrops.wallpaper; radius: Theme.radius.xlarge }
        Rectangle {   // the Material only blurs the wallpaper: veil the (already blurred) home screen below
            anchors.fill: parent
            radius: Theme.radius.xlarge
            color: Theme.dark ? Qt.rgba(0.12, 0.12, 0.13, 0.6) : Qt.rgba(0.97, 0.97, 0.98, 0.6)
        }
        Column {
            id: col
            x: Theme.spacing.l
            y: Theme.spacing.xl
            width: parent.width - 2 * Theme.spacing.l
            spacing: Theme.spacing.xs
            ShellText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.title
                font: Theme.headline
                maximumLineCount: 2
            }
            ShellText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.message
                font: Theme.footnote
                color: Theme.secondaryLabel
                maximumLineCount: 3
            }
            Item { width: 1; height: Theme.spacing.m }
            Repeater {
                model: (root.extraText !== "" ? [{ id: "extra", label: root.extraText, color: Theme.red }] : []).concat([
                    { id: "confirm", label: root.confirmText, color: Theme.red },
                    { id: "cancel", label: root.cancelText, color: Theme.accent }
                ])
                Item {
                    id: btn
                    required property var modelData
                    objectName: "confirm_" + modelData.id
                    width: col.width
                    height: 44
                    Accessible.role: Accessible.Button
                    Accessible.name: btn.modelData.label
                    Accessible.onPressAction: root._choose(btn.modelData.id)
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radius.medium
                        color: Theme.fill
                        opacity: tap.pressed ? 1 : 0.55
                        Behavior on opacity { NumberAnimation { duration: Motion.instant } }
                    }
                    ShellText {
                        anchors.centerIn: parent
                        text: btn.modelData.label
                        font: btn.modelData.id === "cancel" ? Theme.headline : Theme.body
                        color: btn.modelData.color
                    }
                    TapHandler {
                        id: tap
                        onTapped: root._choose(btn.modelData.id)
                    }
                }
            }
        }
    }
}
