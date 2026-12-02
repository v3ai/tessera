// PhotoViewer - full-screen viewer that flies out of (and back into) the grid cell.
//
//   UiHost.viewer.open(model, index, grid, cellRectInWindow)
//
// * The photo is a "hero": a clipped image that interpolates between the cell rectangle and the
//   fitted full-screen rectangle with one spring (`open`, 0..1).
// * Swipe sideways to change photo (ListView with snapping), pinch / double tap to zoom (ZoomPhoto).
// * Drag down (not zoomed): the photo follows the finger and shrinks, the background fades; on release
//   it either springs back or flies into its grid cell with the finger's velocity.
// * Tap toggles the bars; bottom bar: share, favourite, info, delete; top bar: back, date, Edit.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Item {
    id: root
    objectName: "viewer"
    visible: openS.value > 0.001 || closing

    // ---- state
    property var model: null
    property var source: null           // the PhotoGrid the photo came from (cellRect)
    property int index: 0
    property rect origin: Qt.rect(0, 0, 0, 0)
    property bool originValid: false
    property bool closing: false
    property bool dragging: false
    property real dragX: 0
    property real dragY: 0
    property bool chrome: true
    readonly property bool isOpen: visible && !closing
    readonly property bool deletedMode: model ? model.source === "deleted" : false
    readonly property bool editing: editor.active
    readonly property bool zoomedNow: pager.currentItem ? pager.currentItem.zoomed : false
    readonly property int _rev: Library.revision
    readonly property string curPath: model && index >= 0 && index < model.count ? model.pathAt(index) : ""
    readonly property real openProgress: openS.value

    // ---- derived geometry
    readonly property real _aspect: {
        if (_rev < 0 || !model || curPath === "")
            return 1
        const w = model.get(index, "photoWidth"), h = model.get(index, "photoHeight")
        return w > 0 && h > 0 ? w / h : 1
    }
    readonly property real fitW: _aspect > width / Math.max(1, height) ? width : height * _aspect
    readonly property real fitH: _aspect > width / Math.max(1, height) ? width / _aspect : height
    readonly property real dragScale: 1 - 0.38 * KitMotion.clamp(dragY / (height * 0.55), 0, 1)
    readonly property real dragFade: KitMotion.clamp(dragY / (height * 0.4), 0, 1)
    readonly property bool heroMode: openS.running || dragging || release.running || closing
    readonly property string curThumb: { return (_rev >= 0 && model && curPath !== "" ? model.get(index, "thumb") : "") || "" }
    readonly property string curImage: { return (_rev >= 0 && model && curPath !== "" ? model.get(index, "image") : "") || "" }

    function open(m, i, src, rect) {
        model = m
        source = src
        index = i
        origin = rect
        originValid = true
        closing = false
        dragging = false
        dragX = 0
        dragY = 0
        chrome = true
        chromeSpring.snapTo(1)
        pager.currentIndex = i
        pager.positionViewAtIndex(i, ListView.SnapPosition)
        UiHost.hiddenPath = curPath
        UiHost.tabsHidden = true
        openS.snapTo(0)
        openS.animateTo(1, 0)
        KitHaptics.impact(KitHaptics.Light)
    }
    function close() {
        if (closing || !visible)
            return
        if (pager.currentItem)
            pager.currentItem.resetZoom()
        const r = source && source.cellRect ? source.cellRect(index) : null
        if (r) {
            origin = r
            originValid = true
        } else {
            originValid = false
        }
        closing = true
        openS.animateTo(0, 0)
    }
    function _finish() {
        closing = false
        dragging = false
        dragX = 0
        dragY = 0
        UiHost.hiddenPath = ""
        UiHost.tabsHidden = false
        model = null
        source = null
    }
    function toggleChrome() {
        chrome = !chrome
        chromeSpring.animateTo(chrome ? 1 : 0, 0)
    }
    function _afterRemoval() {
        if (!model || model.count === 0)
            _finish()
    }

    KitSpring {
        id: openS
        value: 0
        response: 0.44
        dampingFraction: 0.84
        epsilon: 0.0005
        onSettled: if (root.closing && value < 0.01) root._finish()
    }
    KitSpring {
        id: chromeSpring
        value: 1
        epsilon: 0.0005
        preset: KitMotion.smooth
    }
    // 1 while a drag offset is applied; springs to 0 when a drag is cancelled.
    KitSpring {
        id: release
        value: 0
        epsilon: 0.0005
        response: 0.4
        dampingFraction: 0.8
        onSettled: if (value < 0.01 && !root.closing && root.dragging) {
            root.dragging = false
            root.dragX = 0
            root.dragY = 0
        }
    }
    readonly property real _rel: dragging ? release.value : 0

    // ------------------------------------------------------------ background
    Rectangle {
        id: bg
        objectName: "viewerBackground"
        anchors.fill: parent
        color: KitTheme.background
        opacity: KitMotion.clamp(openS.value, 0, 1) * (1 - root.dragFade * root._rel)
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: 1 - chromeSpring.value
        }
        MouseArea {      // swallow touches so nothing below reacts
            anchors.fill: parent
            enabled: root.visible
        }
    }

    // ------------------------------------------------------------------ pager
    ListView {
        id: pager
        objectName: "viewerPager"
        anchors.fill: parent
        orientation: ListView.Horizontal
        model: root.model
        spacing: 24
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: 0
        preferredHighlightEnd: 0
        highlightMoveDuration: 0
        cacheBuffer: width
        boundsBehavior: Flickable.DragAndOvershootBounds
        interactive: !root.zoomedNow && !root.dragging && root.openProgress > 0.98 && !root.closing && !root.editing
        visible: !root.heroMode
        clip: false
        onCurrentIndexChanged: {
            if (root.model && currentIndex >= 0 && root.visible) {
                root.index = currentIndex
                UiHost.hiddenPath = root.curPath
            }
        }
        delegate: ZoomPhoto {
            required property int index
            required property var model
            objectName: "viewerPage" + index
            width: pager.width
            height: pager.height
            source: model.image
            thumb: model.thumb
            photoWidth: model.photoWidth
            photoHeight: model.photoHeight
            onTapped: root.toggleChrome()
        }
    }

    // ------------------------------------------------------------------- hero
    Item {
        id: hero
        objectName: "viewerHero"
        visible: root.heroMode
        clip: true
        readonly property real dx: root.dragX * root._rel
        readonly property real dy: root.dragY * root._rel
        readonly property real sc: 1 + (root.dragScale - 1) * root._rel
        // The fitted, finger-driven rectangle ...
        readonly property real tw: root.fitW * sc
        readonly property real th: root.fitH * sc
        readonly property real tx: (root.width - tw) / 2 + dx
        readonly property real ty: (root.height - th) / 2 + dy
        // ... and the cell the photo came from (a shrunken copy of the target when there is none).
        readonly property real ox: root.originValid ? root.origin.x : tx + tw * 0.1
        readonly property real oy: root.originValid ? root.origin.y : ty + th * 0.1
        readonly property real ow: root.originValid ? root.origin.width : tw * 0.8
        readonly property real oh: root.originValid ? root.origin.height : th * 0.8
        readonly property real p: KitMotion.clamp(openS.value, -0.2, 1.2)
        x: ox + (tx - ox) * p
        y: oy + (ty - oy) * p
        width: ow + (tw - ow) * p
        height: oh + (th - oh) * p
        opacity: root.originValid ? 1 : KitMotion.clamp(openS.value * 1.5, 0, 1)

        Rectangle {
            anchors.fill: parent
            color: KitTheme.tertiaryFill
        }
        Image {
            anchors.fill: parent
            source: root.curThumb
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: UiHost.thumbSize      // the grid's decoded thumbnail, from the cache
            sourceSize.height: UiHost.thumbSize
            asynchronous: false
        }
        Image {
            anchors.fill: parent
            source: root.curImage
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 2048
            sourceSize.height: 2048
            asynchronous: true
        }
    }

    // ------------------------------------------------------------ dismiss drag
    DragHandler {
        id: dismissDrag
        objectName: "dismissDrag"
        target: null
        xAxis.enabled: false
        enabled: root.visible && !root.zoomedNow && !root.closing && root.openProgress > 0.98 && !root.editing
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
        onActiveChanged: {
            if (active) {
                root.dragging = true
                release.stop()
                release.snapTo(1)
                return
            }
            if (!root.dragging)
                return
            const vy = centroid.velocity.y
            if (root.dragY > 120 || vy > 900) {
                // Fly into the cell: continue from where the finger let go.
                root.close()
            } else {
                KitHaptics.selection()
                release.animateTo(0, 0)
            }
        }
        onTranslationChanged: {
            if (!active)
                return
            const ty = translation.y
            root.dragY = ty > 0 ? ty : -KitMotion.rubberBand(-ty, 300)
            root.dragX = centroid.scenePosition.x - centroid.scenePressPosition.x
        }
    }

    // ------------------------------------------------------------------- bars
    Item {
        id: bars
        anchors.fill: parent
        opacity: KitMotion.clamp(openS.value, 0, 1) * chromeSpring.value * (1 - KitMotion.clamp(root.dragFade * 4, 0, 1) * root._rel)
        visible: opacity > 0.01 && !root.editing
        enabled: chromeSpring.value > 0.5 && !root.closing

        Rectangle {
            id: topBar
            objectName: "viewerTopBar"
            width: parent.width
            // The bar's fill reaches under the status bar; its items sit below it.
            height: KitTheme.safeTop + KitTheme.navBarHeight
            color: KitTheme.chromeFill
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
            NavButton {
                objectName: "viewerBack"
                x: KitTheme.spacing.xs
                y: KitTheme.safeTop
                iconName: "chevron-left"
                text: "Back"
                onClicked: root.close()
            }
            Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: KitTheme.safeTop / 2
                KitText {
                    objectName: "viewerTitle"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        const d = root._rev >= 0 && root.curPath !== "" ? root.model.get(root.index, root.deletedMode ? "deletedAt" : "date") : undefined
                        return d ? Library.dayLabel(d) : ""
                    }
                    font: KitTheme.headline
                }
                KitText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        const d = root._rev >= 0 && root.curPath !== "" ? root.model.get(root.index, "date") : undefined
                        if (!d)
                            return ""
                        return root.deletedMode ? Library.daysLeft(root.curPath) + " days left" : Library.timeLabel(d)
                    }
                    font: KitTheme.caption1
                    color: KitTheme.secondaryLabel
                }
            }
            NavButton {
                objectName: "viewerEdit"
                y: KitTheme.safeTop
                anchors.right: parent.right
                anchors.rightMargin: KitTheme.spacing.xs
                visible: !root.deletedMode
                text: "Edit"
                onClicked: editor.begin(root.curPath)
            }
        }

        Rectangle {
            id: bottomBar
            objectName: "viewerBottomBar"
            y: parent.height - height
            width: parent.width
            height: KitTheme.tabBarHeight + KitTheme.safeBottom
            color: KitTheme.chromeFill
            Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }

            component BarIcon: Item {
                id: bi
                property string iconName
                property bool destructive: false
                property bool lit: false
                property string label: ""
                signal clicked()
                property string accessibleName
                Accessible.role: Accessible.Button
                Accessible.name: accessibleName !== "" ? accessibleName : label
                Accessible.checked: lit
                Accessible.onPressAction: bi.clicked()
                width: parent ? parent.width / parent.children.length : 0
                height: KitTheme.tabBarHeight
                opacity: ba.pressed ? 0.45 : 1
                KitIcon {
                    id: icon
                    anchors.centerIn: parent
                    name: bi.iconName
                    size: 26
                    filled: bi.lit
                    color: bi.destructive ? KitTheme.red : (bi.lit ? KitTheme.pink : KitTheme.accent)
                                    }
                MouseArea {
                    id: ba
                    anchors.fill: parent
                    // A quick second tap can arrive as click + double click: fire once.
                    property double last: 0
                    function fire() {
                        const now = Date.now()
                        if (now - last < 350)
                            return
                        last = now
                        bi.clicked()
                    }
                    onClicked: fire()
                    onDoubleClicked: fire()
                }
            }

            Row {
                id: bottomRow
                visible: !root.deletedMode
                width: parent.width
                height: KitTheme.tabBarHeight
                BarIcon { objectName: "viewerShare"; accessibleName: qsTr("Share"); iconName: "share"; onClicked: actions.share([root.curPath]) }
                BarIcon {
                    id: favButton
                    objectName: "viewerFavorite"
                    accessibleName: qsTr("Favorite")
                    iconName: "heart"
                    lit: root._rev >= 0 && root.curPath !== "" && Library.isFavorite(root.curPath)
                    onClicked: {
                        
                        Library.setFavorite(root.curPath, !Library.isFavorite(root.curPath))
                        KitHaptics.impact(KitHaptics.Light)
                        favPop.restart()
                    }
                    SequentialAnimation {
                        id: favPop
                        NumberAnimation { target: favButton; property: "scale"; to: 1.28; duration: 90 }
                        NumberAnimation { target: favButton; property: "scale"; to: 1; duration: 160; easing.type: Easing.OutBack }
                    }
                }
                BarIcon { objectName: "viewerInfo"; accessibleName: qsTr("Info"); iconName: "info"; onClicked: root._showInfo() }
                BarIcon { objectName: "viewerDelete"; accessibleName: qsTr("Delete"); iconName: "trash"; destructive: true; onClicked: actions.confirmDelete([root.curPath]) }
            }
            Row {
                visible: root.deletedMode
                width: parent.width
                height: KitTheme.tabBarHeight
                BarIcon {
                    objectName: "viewerRecover"
                    accessibleName: qsTr("Recover")
                    iconName: "refresh"
                    onClicked: { Library.restore([root.curPath]); root._afterRemoval() }
                }
                BarIcon { objectName: "viewerPurge"; accessibleName: qsTr("Delete permanently"); iconName: "trash"; destructive: true; onClicked: actions.confirmPurge([root.curPath]) }
            }
        }
    }

    // ------------------------------------------------------------------- info
    property var _info: ({})
    function _showInfo() {
        _info = Library.info(curPath)
        infoSheet.present("medium")
    }
    Sheet {
        id: infoSheet
        objectName: "infoSheet"
        anchors.fill: parent
        title: "Info"
        trailing: NavButton {
            text: "Done"
            bold: true
            onClicked: infoSheet.dismiss()
        }
        InsetGroupedList {
            anchors.fill: parent
            ListSection {
                ListRow { selectable: false; title: "Name"; value: root._info.name !== undefined ? root._info.name : "" }
                ListRow { selectable: false; title: "Date"; value: root._info.date !== undefined ? Library.dayLabel(root._info.date) + ", " + Library.timeLabel(root._info.date) : "" }
                ListRow { selectable: false; title: "Size"; value: root._info.width !== undefined ? root._info.width + " × " + root._info.height + "  ·  " + root._info.megapixels + " MP" : "" }
                ListRow { selectable: false; title: "File"; value: root._info.sizeText !== undefined ? root._info.sizeText : "" }
                ListRow { selectable: false; title: "Folder"; value: root._info.folder !== undefined ? root._info.folder : "" }
                ListRow { selectable: false; title: "Edited"; value: root._info.edited ? "Yes" : "No" }
            }
        }
    }

    PhotoActions {
        id: actions
        objectName: "viewerActions"
        anchors.fill: parent
        onTrashed: root._afterRemoval()
    }

    PhotoEditor {
        id: editor
        objectName: "photoEditor"
        anchors.fill: parent
        z: 20
    }
}
