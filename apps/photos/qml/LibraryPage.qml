// LibraryPage - the whole library on a timeline with three zoom levels (pinch or the control):
//   0 Years   one big collage card per year
//   1 Months  a card per month
//   2 All     every photo as a square, newest at the bottom
// Tapping a card zooms into it; pinching out / in moves one level and keeps the time you were looking at.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Page {
    id: page
    objectName: "libraryPage"
    title: selecting ? (allGrid.selectionCount === 0 ? "Select Items" : allGrid.selectionCount + " Selected") : "Library"

    property int level: 2
    property bool selecting: false
    readonly property real tabInset: KitTheme.tabBarHeight + KitTheme.safeBottom
    readonly property bool empty: Library.ready && Library.count === 0
    property string _menuPath: ""

    flickable: level === 0 ? yearsView : (level === 1 ? monthsView : allGrid)

    onSelectingChanged: {
        UiHost.tabsHidden = selecting
        if (!selecting)
            allGrid.clearSelection()
    }
    Component.onDestruction: UiHost.tabsHidden = false

    trailing: NavButton {
        objectName: "selectButton"
        visible: Library.count > 0 && page.level === 2
        text: page.selecting ? "Cancel" : "Select"
        bold: page.selecting
        onClicked: page.selecting = !page.selecting
    }

    function _centerSection() {
        if (level === 2) {
            const i = allGrid.indexAt(allGrid.width / 2, allGrid.contentY + allGrid.height / 2)
            return allModel.get(Math.max(0, i), "section") || ""
        }
        if (level === 1) {
            const i = monthsView.indexAt(monthsView.width / 2, monthsView.contentY + monthsView.height / 2)
            const m = Library.months[Math.max(0, i)]
            return m ? m.key : ""
        }
        const i = yearsView.indexAt(yearsView.width / 2, yearsView.contentY + yearsView.height / 2)
        const y = Library.years[Math.max(0, i)]
        return y ? y.key + "-01" : ""
    }
    function _monthIndex(section) {
        const ms = Library.months
        for (let i = 0; i < ms.length; ++i)
            if (ms[i].key === section)
                return i
        for (let i = 0; i < ms.length; ++i)
            if (ms[i].key.substring(0, 4) === section.substring(0, 4))
                return i
        return ms.length - 1
    }
    function _yearIndex(section) {
        const ys = Library.years
        for (let i = 0; i < ys.length; ++i)
            if (ys[i].key === section.substring(0, 4))
                return i
        return ys.length - 1
    }
    function setLevel(l, section) {
        if (l === level || l < 0 || l > 2)
            return
        const sec = section !== undefined ? section : _centerSection()
        level = l
        KitHaptics.selection()
        Qt.callLater(() => focusSection(sec))
    }
    function focusSection(sec) {
        if (level === 0) {
            const i = _yearIndex(sec)
            if (i >= 0)
                yearsView.positionViewAtIndex(i, ListView.Center)
        } else if (level === 1) {
            const i = _monthIndex(sec)
            if (i >= 0)
                monthsView.positionViewAtIndex(i, GridView.Center)
        } else {
            const m = Library.months[_monthIndex(sec)]
            const i = m ? allModel.indexOf(m.firstPath) : -1
            if (i >= 0)
                allGrid.positionViewAtIndex(i, GridView.Beginning)
        }
        _clampContent()
    }
    function _clampContent() {
        const f = flickable
        if (!f)
            return
        const lo = f.originY - f.topMargin
        const hi = f.originY + Math.max(0, f.contentHeight + f.bottomMargin - f.height)
        f.contentY = Math.max(lo, Math.min(hi, f.contentY))
    }

    // Start at the newest photos, like a timeline that ends at "now".
    function _place() {
        if (allGrid._placed || allModel.count === 0)
            return
        allGrid._placed = true
        placeTimer.start()      // after the Page's own scroll-to-top
    }
    Timer {
        id: placeTimer
        interval: 40
        onTriggered: {
            allGrid.scrollToEnd()
            for (const v of [yearsView, monthsView])
                v.contentY = Math.max(v.originY - v.topMargin, v.originY + v.contentHeight + v.bottomMargin - v.height)
        }
    }
    Component.onCompleted: _place()

    PhotoModel {
        id: allModel
        library: Library
        source: "all"
        onCountChanged: page._place()
    }

    // Pinch on All changes the column count (3 / 5 / 9 / 13), anchored under the fingers; it never
    // changes Years / Months / All (the control and the cards do that). A PinchHandler on a plain
    // Item, not a PinchArea: QQuickPinchArea declares its own `enabled`, which Qt 6.12 reports at
    // load as overriding Item.enabled.
    Item {
        id: pinchArea
        anchors.fill: parent

        PinchHandler {
            id: pinch
            objectName: "gridPinch"
            target: null
            // Like PinchArea: take the points as soon as two fingers move, so the views and
            // cells below never see a click or a drag, and keep them (no hand-over to a pager).
            dragThreshold: 2
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            // Always takes two-finger gestures (so a pinch never taps a card below), but only the
            // All level zooms.
            readonly property bool zooms: page.level === 2 && !page.selecting
            property real lastScale: 1
            property real lastTime: 0
            property real velocity: 0
            property point lastCenter
            onActiveChanged: {
                if (active) {
                    lastScale = 1
                    lastTime = Date.now()
                    velocity = 0
                    lastCenter = centroid.position
                    return
                }
                if (!zooms)
                    return
                // A pinch that rested before letting go has no velocity left.
                const v = Date.now() - lastTime > 100 ? 0 : KitMotion.clamp(velocity, -4, 4)
                allGrid.endPinch(allGrid.visualScale, v, lastCenter.x, lastCenter.y)
            }
            onActiveScaleChanged: {
                if (!active || !zooms)
                    return
                const now = Date.now(), dt = (now - lastTime) / 1000
                if (dt > 0.001) {
                    velocity = velocity * 0.4 + 0.6 * (activeScale - lastScale) / dt
                    lastScale = activeScale
                    lastTime = now
                }
                lastCenter = centroid.position
                allGrid.pinchZoom(activeScale, lastCenter.x, lastCenter.y)
            }
        }

        // ------------------------------------------------------------------ years
        ListView {
            id: yearsView
            objectName: "yearsView"
            readonly property int myLevel: 0
            anchors.fill: parent
            topMargin: page.headerHeight
            bottomMargin: page.tabInset + 56
            spacing: 3
            clip: true
            model: Library.years
            boundsBehavior: Flickable.DragAndOvershootBounds
            opacity: page.level === 0 ? 1 : 0
            scale: page.level === 0 ? 1 : 0.92
            visible: opacity > 0.01
            enabled: page.level === 0
            Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.0005 } }
            Rectangle { parent: yearsView; z: -1; anchors.fill: parent; color: KitTheme.background }
            delegate: Item {
                id: yc
                required property int index
                required property var modelData
                objectName: "yearCard" + index
                width: ListView.view.width
                height: 292
                Item {
                    anchors.fill: parent
                    clip: true
                    Image {
                        id: big
                        x: 0; y: 0; width: parent.width * 0.64 - 1.5; height: parent.height
                        source: yc.modelData.cover
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 360; sourceSize.height: 360
                    }
                    Image {
                        x: parent.width * 0.64 + 1.5; y: 0; width: parent.width * 0.36 - 1.5; height: parent.height / 2 - 1.5
                        source: yc.modelData.mosaic[0]
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 240; sourceSize.height: 240
                    }
                    Image {
                        x: parent.width * 0.64 + 1.5; y: parent.height / 2 + 1.5; width: parent.width * 0.36 - 1.5; height: parent.height / 2 - 1.5
                        source: yc.modelData.mosaic[2]
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 240; sourceSize.height: 240
                    }
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.45; color: "transparent" }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.55) }
                        }
                    }
                    Column {
                        x: KitTheme.margin
                        y: parent.height - height - KitTheme.margin
                        KitText {
                            text: yc.modelData.title
                            font: KitTheme.largeTitle
                            color: "#FFFFFF"
                        }
                        KitText {
                            text: yc.modelData.count + (yc.modelData.count === 1 ? " Photo" : " Photos")
                            font: KitTheme.subheadline
                            color: Qt.rgba(1, 1, 1, 0.85)
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: KitTheme.pressedFill
                        opacity: ycArea.pressed ? 1 : 0
                    }
                }
                MouseArea {
                    id: ycArea
                    anchors.fill: parent
                    function open() { page.setLevel(1, yc.modelData.key + "-01") }
                    onClicked: open()
                    onDoubleClicked: open()
                }
            }
        }

        // ----------------------------------------------------------------- months
        GridView {
            id: monthsView
            objectName: "monthsView"
            readonly property int myLevel: 1
            anchors.fill: parent
            topMargin: page.headerHeight
            bottomMargin: page.tabInset + 56
            cellWidth: width / 2
            cellHeight: cellWidth * 1.12
            clip: true
            model: Library.months
            boundsBehavior: Flickable.DragAndOvershootBounds
            opacity: page.level === 1 ? 1 : 0
            scale: page.level === 1 ? 1 : (page.level > 1 ? 1.08 : 0.92)
            visible: opacity > 0.01
            enabled: page.level === 1
            Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.0005 } }
            Rectangle { parent: monthsView; z: -1; anchors.fill: parent; color: KitTheme.background }
            delegate: Item {
                id: mc
                required property int index
                required property var modelData
                objectName: "monthCard" + index
                width: monthsView.cellWidth
                height: monthsView.cellHeight
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: KitTheme.radius.medium + 2
                    color: KitTheme.tertiaryFill
                    clip: true
                    scale: mcArea.pressed ? 0.97 : 1
                    Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                    Image {
                        anchors.fill: parent
                        source: mc.modelData.cover
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 360; sourceSize.height: 360
                    }
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.5; color: "transparent" }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.55) }
                        }
                    }
                    Column {
                        x: 12
                        y: parent.height - height - 10
                        width: parent.width - 24
                        KitText {
                            width: parent.width
                            text: mc.modelData.name
                            font.family: KitTheme.displayFontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: "#FFFFFF"
                        }
                        KitText {
                            width: parent.width
                            text: mc.modelData.year + "  ·  " + mc.modelData.count
                            font: KitTheme.footnote
                            color: Qt.rgba(1, 1, 1, 0.85)
                        }
                    }
                }
                MouseArea {
                    id: mcArea
                    anchors.fill: parent
                    function open() { page.setLevel(2, mc.modelData.key) }
                    onClicked: open()
                    onDoubleClicked: open()
                }
            }
        }

        // -------------------------------------------------------------------- all
        PhotoGrid {
            id: allGrid
            objectName: "allGrid"
            property bool _placed: false
            readonly property int myLevel: 2
            anchors.fill: parent
            topMargin: page.headerHeight
            bottomInset: page.tabInset + (page.selecting ? 0 : 56)
            model: allModel
            columns: 5
            Component.onCompleted: {
                const saved = Number(Library.setting("gridColumns", 5))
                if (columnLevels.indexOf(saved) >= 0)
                    columns = saved
            }
            onColumnsChangedByUser: (n) => Library.setSetting("gridColumns", n)
            onContentYChanged: page._updateSpan()
            onCountChanged: page._updateSpan()
            onColumnsChanged: page._updateSpan()
            selecting: page.selecting
            footerText: Library.count > 0 ? Library.count + (Library.count === 1 ? " Photo" : " Photos") : ""
            opacity: page.level === 2 ? 1 : 0
            scale: page.level === 2 ? 1 : 1.08
            visible: opacity > 0.01
            enabled: page.level === 2
            Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.0005 } }
            onPhotoTapped: (i, path, rect) => UiHost.viewer.open(allModel, i, allGrid, rect)
            onPhotoLongPressed: (i, path, x, y) => {
                page._menuPath = path
                menu.popupAt(x, y, [
                    { text: Library.isFavorite(path) ? "Unfavorite" : "Favorite", icon: "heart" },
                    { text: "Add to Album", icon: "folder" },
                    { text: "Share", icon: "share" },
                    { text: "Delete", icon: "trash", destructive: true }
                ])
            }
        }
    }

    EmptyState {
        objectName: "emptyLibrary"
        anchors.fill: parent
        visible: page.empty
        iconName: "camera"
        title: "No Photos Yet"
        message: "Pictures you take with Camera, or put in your Pictures folder, show up here."
    }

    // Date span of the photos on screen, e.g. "14 Oct – 28 Nov 2025" (All level only).
    property string dateSpan: ""
    function _spanText(a, b) {
        if (!a || !b)
            return ""
        if (a > b) {
            const t = a; a = b; b = t
        }
        const sameYear = a.getFullYear() === b.getFullYear()
        if (sameYear && a.getMonth() === b.getMonth() && a.getDate() === b.getDate())
            return Qt.formatDate(a, "d MMM yyyy")
        return Qt.formatDate(a, sameYear ? "d MMM" : "d MMM yyyy") + " – " + Qt.formatDate(b, "d MMM yyyy")
    }
    function _updateSpan() {
        spanTimer.restart()
    }
    Timer {
        id: spanTimer
        interval: 16
        onTriggered: {
            const g = allGrid
            if (g.count === 0) {
                page.dateSpan = ""
                return
            }
            const top = g.contentY + g.topMargin + 1
            const bottom = g.contentY + g.height - g.bottomMargin - 1
            let first = g.indexAt(1, Math.max(top, g.originY + 1))
            let last = g.indexAt(1, Math.max(top, bottom))
            if (first < 0)
                first = 0
            if (last < 0)
                last = g.count - 1
            last = Math.min(g.count - 1, last + g.columns - 1)
            page.dateSpan = page._spanText(allModel.get(first, "date"), allModel.get(last, "date"))
        }
    }
    Rectangle {
        id: spanPill
        objectName: "dateSpanPill"
        visible: page.level === 2 && !page.selecting && !page.empty && page.dateSpan !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: KitTheme.navBarHeight + 6
        z: 5
        width: spanLabel.implicitWidth + 20
        height: 24
        radius: height / 2
        color: Qt.rgba(KitTheme.chromeFill.r, KitTheme.chromeFill.g, KitTheme.chromeFill.b, 1)
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        opacity: allGrid.opacity
        KitText {
            id: spanLabel
            objectName: "dateSpan"
            anchors.centerIn: parent
            text: page.dateSpan
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }

    // Zoom level control, floating above the tab bar.
    Rectangle {
        id: levelPill
        objectName: "levelPill"
        visible: !page.selecting && !page.empty
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - page.tabInset - height - 10
        width: 252
        height: 40
        radius: 14
        color: KitTheme.chromeFill
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        SegmentedControl {
            objectName: "levelControl"
            anchors.centerIn: parent
            width: parent.width - 12
            model: ["Years", "Months", "All"]
            currentIndex: page.level
            onActivated: (i) => page.setLevel(i)
        }
    }

    SelectionBar {
        id: selBar
        objectName: "selectionBar"
        shown: page.selecting
        count: allGrid.selectionCount
        onShareClicked: actions.share(allGrid.selectedPaths())
        onAlbumClicked: actions.addToAlbum(allGrid.selectedPaths())
        onFavoriteClicked: {
            const paths = allGrid.selectedPaths()
            let allFav = true
            for (const p of paths)
                if (!Library.isFavorite(p))
                    allFav = false
            Library.setFavorites(paths, !allFav)
            KitHaptics.notification(KitHaptics.Success)
            page.selecting = false
        }
        onRemoveClicked: actions.confirmDelete(allGrid.selectedPaths())
    }

    ContextMenu {
        id: menu
        objectName: "photoMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const p = page._menuPath
            if (i === 0)
                Library.setFavorite(p, !Library.isFavorite(p))
            else if (i === 1)
                actions.addToAlbum([p])
            else if (i === 2)
                actions.share([p])
            else
                actions.confirmDelete([p])
        }
    }

    PhotoActions {
        id: actions
        anchors.fill: parent
        onTrashed: page.selecting = false
        onAlbumChosen: page.selecting = false
    }
}
