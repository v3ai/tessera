// Harness for tst_webengine.cpp: real BrowserTabs on QtWebEngine, built the way BrowserRoot builds
// them (a Repeater over a ListModel, one shared WebProfiles). The phone crashed in
// QQuickWebEngineView::setProfile when ListModel.append made a tab.
import QtQuick
import TesseraApp.Browser

Item {
    id: root
    width: 393
    height: 807

    readonly property var profiles: WebProfiles {}
    property var tabItems: []

    function addTab(isPrivate, url) {
        tabs.append({ privateTab: isPrivate, startUrl: url })
    }
    function removeTab(i) { tabs.remove(i) }
    function clear() { tabs.clear() }
    function tabCount() { return tabItems.length }

    // Tabs whose engine view exists and finished loading its page (title read back from the page).
    function loadedCount() {
        let n = 0
        for (const t of tabItems)
            if (t.engine && t.engine.view && !t.loading && t.pageTitle.startsWith("tab-"))
                ++n
        return n
    }
    function viewCount() {
        let n = 0
        for (const t of tabItems)
            if (t.engine && t.engine.view)
                ++n
        return n
    }
    // Every view uses the shared profile of its kind, made once.
    function profilesOk() {
        if (!profiles.ready || profiles.normal.offTheRecord || !profiles.incognito.offTheRecord)
            return false
        for (const t of tabItems) {
            const want = t.isPrivate ? profiles.incognito : profiles.normal
            if (!t.engine || !t.engine.view || t.engine.view.profile !== want)
                return false
        }
        return true
    }

    ListModel { id: tabs }
    Repeater {
        model: tabs
        delegate: BrowserTab {
            required property bool privateTab
            required property string startUrl
            anchors.fill: parent
            isPrivate: privateTab
            initialUrl: startUrl
            current: true
            profiles: root.profiles
        }
        onItemAdded: (index, item) => {
            const a = root.tabItems.slice()
            a.splice(index, 0, item)
            root.tabItems = a
        }
        onItemRemoved: (index, item) => {
            const a = root.tabItems.slice()
            a.splice(index, 1)
            root.tabItems = a
        }
    }
}
