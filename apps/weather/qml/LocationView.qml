// LocationView - one full-screen page of the pager: the animated sky, the big current
// conditions (which collapse into a pinned header on scroll) and the cards below.
//
// The pinned header has no fill: the sky shows through it. Cards stop at its bottom edge
// (`headerBottom`): each card's header row sticks there while its body slides up beneath it
// (GlassCard.stickY), so nothing scrolls into the header area.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt
import "Glyphs.js" as Glyphs

Item {
    id: view
    property var store
    property string locId
    property var place: null                 // preview of an unsaved place (search): {id, name, ...}
    property bool active: true               // visible in the pager and the app is in the foreground
    property bool onScreen: true             // some of it is inside the pager right now (sky animates)
    readonly property var loc: {
        if (place)
            return place
        const i = store ? store.indexOf(locId) : -1
        return i >= 0 ? store.locations[i] : ({ name: "", region: "" })
    }
    readonly property var fc: store && store.forecasts[locId] !== undefined ? store.forecasts[locId] : null
    readonly property string error: store && store.errors[locId] !== undefined ? store.errors[locId] : ""
    readonly property bool loading: store ? store.loading.indexOf(locId) >= 0 : false
    readonly property bool imperial: store ? store.imperial : false
    readonly property real nowLocal: fc && store ? Fmt.localNow(fc, store.nowMs()) : 0
    readonly property real daylight: fc ? Fmt.daylight(fc, nowLocal) : 1
    readonly property string kind: fc ? fc.current.kind : "cloudy"
    readonly property real scrollY: scroll.contentY
    // 0 = hero, 1 = pinned header (reached after 140 pt of scrolling).
    readonly property real collapse: KitMotion.clamp(scrollY / collapseDistance, 0, 1)
    readonly property alias flickable: scroll
    readonly property real skyDim: KitTheme.dark ? 0.8 : 1
    readonly property color skyTop: Sky.colors(kind, daylight, skyDim).top
    readonly property color skyBottom: Sky.colors(kind, daylight, skyDim).bottom
    readonly property color cardFill: Sky.cardFill(kind, daylight, GraphicsInfo.api === GraphicsInfo.Software, skyDim)
    readonly property real headerBottom: 96
    readonly property real collapseDistance: 140
    readonly property real heroHeight: 300
    readonly property real bottomInset: 50 + KitTheme.safeBottom   // the floating toolbar of HomeView
    readonly property bool stale: error !== "" && fc !== null && store !== null && store.nowMs() - fc.fetchedAt > 3600000
    signal retry()
    signal detailRequested(string metric, int day)

    function scrollToTop() { scroll.contentY = 0 }
    // Stops a vertical coast (a new touch is about to start; see HomeView's pager).
    function stopFlick() { scroll.cancelFlick() }
    // The pinned header line in the coordinates of a card whose top is `yInCards` inside the card column.
    function stickFor(yInCards) { return view.headerBottom - (cardsHost.y + yInCards - view.scrollY) }

    SkyBackground {
        id: sky
        objectName: "sky"
        anchors.fill: parent
        kind: view.kind
        daylight: view.daylight
        running: view.active && view.fc !== null
        onScreen: view.onScreen
    }

    // ------------------------------------------------------------ content
    Flickable {
        id: scroll
        objectName: "weatherScroll"
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.height + 16 + view.bottomInset
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        visible: view.fc !== null

        Column {
            id: content
            width: scroll.width
            spacing: 12

            // Current conditions. The name lives in the pinned header; these scroll and fade.
            Item {
                id: hero
                objectName: "hero"
                width: parent.width
                height: view.heroHeight
                Accessible.role: Accessible.StaticText
                Accessible.name: view.fc ? view.loc.name + ", " + Math.round(view.imperial ? Fmt.toF(view.fc.current.temp) : view.fc.current.temp)
                                           + " degrees, " + view.fc.current.text
                                           + (view.fc.daily.length > 0 ? ", high " + Fmt.temp(view.fc.daily[0].max, view.imperial).replace("°", "")
                                              + ", low " + Fmt.temp(view.fc.daily[0].min, view.imperial).replace("°", "") : "")
                                         : view.loc.name
                KitText {
                    id: tempText
                    objectName: "currentTemp"
                    y: 80
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    // The degree sign hangs outside the number, so the digits stay centred.
                    text: view.fc ? Fmt.temp(view.fc.current.temp, view.imperial) : ""
                    leftPadding: Math.round(font.pixelSize * 0.2)
                    font.family: KitTheme.displayFontFamily
                    font.pixelSize: 96
                    font.weight: Font.ExtraLight
                    font.letterSpacing: -2
                    color: Sky.ink
                    style: Text.Raised
                    styleColor: Sky.textShadow
                    opacity: 1 - KitMotion.clamp(view.scrollY / 70, 0, 1)
                }
                KitText {
                    objectName: "currentCondition"
                    y: 198
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: view.fc ? view.fc.current.text : ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                    style: Text.Raised
                    styleColor: Sky.textShadow
                    opacity: 1 - KitMotion.clamp((view.scrollY - 40) / 70, 0, 1)
                }
                KitText {
                    objectName: "highLow"
                    y: 226
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: view.fc && view.fc.daily.length > 0 ? "H:" + Fmt.temp(view.fc.daily[0].max, view.imperial) + "   L:" + Fmt.temp(view.fc.daily[0].min, view.imperial) : ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                    style: Text.Raised
                    styleColor: Sky.textShadow
                    opacity: 1 - KitMotion.clamp((view.scrollY - 40) / 70, 0, 1)
                }
                Row {   // the last refresh failed and what is shown is old
                    objectName: "staleNotice"
                    visible: view.stale
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 262
                    spacing: 5
                    opacity: 1 - KitMotion.clamp((view.scrollY - 20) / 60, 0, 1)
                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        path: Glyphs.warning
                        size: 14
                        strokeWidth: 2.2
                        color: Sky.inkSecondary
                    }
                    KitText {
                        objectName: "staleText"
                        anchors.verticalCenter: parent.verticalCenter
                        text: view.fc && view.store ? "Updated " + Fmt.ago(view.store.nowMs() - view.fc.fetchedAt) : ""
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.footnote.pixelSize
                        font.weight: Font.Medium
                        color: Sky.inkSecondary
                    }
                }
            }

            Item {
                id: cardsHost
                width: parent.width
                height: cards.height
                Column {
                    id: cards
                    x: KitTheme.insetMargin
                    width: parent.width - 2 * KitTheme.insetMargin
                    spacing: 12
                    HourlyCard {
                        id: hourlyCard
                        objectName: "hourlyCard"
                        fc: view.fc
                        nowLocal: view.nowLocal
                        imperial: view.imperial
                        fill: view.cardFill
                        stickY: view.stickFor(y)
                        tappable: true
                        onClicked: view.detailRequested("conditions", 0)
                    }
                    DailyCard {
                        id: dailyCard
                        objectName: "dailyCard"
                        fc: view.fc
                        nowLocal: view.nowLocal
                        imperial: view.imperial
                        fill: view.cardFill
                        stickY: view.stickFor(y)
                        onDayClicked: (day) => view.detailRequested("conditions", day)
                    }
                    // The detail tiles are below the fold of every phone and are the most expensive
                    // part of the page (dials, ticks, a canvas): they are built right after the
                    // first frame, or as soon as the page is scrolled. The space is reserved, so
                    // nothing moves when they arrive.
                    Item {
                        id: tilesSlot
                        width: parent.width
                        // (A fresh item has no height until its Flow is laid out.)
                        height: tilesLoader.item && tilesLoader.item.height > 0 ? tilesLoader.item.height
                                                                                : 5 * (width - 12) / 2 + 4 * 12
                        Loader {
                            id: tilesLoader
                            objectName: "detailTilesLoader"
                            active: KitSettings.startupDone || view.scrollY > 0
                            sourceComponent: DetailTiles {
                                objectName: "detailTiles"
                                width: tilesSlot.width
                                fc: view.fc
                                nowLocal: view.nowLocal
                                imperial: view.imperial
                                fill: view.cardFill
                                stickY: view.stickFor(tilesSlot.y)
                                onTileClicked: (metric) => view.detailRequested(metric, 0)
                            }
                        }
                    }
                    KitText {
                        objectName: "attribution"
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        topPadding: 6
                        text: (view.store && view.store.mock ? "Sample data, no network" : "Weather data by Open-Meteo.com")
                              + (view.fc && view.fc.fetchedAt > 0 && view.store ? "  -  Updated " + Fmt.ago(view.store.nowMs() - view.fc.fetchedAt) : "")
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.caption1.pixelSize
                        color: Sky.inkSecondary
                        // Never drawn inside the pinned header.
                        opacity: KitMotion.clamp((-view.stickFor(y)) / 8, 0, 1)
                    }
                }
            }
        }
    }

    PullToRefresh {
        id: pull
        objectName: "pullToRefresh"
        flickable: scroll
        refreshing: view.loading && view.fc !== null && view.store.errors[view.locId] === undefined
        onRefresh: view.store.refresh(view.locId, true)
    }

    // ------------------------------------------------------------ pinned header (no fill)
    Item {
        id: header
        objectName: "pinnedHeader"
        width: parent.width
        height: view.headerBottom
        visible: view.fc !== null
        // Kept for compatibility with tools that look for a fill: the header is transparent.
        Rectangle {
            objectName: "headerFill"
            anchors.fill: parent
            color: "transparent"
            opacity: 0
            visible: false
        }
        KitText {
            id: nameText
            objectName: "cityName"
            width: parent.width - 2 * 48
            x: 48
            y: 44 - 28 * view.collapse
            horizontalAlignment: Text.AlignHCenter
            text: view.loc.name
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 34 - 6 * view.collapse
            font.weight: Font.Normal
            color: Sky.ink
            style: Text.Raised
            styleColor: Sky.textShadow
        }
        KitText {
            objectName: "collapsedLine"
            x: 48
            y: nameText.y + nameText.height + 2
            width: parent.width - 2 * 48
            horizontalAlignment: Text.AlignHCenter
            text: view.fc ? Fmt.temp(view.fc.current.temp, view.imperial) + "  |  " + view.fc.current.text : ""
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.title3.pixelSize
            font.weight: Font.Medium
            color: Sky.ink
            style: Text.Raised
            styleColor: Sky.textShadow
            opacity: KitMotion.clamp((view.scrollY - 80) / 60, 0, 1)
        }
    }

    // ------------------------------------------------------------ waiting / failed
    Item {
        objectName: "placeholder"
        anchors.fill: parent
        visible: view.fc === null
        KitText {
            width: parent.width
            y: 44
            horizontalAlignment: Text.AlignHCenter
            text: view.loc.name
            font.family: KitTheme.displayFontFamily
            font.pixelSize: KitTheme.largeTitle.pixelSize
            font.weight: Font.Normal
            color: Sky.ink
        }
        Spinner {
            visible: view.error === ""
            x: (parent.width - width) / 2
            y: 150
            size: 32
            color: Sky.ink
        }
        Rectangle {
            objectName: "errorCard"
            visible: view.error !== ""
            x: KitTheme.insetMargin
            y: 130
            width: parent.width - 2 * KitTheme.insetMargin
            height: errCol.height + 40
            radius: Sky.cardRadius
            color: view.cardFill
            Column {
                id: errCol
                x: 20
                y: 20
                width: parent.width - 40
                spacing: 16
                KitText {
                    objectName: "errorText"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    text: view.error
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.body.pixelSize
                    color: Sky.ink
                }
                KitButton {
                    objectName: "retryButton"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Try Again"
                    style: "tinted"
                    tint: Sky.ink
                    onClicked: view.store.refresh(view.locId, true)
                }
            }
        }
    }
}
