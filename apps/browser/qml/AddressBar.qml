// AddressBar - the browser chrome. Three layouts (spec 5.1):
//   "compact" (default)  one floating row at the bottom: back button, address capsule, more button
//   "bottom"             the address capsule above a toolbar (back, forward, share, library, tabs)
//   "top"                the address capsule at the top, the toolbar at the bottom; the root makes
//                        the bar as tall as the window (only the two strips take input)
// The capsule shows the page's domain (tap to type an address, swipe sideways to switch tabs, long
// press for actions). `collapse` (0..1, driven by the page's scroll) shrinks it to a slim strip.
//
// The root owns all state; this item only draws and reports intents through signals.
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Item {
    id: bar

    // ---- inputs
    property var tab: null                    // the current BrowserTab
    property string layout: "compact"         // "compact" | "bottom" | "top"
    property bool isPrivate: false
    property real collapse: 0                 // 0 = full bar, 1 = slim strip
    property bool editing: false
    property int tabCount: 1
    property bool bookmarked: false
    property bool hasPrev: false              // a tab to the left in this group
    property bool hasNext: false              // a tab to the right (else a swipe opens a new one)
    property string prevHost: ""
    property string nextHost: ""

    // ---- outputs
    readonly property string text: field.text
    readonly property real c: editing ? 0 : collapse
    readonly property bool compact: layout === "compact"
    readonly property bool topLayout: layout === "top"
    // Local tokens (spec 5.1, est.).
    readonly property real sideMargin: 12
    readonly property real plateSize: 48
    readonly property real plateGap: 8
    readonly property real pillHeight: compact ? 48 - 20 * c : 44 - 16 * c
    readonly property real toolbarHeight: compact ? 0 : 44 * (1 - c) * (1 - editMix)
    readonly property real bottomGap: compact ? 8 * (1 - c) * (1 - editMix) : 0
    // Top layout: the strip starts below the status bar.
    readonly property real topPad: 8 - 4 * c + (topLayout ? KitTheme.safeTop : 0)
    // Top layout: the field's strip at the top and the toolbar strip at the bottom.
    readonly property real topStripHeight: topPad + pillHeight + (8 - 4 * c)
    readonly property real bottomStripHeight: toolbarHeight + KitTheme.safeBottom * (1 - c) * (1 - editMix)
    // What the bar covers at the bottom of the window (the whole bar except in the top layout).
    readonly property real stripHeight: topLayout ? bottomStripHeight : implicitHeight
    // Compact: the side buttons give way while the bar minimises or the capsule widens for typing.
    readonly property real sideIn: compact ? Math.max(editMix, KitMotion.clamp(c / 0.6, 0, 1)) : 1
    readonly property real buttonsOpacity: compact ? Math.max(0, 1 - sideIn) : 0
    readonly property real editMix: _edit.value
    readonly property real swipeOffset: swipe.value
    readonly property bool collapsedLook: c > 0.5

    // "Reader Available" replaces the host for 2 s when a page turns out to be readable.
    property bool readerNote: false
    Connections {
        target: bar.tab
        ignoreUnknownSignals: true
        function onReaderDetected() {
            bar.readerNote = true
            readerNoteTimer.restart()
        }
    }
    onTabChanged: readerNote = false
    Timer {
        id: readerNoteTimer
        interval: 2000
        onTriggered: bar.readerNote = false
    }

    signal submitted(string text)
    signal textEdited(string text)
    signal editRequested()
    signal editCancelled()
    signal expandRequested()
    signal backClicked()
    signal forwardClicked()
    signal shareClicked()
    signal libraryClicked()
    signal tabsClicked()
    signal tabsLongPressed(Item item)
    signal moreClicked()
    signal historyLongPressed(Item item, int dir)   // back (-1) / forward (+1) held: the history list
    signal swipedUp()                         // swipe up on the bar: the tab overview
    signal reloadClicked()
    signal readerClicked()
    signal swiped(int direction)              // +1 next tab (or new tab), -1 previous
    signal pillLongPressed(real x, real y)

    implicitHeight: topPad + pillHeight + toolbarHeight + bottomGap + (KitTheme.safeBottom + (8 - KitTheme.safeBottom) * editMix)

    property int _commitDir: 0

    function beginEdit(initial) {
        field.text = initial
        field.forceActiveFocus()
        Qt.callLater(function () { field.selectAll() })
    }
    function endEdit() {
        field.focus = false
        field.text = ""
    }

    KitSpring {
        id: _edit
        value: 0
        preset: KitMotion.snappy
        epsilon: 0.0005
    }
    onEditingChanged: _edit.animateTo(editing ? 1 : 0, 0)

    KitSpring {
        id: swipe
        preset: KitMotion.snappy
        onSettled: {
            if (bar._commitDir !== 0) {
                const d = bar._commitDir
                bar._commitDir = 0
                swipe.snapTo(0)
                bar.swiped(d)
            }
        }
    }

    // ---------------------------------------------------------------- chrome
    // Compact: a scroll edge fade behind the floating plates so page text never fights them
    // (stands in for the material blur the software renderer cannot do).
    Rectangle {
        objectName: "compactFade"
        visible: bar.compact
        y: -bar.fadeBand
        width: parent.width
        height: parent.height + bar.fadeBand
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(bar.compactFadeBase.r, bar.compactFadeBase.g, bar.compactFadeBase.b, 0) }
            GradientStop { position: bar.fadeBand / Math.max(1, bar.height + bar.fadeBand); color: Qt.rgba(bar.compactFadeBase.r, bar.compactFadeBase.g, bar.compactFadeBase.b, 0.7) }
            GradientStop { position: 1.0; color: Qt.rgba(bar.compactFadeBase.r, bar.compactFadeBase.g, bar.compactFadeBase.b, 0.92) }
        }
    }
    readonly property real fadeBand: 16
    readonly property color compactFadeBase: isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.background

    // Bottom layout: an opaque strip. Compact: the plates float over the page; the strip only
    // fades in behind the minimised host text (and while typing).
    Rectangle {
        objectName: "barBackground"
        width: parent.width
        height: bar.topLayout ? bar.topStripHeight : parent.height
        opacity: bar.compact ? Math.max(KitMotion.clamp((bar.c - 0.3) / 0.5, 0, 1), bar.editMix) : 1
        visible: opacity > 0.01
        color: KitTheme.background       // opaque base: page text must not shimmer through the chrome
        Rectangle {
            anchors.fill: parent
            color: bar.isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.chromeFill
        }
        Rectangle {
            width: parent.width
            height: KitTheme.hairline
            y: bar.topLayout ? parent.height - height : 0
            color: KitTheme.separator
        }
    }
    // Top layout: the toolbar's own strip at the bottom of the window.
    Rectangle {
        objectName: "toolbarBackground"
        visible: bar.topLayout && height > 0.5
        y: parent.height - height
        width: parent.width
        height: bar.bottomStripHeight
        color: KitTheme.background
        Rectangle {
            anchors.fill: parent
            color: bar.isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.chromeFill
        }
        Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
        MouseArea { anchors.fill: parent }      // the strip is chrome: taps do not reach the page
    }
    // Load progress along the top edge.
    Rectangle {
        id: progressBar
        objectName: "progressBar"
        readonly property bool shown: bar.tab !== null && bar.tab.loading
        // Compact: along the bottom inner edge of the capsule; bottom layout: the bar's top edge.
        readonly property real inset: bar.compact ? pillArea.height / 2 : 0
        x: bar.compact ? pillArea.x + inset : 0
        y: bar.compact ? pillArea.y + pillArea.height - height - 1 : (bar.topLayout ? bar.topStripHeight - height : 0)
        z: 1
        width: (bar.compact ? pillArea.width - 2 * inset : bar.width) * (bar.tab ? bar.tab.progress : 0)
        height: 2.5
        color: KitTheme.accent
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
        Behavior on width { enabled: progressBar.shown; NumberAnimation { duration: 60 } }
    }

    // ---------------------------------------------------------------- pill
    Item {
        id: pillArea
        objectName: "addressPill"
        x: bar.compact ? KitMotion.mix(bar.sideMargin + bar.plateSize + bar.plateGap, bar.sideMargin, bar.sideIn) : bar.sideMargin
        y: bar.topPad
        width: bar.width - 2 * x - cancelButton.width * bar.editMix
        height: bar.pillHeight

        Rectangle {
            objectName: "pillFill"
            anchors.fill: parent
            radius: bar.compact ? height / 2 : 12 - 2 * bar.c
            color: bar.compact ? bar.plateColor : (bar.isPrivate ? Qt.rgba(1, 1, 1, 0.16) : KitTheme.tertiaryFill)
            border.width: bar.compact ? KitTheme.hairline : 0
            border.color: KitTheme.separator
            opacity: bar.compact ? 1 - KitMotion.clamp(bar.c * 1.5, 0, 1) * (1 - bar.editMix) : 1
        }

        // Everything that slides with the swipe is clipped to the pill.
        Item {
            anchors.fill: parent
            clip: true
            opacity: 1 - bar.editMix
            visible: opacity > 0.01

            Item {
                id: swipeLayer
                width: parent.width
                height: parent.height
                x: swipe.value

                PillLabel {
                    objectName: "pillCurrent"
                    anchors.fill: parent
                    host: bar.tab ? bar.tab.host : ""
                    secure: bar.tab ? UrlUtil.isSecure(bar.tab.url) : false
                    placeholder: bar.isPrivate ? "Private search" : "Search or enter website"
                    collapse: bar.c
                    onDark: bar.isPrivate
                    note: bar.readerNote && !(bar.tab && bar.tab.readerShown) ? "Reader Available" : ""
                }
                PillLabel {
                    objectName: "pillPrev"
                    x: -swipeLayer.width - 12
                    width: parent.width
                    height: parent.height
                    visible: bar.hasPrev && swipe.value > 1
                    host: bar.prevHost
                    secure: false
                    onDark: bar.isPrivate
                }
                PillLabel {
                    objectName: "pillNext"
                    x: swipeLayer.width + 12
                    width: parent.width
                    height: parent.height
                    visible: swipe.value < -1
                    host: bar.hasNext ? bar.nextHost : ""
                    placeholder: bar.hasNext ? "Start Page" : "New Tab"
                    iconName: bar.hasNext ? "" : "plus"
                    secure: false
                    onDark: bar.isPrivate
                }
            }

            // Reader view (left) and reload / stop (right) fade out while the bar is slim.
            // Reader glyph when the page is readable (accent while the reader is shown), else a plain
            // page glyph that opens the page menu.
            KitIcon {
                objectName: "readerButtonIcon"
                readonly property bool available: bar.tab ? bar.tab.readerAvailable : false
                readonly property bool active: bar.tab ? bar.tab.readerShown : false
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                path: available ? Glyphs.reader : Glyphs.page
                size: 18
                strokeWidth: active ? 2.6 : 2
                color: active ? KitTheme.accent : (bar.isPrivate ? Qt.rgba(1, 1, 1, 0.7) : KitTheme.secondaryLabel)
                opacity: bar.tab && !bar.tab.showsStart ? (1 - bar.c * 2) * (1 - Math.abs(swipe.value) / 40) : 0
                visible: opacity > 0.01
            }
            KitIcon {
                objectName: "reloadIcon"
                x: parent.width - width - 12
                anchors.verticalCenter: parent.verticalCenter
                name: bar.tab && bar.tab.loading ? "xmark" : "refresh"
                size: 18
                strokeWidth: 2
                color: bar.isPrivate ? Qt.rgba(1, 1, 1, 0.7) : KitTheme.secondaryLabel
                opacity: bar.tab && !bar.tab.showsStart ? (1 - bar.c * 2) * (1 - Math.abs(swipe.value) / 40) : 0
                visible: opacity > 0.01
            }
        }

        // Typing mode.
        Item {
            anchors.fill: parent
            opacity: bar.editMix
            visible: opacity > 0.01 || bar.editing     // focusable at once, before the spring has opened it
            KitIcon {
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: 16
                strokeWidth: 2.4
                color: bar.isPrivate ? Qt.rgba(1, 1, 1, 0.7) : KitTheme.secondaryLabel
            }
            TextInput {
                id: field
                objectName: "addressField"
                x: 34
                width: parent.width - 34 - (clearButton.visible ? 36 : 10)
                anchors.verticalCenter: parent.verticalCenter
                color: bar.isPrivate ? "#FFFFFF" : KitTheme.label
                font: KitTheme.body
                selectionColor: KitTheme.accent
                selectedTextColor: "#FFFFFF"
                clip: true
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                EnterKey.type: Qt.EnterKeyGo
                onTextEdited: bar.textEdited(text)
                onAccepted: bar.submitted(text)
                Keys.onEscapePressed: bar.editCancelled()
            }
            Item {
                id: clearButton
                objectName: "addressClear"
                visible: field.text !== ""
                width: 36
                height: parent.height
                anchors.right: parent.right
                Rectangle {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    radius: 8
                    color: KitTheme.secondaryLabel
                    KitIcon { anchors.centerIn: parent; name: "xmark"; size: 10; strokeWidth: 3; color: KitTheme.background }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { field.text = ""; bar.textEdited(""); field.forceActiveFocus() }
                }
            }
        }

        TapHandler {
            id: tap
            enabled: !bar.editing
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: (point) => {
                if (bar.collapsedLook) {
                    bar.expandRequested()
                    return
                }
                const showing = bar.tab && !bar.tab.showsStart
                if (showing && point.position.x > pillArea.width - 48)
                    bar.reloadClicked()
                else if (showing && point.position.x < 48)
                    bar.tab.readerAvailable ? bar.readerClicked() : bar.shareClicked()
                else
                    bar.editRequested()
            }
            onLongPressed: if (!bar.collapsedLook) bar.pillLongPressed(point.position.x + pillArea.x, pillArea.y)
        }

        // Swipe up on the capsule: past 60 pt or faster than 600 pt/s upward opens the tab overview
        // (spec 5.4; est. values).
        DragHandler {
            id: upDrag
            enabled: !bar.editing && !bar.collapsedLook && !bar.topLayout
            target: null
            xAxis.enabled: false
            property real travel: 0
            property real speed: 0
            onTranslationChanged: if (active) { travel = -translation.y; speed = -centroid.velocity.y }
            onActiveChanged: {
                if (active) {
                    travel = 0
                    speed = 0
                    return
                }
                if (travel > 60 || speed > 600) {
                    KitHaptics.impact(KitHaptics.Light)
                    bar.swipedUp()
                }
            }
        }

        DragHandler {
            id: swipeDrag
            enabled: !bar.editing && !bar.collapsedLook
            target: null
            yAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    swipe.snapTo(swipe.value)
                    return
                }
                const w = pillArea.width
                const v = centroid.velocity.x
                const projected = KitMotion.project(swipe.value, v)
                let dir = projected < -w * 0.35 ? 1 : (projected > w * 0.35 ? -1 : 0)
                if (dir === -1 && !bar.hasPrev)
                    dir = 0
                if (dir !== 0) {
                    KitHaptics.selection()
                    bar._commitDir = dir
                    swipe.animateTo(-dir * (w + 12), v)
                } else {
                    swipe.animateTo(0, v)
                }
            }
            onTranslationChanged: {
                if (!active)
                    return
                let x = translation.x
                if (x > 0 && !bar.hasPrev)
                    x = KitMotion.rubberBand(x, 140)
                swipe.snapTo(x)
            }
        }
    }

    // ---------------------------------------------------------------- compact side buttons
    readonly property color plateColor: isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 4 : 2.6) : (KitTheme.dark ? "#2C2C2E" : "#FFFFFF")
    readonly property color plateInk: isPrivate ? "#FFFFFF" : KitTheme.label
    Repeater {
        model: bar.compact ? [{ name: "backButton", icon: "chevron-left", left: true }, { name: "moreButton", icon: "ellipsis", left: false }] : []
        delegate: Item {
            id: plate
            required property var modelData
            objectName: modelData.name
            readonly property bool isEnabled: modelData.left ? (bar.tab !== null && bar.tab.canGoBack) : true
            x: modelData.left ? bar.sideMargin : bar.width - bar.sideMargin - width
            y: bar.topPad
            width: bar.plateSize
            height: bar.plateSize
            opacity: bar.buttonsOpacity
            visible: opacity > 0.01
            scale: 1 - 0.2 * bar.sideIn
            Accessible.role: Accessible.Button
            Accessible.name: modelData.left ? "Back" : "More"
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: bar.plateColor
                border.width: KitTheme.hairline
                border.color: KitTheme.separator
            }
            KitIcon {
                anchors.centerIn: parent
                name: plate.modelData.icon
                size: 20
                strokeWidth: 2.2
                color: bar.plateInk
                opacity: plate.isEnabled ? (plateArea.pressed ? 0.5 : 1) : 0.3
            }
            MouseArea {
                id: plateArea
                anchors.fill: parent
                enabled: plate.isEnabled && bar.buttonsOpacity > 0.5
                onClicked: {
                    KitHaptics.selection()
                    if (plate.modelData.left)
                        bar.backClicked()
                    else
                        bar.moreClicked()
                }
                onPressAndHold: if (plate.modelData.left) bar.historyLongPressed(plate, -1)
            }
        }
    }

    // Cancel (typing mode)
    Item {
        id: cancelButton
        objectName: "addressCancel"
        x: pillArea.x + pillArea.width
        y: pillArea.y
        width: cancelLabel.implicitWidth + 20
        height: pillArea.height
        opacity: bar.editMix
        visible: opacity > 0.01
        KitText {
            id: cancelLabel
            anchors.centerIn: parent
            text: "Cancel"
            color: KitTheme.accent
            elide: Text.ElideNone
        }
        MouseArea { anchors.fill: parent; enabled: bar.editing; onClicked: bar.editCancelled() }
    }

    // ---------------------------------------------------------------- toolbar
    Row {
        id: toolbar
        objectName: "toolbar"
        y: bar.topLayout ? bar.height - bar.bottomStripHeight : bar.topPad + bar.pillHeight
        width: parent.width
        height: bar.toolbarHeight
        enabled: !bar.compact
        clip: true
        opacity: Math.max(0, 1 - bar.c * 1.8 - bar.editMix * 2)
        visible: !bar.compact && opacity > 0.01
        readonly property real slot: width / 5

        ToolButton {
            objectName: "backButton"
            accessibleName: qsTr("Back")
            width: toolbar.slot
            height: 44
            iconName: "chevron-left"
            onDark: bar.isPrivate
            enabled: bar.tab !== null && bar.tab.canGoBack
            onClicked: bar.backClicked()
            onPressAndHold: bar.historyLongPressed(this, -1)
        }
        ToolButton {
            objectName: "forwardButton"
            accessibleName: qsTr("Forward")
            width: toolbar.slot
            height: 44
            iconName: "chevron-right"
            onDark: bar.isPrivate
            enabled: bar.tab !== null && bar.tab.canGoForward
            onClicked: bar.forwardClicked()
            onPressAndHold: bar.historyLongPressed(this, 1)
        }
        ToolButton {
            objectName: "shareButton"
            accessibleName: qsTr("Share")
            width: toolbar.slot
            height: 44
            iconName: "share"
            onDark: bar.isPrivate
            enabled: bar.tab !== null && !bar.tab.showsStart
            onClicked: bar.shareClicked()
        }
        ToolButton {
            objectName: "libraryButton"
            accessibleName: qsTr("Library")
            width: toolbar.slot
            height: 44
            path: Glyphs.book
            onDark: bar.isPrivate
            onClicked: bar.libraryClicked()
        }
        ToolButton {
            objectName: "tabsButton"
            accessibleName: qsTr("Tabs")
            width: toolbar.slot
            height: 44
            onDark: bar.isPrivate
            onClicked: bar.tabsClicked()
            onPressAndHold: bar.tabsLongPressed(this)
            content: Rectangle {
                anchors.centerIn: parent
                width: 24
                height: 24
                radius: 6
                color: "transparent"
                border.width: 1.9
                border.color: bar.isPrivate ? "#FFFFFF" : KitTheme.accent
                KitText {
                    objectName: "tabCount"
                    anchors.centerIn: parent
                    text: String(bar.tabCount)
                    color: bar.isPrivate ? "#FFFFFF" : KitTheme.accent
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideNone
                }
            }
        }
    }
}
