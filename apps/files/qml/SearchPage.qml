import QtQuick
import Tessera.Kit

// Search tab (4.7): one field over every location. Empty: "Recent Searches" (max 6) and
// "Suggested" kinds, which become a token that narrows the results. Results are list rows with the
// enclosing folder as subtitle ("Documents > Projects"), names starting with the query first.
Page {
    id: page
    objectName: "searchPage"
    title: "Search"
    property real bottomInset: 0

    property string query: ""
    property string token: ""               // documents | images | pdfs | audio | videos | archives
    readonly property var suggestions: [
        { id: "documents", title: "Documents", icon: "copy" },
        { id: "images", title: "Images", icon: "camera" },
        { id: "pdfs", title: "PDFs", icon: "copy" },
        { id: "audio", title: "Audio", icon: "bell" },
        { id: "videos", title: "Videos", icon: "copy" },
        { id: "archives", title: "Archives", icon: "tray" }
    ]
    readonly property string tokenTitle: {
        const s = suggestions.find(x => x.id === token)
        return s ? s.title : ""
    }
    readonly property bool searching: query.trim() !== "" || token !== ""
    readonly property var results: searching && FilesBackend.revision >= 0 ? FilesBackend.search(query, token, 400) : []

    function setQuery(q) {
        query = q
        field.text = q
    }
    function setToken(t) {
        token = t
        KitHaptics.selection()
    }
    function openResult(r) {
        if (query.trim() !== "")
            FilesBackend.addRecentSearch(query)
        opener.open(r.path)
    }
    function tint(name) { return KitTheme[name] !== undefined ? KitTheme[name] : KitTheme.gray }

    FileOpener {
        id: opener
        stack: page.stack
        bottomInset: page.bottomInset
        onExternalOpened: toast.show("Opening in another app")
    }

    InsetGroupedList {
        id: list
        objectName: "searchList"
        anchors.fill: parent
        bottomPadding: page.bottomInset + KitTheme.spacing.l

        Item {
            width: parent ? parent.width : page.width
            height: field.height + KitTheme.spacing.s + (page.token !== "" ? tokenChip.height + KitTheme.spacing.s : 0)
            SearchField {
                id: field
                objectName: "searchField"
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                placeholder: "Search"
                onTextEdited: (t) => page.query = t
                onAccepted: FilesBackend.addRecentSearch(page.query)
                onCancelled: { page.setQuery(""); page.token = "" }
            }
            // The kind token (a rounded chip; tap its x to remove it).
            Rectangle {
                id: tokenChip
                objectName: "searchToken"
                visible: page.token !== ""
                x: KitTheme.margin
                y: field.height + KitTheme.spacing.s
                width: chipRow.implicitWidth + 2 * KitTheme.spacing.m
                height: 28
                radius: 6
                color: KitTheme.accent
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: KitTheme.spacing.xs
                    KitText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.tokenTitle
                        color: "#FFFFFF"
                        font: KitTheme.subheadline
                    }
                    KitIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "xmark"
                        size: 12
                        color: "#FFFFFF"
                    }
                }
                MouseArea {
                    objectName: "removeToken"
                    anchors.fill: parent
                    onClicked: page.setToken("")
                }
            }
        }

        // "Recent Searches" with Clear (a plain header item: section headers that start hidden loop).
        Item {
            objectName: "recentSearchesHeader"
            visible: !page.searching && FilesBackend.recentSearches.length > 0
            width: parent ? parent.width : page.width
            height: visible ? recentLabel.implicitHeight + KitTheme.spacing.l : 0
            KitText {
                id: recentLabel
                x: KitTheme.margin
                anchors.bottom: parent.bottom
                anchors.bottomMargin: KitTheme.spacing.xs
                text: "Recent Searches"
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.title3.pixelSize
                font.weight: Font.DemiBold
            }
            KitText {
                objectName: "clearSearches"
                anchors.right: parent.right
                anchors.rightMargin: KitTheme.margin
                anchors.verticalCenter: recentLabel.verticalCenter
                text: "Clear"
                color: KitTheme.accent
                MouseArea { anchors.fill: parent; anchors.margins: -KitTheme.spacing.m; onClicked: FilesBackend.clearRecentSearches() }
            }
        }
        ListSection {
            objectName: "recentSearches"
            visible: !page.searching && FilesBackend.recentSearches.length > 0
            Repeater {
                model: page.searching ? [] : FilesBackend.recentSearches
                delegate: ListRow {
                    required property var modelData
                    objectName: "recentSearch-" + modelData
                    title: modelData
                    iconName: "clock"
                    iconColor: KitTheme.gray
                    onClicked: page.setQuery(modelData)
                }
            }
        }

        ListSection {
            objectName: "suggested"
            visible: !page.searching
            header: "Suggested"
            Repeater {
                model: page.suggestions
                delegate: ListRow {
                    required property var modelData
                    objectName: "suggest-" + modelData.id
                    title: modelData.title
                    iconName: modelData.icon
                    iconColor: KitTheme.accent
                    onClicked: page.setToken(modelData.id)
                }
            }
        }

        ListSection {
            objectName: "searchResults"
            visible: page.results.length > 0
            Repeater {
                model: page.results
                delegate: ListRow {
                    id: row
                    required property var modelData
                    objectName: "searchResult"
                    title: modelData.name
                    subtitle: modelData.detail
                    iconName: modelData.icon
                    iconColor: page.tint(modelData.color)
                    chevron: modelData.isDir === true
                    onClicked: page.openResult(modelData)
                    FileTile { row: row; kind: row.modelData.kind; path: row.modelData.path; tint: row.iconColor }
                }
            }
        }
    }

    EmptyState {
        objectName: "searchEmpty"
        visible: page.searching && page.results.length === 0
        anchors.centerIn: parent
        width: parent.width
        height: 220
        iconName: "search"
        title: "No Results"
        message: page.query.trim() !== "" ? "Nothing matches “" + page.query.trim() + "”." : "No files of this kind."
    }

    Toast { id: toast; bottomOffset: page.bottomInset + 16 }
}
