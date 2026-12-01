import QtQuick
import Tessera.Kit
import TesseraApp.Music

// The queue view inside Now Playing (white on the dark card): "Playing Next" with where the queue
// comes from, Shuffle and Repeat capsule toggles, Clear, and the list. Tap a row to play it, swipe
// left to remove, drag the handle to reorder (the row lifts and follows the finger 1:1, the others
// slide out of the way). A pull-down while the list is at its top is handed to the card
// (pullDown / pullReleased) so the card can be dismissed from here too.
Item {
    id: root
    signal pullDown(real dy)
    signal pullReleased(real vy)

    readonly property real rowHeight: 56
    readonly property alias list: queueList
    // Where the queue comes from: the album when every queued track belongs to it.
    readonly property string sourceName: {
        const cur = Player.current
        if (!cur || !cur.albumId)
            return "Library"
        const next = Player.upNext
        for (let i = 0; i < next.length; ++i)
            if (next[i].albumId !== cur.albumId)
                return "Library"
        return cur.album || "Library"
    }

    // ---- section header
    KitText {
        id: heading
        x: 28
        y: 4
        width: parent.width - 28 - 112
        text: "Playing Next"
        font.family: KitTheme.fontFamily
        font.pixelSize: 17
        font.weight: Font.DemiBold
        color: "white"
        elide: Text.ElideRight
    }
    KitText {
        objectName: "queueSource"
        x: 28
        anchors.top: heading.bottom
        width: parent.width - 28 - 112
        text: Player.upNext.length > 0 ? "From " + root.sourceName : "Nothing queued"
        font: KitTheme.footnote
        color: Qt.rgba(1, 1, 1, 0.6)
        elide: Text.ElideRight
    }
    Row {
        id: toggles
        anchors.right: parent.right
        anchors.rightMargin: 28
        y: 4
        spacing: 8
        Capsule {
            objectName: "shuffleToggle"
            glyph: "shuffle"
            active: Player.shuffle
            accessibleName: "Shuffle, " + (Player.shuffle ? "on" : "off")
            onClicked: { Player.shuffle = !Player.shuffle; KitHaptics.selection() }
        }
        Capsule {
            objectName: "repeatToggle"
            glyph: "repeat"
            active: Player.repeat > 0
            badge: Player.repeat === 2 ? "1" : ""
            accessibleName: Player.repeat === 0 ? "Repeat, off" : (Player.repeat === 1 ? "Repeat all" : "Repeat one")
            onClicked: { Player.cycleRepeat(); KitHaptics.selection() }
        }
    }
    KitText {
        objectName: "clearQueue"
        visible: Player.upNext.length > 0
        anchors.right: parent.right
        anchors.rightMargin: 28
        y: toggles.y + toggles.height + 4
        text: "Clear"
        font: KitTheme.footnote
        color: Qt.rgba(1, 1, 1, 0.6)
        MouseArea {
            anchors.fill: parent
            anchors.margins: -10
            onClicked: Player.clearUpNext()
        }
    }

    // ---- list
    ListView {
        id: queueList
        objectName: "queueList"
        y: 60
        width: parent.width
        height: parent.height - y
        clip: true
        model: Player.upNext
        interactive: root.dragIndex < 0
        boundsBehavior: Flickable.DragOverBounds
        boundsMovement: Flickable.StopAtBounds
        // Pull-down at the top: hand it to the card.
        property real _lastO: 0
        property real _lastT: 0
        property real _vy: 0
        property bool _pulling: false
        onVerticalOvershootChanged: {
            if (!dragging || verticalOvershoot >= 0) {
                return
            }
            const now = Date.now(), dt = now - _lastT
            const dy = -verticalOvershoot
            if (dt > 0 && _pulling)
                _vy = _vy * 0.4 + 0.6 * (dy - _lastO) / dt * 1000
            _lastO = dy
            _lastT = now
            _pulling = true
            root.pullDown(dy)
        }
        onDraggingChanged: {
            if (!dragging && _pulling) {
                _pulling = false
                root.pullReleased(_vy)
                _vy = 0
                _lastO = 0
            }
        }

        delegate: Item {
            id: qrow
            required property var modelData
            required property int index
            objectName: "queueRowSwipe"
            width: queueList.width
            height: root.rowHeight
            z: root.dragIndex === index ? 10 : 0
            // Swipe left to reveal Remove (drawn only while revealed: the card behind is a gradient).
            readonly property real maxReveal: 88
            KitSpring { id: swipeS; value: 0; preset: KitMotion.snappy; epsilon: 0.05 }
            function removeNow() {
                KitHaptics.impact(KitHaptics.Medium)
                swipeS.snapTo(0)
                Player.removeUpNext(index)
            }
            Rectangle {
                objectName: "queueRemove"
                anchors.right: parent.right
                height: parent.height
                width: Math.max(0, -swipeS.value)
                visible: width > 0.5
                color: KitTheme.red
                clip: true
                Text {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: Math.max(0, (parent.width - qrow.maxReveal) / 2)
                    text: "Remove"
                    color: "white"
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Medium
                }
                MouseArea { anchors.fill: parent; onClicked: qrow.removeNow() }
            }
            DragHandler {
                id: swipeDrag
                target: null
                yAxis.enabled: false
                enabled: root.dragIndex < 0
                property real start: 0
                onActiveChanged: {
                    if (active) {
                        start = swipeS.value
                        return
                    }
                    const v = centroid.velocity.x
                    const projected = KitMotion.project(swipeS.value, v, 0.998)
                    if (swipeS.value < -qrow.width * 0.6)
                        qrow.removeNow()
                    else
                        swipeS.animateTo(projected < -qrow.maxReveal / 2 || v < -500 ? -qrow.maxReveal : 0)
                }
                onTranslationChanged: {
                    if (!active)
                        return
                    let x = Math.min(0, start + translation.x)
                    if (x < -qrow.maxReveal)
                        x = -qrow.maxReveal - KitMotion.rubberBand(-qrow.maxReveal - x, qrow.width, 0.55) * 1.6
                    swipeS.snapTo(x)
                }
            }
            // Reorder: the dragged row follows the finger, the rows it passes slide by one row.
            readonly property real shift: {
                const from = root.dragIndex, to = root.dropIndex
                if (from < 0 || index === from)
                    return 0
                if (from < to && index > from && index <= to)
                    return -root.rowHeight
                if (from > to && index < from && index >= to)
                    return root.rowHeight
                return 0
            }
            property real shiftAnimated: shift
            Behavior on shiftAnimated { KitSpringBehavior { preset: KitMotion.snappy } }
            transform: Translate { y: root.dragIndex === qrow.index ? root.dragOffset : qrow.shiftAnimated }

            Item {
                id: rowItem
                objectName: "queueRow"
                property string title: qrow.modelData.title
                x: swipeS.value
                width: qrow.width
                height: root.rowHeight
                scale: root.dragIndex === qrow.index ? 1.03 : 1
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    radius: 10
                    color: Qt.rgba(1, 1, 1, root.dragIndex === qrow.index ? 0.14 : (rowTouch.pressed ? 0.08 : 0))
                }
                MouseArea {
                    id: rowTouch
                    anchors.fill: parent
                    onClicked: {
                        if (swipeS.value < -1)
                            swipeS.animateTo(0, 0)          // an open row closes first
                        else
                            Player.jumpToUpNext(qrow.index)
                    }
                }
                CoverArt {
                    x: 28
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    radius: 6
                    source: qrow.modelData.art ?? ""
                    seed: qrow.modelData.seed ?? ""
                }
                Column {
                    x: 28 + 44 + 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: handle.x - x - 8
                    KitText {
                        width: parent.width
                        text: qrow.modelData.title ?? ""
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 15
                        color: "white"
                        elide: Text.ElideRight
                    }
                    KitText {
                        width: parent.width
                        text: qrow.modelData.artist ?? ""
                        font: KitTheme.footnote
                        color: Qt.rgba(1, 1, 1, 0.6)
                        elide: Text.ElideRight
                    }
                }
                Item {
                    id: handle
                    objectName: "queueHandle"
                    x: parent.width - width - 16
                    width: 44
                    height: parent.height
                    Glyph {
                        anchors.centerIn: parent
                        glyph: "handle"
                        size: 20
                        strokeWidth: 1.5
                        color: Qt.rgba(1, 1, 1, 0.4)
                    }
                    MouseArea {
                        anchors.fill: parent
                        preventStealing: true
                        property real startY: 0
                        onPressed: (m) => {
                            startY = mapToItem(queueList, m.x, m.y).y
                            root.beginReorder(qrow.index)
                        }
                        onPositionChanged: (m) => {
                            if (pressed)
                                root.moveReorder(mapToItem(queueList, m.x, m.y).y - startY)
                        }
                        onReleased: root.endReorder()
                        onCanceled: root.endReorder()
                    }
                }
            }
        }
    }

    // ---- reorder state
    property int dragIndex: -1
    property int dropIndex: -1
    property real dragOffset: 0
    function beginReorder(i) {
        dragIndex = i
        dropIndex = i
        dragOffset = 0
        KitHaptics.selection()
    }
    function moveReorder(dy) {
        if (dragIndex < 0)
            return
        const n = Player.upNext.length
        // Keep the row inside the list.
        const minOff = -dragIndex * rowHeight, maxOff = (n - 1 - dragIndex) * rowHeight
        dragOffset = KitMotion.clamp(dy, minOff - rowHeight / 2, maxOff + rowHeight / 2)
        const target = Math.max(0, Math.min(n - 1, dragIndex + Math.round(dragOffset / rowHeight)))
        if (target !== dropIndex) {
            dropIndex = target
            KitHaptics.selection()
        }
        // Autoscroll near the list edges.
        const yInList = dragIndex * rowHeight + dragOffset - queueList.contentY
        autoscroll.dir = yInList < 30 ? -1 : (yInList > queueList.height - rowHeight - 30 ? 1 : 0)
    }
    function endReorder() {
        autoscroll.dir = 0
        if (dragIndex < 0)
            return
        const from = dragIndex, to = dropIndex
        dragIndex = -1
        dropIndex = -1
        dragOffset = 0
        if (from !== to)
            Player.moveUpNext(from, to)
    }
    Timer {
        id: autoscroll
        property int dir: 0
        interval: 16
        repeat: true
        running: dir !== 0
        onTriggered: {
            const maxY = Math.max(0, queueList.contentHeight - queueList.height)
            const before = queueList.contentY
            queueList.contentY = KitMotion.clamp(queueList.contentY + dir * 6, 0, maxY)
            root.dragOffset += queueList.contentY - before
        }
    }

    component Capsule: Item {
        id: cap
        property string glyph
        property bool active: false
        property string badge: ""
        property string accessibleName
        signal clicked()
        width: 44
        height: 30
        Accessible.role: Accessible.Button
        Accessible.name: accessibleName
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: cap.active ? "white" : Qt.rgba(1, 1, 1, capTouch.pressed ? 0.25 : 0.15)
        }
        Glyph {
            anchors.centerIn: parent
            glyph: cap.glyph
            size: 18
            color: cap.active ? "black" : "white"
        }
        Rectangle {
            visible: cap.badge !== ""
            x: parent.width - width / 2 - 6
            y: -3
            width: 14
            height: 14
            radius: 7
            color: cap.active ? "black" : "white"
            Text {
                anchors.centerIn: parent
                text: cap.badge
                font.family: KitTheme.fontFamily
                font.pixelSize: 9
                font.weight: Font.Bold
                color: cap.active ? "white" : "black"
            }
        }
        MouseArea { id: capTouch; anchors.fill: parent; onClicked: cap.clicked() }
    }
}
