// NavButton - text and/or icon button for a Page's leading / trailing bar slots.
//   Page { trailing: NavButton { iconName: "plus"; onClicked: ... } }
//   Page { leading: NavButton { text: "Edit" } }
import QtQuick

Item {
    id: root
    property string text
    property string iconName
    property bool bold: false
    property bool destructive: false
    property bool enabled: true
    property color tint: destructive ? KitTheme.red : KitTheme.accent
    // A Menu: a tap opens it (on release); press-and-drag or a 0.3 s hold opens it for scrubbing.
    property var menu: null
    readonly property bool pressed: area.pressed || (menu !== null && !!menu.presented && menu.sourceItem === root)
    signal clicked()

    implicitWidth: Math.max(44, row.implicitWidth + 12)
    implicitHeight: 44
    opacity: !enabled ? 0.4 : (pressed ? 0.45 : 1.0)
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: KitTheme.spacing.xs
        KitIcon {
            visible: root.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.iconName
            size: 24
            color: root.tint
        }
        KitText {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.tint
            font.family: KitTheme.fontFamily
            font.pixelSize: 17
            font.weight: root.bold ? Font.DemiBold : Font.Normal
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
