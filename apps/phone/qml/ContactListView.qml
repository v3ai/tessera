import QtQuick
import Tessera.Kit

// The contact list of the Contacts app (spec 4.2), drawn by Phone from the shared store: search
// field under the title, My Card, A-Z sections of 44 pt rows ("Given **Family**"), a footer with the
// count and the alphabet index on the right edge (over the rows, no gutter). Rows: "contactRow<i>".
//   ContactListView { anchors.fill: parent; store: contacts; onPicked: (c) => ... }
ListView {
    id: view
    property var store: null
    property bool showMyCard: true
    property bool searching: store !== null && store.filter !== ""
    property bool indexEnabled: true
    readonly property bool indexShown: indexEnabled && !searching && store !== null && store.total >= 12
    signal picked(var contact)
    signal pickedMe(var contact)
    signal rowLongPressed(Item row, real x, real y, var contact)

    clip: true
    boundsBehavior: Flickable.DragAndOvershootBounds
    bottomMargin: KitTheme.spacing.xxl
    cacheBuffer: 600
    model: store
    // The header grows once My Card is known: stay at the top until the user scrolls.
    property bool _touched: false
    onMovementStarted: _touched = true
    onOriginYChanged: if (!_touched && !moving) contentY = originY - topMargin
    onTopMarginChanged: if (!_touched && !moving) contentY = originY - topMargin
    section.property: "section"
    section.criteria: ViewSection.FullString

    header: Column {
        width: view.width
        Item {
            width: view.width
            height: 52
            SearchField {
                id: search
                objectName: "contactsSearch"
                x: KitTheme.margin
                y: KitTheme.spacing.s
                width: parent.width - 2 * KitTheme.margin
                placeholder: "Search"
                onTextEdited: (t) => { if (view.store) view.store.filter = t }
                onCancelled: if (view.store) view.store.filter = ""
            }
        }
        // My Card: avatar 60, name, "My Card"; hidden while searching.
        Item {
            id: myCard
            objectName: "myCardRow"
            readonly property var me: view.store ? view.store.me : ({})
            visible: view.showMyCard && !view.searching && me.uid !== undefined
            width: view.width
            height: visible ? PhoneTokens.myCardHeight : 0
            Accessible.role: Accessible.Button
            Accessible.name: (me.name || "") + ", My Card"
            Rectangle {
                anchors.fill: parent
                color: KitTheme.pressedFill
                opacity: meArea.pressed ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: meArea.pressed ? 0 : KitMotion.slow } }
            }
            PersonAvatar {
                x: KitTheme.margin
                anchors.verticalCenter: parent.verticalCenter
                size: 60
                name: myCard.me.name || ""
                given: myCard.me.given || ""
                family: myCard.me.family || ""
            }
            Column {
                x: KitTheme.margin + 60 + KitTheme.spacing.m
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - KitTheme.margin
                KitText {
                    width: parent.width
                    text: myCard.me.name || ""
                    font: KitTheme.title3
                }
                KitText {
                    text: "My Card"
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: KitTheme.hairline
                color: KitTheme.separator
            }
            MouseArea {
                id: meArea
                anchors.fill: parent
                onClicked: view.pickedMe(myCard.me)
            }
        }
    }

    section.delegate: Item {
        id: head
        required property string section
        objectName: "sectionHeader"
        width: view.width
        height: PhoneTokens.sectionHeaderHeight
        Rectangle {
            anchors.fill: parent
            color: KitTheme.background
        }
        KitText {
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            text: head.section
            font: PhoneTokens.sectionFont
            color: KitTheme.secondaryLabel
        }
    }

    delegate: Item {
        id: row
        required property int index
        required property var model
        objectName: "contactRow" + index
        readonly property string title: model.name !== undefined ? model.name : ""
        readonly property bool lastInSection: ListView.nextSection !== ListView.section || index === view.count - 1
        width: view.width
        height: PhoneTokens.contactRowHeight
        Accessible.role: Accessible.Button
        Accessible.name: title
        Rectangle {
            anchors.fill: parent
            color: KitTheme.pressedFill
            opacity: rowLit.lit ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: rowLit.lit ? 0 : KitMotion.slow } }
        }
        // "Given " regular + "Family" bold (a company-only card is all bold).
        Text {
            objectName: "rowTitle"
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - KitTheme.margin - PhoneTokens.indexWidth
            elide: Text.ElideRight
            textFormat: Text.StyledText
            font: KitTheme.body
            color: KitTheme.label
            text: {
                const esc = (s) => (s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;")
                const lead = row.model.lead || ""
                return (lead !== "" ? esc(lead) + " " : "") + "<b>" + esc(row.model.bold || row.title) + "</b>"
            }
        }
        Rectangle {
            visible: !row.lastInSection
            anchors.bottom: parent.bottom
            x: KitTheme.margin
            width: parent.width - x
            height: KitTheme.hairline
            color: KitTheme.separator
        }
        Timer {
            id: rowLit
            property bool lit: false
            interval: PhoneTokens.pressDelayMs
            onTriggered: lit = true
        }
        MouseArea {
            anchors.fill: parent
            pressAndHoldInterval: 500
            onPressed: rowLit.restart()
            onReleased: { rowLit.stop(); rowLit.lit = false }
            onCanceled: { rowLit.stop(); rowLit.lit = false }
            onClicked: view.picked(view.store.get(row.index))
            onPressAndHold: (m) => { rowLit.stop(); rowLit.lit = false; view.rowLongPressed(row, m.x, m.y, view.store.get(row.index)) }
        }
    }

    footer: Item {
        width: view.width
        height: view.count > 0 && !view.searching ? 56 : 0
        KitText {
            objectName: "contactsFooter"
            visible: parent.height > 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: KitTheme.spacing.xxl
            text: view.count + (view.count === 1 ? " Contact" : " Contacts")
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }

    Rectangle {
        // Backing colour for overscroll areas, behind the content.
        parent: view
        z: -1
        anchors.fill: parent
        color: KitTheme.background
    }

    // ----- alphabet index (overlays the trailing 16 pt of the rows)
    Item {
        id: alphaIndex
        objectName: "contactsIndex"
        parent: view
        z: 5
        visible: view.indexShown
        readonly property var letters: "ABCDEFGHIJKLMNOPQRSTUVWXYZ#".split("")
        readonly property real avail: view.height - view.topMargin - view.bottomMargin - 16
        readonly property real pitch: Math.min(14, avail / letters.length)
        x: view.width - PhoneTokens.indexWidth
        y: view.topMargin + 8 + (avail - pitch * letters.length) / 2
        width: PhoneTokens.indexWidth
        height: pitch * letters.length
        property string current: ""
        property real bubbleY: 0
        property real show: indexArea.pressed ? 1 : 0
        Behavior on show { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }

        function scrubTo(y) {
            const i = Math.max(0, Math.min(letters.length - 1, Math.floor(y / pitch)))
            bubbleY = Math.max(0, Math.min(height, y))
            const have = view.store ? view.store.sections : []
            let t = ""
            for (let k = i; k < letters.length && t === ""; ++k)
                if (have.indexOf(letters[k]) >= 0)
                    t = letters[k]
            if (t === "" && have.length > 0)
                t = have[have.length - 1]
            if (t === "" || t === current)
                return
            current = t
            KitHaptics.selection()
            const r = view.store.rowForSection(t)
            if (r >= 0)
                view.positionViewAtIndex(r, ListView.Beginning)
        }

        Column {
            Repeater {
                model: alphaIndex.letters
                delegate: KitText {
                    required property string modelData
                    width: alphaIndex.width
                    height: alphaIndex.pitch
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    elide: Text.ElideNone
                    font: PhoneTokens.indexFont
                    color: KitTheme.accent
                }
            }
        }
        Rectangle {
            objectName: "indexBubble"
            visible: alphaIndex.show > 0.01
            opacity: alphaIndex.show
            scale: 0.6 + 0.4 * alphaIndex.show
            width: 56
            height: 56
            radius: KitTheme.radius.medium
            x: -width - KitTheme.spacing.l
            y: alphaIndex.bubbleY - height / 2
            color: KitTheme.chromeFill
            KitText {
                anchors.centerIn: parent
                text: alphaIndex.current
                font: KitTheme.title1
                elide: Text.ElideNone
            }
        }
        MouseArea {
            id: indexArea
            anchors.fill: parent
            anchors.leftMargin: -KitTheme.spacing.s
            preventStealing: true
            onPressed: (m) => alphaIndex.scrubTo(m.y)
            onPositionChanged: (m) => alphaIndex.scrubTo(m.y)
            onReleased: alphaIndex.current = ""
            onCanceled: alphaIndex.current = ""
        }
    }
    function scrubTo(y) { alphaIndex.scrubTo(y) }
}
