// AlphaList — alphabetical app list with sticky section headers and an A-Z scrubber.
import QtQuick
import Tessera.Core
import "Library.js" as Lib

Item {
    id: root
    // Rows sorted by name: [{appId, name}]
    property var rows: []
    signal appActivated(string appId, Item iconItem)
    signal appHeld(string appId, Item iconItem)
    signal appDragStarted(string appId, point scenePoint)
    signal appDragMoved(point scenePoint)
    signal appDragEnded()

    readonly property alias list: list
    readonly property alias scrubber: scrubber
    property bool showScrubber: true

    function scrollToLetter(letter: var): void {
        const r = Lib.rowForLetter(rows, letter)
        if (r >= 0)
            list.positionViewAtIndex(r, ListView.Beginning)
    }

    onRowsChanged: {
        listModel.clear()
        const idx = Lib.letterIndex(rows)
        const avail = {}
        for (const k in idx)
            avail[k] = true
        scrubber.available = avail
        rows.forEach(r => listModel.append({ appId: r.appId, name: r.name, letter: Lib.letterOf(r.name) }))
    }
    ListModel { id: listModel }

    ListView {
        id: list
        objectName: "alphaList"
        anchors.fill: parent
        anchors.rightMargin: root.showScrubber ? scrubber.width : 0
        model: listModel
        clip: true
        bottomMargin: Theme.safeArea.bottom + Theme.spacing.l
        boundsBehavior: Flickable.DragAndOvershootBounds
        keyNavigationEnabled: false
        section.property: "letter"
        section.criteria: ViewSection.FullString
        section.labelPositioning: ViewSection.InlineLabels | ViewSection.CurrentLabelAtStart
        section.delegate: Rectangle {
            required property string section
            objectName: "sectionHeader" + section
            width: list.width
            height: 30
            color: Theme.secondaryBackground
            ShellText {
                x: Theme.margin
                anchors.verticalCenter: parent.verticalCenter
                text: parent.section
                font: Qt.font({ family: Theme.footnote.family, pixelSize: Theme.footnote.pixelSize, weight: Font.DemiBold })
                color: Theme.secondaryLabel
            }
        }
        delegate: Item {
            id: row
            required property string appId
            required property string name
            required property int index
            objectName: "listRow" + index
            Accessible.role: Accessible.Button
            Accessible.name: row.name
            Accessible.onPressAction: root.appActivated(row.appId, icon)
            width: list.width
            height: 60
            readonly property bool lastInSection: index + 1 >= listModel.count || listModel.get(index + 1).letter !== row.letterOfRow
            readonly property string letterOfRow: Lib.letterOf(name)

            Rectangle {
                anchors.fill: parent
                color: tap.pressed ? Theme.tertiaryFill : "transparent"
            }
            AppIcon {
                id: icon
                x: Theme.margin
                anchors.verticalCenter: parent.verticalCenter
                appId: row.appId
                size: 40
                pressed: tap.pressed
            }
            ShellText {
                anchors.left: icon.right
                anchors.leftMargin: Theme.spacing.m
                anchors.right: parent.right
                anchors.rightMargin: Theme.spacing.m
                anchors.verticalCenter: parent.verticalCenter
                text: row.name
                font: Theme.body
            }
            Rectangle {
                visible: !row.lastInSection
                x: icon.x + icon.width + Theme.spacing.m
                width: parent.width - x
                height: 1 / Screen.devicePixelRatio
                anchors.bottom: parent.bottom
                color: Theme.separator
            }
            HoldArea {
                id: tap
                anchors.fill: parent
                onTapped: root.appActivated(row.appId, icon)
                onHeld: root.appHeld(row.appId, icon)
                onDragStarted: (p) => root.appDragStarted(row.appId, p)
                onDragMoved: (p) => root.appDragMoved(p)
                onDragEnded: root.appDragEnded()
            }
        }
    }

    SectionScrubber {
        id: scrubber
        objectName: "scrubber"
        visible: root.showScrubber
        anchors {
            right: parent.right
            top: parent.top
            bottom: parent.bottom
            topMargin: Theme.spacing.s
            bottomMargin: Theme.safeArea.bottom + Theme.spacing.l
        }
        letters: Lib.alphabet()
        onLetterSelected: (l) => root.scrollToLetter(l)
    }
}
