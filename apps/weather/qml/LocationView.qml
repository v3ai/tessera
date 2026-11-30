// LocationView - one full-screen page of the pager: the animated sky, the big current
// conditions (which collapse into a pinned header on scroll) and the cards below.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky
import "Format.js" as Fmt

Item {
    id: view
    property var store
    property string locId
    property bool active: true               // visible in the pager and the app is in the foreground
    readonly property var loc: {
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
    readonly property real collapse: KitMotion.clamp(scrollY / 170, 0, 1)
    readonly property alias flickable: scroll
    readonly property color skyTop: Sky.colors(kind, daylight, KitTheme.dark ? 0.8 : 1).top
    signal retry()

    function scrollToTop() { scroll.contentY = 0 }

    SkyBackground {
        id: sky
        anchors.fill: parent
        kind: view.kind
        daylight: view.daylight
        running: view.active && view.fc !== null
    }

    // ------------------------------------------------------------ content
    Flickable {
        id: scroll
        objectName: "weatherScroll"
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.height + 36 + KitTheme.safeBottom + 84
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        visible: view.fc !== null

        Column {
            id: content
            width: scroll.width
            spacing: 12

            // Current conditions.
            Item {
                id: hero
                width: parent.width
                height: 296
                KitText {
                    id: tempText
                    objectName: "currentTemp"
                    x: 0
                    y: 70
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    // The degree sign hangs outside the number, so the digits stay centred.
                    text: view.fc ? Fmt.temp(view.fc.current.temp, view.imperial) : ""
                    font.family: KitTheme.displayFontFamily
                    font.pixelSize: 108
                    font.weight: Font.Light
                    font.letterSpacing: -2
                    color: Sky.ink
                    leftPadding: 18
                    opacity: 1 - KitMotion.clamp((view.scrollY - 60) / 80, 0, 1)
                }
                KitText {
                    objectName: "currentCondition"
                    x: 0
                    y: 196
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: view.fc ? view.fc.current.text : ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title2.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                    opacity: 1 - KitMotion.clamp((view.scrollY - 30) / 60, 0, 1)
                }
                KitText {
                    objectName: "highLow"
                    x: 0
                    y: 236
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: view.fc && view.fc.daily.length > 0 ? "H:" + Fmt.temp(view.fc.daily[0].max, view.imperial) + "   L:" + Fmt.temp(view.fc.daily[0].min, view.imperial) : ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: Font.Medium
                    color: Sky.ink
                    opacity: 1 - KitMotion.clamp(view.scrollY / 40, 0, 1)
                }
                Rectangle {   // "showing saved forecast" notice
                    objectName: "staleNotice"
                    visible: view.error !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 266
                    width: notice.implicitWidth + 24
                    height: 28
                    radius: 14
                    color: Qt.rgba(0, 0, 0, 0.28)
                    KitText {
                        id: notice
                        anchors.centerIn: parent
                        text: "Can't refresh - showing saved forecast"
                        font.family: KitTheme.fontFamily
                        font.pixelSize: KitTheme.footnote.pixelSize
                        color: Sky.ink
                    }
                }
            }

            Item {
                width: parent.width
                height: cards.height
                Column {
                    id: cards
                    x: KitTheme.insetMargin
                    width: parent.width - 2 * KitTheme.insetMargin
                    spacing: 12
                    HourlyCard {
                        objectName: "hourlyCard"
                        fc: view.fc
                        nowLocal: view.nowLocal
                        imperial: view.imperial
                    }
                    DailyCard {
                        objectName: "dailyCard"
                        fc: view.fc
                        nowLocal: view.nowLocal
                        imperial: view.imperial
                    }
                    DetailTiles {
                        objectName: "detailTiles"
                        width: parent.width
                        fc: view.fc
                        nowLocal: view.nowLocal
                        imperial: view.imperial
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

    // ------------------------------------------------------------ pinned header
    Item {
        id: header
        objectName: "pinnedHeader"
        width: parent.width
        height: 64
        visible: view.fc !== null
        Rectangle {
            anchors.fill: parent
            opacity: view.collapse
            color: view.skyTop
        }
        KitText {
            objectName: "cityName"
            width: parent.width - 2 * 60
            x: 60
            y: 22 - 10 * view.collapse
            horizontalAlignment: Text.AlignHCenter
            text: view.loc.name
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 34 - 14 * view.collapse
            font.weight: Font.DemiBold
            color: Sky.ink
        }
        KitText {
            x: 60
            y: 34
            width: parent.width - 2 * 60
            horizontalAlignment: Text.AlignHCenter
            text: view.fc ? Fmt.temp(view.fc.current.temp, view.imperial) + "  |  " + view.fc.current.text : ""
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.subheadline.pixelSize
            font.weight: Font.Medium
            color: Sky.ink
            opacity: KitMotion.clamp((view.collapse - 0.7) / 0.3, 0, 1)
        }
    }

    // ------------------------------------------------------------ waiting / failed
    Item {
        objectName: "placeholder"
        anchors.fill: parent
        visible: view.fc === null
        KitText {
            width: parent.width
            y: 110
            horizontalAlignment: Text.AlignHCenter
            text: view.loc.name
            font.family: KitTheme.displayFontFamily
            font.pixelSize: KitTheme.largeTitle.pixelSize
            font.weight: Font.DemiBold
            color: Sky.ink
        }
        Spinner {
            visible: view.error === ""
            x: (parent.width - width) / 2
            y: 190
            size: 32
            color: Sky.ink
        }
        Column {
            visible: view.error !== ""
            x: 40
            y: 190
            width: parent.width - 80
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
                text: "Try again"
                style: "tinted"
                tint: Sky.ink
                onClicked: view.store.refresh(view.locId, true)
            }
        }
    }
}
