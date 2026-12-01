// ListRow - one row of a ListSection. Variants are property combinations:
//   ListRow { title: "Wi-Fi"; value: "Home"; chevron: true }          value + chevron
//   ListRow { title: "Airplane mode"; showSwitch: true; checked: false; onToggled: (on) => ... }
//   ListRow { title: "Storage"; subtitle: "12 GB of 64 GB used" }       detail (second line)
//   ListRow { title: "Delete all"; destructive: true }
//   ListRow { iconName: "wifi"; iconColor: KitTheme.blue; title: "Wi-Fi" }  coloured icon tile
// Extra custom trailing content goes into `trailingContent` (default property).
// At accessibility text sizes (`stacked`) the value moves under the title, text wraps instead of
// truncating and the row grows with the text (foundations spec 3.8).
// Context menu: set `contextMenu` (a ContextMenu) and optionally `contextMenuItems`; holding the
// row squeezes it from 0.15 s and at 0.5 s lifts it out as a preview with the menu beside it;
// sliding the same finger onto a row of the menu and lifting chooses it. Rows that open a menu
// themselves from onLongPressed (popupFrom(row, x, y)) get the same finger scrubbing.
import QtQuick

Item {
    id: row
    property string title
    property string subtitle
    property string value
    property string iconName
    property color iconColor: KitTheme.blue
    property bool chevron: false
    property bool showSwitch: false
    property bool checked: false
    property bool destructive: false
    property bool checkmark: false          // trailing check (selection lists)
    property bool selectable: true          // false: no pressed highlight / click
    property bool isLast: false             // set by ListSection
    property bool isFirst: false            // set by ListSection
    property real cornerRadius: 0           // set by ListSection (inset sections round the first/last row)
    property bool showSeparator: !isLast
    property Item contextMenu: null         // a ContextMenu: hold the row to open it with a preview
    property var contextMenuItems: undefined // rows for this row's menu (default: the menu's items)
    readonly property bool pressed: area.pressed && selectable && !showSwitch && _scrubMenu === null
    // Value under the title instead of trailing (accessibility text sizes).
    readonly property bool stacked: KitTheme.isAccessibilitySize
    // The card colour behind this row (ListSection / GroupedListView draw it): elevated in overlays.
    readonly property color backgroundColor: KitTheme.bg("secondaryGrouped", row.Elevation.elevated)
    default property alias trailingContent: trailing.data
    signal clicked()
    signal toggled(bool on)
    signal longPressed(real x, real y)      // in row coordinates

    // ---- hold: squeeze toward 0.97 from 0.15 s, commit at 0.5 s (only with a context menu)
    property real _hold: 0
    property Item _scrubMenu: null          // set by ContextMenu while this row's finger is down
    function _beginScrub() { area.preventStealing = true }
    // The hold animation and squeeze spring are made on the first press of a row that has a
    // context menu; rows without one (most of a long list) never pay for them.
    property QtObject _holdFx: null
    readonly property real _squeeze: _holdFx ? _holdFx.squeeze.value : 1
    Component {
        id: holdFxComponent
        QtObject {
            readonly property SequentialAnimation anim: SequentialAnimation {
                PauseAnimation { duration: 150 }
                NumberAnimation { target: row; property: "_hold"; from: 0; to: 1; duration: 350 }
            }
            readonly property KitSpring squeeze: KitSpring { value: 1; preset: KitMotion.press }
        }
    }
    on_HoldChanged: if (_holdFx && _holdFx.anim.running) _holdFx.squeeze.snapTo(1 - 0.03 * _hold)
    function _startHold() {
        if (!_holdFx)
            _holdFx = holdFxComponent.createObject(row)
        _holdFx.anim.restart()
    }
    function _releaseHold() {
        if (!_holdFx)
            return                          // never pressed with a menu: nothing is held
        _holdFx.anim.stop()
        _hold = 0
        if (_holdFx.squeeze.value !== 1)
            _holdFx.squeeze.animateTo(1, 0)
    }
    transform: Scale {
        origin.x: row.width / 2
        origin.y: row.height / 2
        xScale: row._squeeze
        yScale: row._squeeze
    }

    implicitWidth: parent ? parent.width : 320
    // Minimum height grows with the text at large sizes: max(44, body leading + 22).
    implicitHeight: Math.max(KitTheme.rowHeight, KitTheme.leading.body + 22, textCol.implicitHeight + 2 * 11)
    width: parent ? parent.width : implicitWidth
    opacity: enabled ? 1 : 0.4

    readonly property real textLeft: KitTheme.margin + (iconName !== "" ? KitTheme.iconTile + KitTheme.spacing.m : 0)

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row.pressed ? 0 : KitMotion.normal } }
    }

    // The row's tap area sits BELOW the text and trailing content, so interactive trailing
    // controls (a SegmentedControl, Stepper, KitButton...) get their own presses; labels and icons
    // do not take touches, so taps on them still reach the row.
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: row.enabled && row.selectable && !row.showSwitch
        pressAndHoldInterval: 500
        // The switch handles its own taps; the rest of a switch row toggles it too.
        onClicked: row.clicked()
        property point pressPos
        property bool holdCancelled: false
        onPressed: (m) => {
            pressPos = Qt.point(m.x, m.y)
            holdCancelled = false
            if (row.contextMenu)
                row._startHold()
        }
        onPressAndHold: (m) => {
            if (holdCancelled)
                return
            if (row.contextMenu) {
                row._releaseHold()
                row.contextMenu.popupFor(row, row.contextMenuItems)
                return
            }
            KitHaptics.impact(KitHaptics.Medium)
            row.longPressed(m.x, m.y)
        }
        onPositionChanged: (m) => {
            if (row._scrubMenu) {
                const p = mapToItem(null, m.x, m.y)
                row._scrubMenu.scrubMove(p.x, p.y)
            } else if (!holdCancelled && Math.hypot(m.x - pressPos.x, m.y - pressPos.y) > KitTheme.hysteresis) {
                holdCancelled = true             // moved before the hold committed
                row._releaseHold()
            }
        }
        onReleased: (m) => {
            row._releaseHold()
            if (row._scrubMenu) {
                const p = mapToItem(null, m.x, m.y)
                row._scrubMenu.scrubRelease(p.x, p.y)
                row._scrubMenu = null
            }
            preventStealing = false
        }
        onCanceled: {
            row._releaseHold()
            row._scrubMenu = null
            preventStealing = false
        }
    }

    // Optional parts (icon tile, stacked value, subtitle, switch, checkmark) are only created
    // when the row uses them: a plain row is about a third of the items it used to be, which is
    // what a list pays for every row that scrolls in.
    Loader {
        id: tile
        active: row.iconName !== ""
        visible: active
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: Rectangle {
            width: KitTheme.iconTile
            height: KitTheme.iconTile
            radius: KitTheme.radius.iconTile
            color: row.iconColor
            KitIcon {
                anchors.centerIn: parent
                name: row.iconName
                size: 18
                color: KitTheme.accentForeground
            }
        }
    }

    Column {
        id: textCol
        x: row.textLeft
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, trailingRow.x - x - KitTheme.spacing.s)
        spacing: 1
        KitText {
            objectName: "rowTitle"
            width: parent.width
            text: row.title
            color: row.destructive ? KitTheme.red : KitTheme.label
            wrapMode: row.stacked ? Text.WordWrap : Text.NoWrap
            elide: row.stacked ? Text.ElideNone : Text.ElideRight
        }
        Loader {
            // The value under the title at accessibility sizes.
            active: row.stacked && row.value !== ""
            visible: active
            width: parent.width
            sourceComponent: KitText {
                objectName: "rowValue"
                text: row.value
                color: KitTheme.secondaryLabel
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }
        Loader {
            active: row.subtitle !== ""
            visible: active
            width: parent.width
            sourceComponent: KitText {
                objectName: "rowSubtitle"
                text: row.subtitle
                textStyle: "footnote"
                color: KitTheme.secondaryLabel
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }
    }

    Row {
        id: trailingRow
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - KitTheme.margin
        spacing: KitTheme.spacing.s
        KitText {
            objectName: row.stacked ? "rowValueTrailing" : "rowValue"
            visible: row.value !== "" && !row.stacked
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            color: KitTheme.secondaryLabel
            width: Math.min(implicitWidth, row.width * 0.5)
        }
        Item {
            id: trailing
            width: childrenRect.width
            height: childrenRect.height
            anchors.verticalCenter: parent.verticalCenter
        }
        Loader {
            active: row.showSwitch
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Toggle {
                id: sw
                objectName: "rowSwitch"
                enabled: row.enabled
                onToggled: { row.checked = checked; row.toggled(checked) }
                Binding { target: sw; property: "checked"; value: row.checked }
            }
        }
        Loader {
            active: row.checkmark
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: KitIcon {
                name: "check"
                size: 20
                strokeWidth: 2.4
                color: KitTheme.accent
            }
        }
        KitIcon {
            objectName: "rowChevron"
            visible: row.chevron
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 16
            strokeWidth: 2.6
            color: KitTheme.tertiaryLabel
        }
    }

    Rectangle {
        visible: row.showSeparator
        anchors.bottom: parent.bottom
        x: row.textLeft
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    MouseArea {
        anchors.fill: parent
        enabled: row.enabled && row.showSwitch
        anchors.rightMargin: 70
        onClicked: { row.checked = !row.checked; KitHaptics.selection(); row.toggled(row.checked) }
    }
}
