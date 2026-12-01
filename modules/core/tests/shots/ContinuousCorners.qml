// Screenshot scene (not a test): circular vs continuous corners at the same radius.
//   tessera-shot --component modules/core/tests/shots/ContinuousCorners.qml --backdrop none \
//       --size 393x460 --out modules/core/screens/continuous-corners.png
import QtQuick
import Tessera.Core

Rectangle {
    id: root
    color: Theme.groupedBackground

    Column {
        anchors.centerIn: parent
        spacing: 16

        Row {
            spacing: 24
            anchors.horizontalCenter: parent.horizontalCenter
            Column {
                spacing: 8
                Rectangle { width: 160; height: 160; radius: 40; color: Theme.blue }
                ShellText { text: "Circular, r 40"; textStyle: "footnote"; color: Theme.secondaryLabel }
            }
            Column {
                spacing: 8
                ContinuousRect { width: 160; height: 160; radius: 40; color: Theme.blue }
                ShellText { text: "Continuous, r 40"; textStyle: "footnote"; color: Theme.secondaryLabel }
            }
        }

        // Overlay of the top-left corner, zoomed 3x: circle in red, continuous in blue.
        Item {
            width: 300
            height: 170
            anchors.horizontalCenter: parent.horizontalCenter
            clip: true
            // drawn at 3x size (r 120) rather than scaled, so both outlines stay sharp
            Rectangle {
                x: 6; y: 6; width: 480; height: 480; radius: 120
                color: "transparent"; border.width: 2; border.color: Theme.red
            }
            ContinuousRect {
                x: 6; y: 6; width: 480; height: 480; radius: 120
                border.width: 2; border.color: Theme.blue
            }
        }
        ShellText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Top-left corner, 3x: circular (red), continuous (blue)"
            textStyle: "footnote"
            color: Theme.secondaryLabel
        }
    }
}
