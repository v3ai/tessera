// EmojiPage - the emoji keyboard (docs/specs/keyboard.md 2.13): sticky section headings,
// a horizontally scrolling grid of 5 rows, and a category bar (ABC, 9 categories, delete).
// Fills the bar + key area of KeyboardView; the bottom strip stays the view's.
import QtQuick
import Tessera.Core

Item {
    id: page
    objectName: "emojiPage"
    property KeyboardEngine engine
    property var emojiData: null

    readonly property real cellWidth: KbStyle.emojiCellWidth
    readonly property real cellHeight: KbStyle.emojiCellHeight
    readonly property string emojiFont: Qt.fontFamilies().indexOf("Noto Color Emoji") >= 0 ? "Noto Color Emoji" : Theme.fontFamily
    readonly property var sections: emojiData ? emojiData.sections : []
    // Section whose columns are at the left edge (follows the scroll position).
    readonly property int currentSection: {
        if (!emojiData || sections.length === 0)
            return 0
        if (grid.atXEnd && grid.contentWidth > grid.width && _jumpSection >= 0)
            return _jumpSection
        var col = Math.floor((grid.contentX + cellWidth / 2) / cellWidth)
        return emojiData.sectionAt(col * emojiData.rows)
    }
    property int _jumpSection: -1

    function scrollToSection(id: var): void {
        var i = emojiData ? emojiData.sectionIndex(id) : -1
        if (i < 0)
            return
        _jumpSection = i
        var target = Math.min(sections[i].column * cellWidth, Math.max(0, grid.contentWidth - grid.width))
        jump.stop()
        jump.to = target
        jump.start()
    }

    Component.onCompleted: if (emojiData) emojiData.refresh()

    // ---- sticky section headings
    Item {
        id: headings
        width: parent.width
        height: KbStyle.emojiHeadingHeight
        y: 4
        clip: true
        Repeater {
            model: page.sections
            Text {
                required property var modelData
                required property int index
                readonly property real start: modelData.column * page.cellWidth - grid.contentX
                readonly property real next: index + 1 < page.sections.length
                                             ? page.sections[index + 1].column * page.cellWidth - grid.contentX : 1e9
                x: Math.min(Math.max(start + Theme.spacing.s, Theme.spacing.s), next - width - Theme.spacing.s)
                visible: next > 0 && start < headings.width
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.name.toUpperCase()
                color: Theme.secondaryLabel
                font.family: Theme.fontFamily
                font.pixelSize: KbStyle.emojiHeadingSize
                font.weight: Font.DemiBold
            }
        }
    }

    GridView {
        id: grid
        objectName: "emojiGrid"
        y: headings.y + headings.height
        width: parent.width
        height: page.cellHeight * (page.emojiData ? page.emojiData.rows : 5)
        flow: GridView.FlowTopToBottom
        cellWidth: page.cellWidth
        cellHeight: page.cellHeight
        model: page.emojiData ? page.emojiData.cells : []
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        cacheBuffer: page.cellWidth * 4
        onMovementStarted: { jump.stop(); page._jumpSection = -1 }

        delegate: Item {
            id: cell
            required property string modelData
            required property int index
            width: page.cellWidth
            height: page.cellHeight
            objectName: "emoji_" + index

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Theme.radius.small
                color: KbStyle.emojiPressed
                visible: area.pressed && cell.modelData !== ""
            }
            Text {
                anchors.centerIn: parent
                text: cell.modelData
                font.family: page.emojiFont
                color: KbStyle.keyLabel   // monochrome fallback glyphs; colour fonts ignore it
                font.pixelSize: KbStyle.emojiSize * 0.9
            }
            MouseArea {
                id: area
                anchors.fill: parent
                enabled: cell.modelData !== ""
                preventStealing: tones.visible
                onPressAndHold: {
                    if (page.emojiData && page.emojiData.hasTones(cell.modelData))
                        tones.open(cell, page.emojiData.toneVariants(cell.modelData))
                }
                onPositionChanged: (mouse) => { if (tones.visible) tones.track(cell.mapToItem(page, mouse.x, mouse.y)) }
                onReleased: {
                    if (tones.visible) {
                        var t = tones.chosen()
                        tones.close()
                        if (t !== "")
                            page.pick(t)
                    }
                }
                onClicked: if (!tones.visible) page.pick(cell.modelData)
            }
        }
    }

    function pick(e: var): void {
        engine.commitEmoji(e)
        if (emojiData)
            emojiData.use(e)
    }

    SpringAnimation {
        id: jump
        target: grid
        property: "contentX"
        readonly property var _p: Motion.qtSpring(KbMotion.emojiScroll)
        spring: _p.spring
        damping: _p.damping
        epsilon: 0.25
    }

    // ---- skin-tone variants for a held emoji
    Item {
        id: tones
        objectName: "emojiTones"
        visible: false
        z: 5
        property var variants: []
        property int current: 0
        function open(cellItem: var, list: var): void {
            variants = list
            var p = cellItem.mapToItem(page, cellItem.width / 2, 0)
            width = list.length * page.cellWidth
            height = page.cellHeight + 8
            x = Math.max(4, Math.min(page.width - 4 - width, p.x - width / 2))
            y = Math.max(0, p.y - height - 4)
            current = 0
            visible = true
            page.engine.haptic("selection")
        }
        function track(pt: var): void {
            var i = Math.max(0, Math.min(variants.length - 1, Math.floor((pt.x - x) / page.cellWidth)))
            if (i !== current) {
                current = i
                page.engine.haptic("selection")
            }
        }
        function chosen(): var { return variants.length ? variants[current] : "" }
        function close(): void { visible = false; variants = [] }

        Rectangle {
            anchors.fill: parent
            radius: KbStyle.alternatesRadius
            color: KbStyle.keyFill
            border.width: 0.5
            border.color: KbStyle.popupShadow
        }
        Row {
            anchors.centerIn: parent
            Repeater {
                model: tones.variants
                Item {
                    required property string modelData
                    required property int index
                    width: page.cellWidth
                    height: page.cellHeight
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: KbStyle.alternatesCellRadius
                        color: KbStyle.alternatesHighlight
                        visible: tones.current === parent.index
                    }
                    Text {
                        anchors.centerIn: parent
                        text: parent.modelData
                        font.family: page.emojiFont
                        color: KbStyle.keyLabel   // monochrome fallback glyphs; colour fonts ignore it
                        font.pixelSize: KbStyle.emojiSize * 0.9
                    }
                }
            }
        }
    }

    // ---- category bar
    Item {
        id: categories
        objectName: "emojiCategories"
        y: parent.height - height
        width: parent.width
        height: KbStyle.emojiCategoryBar
        readonly property var ids: ["recent", "smileys", "nature", "food", "activity", "travel", "objects", "symbols", "flags"]
        readonly property real slot: (width - 2 * 44 - 2 * Theme.spacing.xs) / ids.length

        Item {
            objectName: "emojiAbc"
            x: Theme.spacing.xs
            width: 44
            height: parent.height
            Accessible.role: Accessible.Button
            Accessible.name: "Letters"
            Text {
                anchors.centerIn: parent
                text: "ABC"
                color: KbStyle.keyLabel
                font.family: Theme.fontFamily
                font.pixelSize: KbStyle.functionSize
                font.weight: KbStyle.labelWeight
            }
            MouseArea {
                anchors.fill: parent
                onPressed: { page.engine.keySound("modifier"); page.engine.haptic("selection") }
                onClicked: page.engine.layer = "letters"
            }
        }
        Repeater {
            model: categories.ids
            Item {
                required property string modelData
                required property int index
                objectName: "emojiCategory_" + modelData
                x: Theme.spacing.xs + 44 + index * categories.slot
                width: categories.slot
                height: categories.parent ? categories.height : 0
                readonly property bool current: page.sections.length > index && page.currentSection === index
                Accessible.role: Accessible.Button
                Accessible.name: page.sections.length > index ? page.sections[index].name : modelData
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, 30)
                    height: width
                    radius: width / 2
                    color: KbStyle.emojiCategoryCurrent
                    visible: parent.current
                }
                KbGlyph {
                    anchors.centerIn: parent
                    name: parent.modelData
                    size: KbStyle.emojiCategoryGlyph
                    strokeWidth: 2
                    color: parent.current ? KbStyle.keyLabel : KbStyle.stripGlyph
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { page.engine.haptic("selection"); page.scrollToSection(parent.modelData) }
                }
            }
        }
        Item {
            objectName: "emojiDelete"
            x: parent.width - 44 - Theme.spacing.xs
            width: 44
            height: parent.height
            Accessible.role: Accessible.Button
            Accessible.name: "Delete"
            KbGlyph {
                anchors.centerIn: parent
                name: delArea.pressed ? "deleteOn" : "delete"
                size: 24
                color: KbStyle.keyLabel
                knockoutColor: KbStyle.panelFallback
            }
            MouseArea {
                id: delArea
                anchors.fill: parent
                onPressed: page.engine.deletePressed()
                onReleased: page.engine.deleteReleased()
                onCanceled: page.engine.deleteReleased()
            }
        }
    }
}
