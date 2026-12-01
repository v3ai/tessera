// EditPreview - an image that keeps showing the last finished frame while the next source loads
// (two Images, swapped when the new one is ready), so live edits never flash an empty frame.
// Source changes are coalesced to at most one request per ~33 ms.
import QtQuick

Item {
    id: root
    property string source: ""
    property int fillMode: Image.PreserveAspectFit
    property int maxSize: 1200
    readonly property string shownSource: front === 0 ? a.source : b.source
    readonly property bool loading: a.status === Image.Loading || b.status === Image.Loading
    property int front: 0

    onSourceChanged: throttle.restart()
    Timer {
        id: throttle
        interval: 33
        onTriggered: root._load()
    }
    function _load() {
        const want = root.source
        const cur = front === 0 ? a : b, back = front === 0 ? b : a
        if (String(cur.source) === want && cur.status === Image.Ready)
            return
        back.source = want
        if (want === "" || back.status === Image.Ready)
            front = back === a ? 0 : 1
    }

    Image {
        id: a
        anchors.fill: parent
        visible: root.front === 0
        fillMode: root.fillMode
        asynchronous: true
        cache: false
        sourceSize.width: root.maxSize
        sourceSize.height: root.maxSize
        onStatusChanged: if (status === Image.Ready && root.front !== 0 && String(source) === root.source) root.front = 0
    }
    Image {
        id: b
        anchors.fill: parent
        visible: root.front === 1
        fillMode: root.fillMode
        asynchronous: true
        cache: false
        sourceSize.width: root.maxSize
        sourceSize.height: root.maxSize
        onStatusChanged: if (status === Image.Ready && root.front !== 1 && String(source) === root.source) root.front = 1
    }
}
