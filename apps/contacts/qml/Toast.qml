import QtQuick
import Tessera.Kit

// Short confirmation pill near the bottom ("Copied"). Springs in, fades out after a moment.
//   Toast { id: toast; anchors.fill: parent }   toast.show("Copied")
Item {
    id: root
    property string text
    readonly property bool shown: _target > 0
    property real _target: 0

    function show(t) {
        text = t
        _target = 1
        hideTimer.restart()
    }

    Timer {
        id: hideTimer
        interval: ContactsTokens.toastDuration
        onTriggered: root._target = 0
    }
    QtObject {
        id: spring
        property real value: root._target
        Behavior on value { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
    }

    Rectangle {
        objectName: "toast"
        visible: spring.value > 0.01
        opacity: spring.value
        scale: 0.9 + 0.1 * spring.value
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - KitTheme.safeBottom - height - KitTheme.spacing.xl + (1 - spring.value) * KitTheme.spacing.l
        width: label.implicitWidth + 2 * KitTheme.spacing.l
        height: ContactsTokens.toastHeight
        radius: height / 2
        color: KitTheme.chromeFill
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        KitText {
            id: label
            objectName: "toastText"
            anchors.centerIn: parent
            text: root.text
            font: KitTheme.subheadline
        }
    }
}
