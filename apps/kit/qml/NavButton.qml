// NavButton - text and/or icon button for a Page's leading / trailing bar slots (and toolbars).
//   Page { trailing: NavButton { iconName: "plus"; accessibleName: "Add"; onClicked: ... } }
//   Page { leading: NavButton { text: "Edit" } }
//   Page { trailing: NavButton { text: "Done"; prominent: true } }
// Inside a Page bar the Page groups buttons onto floating surfaces (consecutive icon buttons share
// one capsule, every text button gets its own) and glyphs are monochrome (`KitTheme.label`);
// `tint` colours only the glyph / text, `prominent` tints the surface. Outside a bar (sheet
// headers, custom bars) it is a plain tinted button as before.
import QtQuick

Item {
    id: root
    property string text
    property string iconName
    property string accessibleName
    property bool bold: false
    property bool destructive: false
    property bool prominent: false
    property bool enabled: true
    property color tint: destructive ? KitTheme.red
                       : prominent && _inBar ? KitTheme.labelOnAccent
                       : _inBar ? KitTheme.label : KitTheme.accent
    readonly property bool pressed: area.pressed
    readonly property bool iconOnly: text === "" && iconName !== ""
    signal clicked()

    // Set by Page / toolbar layout.
    readonly property bool _kitBarItem: true
    property bool _inBar: false
    property real _barHeight: KitTheme.barButtonSize

    implicitWidth: _inBar ? (iconOnly ? _barHeight : Math.ceil(row.implicitWidth) + 28)
                          : Math.max(44, row.implicitWidth + 12)
    implicitHeight: _inBar ? _barHeight : 44
    opacity: !enabled ? 0.4 : (pressed && !_inBar ? 0.45 : 1.0)
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    Accessible.role: Accessible.Button
    Accessible.name: accessibleName !== "" ? accessibleName : text
    Accessible.onPressAction: if (enabled) clicked()

    Rectangle {
        // Pressed highlight of one button inside a shared capsule.
        visible: root._inBar
        anchors.centerIn: parent
        width: root.iconOnly ? parent.height - 6 : parent.width - 6
        height: parent.height - 6
        radius: height / 2
        color: KitTheme.pressedFill
        opacity: root.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: root.pressed ? 0 : KitMotion.normal } }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: KitTheme.spacing.xs
        KitIcon {
            visible: root.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.iconName
            size: root._inBar ? 22 : 24
            color: root.tint
        }
        KitText {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.tint
            objectName: "navButtonLabel"
            // Bar buttons follow the text size up to xxxLarge (foundations spec 3.4).
            font: root.bold || root.prominent ? KitTheme.barButtonEmphasized : KitTheme.barButton
            elide: Text.ElideNone
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()     // a fast second tap must count too
    }
}
