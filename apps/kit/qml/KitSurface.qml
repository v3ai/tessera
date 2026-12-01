// KitSurface - the floating shape bar buttons, the tab capsule and toolbar items sit on.
//   KitSurface { width: 44; height: 44 }                 circle (radius = height / 2)
//   KitSurface { width: 120; height: 44; prominent: true } tinted capsule (content in white)
// Fill without blur is a translucent plate with a thin rim and a soft shadow; `pressed` scales
// it to 0.94 and brightens it (spring). Never put a surface on a surface.
import QtQuick

Item {
    id: root
    property bool pressed: false
    property bool prominent: false
    property color tint: KitTheme.accent
    property real radius: height / 2
    property color fill: KitTheme.surfaceFill   // plate colour when not prominent
    property bool shadow: true
    // Colour for glyphs / text placed on the surface.
    readonly property color contentColor: prominent ? KitTheme.labelOnAccent : KitTheme.label

    scale: pressed ? 0.94 : 1
    Behavior on scale { KitSpringBehavior { preset: ({ response: 0.25, dampingFraction: 0.8 }); epsilon: 0.002 } }

    // Cheap soft shadow without a blur pass: two faint, slightly larger plates below.
    Rectangle {
        visible: root.shadow
        x: -2
        y: 0
        width: parent.width + 4
        height: parent.height + 5
        radius: root.radius + 2
        color: KitTheme.surfaceShadow
        opacity: 0.25
    }
    Rectangle {
        visible: root.shadow
        x: -1
        y: 0.5
        width: parent.width + 2
        height: parent.height + 2
        radius: root.radius + 1
        color: KitTheme.surfaceShadow
        opacity: 0.4
    }
    Rectangle {
        objectName: "surfaceFill"
        anchors.fill: parent
        radius: root.radius
        color: root.prominent ? root.tint : root.fill
        border.width: KitTheme.hairline
        border.color: root.prominent ? Qt.rgba(1, 1, 1, 0.25) : KitTheme.surfaceRim
        Rectangle {
            // Press brightening.
            anchors.fill: parent
            radius: parent.radius
            color: "#FFFFFF"
            opacity: root.pressed ? 0.06 : 0
        }
    }
}
