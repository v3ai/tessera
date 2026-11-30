// Tessera.Search / SearchOverlay: pull-down search.
//
// One spring (`prog`, 0..1) drives everything: backdrop blur + dim, content
// fade/slide. While a finger is down (the home pull, or a swipe-up dismiss
// here) it is snapped 1:1 to the gesture; on release it springs to the settled
// state keeping the finger velocity, and a new touch mid-flight just takes
// over from where it is (interruptible).
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "searchOverlay"

    // 0..1: how far the overlay is shown (blur/dim scrub with this).
    readonly property real shown: prog.value
    property alias query: field.text       // current text (settable: tests, deep links)
    readonly property var results: SearchEngine.search(field.text)
    readonly property bool dragging: _dragging
    // Distance (pt) of an upward swipe that fully dismisses.
    readonly property real dismissTravel: 260

    property bool _dragging: false
    property bool _pastDetent: false
    property real _startProgress: 1
    property real _lastMoveMs: 0

    visible: shown > 0.001
    // Stays touchable while a spring is still carrying it (catch it mid-flight).
    enabled: ShellState.searchOpen || _dragging || prog.running

    SpringValue {
        id: prog
        preset: Motion.interactive
    }
    SpringValue {
        id: kb                  // keyboard inset, smoothed so the list follows the panel
        preset: Motion.smooth
    }

    // ------------------------------------------------------------ state sync
    function settle() {
        if (_dragging || ShellState.searchProgress > 0)
            return
        const target = ShellState.searchOpen ? 1 : 0
        if (ShellState.reduceMotion)
            prog.snapTo(target)
        else
            prog.animateTo(target)
    }
    Connections {
        target: ShellState
        function onSearchProgressChanged() {
            if (root._dragging)
                return
            if (ShellState.searchProgress > 0)
                prog.snapTo(ShellState.searchProgress)   // follows the home pull 1:1
            else
                Qt.callLater(root.settle)                // released: spring on from here
        }
        function onSearchOpenChanged() {
            if (ShellState.searchOpen) {
                // Focus now (not when the spring ends) so the keyboard rises with the field.
                field.forceActiveFocus()
            } else {
                field.focus = false
                Qt.inputMethod.hide()
            }
            Qt.callLater(root.settle)
        }
        function onKeyboardHeightChanged() { kb.animateTo(ShellState.keyboardHeight) }
    }
    Component.onCompleted: {
        prog.snapTo(ShellState.searchOpen ? 1 : ShellState.searchProgress)
        kb.snapTo(ShellState.keyboardHeight)
        if (ShellState.searchOpen)
            field.forceActiveFocus()
    }
    onShownChanged: {
        if (shown <= 0.001 && field.text.length > 0)
            field.text = ""
    }

    // ------------------------------------------------------------ dismiss drag
    function beginDrag() {
        _dragging = true
        _startProgress = prog.value
        _pastDetent = prog.value < 0.5
        prog.stop()
        Qt.inputMethod.hide()
    }
    function dragTo(dy) {
        const p = Motion.clamp(_startProgress + dy / dismissTravel, 0, 1)
        prog.snapTo(p)
        _lastMoveMs = Date.now()
        ShellState.searchProgress = p
        const past = p < 0.5
        if (past !== _pastDetent) {
            _pastDetent = past
            Haptics.selection()
        }
    }
    function endDrag() {
        if (!_dragging)
            return
        // A finger that rested before lifting has no fling velocity.
        const v = Date.now() - _lastMoveMs > 90 ? 0 : prog.velocity
        const open = Motion.project(prog.value, v) > 0.5
        _dragging = false
        ShellState.searchProgress = 0
        ShellState.searchOpen = open
        if (open) {
            field.forceActiveFocus()
            prog.animateTo(1, v)
        } else {
            prog.animateTo(0, v)
        }
    }
    function dismiss() { ShellState.searchOpen = false }

    // ------------------------------------------------------------ backdrop
    Item {
        id: backdrop
        objectName: "searchBackdrop"
        anchors.fill: parent

        Material {
            anchors.fill: parent
            kind: "overlay"
            strength: root.shown
        }
        Rectangle {
            anchors.fill: parent
            color: Theme.dimmer
            opacity: root.shown
        }
        TapHandler { onTapped: root.dismiss() }
        DragHandler {
            id: dismissDrag
            target: null
            xAxis.enabled: false
            onActiveChanged: active ? root.beginDrag() : root.endDrag()
            onTranslationChanged: if (active) root.dragTo(translation.y)
        }
    }

    // ------------------------------------------------------------ content
    Item {
        id: content
        anchors.fill: parent
        opacity: Motion.clamp((root.shown - 0.15) / 0.85, 0, 1)
        transform: Translate { y: -(1 - root.shown) * 28 }

        // Search field + cancel
        Item {
            id: header
            objectName: "searchHeader"
            x: Theme.margin
            y: Theme.safeArea.top + Theme.spacing.xs
            width: parent.width - 2 * Theme.margin
            height: 40

            DragHandler {
                target: null
                xAxis.enabled: false
                onActiveChanged: active ? root.beginDrag() : root.endDrag()
                onTranslationChanged: if (active) root.dragTo(translation.y)
            }

            Rectangle {
                id: fieldBox
                objectName: "searchField"
                width: parent.width - cancel.width - Theme.spacing.m
                height: parent.height
                radius: 11
                color: Theme.tileOff

                Icon {
                    id: glass
                    x: Theme.spacing.s + 2
                    anchors.verticalCenter: parent.verticalCenter
                    name: "system-search-symbolic"
                    color: Theme.onWallpaperSecondary
                    size: 17
                }
                TextInput {
                    id: field
                    objectName: "searchInput"
                    anchors.left: glass.right
                    anchors.leftMargin: Theme.spacing.s
                    anchors.right: clearButton.left
                    anchors.verticalCenter: parent.verticalCenter
                    font: Theme.body
                    color: Theme.onWallpaper
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.onWallpaper
                    clip: true
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    Keys.onReturnPressed: root.activateDefault()
                    Keys.onEnterPressed: root.activateDefault()
                    Keys.onEscapePressed: root.dismiss()

                    ShellText {
                        visible: field.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Search"
                        font: Theme.body
                        color: Theme.onWallpaperSecondary
                    }
                }
                Item {
                    id: clearButton
                    objectName: "searchClear"
                    anchors.right: parent.right
                    width: field.text.length > 0 ? 34 : Theme.spacing.s
                    height: parent.height
                    Icon {
                        visible: field.text.length > 0
                        anchors.centerIn: parent
                        name: "edit-clear-symbolic"
                        color: Theme.onWallpaperSecondary
                        size: 16
                    }
                    TapHandler { enabled: field.text.length > 0; onTapped: field.text = "" }
                }
            }

            ShellText {
                id: cancel
                objectName: "searchCancel"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "Cancel"
                font: Theme.body
                color: Theme.onWallpaper
                elide: Text.ElideNone
                opacity: cancelTap.pressed ? 0.5 : 1
                TapHandler { id: cancelTap; onTapped: root.dismiss() }
            }
        }

        // Results / suggestions
        Flickable {
            id: flick
            objectName: "searchResults"
            x: 0
            y: header.y + header.height + Theme.spacing.s
            width: parent.width
            height: parent.height - y - Math.max(kb.value, Theme.safeArea.bottom)
            contentWidth: width
            contentHeight: column.height + Theme.spacing.xl
            interactive: contentHeight > height
            clip: true
            boundsBehavior: Flickable.DragAndOvershootBounds
            onMovementStarted: Qt.inputMethod.hide()

            Column {
                id: column
                x: Theme.margin
                width: flick.width - 2 * Theme.margin
                spacing: Theme.spacing.l

                // Suggested apps (empty query)
                Column {
                    id: suggested
                    objectName: "suggestions"
                    visible: field.text.trim().length === 0 && suggestionModel.length > 0
                    width: parent.width
                    spacing: Theme.spacing.s
                    readonly property var suggestionModel: SearchEngine.suggestions(4)

                    SectionHeader { text: "Suggested" }
                    Rectangle {
                        width: parent.width
                        height: 104
                        radius: Theme.radius.large
                        color: Theme.tileOff
                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.spacing.l
                            Repeater {
                                model: suggested.suggestionModel
                                delegate: Item {
                                    id: sug
                                    required property var modelData
                                    objectName: "suggestion_" + modelData.appId
                                    width: 64
                                    height: 84
                                    AppIcon {
                                        id: sugIcon
                                        appId: sug.modelData.appId
                                        size: 56
                                        x: 4
                                        pressed: sugTap.pressed
                                    }
                                    ShellText {
                                        y: 62
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        text: sug.modelData.title
                                        font: Theme.iconLabel
                                        color: Theme.onWallpaper
                                    }
                                    TapHandler {
                                        id: sugTap
                                        onTapped: root.open(sug.modelData, sugIcon)
                                    }
                                }
                            }
                        }
                    }
                }

                // Result sections
                Repeater {
                    id: sectionRepeater
                    model: root.sectionModel
                    delegate: Column {
                        id: sec
                        required property var modelData
                        objectName: "section_" + modelData.id
                        width: column.width
                        spacing: Theme.spacing.s

                        SectionHeader { text: sec.modelData.title; visible: text.length > 0 }
                        Rectangle {
                            width: parent.width
                            height: itemsColumn.height
                            radius: Theme.radius.large
                            color: Theme.tileOff
                            clip: true
                            Column {
                                id: itemsColumn
                                width: parent.width
                                Repeater {
                                    model: sec.modelData.items
                                    delegate: SearchRow {
                                        id: srow
                                        required property var modelData
                                        required property int index
                                        result: modelData
                                        big: sec.modelData.id === "top"
                                        last: index === sec.modelData.items.length - 1
                                        onActivated: root.open(modelData, srow)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Top hit first, then the engine's sections.
    readonly property var sectionModel: {
        const r = results
        const out = []
        if (r.topHit)
            out.push({ id: "top", title: "Top Hit", items: [r.topHit] })
        return out.concat(r.sections)
    }

    component SectionHeader: ShellText {
        x: Theme.spacing.s
        font: Theme.headline
        color: Theme.onWallpaper
        opacity: 0.9
    }

    // ------------------------------------------------------------ actions
    // Launch/open a result row; `item` is the visual it came from (zoom origin).
    function open(row, item) {
        if (row.kind === "app") {
            const from = item || sectionRepeater.itemAt(0)   // Enter: zoom from the top result
            if (from) {
                const r = from.mapToItem(null, 0, 0, from.width, from.height)
                ShellState.launchOrigin = Qt.rect(r.x, r.y, r.width, r.height)
            }
            ShellState.launchingAppId = row.appId
        }
        if (SearchEngine.activate(row)) {
            ShellState.searchOpen = false
        } else {
            Haptics.notification(Haptics.Error)
        }
    }
    // Enter: the top hit, else the first result of any section.
    function activateDefault() {
        const r = results
        if (r.topHit) { open(r.topHit, null); return }
        for (const s of r.sections)
            if (s.items.length > 0) { open(s.items[0], null); return }
    }
}
