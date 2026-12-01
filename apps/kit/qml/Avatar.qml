// Avatar - round picture or initials on a colour derived from the name.
//   Avatar { name: "Ada Lovelace"; size: 44 }
import QtQuick

Item {
    id: root
    property string name
    property url source
    property real size: 40
    implicitWidth: size
    implicitHeight: size

    readonly property string initials: {
        const parts = name.trim().split(/\s+/).filter(p => p.length > 0)
        if (parts.length === 0)
            return ""
        if (parts.length === 1)
            return parts[0].charAt(0).toUpperCase()
        return (parts[0].charAt(0) + parts[parts.length - 1].charAt(0)).toUpperCase()
    }
    readonly property var _palette: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.purple, KitTheme.pink, KitTheme.teal, KitTheme.indigo]
    readonly property color tint: {
        let h = 0
        for (let i = 0; i < name.length; ++i)
            h = (h * 31 + name.charCodeAt(i)) >>> 0
        return _palette[h % _palette.length]
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.tint
        visible: img.status !== Image.Ready
        KitText {
            anchors.centerIn: parent
            text: root.initials
            color: KitTheme.accentForeground
            font.family: KitTheme.fontFamily
            font.pixelSize: root.size * 0.4
            font.weight: KitTheme.weight(Font.DemiBold)
        }
    }
    Image {
        id: img
        anchors.fill: parent
        source: root.source
        fillMode: Image.PreserveAspectCrop
        visible: status === Image.Ready
        asynchronous: true
        sourceSize: Qt.size(root.size * 3, root.size * 3)
    }
}
