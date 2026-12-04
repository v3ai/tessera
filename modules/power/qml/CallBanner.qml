// CallBanner - compact ringing-call banner for an unlocked phone: the app below
// stays usable. Accept / Decline buttons; swipe up to dismiss (the call keeps
// ringing); tap the body for the full-screen call view. Takes touches only
// inside its own bounds.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "callBanner"

    property string name
    property string number
    property bool ringing: false
    readonly property string caller: name.length > 0 ? name : (number.length > 0 ? number : qsTr("Unknown caller"))

    signal accepted()
    signal declined()
    signal dismissed()
    signal expand()

    readonly property real presence: present.value
    readonly property real bannerHeight: 92
    readonly property real buttonSize: 44
    property real _startY: 0

    visible: ringing || presence > 0.001
    // Zero-size host: only the card takes touches.
    width: parent ? parent.width : 393
    height: 0

    SpringValue { id: present; preset: Motion.bouncy }
    // Vertical offset of the card: 0 resting, negative while swiped up.
    SpringValue { id: offset; preset: Motion.snappy }

    onRingingChanged: {
        offset.snapTo(0)
        if (ShellState.reduceMotion)
            present.snapTo(ringing ? 1 : 0)
        else
            present.animateTo(ringing ? 1 : 0)
    }
    Component.onCompleted: present.snapTo(ringing ? 1 : 0)

    Rectangle {
        id: card
        objectName: "callBannerCard"
        x: Theme.spacing.s
        width: root.width - 2 * Theme.spacing.s
        height: root.bannerHeight
        radius: Theme.radius.banner
        color: Theme.secondaryBackground
        y: Theme.spacing.s - (1 - Motion.clamp(root.presence, 0, 1.2)) * (height + Theme.spacing.s) + offset.value
        opacity: Motion.clamp(root.presence * 1.5, 0, 1)

        Column {
            anchors {
                left: parent.left
                right: buttons.left
                verticalCenter: parent.verticalCenter
                leftMargin: Theme.spacing.l
                rightMargin: Theme.spacing.m
            }
            spacing: Theme.spacing.xxs
            ShellText {
                objectName: "bannerCaption"
                text: qsTr("incoming call")
                font: Theme.caption1
                color: Theme.secondaryLabel
            }
            ShellText {
                objectName: "bannerCaller"
                width: parent.width
                text: root.caller
                font: Theme.headline
                color: Theme.label
                elide: Text.ElideRight
            }
        }

        Row {
            id: buttons
            anchors {
                right: parent.right
                rightMargin: Theme.spacing.l
                verticalCenter: parent.verticalCenter
            }
            spacing: Theme.spacing.m
            Repeater {
                model: [
                    { name: "declineCall", accept: false, icon: "call-stop-symbolic" },
                    { name: "acceptCall", accept: true, icon: "call-start-symbolic" }
                ]
                delegate: Rectangle {
                    id: btn
                    required property var modelData
                    objectName: modelData.name
                    width: root.buttonSize
                    height: width
                    radius: width / 2
                    color: modelData.accept ? Theme.green : Theme.red
                    scale: area.pressed ? 0.92 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Icon {
                        anchors.centerIn: parent
                        name: btn.modelData.icon
                        size: Theme.iconSize.small
                        color: Theme.onWallpaper
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        anchors.margins: -4
                        onClicked: {
                            Haptics.impact(Haptics.Medium)
                            if (btn.modelData.accept)
                                root.accepted()
                            else
                                root.declined()
                        }
                    }
                }
            }
        }

        // Body: tap expands, a vertical drag swipes the banner away.
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: root.expand()
        }
        DragHandler {
            target: null
            xAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    offset.stop()
                    root._startY = offset.value
                    return
                }
                const vy = centroid.velocity.y
                if (offset.value < -root.bannerHeight * 0.3 || Motion.project(offset.value, vy, 0.998) < -root.bannerHeight) {
                    offset.animateTo(-(root.bannerHeight + 2 * Theme.spacing.l), vy)
                    root.dismissed()
                } else {
                    offset.animateTo(0, vy)
                }
            }
            onCentroidChanged: {
                if (!active)
                    return
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y
                const v = root._startY + dy
                // Free upwards, rubber band downwards.
                offset.snapTo(v < 0 ? v : Motion.rubberBand(v, root.bannerHeight, 0.55))
            }
        }
    }
}
