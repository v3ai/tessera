// Icon — a monochrome (freedesktop "-symbolic") icon tinted with `color`.
//   Icon { name: "network-wireless-signal-good-symbolic"; color: Theme.label; size: 17 }
// Icons resolve from the installed icon themes (Adwaita/breeze/hicolor) via
// image://tessera/icon. `name` may also be an absolute filesystem path to a
// monochrome SVG (all explicit colours in it are replaced by `color`).
import QtQuick

Item {
    id: root
    property string name
    property color color: Theme.label
    property real size: Theme.iconSize.small

    implicitWidth: size
    implicitHeight: size

    readonly property string _hex: String(color).substring(1)

    Image {
        anchors.fill: parent
        source: root.name.length > 0 ? "image://tessera/icon/" + root.name + "?color=" + root._hex : ""
        sourceSize: Qt.size(Math.ceil(root.width * Screen.devicePixelRatio), Math.ceil(root.height * Screen.devicePixelRatio))
        fillMode: Image.PreserveAspectFit
        smooth: true
    }
}
