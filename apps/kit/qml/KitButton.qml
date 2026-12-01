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
// menu: a Menu: a tap opens it on release instead of clicked(); press-and-drag (10 pt) or a
// 0.3 s hold opens it at once for scrubbing (release on a row chooses it). With menuOnLongPress
// the tap clicks and a 0.35 s hold opens it.
import QtQuick
import QtQuick.Shapes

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
    property string trailingIndicator: ""        // "updown": the chevron pair of a pop-up button
    // pressed while touched, and while its menu is open
    readonly property bool pressed: (mouse.pressed && mouse.armed)
                                    || (menu !== null && !!menu.presented && menu.sourceItem === root)
    signal clicked()

    // ---- metrics
    readonly property var _metrics: ({
        mini: { h: 28, style: "footnote", pad: 10, icon: 13, gap: 4 },
        small: { h: 34, style: "subheadline", pad: 12, icon: 15, gap: 5 },
        medium: { h: 40, style: "body", pad: 16, icon: 17, gap: 6 },
        large: { h: 50, style: "headline", pad: 20, icon: 20, gap: 8 }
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
            return KitTheme.foregroundOn(tint)          // black on the light fills (yellow, mint...)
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
        readonly property real radius: root.cornerStyle === "rounded" ? KitTheme.radius.medium - 2 : height / 2

        KitMaterial {
            anchors.fill: parent
            visible: root.style === "glass" || root.style === "prominentGlass"
            radius: visual.radius
            tint: root.style === "prominentGlass" ? Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.8) : KitTheme.materialTint
            // no blur source: a button lives inside the content it would sample
            fallback: root.style === "prominentGlass" ? Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.9) : KitTheme.materialFallback
            solid: root.style === "prominentGlass" ? root.tint : KitTheme.bg("secondaryGrouped", true)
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
                font: KitTheme.styleFont(root._m.style, root._bold ? Font.DemiBold
                                         : (root.size === "mini" || root.size === "small" ? Font.Medium : Font.Normal))
                color: root._labelColor
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideNone
            }
            Shape {
                // up / down chevron pair of a pop-up button
                objectName: "buttonUpDown"
                visible: root.trailingIndicator === "updown"
                width: 8
                height: 12
                anchors.verticalCenter: parent.verticalCenter
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: root._labelColor
                    strokeWidth: 1.6
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: 1; startY: 4.5
                    PathLine { x: 4; y: 1.5 }
                    PathLine { x: 7; y: 4.5 }
                    PathMove { x: 1; y: 7.5 }
                    PathLine { x: 4; y: 10.5 }
                    PathLine { x: 7; y: 7.5 }
                }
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
        preventStealing: scrubbing
        property bool armed: false
        property bool scrubbing: false            // menu opened by press-and-drag / hold
        property real pressX
        property real pressY
        readonly property real slack: 70
        function inside(m) {
            return m.x >= -slack && m.y >= -slack && m.x <= width + slack && m.y <= height + slack
        }
        function beginScrub() {
            if (scrubbing || !root.menu || !root.menu.open)
                return
            scrubbing = true
            KitHaptics.impact(KitHaptics.Light)
            root.menu.open(root)
        }
        Timer {
            id: hold
            interval: root.menuOnLongPress ? 350 : 300
            onTriggered: if (mouse.pressed && mouse.armed) mouse.beginScrub()
        }
        onPressed: (m) => {
            armed = true
            scrubbing = false
            pressX = m.x
            pressY = m.y
            pressScale.animateTo(0.96, 0)
            if (root.menu)
                hold.restart()
        }
        onPositionChanged: (m) => {
            if (scrubbing) {
                const p = mapToItem(null, m.x, m.y)
                if (root.menu.scrubMove)
                    root.menu.scrubMove(p.x, p.y)
                return
            }
            if (root.menu && !root.menuOnLongPress
                    && Math.hypot(m.x - pressX, m.y - pressY) > KitTheme.hysteresis) {
                hold.stop()
                beginScrub()
                return
            }
            const a = inside(m)
            if (a !== armed) {
                armed = a
                pressScale.animateTo(a ? 0.96 : 1, 0)
            }
        }
        onReleased: (m) => {
            hold.stop()
            pressScale.animateTo(1, 0)
            if (scrubbing) {
                scrubbing = false
                armed = false
                const p = mapToItem(null, m.x, m.y)
                if (root.menu.scrubRelease)
                    root.menu.scrubRelease(p.x, p.y)
                return
            }
            const fire = armed && inside(m)
            armed = false
            if (fire)
                root._activate()
        }
        onCanceled: {
            hold.stop()
            armed = false
            scrubbing = false
            pressScale.animateTo(1, 0)
        }
    }
}
