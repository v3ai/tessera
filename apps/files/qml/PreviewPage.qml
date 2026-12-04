import QtQuick
import Tessera.Kit

// Quick look (4.8): images (pinch, double tap, swipe to the neighbours in the folder's sort order,
// drag down to dismiss, tap to hide the chrome on black), text, PDF pages (QtPdf or pdftoppm);
// anything else shows a card with an "Open With…" button (OpenWithSheet: the installed apps for the
// file type, or xdg-open); AppImages also get "Install App" (AppImageApps).
// Opened from a thumbnail (`originRect`, stack coordinates) the image zooms out of it and back.
Page {
    id: page
    objectName: "previewPage"
    property string path
    property string kind: "other"
    property rect originRect: Qt.rect(0, 0, 0, 0)
    property bool chromeHidden: false
    readonly property color viewerBlack: "#000000"         // the spec's black viewer background (no Kit token)
    property real bottomInset: 0
    readonly property bool hidesTabBar: true               // full-screen viewer
    readonly property var meta: FilesBackend.fileInfo(path)
    property var text: ({ "ok": false, "text": "", "truncated": false })
    readonly property int pdfPages: kind === "pdf" ? FilesBackend.pdfPageCount(path) : 0      // QtPdf builds
    property var pdfImages: []              // pages rendered by the external renderer (no QtPdf)
    property bool pdfRendering: false
    readonly property int pdfCount: pdfPages > 0 ? pdfPages : pdfImages.length
    readonly property string mode: kind === "image" ? "image"
                                 : (kind === "text" && text.ok ? "text"
                                 : (pdfCount > 0 ? "pdf" : (pdfRendering ? "loading" : "card")))

    title: FilesBackend.baseName(path)
    largeTitle: false
    // The viewer draws its own background (it fades during zoom and drag-down).
    backgroundColor: mode === "image" ? "transparent" : KitTheme.groupedBackground

    Component.onCompleted: {
        if (kind === "text")
            text = FilesBackend.readText(path)
        else if (kind === "pdf" && pdfPages === 0)
            pdfRendering = FilesBackend.renderPdf(path, 900)
        for (let i = 0; i < children.length; ++i)
            if (children[i].objectName === "navBar")
                _navBar = children[i]
        if (zooming) {
            zoom = 0                        // jump to the cell, then spring out of it
            _zoomAnimated = true
            zoom = 1
        }
    }

    // ---- chrome: the nav bar and the bottom toolbar fade together (0.2 s feel, snappy spring)
    property Item _navBar: null
    property real chromeOpacity: chromeHidden || zoom < 0.98 ? 0 : 1
    Behavior on chromeOpacity { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.002 } }
    Binding { target: page._navBar; property: "opacity"; value: page.chromeOpacity; when: page._navBar !== null }
    Binding { target: page._navBar; property: "visible"; value: page.chromeOpacity > 0.01; when: page._navBar !== null }
    function toggleChrome() {
        chromeHidden = !chromeHidden
    }

    // ---- neighbours: images of the same folder in the current sort order
    FolderModel {
        id: siblingsModel
        path: FilesBackend.parentOf(page.path)
        sortKey: FilesBackend.sortKey
        ascending: FilesBackend.ascending
        showHidden: FilesBackend.showHidden
    }
    readonly property var siblings: {
        const out = []
        for (let i = 0; i < siblingsModel.count; ++i) {
            const r = siblingsModel.get(i)
            if (r.kind === "image")
                out.push(r.path)
        }
        return out
    }
    readonly property int siblingIndex: siblings.indexOf(path)
    function neighbour(dir) {
        const i = siblingIndex + dir
        return siblingIndex >= 0 && i >= 0 && i < siblings.length ? siblings[i] : ""
    }

    // ---- zoom from / to the cell
    readonly property bool zooming: originRect.width > 0 && kind === "image"
    property real zoom: 1                   // 0 = at the cell, 1 = full screen
    property bool _zoomAnimated: false
    property bool _closing: false
    Behavior on zoom { enabled: page._zoomAnimated; KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.002 } }
    onZoomChanged: if (_closing && zoom < 0.02 && stack) { _closing = false; stack.pop() }
    function dismiss() {
        if (zooming) {
            _closing = true
            zoom = 0
        } else if (stack) {
            stack.pop()
        }
    }

    // ---- gesture state
    property real swipeX: 0                 // horizontal paging offset
    property real dragDown: 0               // vertical dismiss offset
    property bool _settling: false
    Behavior on swipeX { enabled: !pager.active && !page._jump; KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.05 } }
    Behavior on dragDown { enabled: !pager.active; KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.05 } }
    property bool _jump: false
    function go(dir) {
        const next = neighbour(dir)
        if (next === "")
            return false
        resetZoom()
        _jump = true
        swipeX = swipeX + dir * imageBox.width
        path = next
        _jump = false
        swipeX = 0
        KitHaptics.selection()
        return true
    }
    Connections {
        target: FilesBackend
        function onPdfRendered(p, pages) {
            if (p !== page.path)
                return
            page.pdfImages = pages
            page.pdfRendering = false
        }
    }

    trailing: NavButton {
        objectName: "previewMore"
        iconName: "ellipsis"
        onClicked: previewMenu.popupAt(page.width - 24, page.barBottom + 8)
    }
    function openWith() {
        openWithSheet.show(page.path)
    }

    // ---- AppImages: "Install App" through tessera-appimage (the app then shows on the Home Screen)
    readonly property bool isAppImage: AppImageApps.isAppImage(path)
    readonly property var appImageInfo: isAppImage ? AppImageApps.info(path) : ({})
    readonly property bool appImageRuns: appImageInfo.compatible === true
    property string installResult: ""        // "" | "installed" | "failed" (for this page's file)
    property string installMessage: ""
    function installApp() {
        installResult = ""
        installMessage = ""
        if (!AppImageApps.install(page.path)) {
            toast.show(AppImageApps.statusText !== "" ? AppImageApps.statusText : "Another app is being installed")
            return
        }
        KitHaptics.selection()
    }
    Connections {
        target: AppImageApps
        function onInstallFinished(p, ok, message, appName) {
            if (p !== page.path)
                return
            page.installResult = ok ? "installed" : "failed"
            page.installMessage = message
            KitHaptics.notification(ok ? KitHaptics.Success : KitHaptics.Error)
            toast.show(ok ? message : "Not installed: " + message)
        }
    }
    function deleteCurrent() {
        const gone = page.path
        const next = page.neighbour(1) !== "" ? page.neighbour(1) : page.neighbour(-1)
        if (FilesBackend.trash([gone]) !== "")
            return
        KitHaptics.notification(KitHaptics.Success)
        if (next !== "") page.path = next
        else if (page.stack) page.stack.pop()
    }

    // ---- image ----
    Item {
        id: imageBox
        objectName: "imageBox"
        anchors.fill: parent
        visible: page.mode === "image"
        // Horizontal drags page between images (and pan a zoomed one): keep the stack's
        // content back swipe off the viewer; the left-edge swipe still goes back.
        KitGesture.claimsHorizontal: visible
        // While zooming the page stays put although the stack slides it in.
        transform: Translate { x: page.zooming ? -page.x : 0 }
        readonly property real downProgress: Math.min(1, page.dragDown / 300)
        Rectangle {
            objectName: "viewerBackground"
            anchors.fill: parent
            color: page.chromeHidden ? page.viewerBlack : KitTheme.background
            opacity: page.zoom * (1 - imageBox.downProgress)
        }
        DragHandler {
            id: pager
            objectName: "pager"
            target: null
            enabled: img.scale <= 1.02 && page.zoom > 0.98
            property string axis: ""
            onActiveChanged: {
                if (active) {
                    axis = ""
                    return
                }
                const vx = centroid.velocity.x, vy = centroid.velocity.y
                if (axis === "x") {
                    const dir = page.swipeX < 0 ? 1 : -1
                    if ((Math.abs(page.swipeX) > imageBox.width / 2 || Math.abs(vx) > 500) && Math.sign(vx || -dir) === -dir && page.go(dir))
                        return
                    page.swipeX = 0
                } else if (axis === "y") {
                    if (page.dragDown > 120 || vy > 800) {
                        page.dismiss()
                        if (page.zooming)
                            page.dragDown = 0
                        return
                    }
                    page.dragDown = 0
                }
            }
            onTranslationChanged: {
                if (axis === "") {
                    if (Math.abs(translation.x) > 10 && Math.abs(translation.x) > Math.abs(translation.y))
                        axis = "x"
                    else if (translation.y > 10 && translation.y > Math.abs(translation.x))
                        axis = "y"
                    else
                        return
                }
                if (axis === "x") {
                    const t = translation.x
                    const blocked = page.neighbour(t < 0 ? 1 : -1) === ""
                    page.swipeX = blocked ? t * 0.5 : t           // rubber band at the ends
                } else {
                    page.dragDown = Math.max(0, translation.y)
                }
            }
        }
        // Single tap: chrome; double tap: zoom (the single tap waits for a possible second one).
        Timer { id: singleTap; interval: 260; onTriggered: page.toggleChrome() }
        TapHandler {
            onTapped: singleTap.restart()
            onDoubleTapped: { singleTap.stop(); img.scale > 1.02 ? page.resetZoom() : (img.scale = 2.5) }
        }
        Item {
            id: stage
            readonly property real fullY: page.headerHeight
            readonly property real fullH: imageBox.height - page.headerHeight - KitTheme.safeBottom
            y: fullY
            width: parent.width
            height: fullH
            // Zoom from the cell: scale and move the stage between the cell rect and full screen.
            readonly property real zs: page.zooming ? page.originRect.width / width + (1 - page.originRect.width / width) * page.zoom : 1
            readonly property real downScale: 1 - 0.4 * imageBox.downProgress
            transform: [
                Scale { origin.x: stage.width / 2; origin.y: stage.height / 2; xScale: stage.zs * stage.downScale; yScale: stage.zs * stage.downScale },
                Translate {
                    x: page.swipeX + (page.zooming ? (1 - page.zoom) * (page.originRect.x + page.originRect.width / 2 - stage.width / 2) : 0)
                    y: page.dragDown * 0.8 + (page.zooming ? (1 - page.zoom) * (page.originRect.y + page.originRect.height / 2 - stage.fullY - stage.height / 2) : 0)
                }
            ]
            Image {
                id: img
                objectName: "previewImage"
                width: stage.width
                height: stage.height
                source: page.mode === "image" ? FilesBackend.fileUrl(page.path) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                sourceSize.width: 2048
                sourceSize.height: 2048
                transformOrigin: Item.Center
                PinchHandler {
                    id: pinch
                    target: img
                    minimumRotation: 0
                    maximumRotation: 0
                    minimumScale: 1
                    maximumScale: 6
                    onActiveChanged: if (!active && img.scale < 1.02) page.resetZoom()
                }
                DragHandler {
                    target: img
                    enabled: img.scale > 1.02
                }
                Behavior on scale { enabled: !pinch.active; KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
                Behavior on x { enabled: !pinch.active; KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.05 } }
                Behavior on y { enabled: !pinch.active; KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.05 } }
            }
            Spinner { anchors.centerIn: parent; visible: img.status === Image.Loading }
        }
    }
    function resetZoom() {
        img.scale = 1
        img.x = 0
        img.y = 0
    }

    // ---- text ----
    Flickable {
        id: textFlick
        objectName: "textFlick"
        anchors.fill: parent
        visible: page.mode === "text"
        contentWidth: width
        contentHeight: body.height + page.headerHeight + 2 * KitTheme.margin + KitTheme.safeBottom
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        clip: true
        Column {
            id: body
            y: KitTheme.margin
            x: KitTheme.margin
            width: parent.width - 2 * KitTheme.margin
            spacing: KitTheme.spacing.m
            KitText {
                objectName: "previewText"
                width: parent.width
                text: page.text.text
                font.family: page.path.toLowerCase().endsWith(".md") || page.path.toLowerCase().endsWith(".txt") ? KitTheme.fontFamily : "monospace"
                font.pixelSize: 15
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                lineHeight: 1.25
            }
            KitText {
                visible: page.text.truncated
                width: parent.width
                text: "Only the beginning is shown. Open the file in another app to see all of it."
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }
    }

    // ---- pdf ----
    ListView {
        id: pdfView
        objectName: "pdfView"
        anchors.fill: parent
        visible: page.mode === "pdf"
        clip: true
        spacing: KitTheme.spacing.m
        topMargin: page.headerHeight + KitTheme.spacing.m
        bottomMargin: KitTheme.safeBottom + KitTheme.margin
        model: page.mode === "pdf" ? page.pdfCount : 0
        boundsBehavior: Flickable.DragAndOvershootBounds
        delegate: Item {
            required property int index
            width: pdfView.width
            height: img.implicitHeight > 0 ? (pdfView.width - 2 * KitTheme.margin) * img.implicitHeight / Math.max(1, img.implicitWidth) : 400
            Image {
                id: img
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                height: parent.height
                objectName: "pdfPageImage"
                source: page.pdfImages.length > 0 ? page.pdfImages[parent.index] : FilesBackend.pdfPage(page.path, parent.index, 900)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
            }
        }
    }

    Spinner {
        objectName: "pdfSpinner"
        anchors.centerIn: parent
        visible: page.mode === "loading"
    }

    // ---- fallback card ----
    Item {
        id: card
        objectName: "previewCard"
        anchors.fill: parent
        visible: page.mode === "card"
        Column {
            anchors.centerIn: parent
            width: parent.width - 4 * KitTheme.margin
            spacing: KitTheme.spacing.m
            FileGlyph {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 120
                height: 120
                kind: page.kind
                iconName: page.meta.kind !== undefined ? (page.kind === "folder" ? "folder" : "copy") : "copy"
                colorName: page.kind === "pdf" ? "red" : (page.kind === "audio" ? "pink" : (page.kind === "video" ? "purple" : (page.kind === "app" ? "indigo" : "teal")))
            }
            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: page.meta.name !== undefined ? page.meta.name : page.title
                font: KitTheme.title3
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 3
            }
            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: (page.isAppImage ? "App (AppImage)" : (page.meta.kindLabel !== undefined ? page.meta.kindLabel : "")) + (page.meta.sizeText !== undefined ? " · " + page.meta.sizeText : "")
                color: KitTheme.secondaryLabel
            }
            KitText {
                visible: page.kind === "pdf"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "There is no PDF renderer on this phone. Use Open With… to read it in another app."
                color: KitTheme.secondaryLabel
                font: KitTheme.footnote
                wrapMode: Text.WordWrap
            }
            // AppImage: install it (progress while it unpacks, then the result).
            Column {
                objectName: "appImageBox"
                visible: page.isAppImage
                width: parent.width
                spacing: KitTheme.spacing.m
                KitButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    objectName: "installAppButton"
                    text: page.installResult === "installed" ? "Installed" : "Install App"
                    visible: !AppImageApps.installing
                    enabled: AppImageApps.canInstall && page.appImageRuns && page.installResult !== "installed"
                    onClicked: page.installApp()
                }
                Row {
                    objectName: "installProgress"
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: AppImageApps.installing
                    spacing: KitTheme.spacing.s
                    ProgressRing { size: 22; indeterminate: true; anchors.verticalCenter: parent.verticalCenter }
                    KitText { text: "Installing…"; color: KitTheme.secondaryLabel; anchors.verticalCenter: parent.verticalCenter }
                }
                KitText {
                    objectName: "installStatus"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: text !== ""
                    text: page.installResult !== "" ? page.installMessage
                                                    : (!AppImageApps.available ? AppImageApps.statusText
                                                       : (page.appImageRuns || !page.isAppImage ? "" : (page.appImageInfo.message || "")))
                    color: page.installResult === "failed" ? KitTheme.red : KitTheme.secondaryLabel
                    font: KitTheme.footnote
                    wrapMode: Text.WordWrap
                }
            }
            KitButton {
                anchors.horizontalCenter: parent.horizontalCenter
                objectName: "openButton"
                text: "Open With…"
                onClicked: page.openWith()
            }
        }
    }

    // ---- bottom toolbar: Open With… / Info / Delete
    Rectangle {
        id: toolbar
        objectName: "previewToolbar"
        visible: page.mode === "image" && page.chromeOpacity > 0.01
        opacity: page.chromeOpacity
        anchors.bottom: parent.bottom
        width: parent.width
        height: KitTheme.tabBarHeight + KitTheme.safeBottom
        color: KitTheme.chromeFill
        z: 5
        Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
        Row {
            width: parent.width
            height: KitTheme.tabBarHeight
            BarButton { objectName: "previewShare"; width: parent.width / 3; text: "Open With…"; iconName: "share"
                onClicked: page.openWith() }
            BarButton { objectName: "previewInfo"; width: parent.width / 3; text: "Info"; iconName: "info"
                onClicked: infoSheet.show(page.path) }
            BarButton { objectName: "previewDelete"; width: parent.width / 3; text: "Delete"; iconName: "trash"; destructive: true
                onClicked: page.deleteCurrent() }
        }
    }
    InfoSheet { id: infoSheet; anchors.fill: parent; z: 20 }
    OpenWithSheet {
        id: openWithSheet
        anchors.fill: parent
        z: 20
        onLaunched: (appName) => toast.show(appName !== "" ? "Opening in " + appName : "Opening in another app")
        onInstallRequested: page.installApp()
    }
    ContextMenu {
        id: previewMenu
        objectName: "previewMenu"
        anchors.fill: parent
        z: 21
        items: [{ text: "Get Info", icon: "info" }, { text: "Open With…", icon: "share" },
                { text: "Delete", icon: "trash", destructive: true }]
        onTriggered: (i) => {
            if (i === 0) infoSheet.show(page.path)
            else if (i === 1) page.openWith()
            else page.deleteCurrent()
        }
    }

    onPathChanged: {
        if (kind === "text")
            text = FilesBackend.readText(path)
    }

    Toast { id: toast }
}
