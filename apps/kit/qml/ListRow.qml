// ListRow - one row of a ListSection. Variants are property combinations:
//   ListRow { title: "Wi-Fi"; value: "Home"; chevron: true }          value + chevron
//   ListRow { title: "Airplane mode"; showSwitch: true; checked: false; onToggled: (on) => ... }
//   ListRow { title: "Storage"; subtitle: "12 GB of 64 GB used" }       detail (second line)
//   ListRow { title: "Delete all"; destructive: true }
//   ListRow { iconName: "wifi"; iconColor: KitTheme.blue; title: "Wi-Fi" }  coloured icon tile
// Extra custom trailing content goes into `trailingContent` (default property).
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
    readonly property bool pressed: area.pressed && selectable && !showSwitch
    default property alias trailingContent: trailing.data
    signal clicked()
    signal toggled(bool on)
    signal longPressed(real x, real y)      // in row coordinates

    implicitWidth: parent ? parent.width : 320
    implicitHeight: Math.max(KitTheme.rowHeight, textCol.implicitHeight + 2 * 11)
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
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }

    Rectangle {
        id: tile
        visible: row.iconName !== ""
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: KitTheme.iconTile
        height: KitTheme.iconTile
        radius: 7
        color: row.iconColor
        KitIcon {
            anchors.centerIn: parent
            name: row.iconName
            size: 18
            color: "#FFFFFF"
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
        }
        KitText {
            objectName: "rowSubtitle"
            width: parent.width
            visible: row.subtitle !== ""
            text: row.subtitle
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }

    Row {
        id: trailingRow
        anchors.verticalCenter: parent.verticalCenter
        x: row.width - width - KitTheme.margin
        spacing: KitTheme.spacing.s
        KitText {
            objectName: "rowValue"
            visible: row.value !== ""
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
        Toggle {
            id: sw
            objectName: "rowSwitch"
            visible: row.showSwitch
            anchors.verticalCenter: parent.verticalCenter
            enabled: row.enabled
            onToggled: { row.checked = checked; row.toggled(checked) }
            Binding { target: sw; property: "checked"; value: row.checked }
        }
        KitIcon {
            visible: row.checkmark
            anchors.verticalCenter: parent.verticalCenter
            name: "check"
            size: 20
            strokeWidth: 2.4
            color: KitTheme.accent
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
