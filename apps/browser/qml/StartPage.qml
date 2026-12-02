// StartPage - what a fresh tab shows: favorites (bookmarks), the reading list and, in a private tab,
// a short explanation of what private browsing does.
import QtQuick
import Tessera.Kit
import "MockSite.js" as Mock
import "Glyphs.js" as Glyphs

Item {
    id: root

    property var store: null
    property bool isPrivate: false
    property real bottomInset: 0
    property real topInset: 0          // status bar height when the page runs under it
    readonly property real scrollY: flick.contentY
    readonly property real contentHeight: flick.contentHeight
    readonly property bool dragging: flick.dragging
    readonly property var favorites: store ? store.bookmarks.slice(0, 8) : []
    readonly property var reading: store ? store.readingList.filter(e => !e.read).slice(0, 3) : []
    signal openUrl(string url)

    readonly property var tileColors: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.pink, KitTheme.teal, KitTheme.indigo, KitTheme.purple]

    Rectangle {
        anchors.fill: parent
        color: root.isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 5 : 3) : KitTheme.groupedBackground
    }

    // ---------------------------------------------------------------- private tab
    Column {
        visible: root.isPrivate
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -root.bottomInset / 2
        width: parent.width - 2 * KitTheme.margin * 2
        spacing: KitTheme.spacing.m
        KitIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            path: Glyphs.privateMode
            size: 44
            color: "#FFFFFF"
        }
        KitText {
            objectName: "privateTitle"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Private Browsing"
            font: KitTheme.title2
            color: "#FFFFFF"
        }
        KitText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            maximumLineCount: 6
            text: "Pages you visit in a private tab are not added to History, and their cookies and site data are deleted when you close the tab. Downloads and bookmarks you make are kept."
            font: KitTheme.subheadline
            color: Qt.rgba(1, 1, 1, 0.75)
        }
    }

    // ---------------------------------------------------------------- normal start page
    Flickable {
        id: flick
        visible: !root.isPrivate
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.height + root.bottomInset + KitTheme.spacing.xl
        boundsBehavior: Flickable.DragAndOvershootBounds
        clip: true

        Column {
            id: content
            width: flick.width
            topPadding: root.topInset + KitTheme.spacing.xl
            spacing: KitTheme.spacing.l

            KitText {
                x: KitTheme.margin
                text: "Favorites"
                font: KitTheme.title2
            }

            Grid {
                id: grid
                objectName: "favoritesGrid"
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                columns: 4
                columnSpacing: 0
                rowSpacing: KitTheme.spacing.l
                visible: root.favorites.length > 0
                Repeater {
                    model: root.favorites
                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index
                        objectName: "favorite" + index
                        width: grid.width / 4
                        height: 96
                        opacity: area.pressed ? 0.6 : 1
                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: KitTheme.spacing.s
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 60
                                height: 60
                                radius: 15
                                color: root.tileColors[Mock.hash(UrlUtil.displayHost(tile.modelData.url)) % root.tileColors.length]
                                KitText {
                                    anchors.centerIn: parent
                                    text: UrlUtil.displayHost(tile.modelData.url).charAt(0).toUpperCase()
                                    color: "#FFFFFF"
                                    font.family: KitTheme.fontFamily
                                    font.pixelSize: 28
                                    font.weight: Font.DemiBold
                                }
                            }
                            KitText {
                                width: tile.width - 8
                                horizontalAlignment: Text.AlignHCenter
                                text: UrlUtil.displayHost(tile.modelData.url).split(".")[0]
                                font: KitTheme.caption1
                                color: KitTheme.label
                            }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            onClicked: { KitHaptics.selection(); root.openUrl(tile.modelData.url) }
                        }
                    }
                }
            }

            EmptyState {
                visible: root.favorites.length === 0
                width: parent.width
                height: 160
                iconName: "star"
                title: "No favorites yet"
                message: "Bookmark a page and it shows up here."
            }

            KitText {
                visible: root.reading.length > 0
                x: KitTheme.margin
                text: "Reading List"
                font: KitTheme.title2
                topPadding: KitTheme.spacing.s
            }
            Rectangle {
                visible: root.reading.length > 0
                x: KitTheme.insetMargin
                width: parent.width - 2 * KitTheme.insetMargin
                height: readingCol.height
                radius: KitTheme.radius.medium + 2
                color: KitTheme.groupedRowBackground
                Column {
                    id: readingCol
                    width: parent.width
                    Repeater {
                        model: root.reading
                        delegate: ListRow {
                            required property var modelData
                            required property int index
                            objectName: "readingRow" + index
                            width: parent.width
                            title: modelData.title
                            subtitle: UrlUtil.shortUrl(modelData.url)
                            isFirst: index === 0
                            isLast: index === root.reading.length - 1
                            cornerRadius: KitTheme.radius.medium + 2
                            onClicked: root.openUrl(modelData.url)
                        }
                    }
                }
            }
        }
    }
}
