// Sheet - modal bottom sheet with detents ("medium" ~ half the screen, "large" ~ full)
// that follows the finger and dismisses with a downward drag or a tap on the dim.
//
//   Item { id: appContent ... }
//   Sheet { id: sheet; anchors.fill: parent; title: "New item"; detents: ["medium", "large"]
//           InsetGroupedList { anchors.fill: parent } }
//   sheet.present("medium");  sheet.dismiss()
//
// Declare it anywhere (e.g. inside the Page that opens it): inside an AppWindow it moves into the
// window's overlay layer while presented, above the pages and the nav bar (see Overlay.qml).
// `leading` / `trailing` are header slots for Cancel / Done buttons:
//   Sheet { leading: NavButton { text: "Cancel"; onClicked: sheet.dismiss() } ... }
// A window resize (on-screen keyboard, rotation) keeps the sheet on its detent. Drag the header
// area (grabber and title) to move between detents. `position` is the sheet's top edge in px, `detent`
// the current stop ("medium" | "large" | "").
import QtQuick

Overlay {
    id: root
    property string title
    property var detents: ["medium", "large"]
    property real mediumFraction: 0.5
    property real largeInset: 12            // gap above the large detent
    property bool dismissOnDimTap: true
    property bool showHeader: true
    property Item leading: null             // header slot, left (e.g. a Cancel button)
    property Item trailing: null            // header slot, right (e.g. a Done button)
    property color backgroundColor: KitTheme.groupedBackground
    default property alias content: body.data
    readonly property bool presented: _target !== ""
    readonly property string detent: _target
    readonly property real position: spring.value
    readonly property real mediumY: height * (1 - mediumFraction)
    readonly property real largeY: largeInset
    readonly property real hiddenY: height
    signal dismissed()

    property string _target: ""
    property bool _dragging: false

    visible: presented || spring.running || spring.value < hiddenY - 0.5
    // A sheet animating away no longer takes input: taps go to the page underneath
    // straight away (an interactive drag keeps `presented` true until release).
    enabled: presented

    // No binding on `value`: a declarative binding would snap an open sheet to hiddenY
    // whenever the window resizes. onHeightChanged keeps it on its detent instead.
    onHeightChanged: spring.snapTo(presented ? _y(_target) : hiddenY)
    Component.onCompleted: spring.snapTo(hiddenY)
    onLeadingChanged: if (leading) leading.parent = leadingSlot
    onTrailingChanged: if (trailing) trailing.parent = trailingSlot

    KitSpring {
        id: spring
        response: 0.45
        dampingFraction: 0.92
    }

    function _y(d) { return d === "large" ? largeY : mediumY }
    function _snapDetents() {
        const out = []
        for (const d of detents)
            out.push({ name: d, y: _y(d) })
        return out
    }
    function present(detent) {
        _attach()
        let d = detent !== undefined ? detent : (detents.indexOf("medium") >= 0 ? "medium" : detents[0])
        if (detents.indexOf(d) < 0)
            d = detents[0]
        if (!presented)
            KitHaptics.impact(KitHaptics.Light)
        _target = d
        if (!presented || spring.value > hiddenY - 1)
            spring.snapTo(hiddenY)
        spring.animateTo(_y(d), 0)
    }
    function dismiss() {
        if (!presented)
            return
        _target = ""
        spring.animateTo(hiddenY, 0)
        dismissed()
    }
    function setDetent(d) {
        if (!presented || detents.indexOf(d) < 0)
            return
        _target = d
        spring.animateTo(_y(d), 0)
    }

    // Dim behind the sheet; opacity follows the sheet position.
    Rectangle {
        id: dim
        anchors.fill: parent
        color: "#000000"
        opacity: KitMotion.map(root.position, root.hiddenY, root.mediumY, 0, KitTheme.dark ? 0.55 : 0.35)
        visible: opacity > 0.001
        MouseArea {
            anchors.fill: parent
            enabled: root.presented
            onClicked: if (root.dismissOnDimTap) root.dismiss()
        }
    }

    Rectangle {
        id: card
        objectName: "sheetCard"
        x: 0
        y: root.position >= root.largeY ? root.position : root.largeY - KitMotion.rubberBand(root.largeY - root.position, 120)
        width: parent.width
        height: root.height - root.largeY + 40      // extra so overshoot never shows a gap
        radius: KitTheme.radius.medium + 4
        color: root.backgroundColor
        clip: true

        Item {
            id: header
            objectName: "sheetHeader"
            width: parent.width
            height: root.showHeader ? (root.title !== "" || root.leading || root.trailing ? 56 : 28) : 0
            visible: root.showHeader
            Rectangle {
                y: 6
                anchors.horizontalCenter: parent.horizontalCenter
                width: 36
                height: 5
                radius: 2.5
                color: KitTheme.tertiaryLabel
            }
            Item {
                id: leadingSlot
                x: KitTheme.spacing.m
                y: 12
                width: childrenRect.width
                height: 40
            }
            Item {
                id: trailingSlot
                x: parent.width - width - KitTheme.spacing.m
                y: 12
                width: childrenRect.width
                height: 40
            }
            KitText {
                visible: root.title !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                y: 20
                width: parent.width - 2 * Math.max(leadingSlot.width, trailingSlot.width, 60) - 2 * KitTheme.spacing.m
                horizontalAlignment: Text.AlignHCenter
                text: root.title
                font: KitTheme.headline
            }
            DragHandler {
                id: drag
                target: null
                xAxis.enabled: false
                grabPermissions: PointerHandler.CanTakeOverFromAnything
                property real start
                onActiveChanged: {
                    if (active) {
                        spring.stop()
                        start = spring.value
                        return
                    }
                    const v = centroid.velocity.y
                    const projected = KitMotion.project(spring.value, v)
                    const stops = root._snapDetents()
                    stops.push({ name: "", y: root.hiddenY })
                    let best = stops[0]
                    for (const s of stops)
                        if (Math.abs(s.y - projected) < Math.abs(best.y - projected))
                            best = s
                    if (best.name === "") {
                        root._target = ""
                        spring.animateTo(root.hiddenY, v)
                        root.dismissed()
                    } else {
                        root._target = best.name
                        if (best.y !== spring.value)
                            KitHaptics.selection()
                        spring.animateTo(best.y, v)
                    }
                }
                onTranslationChanged: if (active) spring.snapTo(drag.start + translation.y)
            }
        }
        Item {
            id: body
            y: header.height
            width: parent.width
            height: root.height - root.largeY - header.height
        }
    }
}
