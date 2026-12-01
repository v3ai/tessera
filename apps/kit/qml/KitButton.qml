// KitButton - capsule button in several styles and sizes.
//   KitButton { text: "Continue"; style: "filled"; onClicked: ... }
//   KitButton { text: "Share"; iconName: "share"; style: "gray"; size: "small" }
//   KitButton { text: "Save"; busy: model.saving; busyText: "Saving" }
//
// style: "filled" | "tinted" | "gray" | "plain" | "glass" | "prominentGlass".
// size: "mini" (28) | "small" (34) | "medium" (40) | "large" (50); the default keeps the earlier
// look (large for filled / tinted / gray / glass, medium for plain, small with `compact: true`).
// role: "normal" | "primary" | "cancel" | "destructive" (red tint; `destructive: true` still works).
// cornerStyle: "capsule" (default) | "rounded". The hit area is padded to at least 44 x 44.
// Touch-down scales to 0.96 with the press spring (filled darkens, the others fade to 0.75);
// release inside clicks; sliding more than 70 pt outside cancels, sliding back re-arms.
// busy: a spinner replaces the icon (or the label, with busyText) and taps are ignored.
// menu: any object with open(sourceItem) (e.g. a Popover-based menu): a tap opens it instead of
// clicked(); with menuOnLongPress the tap clicks and a 0.35 s hold opens it.
import QtQuick

