import QtQuick
import Tessera.Kit

// Quick look: images (pinch, double tap), text, PDF pages (when QtPdf is built in);
// anything else shows a card with an "Open" button that hands the file to xdg-open.
Page {
    id: page
    objectName: "previewPage"
    property string path
    property string kind: "other"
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
    backgroundColor: mode === "image" ? KitTheme.background : KitTheme.groupedBackground

    Component.onCompleted: {
        if (kind === "text")
            text = FilesBackend.readText(path)
        else if (kind === "pdf" && pdfPages === 0)
            pdfRendering = FilesBackend.renderPdf(path, 900)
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
        objectName: "openExternal"
        iconName: "share"
        onClicked: { FilesBackend.openExternally(page.path); toast.show("Opening in another app") }
    }

    // ---- image ----
    Item {
        id: imageBox
        objectName: "imageBox"
        anchors.fill: parent
        visible: page.mode === "image"
        clip: true
        Item {
            id: stage
            y: page.headerHeight
            width: parent.width
            height: parent.height - page.headerHeight - KitTheme.safeBottom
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
                TapHandler {
                    onDoubleTapped: img.scale > 1.02 ? page.resetZoom() : (img.scale = 2.5)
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
                colorName: page.kind === "pdf" ? "red" : (page.kind === "audio" ? "pink" : (page.kind === "video" ? "purple" : "teal"))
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
                text: (page.meta.kindLabel !== undefined ? page.meta.kindLabel : "") + (page.meta.sizeText !== undefined ? " · " + page.meta.sizeText : "")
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
            KitButton {
                anchors.horizontalCenter: parent.horizontalCenter
                objectName: "openButton"
                text: "Open With…"
                onClicked: { FilesBackend.openExternally(page.path); toast.show("Opening in another app") }
            }
        }
    }

    Toast { id: toast }
}
