// PageControl - the one capsule above the dock. It has two faces: "Search" (idle) and the page
// dots (while paging, scrubbing and in edit mode). The capsule width springs between the faces
// and the faces crossfade. Input is handled by the home screen's touch layer; this item only draws.
import QtQuick
import Tessera.Core

Item {
    id: root
    // Number of home pages and the fractional pager position (0 = first page).
    property int count: 1
    property real position: 0
    // Which face is shown: false = search, true = dots.
    property bool dots: false
    // The material capsule behind the dots (always behind the search face).
    property bool capsule: false
    // Press feedback of the search face.
    property bool pressed: false

    readonly property alias dotsFace: dotsFace
    readonly property alias searchFace: searchFace
    readonly property real searchWidth: 96
    readonly property real dotsPadding: 8
    readonly property real dotsWidth: dotsFace.implicitWidth + 2 * dotsPadding
    readonly property real faceProgress: faceSpring.value     // 0 = search, 1 = dots

    implicitHeight: 30
    width: widthSpring.value
    height: implicitHeight

    SpringValue { id: widthSpring; preset: Motion.snappy; Component.onCompleted: snapTo(root.dots ? root.dotsWidth : root.searchWidth) }
    SpringValue { id: faceSpring; preset: Motion.snappy; Component.onCompleted: snapTo(root.dots ? 1 : 0) }
    readonly property real _wantWidth: dots ? dotsWidth : searchWidth
    on_WantWidthChanged: ShellState.reduceMotion ? widthSpring.snapTo(_wantWidth) : widthSpring.animateTo(_wantWidth)
    onDotsChanged: ShellState.reduceMotion ? faceSpring.snapTo(dots ? 1 : 0) : faceSpring.animateTo(dots ? 1 : 0)

    // Which dot is at x (this item's coordinates); clamped.
    function indexAt(x: var): var { return dotsFace.indexAt(x - dotsFace.x) }

    Material {
        id: plate
        anchors.fill: parent
        kind: "dock"
        source: Backdrops.wallpaper
        radius: height / 2
        // the search face always sits on the capsule; the dots only while touched / editing
        opacity: Math.max(1 - root.faceProgress, root.capsule ? 1 : 0)
        visible: opacity > 0.01
        Behavior on opacity { enabled: root.faceProgress > 0.99; NumberAnimation { duration: Motion.fast } }
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Theme.dimmer
        opacity: root.pressed && !root.dots ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
    }

    SearchPill {
        id: searchFace
        objectName: "searchPill"
        anchors.centerIn: parent
        opacity: 1 - root.faceProgress
        visible: opacity > 0.01
    }
    PageDots {
        id: dotsFace
        objectName: "pageDots"
        anchors.centerIn: parent
        count: root.count
        position: root.position
        opacity: root.faceProgress
        visible: opacity > 0.01
    }
}
