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
    // Velocity (progress/s) of the home pull, derived from the progress writes, handed to the settle spring.
    property real _pullV: 0
    property real _pullP: 0
    property real _pullMs: 0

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
    function settle(): void {
        if (_dragging || ShellState.searchProgress > 0)
            return
        const target = ShellState.searchOpen ? 1 : 0
        // A finger that rested before lifting has no fling velocity.
        const v = Date.now() - _pullMs > 90 ? 0 : _pullV
        _pullV = 0
        if (ShellState.reduceMotion)
            prog.snapTo(target)
        else
            prog.animateTo(target, v)
    }
    Connections {
        target: ShellState
        function onSearchProgressChanged() {
            if (root._dragging)
                return
            if (ShellState.searchProgress > 0) {
                const now = Date.now(), p = ShellState.searchProgress
                if (now > root._pullMs && now - root._pullMs < 200) {
                    const inst = (p - root._pullP) / ((now - root._pullMs) / 1000)
                    root._pullV = root._pullV * 0.5 + inst * 0.5
                }
                else
                    root._pullV = 0
                root._pullP = p
                root._pullMs = now
                prog.snapTo(p)   // follows the home pull 1:1
            }
            else
                Qt.callLater(root.settle)                // released: spring on from here
        }
        function onSearchOpenChanged() {
            if (ShellState.searchOpen) {
                SearchEngine.refresh()   // contacts added since last open, settings handler
                // Focus now (not when the spring ends) so the keyboard rises with the field.
                root.focusField()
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
            focusField()
    }
    // Give the field keyboard focus and ask for the on-screen keyboard: a
    // programmatic focus change alone does not raise the input panel.
    property int focusRequests: 0   // keyboard requests since load (tests)
    function focusField(): void {
        ++focusRequests
        field.forceActiveFocus()
        Qt.inputMethod.show()
    }
    onShownChanged: {
        if (shown <= 0.001 && field.text.length > 0)
            field.text = ""
        if (shown <= 0.001) copiedId = ""
    }

    // ------------------------------------------------------------ dismiss drag
    function beginDrag(): void {
        _dragging = true
        _startProgress = prog.value
        _pastDetent = prog.value < 0.5
        prog.stop()
        Qt.inputMethod.hide()
    }
    function dragTo(dy: var): void {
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
    function endDrag(): void {
        if (!_dragging)
            return
        // A finger that rested before lifting has no fling velocity.
        const v = Date.now() - _lastMoveMs > 90 ? 0 : prog.velocity
        const open = Motion.project(prog.value, v, 0.998) > 0.5
        _dragging = false
        ShellState.searchProgress = 0
        ShellState.searchOpen = open
        if (open) {
            focusField()
            prog.animateTo(1, v)
        } else {
            prog.animateTo(0, v)
        }
    }
    function dismiss(): void { ShellState.searchOpen = false }

    // ------------------------------------------------------------ backdrop
    Item {
        id: backdrop
        objectName: "searchBackdrop"
        anchors.fill: parent

        // Everything that moves under the veil while it fades in (the wallpaper's dim and
        // blur) moves because of the veil: a live capture re-captured and re-blurred the
        // home screen on every frame of the pull (15 offscreen passes a frame). The home
        // screen as it was when the pull began is captured and blurred once, each time search
        // shows; the veil then samples that texture (one lookup per pixel, where a Material
        // blurring on its own mixes six blur levels per pixel in every frame it is on screen).
        MaterialBackdrop {
            id: veilGlass
            objectName: "searchVeilGlass"
            active: root.visible
            live: false
            blur: Theme.materials.overlay.blur
        }
        Material {
            id: veil
            anchors.fill: parent
            backdrop: veilGlass
            kind: "overlay"
            occlude: true
            strength: root.shown
            // The dimmer folded into the tint: one full-screen blend less per frame. With
            // the material at opacity s, tint (c1, a1) then dimmer (c2, a2) at opacity s give
            // the same pixels as one tint of alpha a1 + a2 - s a1 a2 and premultiplied
            // colour c1 (1 - s a2) + c2 drawn at opacity s. Software and Reduce
            // Transparency keep the material's own fill and the separate dimmer.
            tint: effectsAvailable ? root.veilTint(spec.tint, Theme.dimmer, root.shown) : undefined
        }
        Rectangle {
            anchors.fill: parent
            visible: !veil.effectsAvailable
            color: Theme.dimmer
            opacity: root.shown
        }
        // Accept the press so the home screen below never gets the sequence.
        MouseArea {
            objectName: "searchInputShield"
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            TapHandler { onTapped: root.dismiss() }
            DragHandler {
                id: dismissDrag
                target: null
                // both axes: sideways drags must not reach the home screen below
                onActiveChanged: active ? root.beginDrag() : root.endDrag()
                onTranslationChanged: if (active) root.dragTo(translation.y)
            }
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
                    EnterKey.type: Qt.EnterKeyGo
                    Keys.onReturnPressed: root.activateDefault()
                    Keys.onEnterPressed: root.activateDefault()
                    Keys.onEscapePressed: root.dismiss()

                    ShellText {
                        visible: field.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Search")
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
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Clear text")
                    Accessible.ignored: field.text.length === 0
                    Accessible.onPressAction: field.text = ""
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
                text: qsTr("Cancel")
                font: Theme.body
                color: Theme.onWallpaper
                elide: Text.ElideNone
                opacity: cancelTap.pressed ? 0.5 : 1
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Cancel")
                Accessible.onPressAction: root.dismiss()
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
            // Room above the keyboard once it has risen (not the animated value, so the idle state
            // does not change shape mid-spring): a short screen shows one row of suggestions.
            readonly property real settledHeight: parent.height - y - Math.max(ShellState.keyboardHeight, Theme.safeArea.bottom)
            readonly property bool shortRoom: settledHeight < 320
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

                // Idle state (empty query): suggested apps, recent searches, settings shortcuts.
                Item {
                    id: idle
                    objectName: "idleState"
                    readonly property bool present: field.text.trim().length === 0
                    readonly property var suggestionModel: { SearchEngine.recents; return SearchEngine.suggestions(flick.shortRoom ? 4 : 8) }
                    width: parent.width
                    height: (idleColumn.height + Theme.spacing.l) * idleAppear.value
                    visible: idleAppear.value > 0.001
                    opacity: Motion.clamp(idleAppear.value, 0, 1)
                    SpringValue { id: idleAppear; preset: Motion.smooth }
                    onPresentChanged: root.springTo(idleAppear, present ? 1 : 0)
                    Component.onCompleted: idleAppear.snapTo(present ? 1 : 0)

                    Column {
                        id: idleColumn
                        width: parent.width
                        spacing: Theme.spacing.l

                        Column {
                            id: suggested
                            objectName: "suggestions"
                            visible: LiveSettings.homeSuggestions && idle.suggestionModel.length > 0   // Settings > Home Screen > Suggestions
                            readonly property var suggestionModel: idle.suggestionModel
                            width: parent.width
                            spacing: Theme.spacing.s

                            SectionHeader { text: qsTr("Suggested") }
                            Rectangle {
                                width: parent.width
                                height: sugGrid.height + 2 * Theme.spacing.m
                                radius: Theme.radius.large
                                color: Theme.tileOff
                                Grid {
                                    id: sugGrid
                                    anchors.centerIn: parent
                                    columns: 4
                                    rowSpacing: Theme.spacing.s
                                    columnSpacing: Math.max(0, (parent.width - 4 * 64 - 2 * Theme.spacing.m) / 3)
                                    Repeater {
                                        model: suggested.suggestionModel
                                        delegate: Item {
                                            id: sug
                                            required property var modelData
                                            objectName: "suggestion_" + modelData.appId
                                            width: 64
                                            height: 84
                                            Accessible.role: Accessible.Button
                                            Accessible.name: sug.modelData.title
                                            Accessible.onPressAction: root.open(sug.modelData, sugIcon)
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

                        Column {
                            id: recent
                            objectName: "recents"
                            visible: SearchEngine.recents.length > 0
                            width: parent.width
                            spacing: Theme.spacing.s

                            Item {
                                width: parent.width
                                height: recentHeader.height
                                SectionHeader { id: recentHeader; text: qsTr("Recent") }
                                ShellText {
                                    objectName: "recentsClear"
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.spacing.s
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Clear")
                                    font: Theme.footnote
                                    color: Theme.accent
                                    opacity: clearTap.pressed ? 0.5 : 1
                                    Accessible.role: Accessible.Button
                                    Accessible.name: qsTr("Clear recent searches")
                                    Accessible.onPressAction: SearchEngine.clearRecents()
                                    TapHandler { id: clearTap; onTapped: SearchEngine.clearRecents() }
                                }
                            }
                            Rectangle {
                                width: parent.width
                                height: recentColumn.height
                                radius: Theme.radius.large
                                color: Theme.tileOff
                                clip: true
                                Column {
                                    id: recentColumn
                                    width: parent.width
                                    Repeater {
                                        model: SearchEngine.recents
                                        delegate: Item {
                                            id: rec
                                            required property string modelData
                                            required property int index
                                            objectName: "recentRow"
                                            width: recentColumn.width
                                            height: 44
                                            opacity: recTap.pressed ? 0.5 : 1
                                            Accessible.role: Accessible.Button
                                            Accessible.name: rec.modelData
                                            Accessible.onPressAction: { field.text = rec.modelData; field.cursorPosition = field.text.length }
                                            Icon {
                                                id: recIcon
                                                x: Theme.spacing.l
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: "document-open-recent-symbolic"
                                                color: Theme.onWallpaperSecondary
                                                size: 17
                                            }
                                            ShellText {
                                                anchors.left: recIcon.right
                                                anchors.leftMargin: Theme.spacing.m
                                                anchors.right: parent.right
                                                anchors.rightMargin: Theme.spacing.l
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: rec.modelData
                                                font: Theme.body
                                                color: Theme.onWallpaper
                                            }
                                            Rectangle {
                                                visible: rec.index < SearchEngine.recents.length - 1
                                                anchors.bottom: parent.bottom
                                                anchors.left: parent.left
                                                anchors.leftMargin: Theme.spacing.l + 17 + Theme.spacing.m
                                                anchors.right: parent.right
                                                height: 1
                                                color: Theme.tileOff
                                            }
                                            TapHandler {
                                                id: recTap
                                                onTapped: {
                                                    field.text = rec.modelData
                                                    field.cursorPosition = field.text.length
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                    }
                }

                // Nothing but the web row matched.
                ShellText {
                    objectName: "noResults"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: field.text.trim().length > 0 && !root.results.topHit
                             && root.results.sections.length <= 1
                    text: qsTr("No Results")
                    font: Theme.title3
                    color: Theme.onWallpaperSecondary
                }

                // Result sections: persistent slots so a section fades/slides in and out
                // (spring) as the query changes instead of swapping abruptly.
                Repeater {
                    id: sectionRepeater
                    model: ["top", "calc", "apps", "settings", "contacts", "web"]
                    delegate: Item {
                        id: sec
                        required property string modelData
                        readonly property var sectionData: root.sectionById(modelData)
                        readonly property bool present: sectionData !== null
                        property var shownData: ({ id: modelData, title: "", items: [], limit: 1 })
                        property bool more: false          // "Show More" pressed
                        readonly property int cap: shownData.limit || 1
                        readonly property bool hasMore: shownData.items.length > cap
                        readonly property var visibleItems: more ? shownData.items : shownData.items.slice(0, cap)
                        // Rows are a pool that only grows: a keystroke rebinds the rows to the
                        // new results instead of destroying and creating them. Spare rows hide.
                        property int rowPool: 0
                        onVisibleItemsChanged: if (visibleItems.length > rowPool) rowPool = visibleItems.length
                        objectName: present ? "section_" + modelData : ""
                        width: column.width
                        height: (secColumn.height + Theme.spacing.l) * appear.value
                        visible: appear.value > 0.001
                        opacity: Motion.clamp(appear.value, 0, 1)
                        onSectionDataChanged: if (sectionData) shownData = sectionData
                        onPresentChanged: {
                            if (!present) more = false
                            root.springTo(appear, present ? 1 : 0)
                        }
                        Component.onCompleted: {
                            if (sectionData) shownData = sectionData
                            appear.snapTo(present ? 1 : 0)
                            if (visibleItems.length > rowPool) rowPool = visibleItems.length
                        }
                        SpringValue { id: appear; preset: Motion.smooth }

                        Column {
                            id: secColumn
                            width: parent.width
                            y: (1 - appear.value) * -10
                            spacing: Theme.spacing.s

                            Item {
                                width: parent.width
                                height: secHeader.implicitHeight
                                visible: sec.shownData.title.length > 0
                                SectionHeader { id: secHeader; text: sec.shownData.title }
                                ShellText {
                                    objectName: "showMore_" + sec.modelData
                                    visible: sec.hasMore
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.spacing.s
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: sec.more ? qsTr("Show Less") : qsTr("Show More")
                                    font: Theme.footnote
                                    color: Theme.onWallpaperSecondary
                                    opacity: moreTap.pressed ? 0.5 : 1
                                    Accessible.role: Accessible.Button
                                    Accessible.name: text
                                    Accessible.ignored: !visible
                                    Accessible.onPressAction: sec.more = !sec.more
                                    TapHandler { id: moreTap; onTapped: sec.more = !sec.more }
                                }
                            }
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
                                        model: sec.rowPool
                                        delegate: SearchRow {
                                            id: srow
                                            required property int index
                                            readonly property bool used: index < sec.visibleItems.length
                                            readonly property var modelData: used ? sec.visibleItems[index] : root.noResult
                                            visible: used
                                            result: modelData
                                            live: sec.present && used
                                            big: sec.modelData === "top"
                                            copied: root.copiedId !== "" && modelData.kind === "calc"
                                                    && modelData.id === root.copiedId
                                            query: field.text
                                            last: index === sec.visibleItems.length - 1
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
    }

    readonly property var noResult: ({ kind: "", id: "", title: "" })
    function veilTint(t1: var, t2: var, s: var): var {
        s = Math.max(s, 0.001)
        const a = t1.a + t2.a - s * t1.a * t2.a
        if (a <= 0)
            return Qt.rgba(0, 0, 0, 0)
        const k1 = t1.a * (1 - s * t2.a), k2 = t2.a
        return Qt.rgba((t1.r * k1 + t2.r * k2) / a, (t1.g * k1 + t2.g * k2) / a, (t1.b * k1 + t2.b * k2) / a, a)
    }
    function springTo(sv: var, target: var): void {
        if (ShellState.reduceMotion) sv.snapTo(target)
        else sv.animateTo(target)
    }
    function sectionById(id: var): var {
        const m = sectionModel
        for (let i = 0; i < m.length; ++i)
            if (m[i].id === id)
                return m[i]
        return null
    }
    property string copiedId: ""
    Timer { id: copiedTimer; interval: 1600; onTriggered: root.copiedId = "" }

    // Top hit first, then the engine's sections.
    readonly property var sectionModel: {
        const r = results
        const out = []
        if (r.topHit)
            out.push({ id: "top", title: "", items: [r.topHit], limit: 1 })   // spec 9.5: no header, just the row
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
    function open(row: var, item: var): void {
        if (row.kind === "app") {
            const from = item || sectionRepeater.itemAt(0) || sectionRepeater.itemAt(2)   // Enter: zoom from the top result
            if (from) {
                const r = from.mapToItem(null, 0, 0, from.width, from.height)
                ShellState.launchOrigin = Qt.rect(r.x, r.y, r.width, r.height)
            }
            ShellState.launchingAppId = row.appId
        }
        if (SearchEngine.activate(row)) {
            if (row.kind === "calc") {
                // Copied to the clipboard: confirm in place, stay open.
                copiedId = row.id
                copiedTimer.restart()
                Haptics.notification(Haptics.Success)
                return
            }
            SearchEngine.noteQuery(field.text)
            ShellState.searchOpen = false
        } else {
            Haptics.notification(Haptics.Error)
        }
    }
    // Enter: the top hit, else the first result of any section.
    function activateDefault(): void {
        const r = results
        if (r.topHit) { open(r.topHit, null); return }
        for (const s of r.sections)
            if (s.items.length > 0) { open(s.items[0], null); return }
    }
}
