// AddressBar - the bottom chrome: a pill with the page's domain (tap to type an address, swipe
// sideways to switch tabs, long press for actions) above a toolbar (back, forward, share,
// library, tabs). `collapse` (0..1, driven by the page's scroll) shrinks it to a slim domain strip.
//
// The root owns all state; this item only draws and reports intents through signals.
import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

Item {
    id: bar

    // ---- inputs
    property var tab: null                    // the current BrowserTab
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
    readonly property real pillHeight: 44 - 16 * c
    readonly property real toolbarHeight: 44 * (1 - c) * (1 - editMix)
    readonly property real topPad: 8 - 4 * c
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
    signal reloadClicked()
    signal readerClicked()
    signal swiped(int direction)              // +1 next tab (or new tab), -1 previous
    signal pillLongPressed(real x, real y)

    height: topPad + pillHeight + toolbarHeight + (KitTheme.safeBottom + (8 - KitTheme.safeBottom) * editMix)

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
    Rectangle {
        objectName: "barBackground"
        anchors.fill: parent
        color: KitTheme.background       // opaque base: page text must not shimmer through the chrome
        Rectangle {
            anchors.fill: parent
            color: bar.isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.chromeFill
        }
        Rectangle {
            width: parent.width
            height: KitTheme.hairline
            color: KitTheme.separator
        }
    }
    // Load progress along the top edge.
    Rectangle {
        id: progressBar
        objectName: "progressBar"
        readonly property bool shown: bar.tab !== null && bar.tab.loading
        width: bar.width * (bar.tab ? bar.tab.progress : 0)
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
        x: 12
        y: bar.topPad
        width: bar.width - 24 - cancelButton.width * bar.editMix
        height: bar.pillHeight

        Rectangle {
            anchors.fill: parent
            radius: 12 - 2 * bar.c
            color: bar.isPrivate ? Qt.rgba(1, 1, 1, 0.16) : KitTheme.tertiaryFill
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
            visible: opacity > 0.01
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
        y: bar.topPad + bar.pillHeight
        width: parent.width
        height: bar.toolbarHeight
        clip: true
        opacity: Math.max(0, 1 - bar.c * 1.8 - bar.editMix * 2)
        visible: opacity > 0.01
        readonly property real slot: width / 5

        ToolButton {
            objectName: "backButton"
            width: toolbar.slot
            height: 44
            iconName: "chevron-left"
            onDark: bar.isPrivate
            enabled: bar.tab !== null && bar.tab.canGoBack
            onClicked: bar.backClicked()
        }
        ToolButton {
            objectName: "forwardButton"
            width: toolbar.slot
            height: 44
            iconName: "chevron-right"
            onDark: bar.isPrivate
            enabled: bar.tab !== null && bar.tab.canGoForward
            onClicked: bar.forwardClicked()
        }
        ToolButton {
            objectName: "shareButton"
            width: toolbar.slot
            height: 44
            iconName: "share"
            onDark: bar.isPrivate
            enabled: bar.tab !== null && !bar.tab.showsStart
            onClicked: bar.shareClicked()
        }
        ToolButton {
            objectName: "libraryButton"
            width: toolbar.slot
            height: 44
            path: Glyphs.book
            onDark: bar.isPrivate
            onClicked: bar.libraryClicked()
        }
        ToolButton {
            objectName: "tabsButton"
            width: toolbar.slot
            height: 44
            onDark: bar.isPrivate
            onClicked: bar.tabsClicked()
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
