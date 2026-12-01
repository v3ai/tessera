// Screenshot scene (not a test): every mock app's icon in one appearance (mock mode draws the
// first-party artwork from apps/*/assets; Calendar shows Clock's date).
//   tessera-shot --component modules/core/tests/shots/AppIcons.qml --backdrop none --size 393x560 \
//       --props '{"look":"default"}' --out modules/core/screens/app-icons-default.png
//   ... --dark --props '{"look":"dark"}' --out modules/core/screens/app-icons-dark.png
//   ... --dark --props '{"look":"tinted","hue":210}' --out modules/core/screens/app-icons-tinted.png
import QtQuick
import Tessera.Core

Rectangle {
    id: root
    property string look: "default"
    property int hue: 210
    color: Theme.groupedBackground

    Grid {
        anchors.centerIn: parent
        columns: 4
        columnSpacing: 22
        rowSpacing: 14

        Repeater {
            model: AppModel
            delegate: Column {
                required property string appId
                required property string name
                spacing: 4
                width: Theme.iconSize.app + 10
                AppIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    appId: parent.appId
                    appearance: root.look
                    tint: Qt.hsva(root.hue / 360, 150 / 255, 1, 1)
                }
                ShellText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: parent.name
                    font: Theme.fixed.iconLabel
                    color: Theme.label
                }
            }
        }
    }
}
