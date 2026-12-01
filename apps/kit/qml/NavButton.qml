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
    // A Menu: a tap opens it (on release); press-and-drag or a 0.3 s hold opens it for scrubbing.
    property var menu: null
    readonly property bool pressed: area.pressed || (menu !== null && !!menu.presented && menu.sourceItem === root)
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
        preventStealing: scrubbing
        property bool scrubbing: false
        property bool scrubbed: false             // this press opened the menu: no click
        property real pressX
        property real pressY
        function beginScrub() {
            if (scrubbing || !root.menu)
                return
            scrubbing = true
            scrubbed = true
            KitHaptics.impact(KitHaptics.Light)
            root.menu.open(root)
        }
        Timer {
            id: hold
            interval: 300
            onTriggered: if (area.pressed) area.beginScrub()
        }
        onPressed: (m) => {
            scrubbing = false
            scrubbed = false
            pressX = m.x
            pressY = m.y
            if (root.menu)
                hold.restart()
        }
        onPositionChanged: (m) => {
            if (scrubbing) {
                const p = mapToItem(null, m.x, m.y)
                root.menu.scrubMove(p.x, p.y)
            } else if (root.menu && Math.hypot(m.x - pressX, m.y - pressY) > KitTheme.hysteresis) {
                hold.stop()
                beginScrub()
            }
        }
        onReleased: (m) => {
            hold.stop()
            if (scrubbing) {
                scrubbing = false
                const p = mapToItem(null, m.x, m.y)
                root.menu.scrubRelease(p.x, p.y)
            }
        }
        onCanceled: {
            hold.stop()
            scrubbing = false
        }
        onClicked: root._tap()
        onDoubleClicked: root._tap()        // a fast second tap must count too
    }
    function _tap() {
        if (area.scrubbed)
            return
        if (menu)
            menu.open(root)
        else
            clicked()
    }
}