Item {
    id: root
    property string text
    property string iconName
    property string style: "filled"
    property string role: "normal"
    property bool destructive: role === "destructive"
    property bool compact: false
    property string size: compact ? "small" : (style === "plain" ? "medium" : "large")
    property string cornerStyle: "capsule"
    property bool neutral: false                 // gray style: label colour instead of the tint
    property color tint: destructive ? KitTheme.red : KitTheme.accent
    property bool enabled: true
    property bool busy: false
    property string busyText
    property string accessibleName: text
    property var menu: null
    property bool menuOnLongPress: false
    readonly property bool pressed: mouse.pressed && mouse.armed
    signal clicked()

    // ---- metrics
    readonly property var _metrics: ({
        mini: { h: 28, font: KitTheme.footnote, pad: 10, icon: 13, gap: 4 },
        small: { h: 34, font: KitTheme.subheadline, pad: 12, icon: 15, gap: 5 },
        medium: { h: 40, font: KitTheme.body, pad: 16, icon: 17, gap: 6 },
        large: { h: 50, font: KitTheme.headline, pad: 20, icon: 20, gap: 8 }
    })
    readonly property var _m: _metrics[size] || _metrics.medium
    readonly property bool _bold: style === "filled" || style === "prominentGlass" || size === "large"
    readonly property real _contentW: content.implicitWidth + (style === "plain" ? 0 : 2 * _m.pad)

    implicitWidth: Math.max(44, _contentW)
    implicitHeight: Math.max(_m.h, content.implicitHeight + 12)
    Behavior on implicitWidth { enabled: root._ready; KitSpringBehavior { preset: KitMotion.present } }
    property bool _ready: false
    Component.onCompleted: _ready = true
    opacity: enabled ? 1 : 0.4

    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: if (enabled && !busy) root._activate()

    readonly property color _labelColor: {
        if (style === "filled" || style === "prominentGlass")
            return KitTheme.accentForeground
        if (style === "glass" || (style === "gray" && neutral))
            return KitTheme.label
        return tint
    }

    // ---- press feedback: scale with the press spring, fill darkens or fades
    KitSpring { id: pressScale; value: 1; epsilon: 0.0005; preset: KitMotion.press }
    Item {
        id: visual
        objectName: "buttonVisual"
        anchors.fill: parent
        scale: pressScale.value
        opacity: root.pressed && root.style !== "filled" && root.style !== "prominentGlass" ? 0.75 : 1
        readonly property real radius: root.cornerStyle === "rounded" ? 10 : height / 2

        KitMaterial {
            anchors.fill: parent
            visible: root.style === "glass" || root.style === "prominentGlass"
            radius: visual.radius
            tint: root.style === "prominentGlass" ? Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.8) : KitTheme.materialTint
            // no blur source: a button lives inside the content it would sample
            fallback: root.style === "prominentGlass" ? Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.9) : KitTheme.materialFallback
        }
        Rectangle {
            // glass: hairline highlight at the top edge
            visible: root.style === "glass"
            anchors.fill: parent
            radius: visual.radius
            color: "transparent"
            border.width: KitTheme.hairline
            border.color: Qt.rgba(1, 1, 1, KitTheme.dark ? 0.18 : 0.6)
        }
        Rectangle {
            id: fill
            anchors.fill: parent
            radius: visual.radius
            visible: root.style === "filled" || root.style === "tinted" || root.style === "gray"
            color: root.style === "filled" ? root.tint
                 : root.style === "tinted" ? Qt.rgba(root.tint.r, root.tint.g, root.tint.b, KitTheme.dark ? 0.22 : 0.15)
                 : KitTheme.controlFill
        }
        Rectangle {
            // filled: darken (light) / lighten (dark) while pressed instead of fading
            anchors.fill: parent
            radius: visual.radius
            visible: root.style === "filled" || root.style === "prominentGlass"
            color: KitTheme.dark ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(0, 0, 0, 0.15)
            opacity: root.pressed ? 1 : 0
        }
        Row {
            id: content
            anchors.centerIn: parent
            spacing: root._m.gap
            Spinner {
                objectName: "buttonSpinner"
                visible: root.busy
                running: root.busy
                size: root._m.icon
                color: root._labelColor
                anchors.verticalCenter: parent.verticalCenter
            }
            KitIcon {
                visible: root.iconName !== "" && !root.busy
                name: root.iconName !== "" ? root.iconName : "info"
                size: root._m.icon
                anchors.verticalCenter: parent.verticalCenter
                color: root._labelColor
            }
            KitText {
                id: label
                objectName: "buttonLabel"
                visible: text !== ""
                text: root.busy && root.iconName === "" ? root.busyText : root.text
                font.family: root._m.font.family
                font.pixelSize: root._m.font.pixelSize
                font.letterSpacing: root._m.font.letterSpacing
                font.weight: root._bold ? Font.DemiBold : (root.size === "mini" || root.size === "small" ? Font.Medium : Font.Normal)
                color: root._labelColor
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideNone
            }
        }
    }

    function _activate() {
        if (menu && !menuOnLongPress && menu.open) {
            menu.open(root)
            return
        }
        clicked()
    }

    // ---- input: at least 44 x 44, centred on the visual
    MouseArea {
        id: mouse
        objectName: "buttonHitArea"
        x: Math.min(0, (root.width - 44) / 2)
        y: Math.min(0, (root.height - 44) / 2)
        width: Math.max(44, root.width)
        height: Math.max(44, root.height)
        enabled: root.enabled && !root.busy
        pressAndHoldInterval: 350
        property bool armed: false
        readonly property real slack: 70
        function inside(m) {
            return m.x >= -slack && m.y >= -slack && m.x <= width + slack && m.y <= height + slack
        }
        onPressed: (m) => {
            armed = true
            pressScale.animateTo(0.96, 0)
        }
        onPositionChanged: (m) => {
            const a = inside(m)
            if (a !== armed) {
                armed = a
                pressScale.animateTo(a ? 0.96 : 1, 0)
            }
        }
        onReleased: (m) => {
            pressScale.animateTo(1, 0)
            const fire = armed && inside(m)
            armed = false
            if (fire && !_heldForMenu)
                root._activate()
            _heldForMenu = false
        }
        onCanceled: {
            armed = false
            _heldForMenu = false
            pressScale.animateTo(1, 0)
        }
        property bool _heldForMenu: false
        onPressAndHold: {
            if (root.menu && root.menuOnLongPress && root.menu.open) {
                _heldForMenu = true
                KitHaptics.impact(KitHaptics.Light)
                root.menu.open(root)
            }
        }
    }
}
