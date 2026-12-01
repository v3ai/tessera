// ReaderView - the article of the current page in a clean column (spec 5.7). It draws the
// ReaderExtractor blocks natively, so it looks the same on both engines and never runs page code.
//
//   article    ReaderExtractor result ({title, byline, siteName, minutes, blocks, ...})
//   theme      "light" | "sepia" | "grey" | "dark"
//   serif      serif body font instead of Inter
//   sizeIndex  index into sizes (body text size)
//
// Links in the article navigate the tab (and leave the reader): linkActivated(url).
import QtQuick
import Tessera.Kit

Rectangle {
    id: root

    property var article: null
    property string theme: "light"
    property bool serif: false
    property int sizeIndex: defaultSizeIndex
    property real bottomInset: 0

    readonly property alias flickable: flick
    readonly property real scrollY: flick.contentY
    readonly property real contentHeight: flick.contentHeight
    readonly property real viewportHeight: flick.height

    signal linkActivated(string url)

    // ---- local tokens (spec 5.7, est.)
    readonly property var sizes: [14, 15, 16, 17, 19, 21, 23, 26, 29, 33, 37, 42]
    readonly property int defaultSizeIndex: 4
    readonly property var themes: ({
        "light": { bg: "#FFFFFF", ink: "#1C1C1E", secondary: "#6C6C70", rule: "#D1D1D6", link: "#0A64D8" },
        "sepia": { bg: "#F8F1E3", ink: "#4F321C", secondary: "#8A6E55", rule: "#D9C9AE", link: "#9A4E12" },
        "grey":  { bg: "#4A4A4D", ink: "#E5E5EA", secondary: "#B4B4BA", rule: "#6A6A6E", link: "#8EC5FF" },
        "dark":  { bg: "#000000", ink: "#B8B8BD", secondary: "#7C7C82", rule: "#2C2C2E", link: "#5AA9FF" }
    })
    readonly property var palette: themes[theme] || themes.light
    readonly property color background: palette.bg
    readonly property color ink: palette.ink
    readonly property real bodySize: sizes[Math.max(0, Math.min(sizes.length - 1, sizeIndex))] * KitTheme.textScale
    readonly property real columnMax: 600
    readonly property real sideMargin: 24
    readonly property real titleSize: 28 * KitTheme.textScale
    readonly property real bylineSize: 15 * KitTheme.textScale
    readonly property real captionSize: 13 * KitTheme.textScale
    readonly property real bodyLineHeight: 1.55
    readonly property real imageRadius: 8
    readonly property real quoteRule: 3
    readonly property string serifFamily: {
        const have = Qt.fontFamilies()
        for (const f of ["Noto Serif", "Source Serif 4", "Source Serif Pro", "DejaVu Serif", "Liberation Serif"])
            if (have.indexOf(f) >= 0)
                return f
        return "serif"
    }
    readonly property string bodyFamily: serif ? serifFamily : KitTheme.fontFamily

    color: background

    function bylineText() {
        if (!article)
            return ""
        const parts = []
        if (article.byline)
            parts.push(article.byline.indexOf("By ") === 0 ? article.byline : "By " + article.byline)
        if (article.siteName)
            parts.push(article.siteName)
        parts.push(article.minutes + " min read")
        return parts.join("  ·  ")
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height + root.bottomInset + KitTheme.spacing.xxxl
        boundsBehavior: Flickable.DragAndOvershootBounds
        clip: true

        Column {
            id: col
            width: Math.min(root.columnMax, flick.width - 2 * root.sideMargin)
            x: (flick.width - width) / 2
            topPadding: KitTheme.spacing.xxxl
            spacing: root.bodySize * 0.8

            Text {
                objectName: "readerTitle"
                width: parent.width
                text: root.article ? root.article.title : ""
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                font.family: KitTheme.fontFamily
                font.pixelSize: root.titleSize
                font.weight: Font.Bold
                lineHeight: 1.2
                color: root.ink
            }
            Text {
                objectName: "readerByline"
                width: parent.width
                text: root.bylineText()
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                font.family: KitTheme.fontFamily
                font.pixelSize: root.bylineSize
                color: root.palette.secondary
            }
            Item { width: 1; height: KitTheme.spacing.xxl - col.spacing }

            Repeater {
                model: root.article ? root.article.blocks : []
                delegate: Item {
                    id: blockItem
                    required property var modelData
                    required property int index
                    readonly property string type: modelData.type
                    readonly property bool isText: type !== "img" && type !== "hr"
                    readonly property real indent: type === "li" ? root.bodySize * 1.4 : (type === "quote" ? root.bodySize : 0)
                    objectName: "readerBlock" + index
                    width: col.width
                    height: isText ? body.height : (type === "img" ? img.height : 1)

                    // Block quote rule / list marker.
                    Rectangle {
                        visible: blockItem.type === "quote"
                        width: root.quoteRule
                        height: parent.height
                        radius: width / 2
                        color: root.palette.rule
                    }
                    Text {
                        visible: blockItem.type === "li"
                        width: blockItem.indent - root.bodySize * 0.4
                        horizontalAlignment: Text.AlignRight
                        text: blockItem.modelData.ordered ? blockItem.modelData.number + "." : "•"
                        textFormat: Text.PlainText
                        font.family: root.bodyFamily
                        font.pixelSize: root.bodySize
                        lineHeight: root.bodyLineHeight
                        color: root.ink
                    }
                    Text {
                        id: body
                        visible: blockItem.isText
                        x: blockItem.indent
                        width: parent.width - x
                        text: blockItem.modelData.text || ""
                        textFormat: Text.StyledText
                        wrapMode: Text.Wrap
                        linkColor: root.palette.link
                        font.family: blockItem.type === "pre" ? "monospace" : (blockItem.type.charAt(0) === "h" ? KitTheme.fontFamily : root.bodyFamily)
                        font.pixelSize: blockItem.type === "h2" ? root.bodySize * 1.3
                                      : blockItem.type === "h3" ? root.bodySize * 1.15
                                      : blockItem.type === "h4" ? root.bodySize * 1.05
                                      : blockItem.type === "caption" ? root.captionSize
                                      : blockItem.type === "pre" ? root.bodySize * 0.85
                                      : root.bodySize
                        font.weight: blockItem.type.charAt(0) === "h" ? Font.Bold : Font.Normal
                        font.italic: blockItem.type === "quote"
                        lineHeight: blockItem.type.charAt(0) === "h" ? 1.25 : root.bodyLineHeight
                        color: blockItem.type === "caption" ? root.palette.secondary : root.ink
                        onLinkActivated: (link) => root.linkActivated(link)
                    }
                    Rectangle {
                        visible: blockItem.type === "hr"
                        width: parent.width
                        height: 1
                        color: root.palette.rule
                    }
                    Rectangle {
                        id: img
                        visible: blockItem.type === "img"
                        width: parent.width
                        height: visible ? (pic.status === Image.Ready && pic.implicitWidth > 0
                                           ? width * pic.implicitHeight / pic.implicitWidth : width * 0.56) : 0
                        radius: root.imageRadius
                        color: root.palette.rule
                        clip: true
                        Image {
                            id: pic
                            anchors.fill: parent
                            source: blockItem.type === "img" && BrowserEnv.engineAvailable && !BrowserEnv.mock ? blockItem.modelData.src : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Accessible.role: Accessible.Graphic
                        Accessible.name: blockItem.modelData.alt || ""
                    }
                }
            }
        }
    }
}
