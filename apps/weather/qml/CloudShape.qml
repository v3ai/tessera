// CloudShape - a flat cloud made of one rounded body and two puffs. Width sets the size.
import QtQuick

Item {
    id: root
    property color color: "white"
    property color bottomColor: color      // set to get a vertical gradient
    implicitWidth: 100
    width: implicitWidth
    height: width * 0.6

    component Puff: Rectangle {
        radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: root.color }
            GradientStop { position: 1; color: root.bottomColor }
        }
    }

    Rectangle {
        y: root.height * 0.38
        width: root.width
        height: root.height * 0.62
        radius: height / 2
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.tint(root.color, Qt.rgba(root.bottomColor.r, root.bottomColor.g, root.bottomColor.b, 0.35)) }
            GradientStop { position: 1; color: root.bottomColor }
        }
    }
    Puff {
        x: root.width * 0.34 - width / 2
        y: root.height * 0.42 - height / 2
        width: root.height * 0.62
        height: width
    }
    Puff {
        x: root.width * 0.62 - width / 2
        y: root.height * 0.40 - height / 2
        width: root.height * 0.86
        height: width
    }
}
