// CaptureReview - the photos and videos just taken, inside Camera: a black full-window viewer that
// grows out of the last-capture thumbnail and can be thrown back into it.
//
//   review.show()          opens on the newest capture (hero from `thumbnail`)
//   review.close()         flies back into the thumbnail
//
// * Hero: one clipped image interpolates between the thumbnail rect and the fitted rect with one
//   spring (`progress`, 0..1): (0.42, 0.90) to open, (0.42, 1.0) for Done, (0.45, 0.80) with the
//   finger's velocity after a swipe down.
// * Swipe sideways pages (newest first), pinch / double tap zooms (ReviewPhoto).
// * Drag down (not zoomed): the photo follows the finger in x and y and shrinks, the background
//   fades; release past 90 pt or faster than 500 pt/s closes, otherwise it springs back (0.40, 0.80).
// * Bottom bar: Share (placeholder), Delete (confirmation), All Photos (hidden until the shell can
//   open Photos with a file).
import QtQuick
import Tessera.Kit
import TesseraApp.Camera

Item {
    id: root
    objectName: "captureReview"

    property MediaStore store
    property Item thumbnail                // the hero flies from / to this item
    // True from show() until a close starts; `visible` also covers the closing flight.
    property bool open: false
    property var items: []                 // capture URLs, newest first
    property int index: 0
    property bool chrome: true
    property bool dragging: false
    property real dragX: 0
    property real dragY: 0
    readonly property real progress: openS.value
    readonly property url currentUrl: index >= 0 && index < items.length ? items[index] : ""
    readonly property bool currentIsVideo: store && currentUrl.toString() !== "" ? store.isVideo(currentUrl) : false
    readonly property url currentPreview: store && currentUrl.toString() !== "" ? store.previewFor(currentUrl) : ""
    readonly property bool zoomedNow: pager.currentItem ? pager.currentItem.zoomed : false
    readonly property int count: items.length
    signal closed()
    signal message(string text)

    visible: open || openS.value > 0.001
    enabled: open

    // ---- geometry of the current photo
    readonly property real aspect: heroImage.implicitWidth > 0 && heroImage.implicitHeight > 0
                                   ? heroImage.implicitWidth / heroImage.implicitHeight : 3 / 4
    readonly property real fitW: aspect > width / Math.max(1, height) ? width : height * aspect
    readonly property real fitH: aspect > width / Math.max(1, height) ? width / aspect : height
    readonly property rect origin: {
        if (!thumbnail || !thumbnail.visible && !open)
            return Qt.rect(width / 2 - 25, height - 100, 50, 50)
        const p = thumbnail.mapToItem(root, 0, 0)
        return Qt.rect(p.x, p.y, thumbnail.width, thumbnail.height)
    }
    readonly property real dragScale: 1 - KitMotion.clamp(dragY / 800, 0, 0.45)
    readonly property real dragFade: KitMotion.clamp(dragY / 260, 0, 1)
    readonly property bool heroMode: openS.running || dragging || !open

    function reload() {
        items = store ? store.captures() : []
        if (index >= items.length)
            index = Math.max(0, items.length - 1)
    }
    function show() {
        if (!store)
            return
        items = store.captures()
        if (items.length === 0)
            return
        index = 0
        dragging = false
        dragX = 0
        dragY = 0
        chrome = true
        chromeS.snapTo(1)
        release.snapTo(0)
        pager.currentIndex = 0
        pager.positionViewAtIndex(0, ListView.Beginning)
        open = true
        openS.preset = root.heroOpen
        openS.snapTo(0)
        openS.animateTo(1, 0)
    }
    // velocity: progress units per second (negative = towards the thumbnail), 0 for a tap.
    function close(velocity) {
        if (!open)
            return
        if (pager.currentItem)
            pager.currentItem.resetZoom()
        open = false
        openS.preset = velocity !== undefined && velocity !== 0 ? root.heroFlick : root.heroTap
        openS.animateTo(0, velocity !== undefined ? velocity : 0)
    }
    function toggleChrome() {
        chrome = !chrome
        chromeS.animateTo(chrome ? 1 : 0, 0)
    }
    function deleteCurrent() {
        const url = currentUrl
        if (url.toString() === "")
            return
        if (!store.remove(url)) {
            message(currentIsVideo ? "Couldn't delete video" : "Couldn't delete photo")
            KitHaptics.notification(KitHaptics.Error)
            return
        }
        KitHaptics.impact(KitHaptics.Light)
        const was = index
        reload()
        if (items.length === 0) {
            open = false
            openS.preset = root.heroTap
            openS.animateTo(0, 0)
            return
        }
        index = Math.min(was, items.length - 1)
        pager.currentIndex = index
    }

    // Local media motion tokens (a Kit request: KitMotion.heroOpen / heroFlick).
    readonly property var heroOpen: ({ response: 0.42, dampingFraction: 0.90 })
    readonly property var heroTap: ({ response: 0.42, dampingFraction: 1.0 })
    readonly property var heroFlick: ({ response: 0.45, dampingFraction: 0.80 })

    KitSpring {
        id: openS
        value: 0
        epsilon: 0.0005
        onSettled: if (!root.open && value < 0.01) {
            root.dragging = false
            root.dragX = 0
            root.dragY = 0
            root.closed()
        }
    }
    KitSpring { id: chromeS; value: 1; epsilon: 0.0005; preset: KitMotion.smooth }
    // 1 while the drag offset applies; springs to 0 when a drag is cancelled.
    KitSpring {
        id: release
        value: 0
        epsilon: 0.0005
        response: 0.40
        dampingFraction: 0.80
        onSettled: if (value < 0.01 && root.open && root.dragging) {
            root.dragging = false
            root.dragX = 0
            root.dragY = 0
        }
    }
    readonly property real _rel: dragging ? release.value : 0

    // ---- background
    Rectangle {
        id: bg
        objectName: "reviewBackground"
        anchors.fill: parent
        color: "black"
        opacity: KitMotion.clamp(openS.value, 0, 1) * (1 - root.dragFade * root._rel)
        MouseArea { anchors.fill: parent; enabled: root.visible }     // nothing below reacts
    }

    // ---- pager
    ListView {
        id: pager
        objectName: "reviewPager"
        anchors.fill: parent
        orientation: ListView.Horizontal
        model: root.items
        spacing: 20
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: 0
        preferredHighlightEnd: 0
        highlightMoveDuration: 0
        cacheBuffer: width
        boundsBehavior: Flickable.DragAndOvershootBounds
        interactive: root.open && !root.zoomedNow && !root.dragging && openS.value > 0.98
        visible: !root.heroMode
        onCurrentIndexChanged: if (root.open && currentIndex >= 0) root.index = currentIndex
        delegate: ReviewPhoto {
            required property int index
            required property var modelData
            objectName: "reviewPage" + index
            width: pager.width
            height: pager.height
            video: root.store ? root.store.isVideo(modelData) : false
            source: root.store ? root.store.previewFor(modelData) : ""
            onTapped: root.toggleChrome()
        }
    }

    // ---- hero
    Item {
        id: hero
        objectName: "reviewHero"
        visible: root.heroMode
        clip: true
        readonly property real dx: root.dragX * root._rel
        readonly property real dy: root.dragY * root._rel
        readonly property real sc: 1 + (root.dragScale - 1) * root._rel
        readonly property real tw: root.fitW * sc
        readonly property real th: root.fitH * sc
        readonly property real tx: (root.width - tw) / 2 + dx
        readonly property real ty: (root.height - th) / 2 + dy
        readonly property real p: KitMotion.clamp(openS.value, -0.2, 1.2)
        x: root.origin.x + (tx - root.origin.x) * p
        y: root.origin.y + (ty - root.origin.y) * p
        width: root.origin.width + (tw - root.origin.width) * p
        height: root.origin.height + (th - root.origin.height) * p

        Rectangle { anchors.fill: parent; color: Qt.rgba(0.16, 0.16, 0.18, 1) }
        Image {
            id: heroImage
            anchors.fill: parent
            source: root.currentPreview
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 1024
            sourceSize.height: 1024
            asynchronous: false
            cache: false
        }
    }

    // ---- swipe down to close
    DragHandler {
        id: dismissDrag
        objectName: "reviewDismissDrag"
        target: null
        xAxis.enabled: false
        enabled: root.open && !root.zoomedNow && openS.value > 0.98
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
        property real lastY: 0
        property real lastT: 0
        property real vy: 0
        onActiveChanged: {
            if (active) {
                root.dragging = true
                release.stop()
                release.snapTo(1)
                lastY = 0
                lastT = Date.now()
                vy = 0
                return
            }
            if (!root.dragging)
                return
            if (root.dragY > 90 || vy > 500) {
                // Fly into the thumbnail carrying the finger's speed: progress runs over the
                // distance between the dragged photo and the thumbnail.
                const dist = Math.max(80, hero.ty + hero.th / 2 - (root.origin.y + root.origin.height / 2))
                root.close(-Math.max(0, vy) / dist)
            } else {
                release.animateTo(0, 0)
            }
        }
        onTranslationChanged: {
            if (!active)
                return
            const now = Date.now()
            const dt = now - lastT
            if (dt > 0) {
                vy = vy * 0.4 + 0.6 * (translation.y - lastY) / dt * 1000
                lastY = translation.y
                lastT = now
            }
            const ty = translation.y
            root.dragY = ty > 0 ? ty : -KitMotion.rubberBand(-ty, 300, 0.55)
            root.dragX = translation.x
        }
    }

    // ---- chrome: top (Done, date) and bottom (Share, Delete, All Photos)
    Item {
        id: bars
        anchors.fill: parent
        opacity: KitMotion.clamp(openS.value, 0, 1) * chromeS.value * (1 - KitMotion.clamp(root.dragY / 40, 0, 1) * root._rel)
        visible: opacity > 0.01
        enabled: root.open && chromeS.value > 0.5

        Rectangle {
            id: topBar
            objectName: "reviewTopBar"
            width: parent.width
            height: 52
            color: Qt.rgba(0, 0, 0, 0.55)
            Item {
                id: doneButton
                objectName: "reviewDone"
                width: doneText.implicitWidth + 32
                height: 44
                anchors.verticalCenter: parent.verticalCenter
                Accessible.role: Accessible.Button
                Accessible.name: "Done"
                Text {
                    id: doneText
                    anchors.centerIn: parent
                    text: "Done"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: Math.min(KitTheme.body.pixelSize, 17 * 1.3)
                    font.weight: Font.DemiBold
                    color: KitTheme.yellow
                    opacity: doneTouch.pressed ? 0.5 : 1
                }
                MouseArea { id: doneTouch; anchors.fill: parent; onClicked: root.close() }
            }
            Column {
                anchors.centerIn: parent
                Text {
                    objectName: "reviewTitle"
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property date when: root.store && root.currentUrl.toString() !== "" ? root.store.capturedAt(root.currentUrl) : new Date(0)
                    text: root.currentUrl.toString() === "" ? "" : Qt.formatDate(when, "d MMMM yyyy")
                    font.family: KitTheme.fontFamily
                    font.pixelSize: Math.min(KitTheme.subheadline.pixelSize, 15 * 1.3)
                    font.weight: Font.DemiBold
                    color: "white"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property date when: root.store && root.currentUrl.toString() !== "" ? root.store.capturedAt(root.currentUrl) : new Date(0)
                    text: root.currentUrl.toString() === "" ? "" : Qt.formatTime(when, "HH:mm")
                    font.family: KitTheme.fontFamily
                    font.pixelSize: Math.min(KitTheme.caption1.pixelSize, 12 * 1.3)
                    color: Qt.rgba(1, 1, 1, 0.6)
                }
            }
        }

        Rectangle {
            id: bottomBar
            objectName: "reviewBottomBar"
            y: parent.height - height
            width: parent.width
            height: 49 + KitTheme.safeBottom
            color: Qt.rgba(0, 0, 0, 0.55)

            component BarButton: Item {
                id: bb
                property string iconName
                property string iconPath
                property color tint: "white"
                property string label
                signal clicked()
                width: 64
                height: 49
                Accessible.role: Accessible.Button
                Accessible.name: label
                opacity: bbTouch.pressed ? 0.45 : 1
                KitIcon {
                    anchors.centerIn: parent
                    name: bb.iconName
                    path: bb.iconPath
                    size: 24
                    color: bb.tint
                }
                MouseArea {
                    id: bbTouch
                    anchors.fill: parent
                    property double last: 0
                    function fire() {
                        const now = Date.now()
                        if (now - last < 350)
                            return
                        last = now
                        bb.clicked()
                    }
                    onClicked: fire()
                    onDoubleClicked: fire()
                }
            }

            BarButton {
                objectName: "reviewShare"
                x: 12
                iconName: "share"
                label: "Share"
                onClicked: root.message("Sharing is not available yet")
            }
            // Opens Tessera Photos once the shell can launch an app with a file (core request 2).
            Rectangle {
                objectName: "reviewAllPhotos"
                visible: false
                anchors.horizontalCenter: parent.horizontalCenter
                y: (49 - height) / 2
                width: allText.implicitWidth + 24
                height: 30
                radius: 15
                color: Qt.rgba(1, 1, 1, 0.16)
                Text { id: allText; anchors.centerIn: parent; text: "All Photos"; color: "white"; font: KitTheme.footnote }
                MouseArea { anchors.fill: parent; onClicked: root.store.openInPhotos(root.currentUrl) }
            }
            BarButton {
                objectName: "reviewDelete"
                x: parent.width - width - 12
                iconName: "trash"
                label: "Delete"
                tint: KitTheme.red
                onClicked: deleteSheet.present()
            }
        }
    }

    ActionSheet {
        id: deleteSheet
        objectName: "reviewDeleteSheet"
        anchors.fill: parent
        message: root.currentIsVideo ? "This video will be deleted." : "This photo will be deleted."
        actions: [{ text: root.currentIsVideo ? "Delete Video" : "Delete Photo", destructive: true }]
        onTriggered: (i) => { if (i === 0) root.deleteCurrent() }
    }

    // The library changed under us (a new capture finished processing): keep the list fresh.
    Connections {
        target: root.store
        enabled: root.open
        function onLatestChanged() { root.reload() }
    }
}
