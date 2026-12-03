// ChargingLine - "Charging, 82%" with a bolt, shown on the lock screen in place
// of the date for a few seconds after the charger is connected. "Charged" once full.
import QtQuick
import Tessera.Core

Row {
    id: root

    // 0..1 (Battery.level)
    property real level: 0
    property color color: Theme.onWallpaperSecondary
    readonly property int percent: Math.round(Math.max(0, Math.min(1, level)) * 100)
    readonly property string text: percent >= 100 ? qsTr("Charged") : qsTr("Charging, %1%").arg(percent)

    spacing: Theme.spacing.xs
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    Image {
        anchors.verticalCenter: parent.verticalCenter
        width: 14
        height: 14
        sourceSize: Qt.size(28, 28)
        smooth: true
        source: "qrc:/qt/qml/Tessera/LockScreen/assets/bolt.svg"
    }
    ShellText {
        objectName: "lockChargingText"
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        font: Theme.lockDate
        color: root.color
    }
}
