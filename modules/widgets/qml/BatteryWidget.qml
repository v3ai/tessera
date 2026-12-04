// BatteryWidget — ring gauges for the phone and connected Bluetooth devices.
//
// Devices come from Bluetooth.devices: connected entries that report a
// `battery` level (0..1, or 0..100). Under TESSERA_MOCK the mock devices have
// no battery, so a few sample devices are shown instead.
import QtQuick
import Tessera.Core
import Tessera.Services

WidgetFrame {
    id: root
    size: "small"

    readonly property var _mockDevices: [
        { name: "Earbuds", type: "headphones", battery: 0.64 },
        { name: "Watch", type: "watch", battery: 0.41 },
        { name: "Keyboard", type: "keyboard", battery: 0.87 }
    ]
    function _norm(b: var): var { return b > 1 ? b / 100 : b }
    function _glyph(type: var): var {
        switch (type) {
        case "headphones": case "headset": return "audio-headphones-symbolic"
        case "keyboard": return "input-keyboard-symbolic"
        case "gamepad": return "input-gaming-symbolic"
        case "computer": return "computer-symbolic"
        case "watch": return "preferences-system-time-symbolic"
        default: return "bluetooth-active-symbolic"
        }
    }

    // [{name, level, charging, glyph, phone}]
    readonly property var entries: {
        var out = [{ name: qsTr("Phone"), level: Battery.present ? Battery.level : 1, charging: Battery.charging,
                     glyph: "phone-symbolic", phone: true }]
        var devs = Bluetooth.enabled ? Bluetooth.devices : []
        var found = false
        for (var i = 0; i < devs.length; ++i) {
            var d = devs[i]
            if (d.connected && d.battery !== undefined && d.battery >= 0) {
                out.push({ name: d.name, level: _norm(d.battery), charging: false, glyph: _glyph(d.type), phone: false })
                found = true
            }
        }
        if (!found && Session.mock && Bluetooth.enabled)
            for (var j = 0; j < _mockDevices.length; ++j)
                out.push({ name: _mockDevices[j].name, level: _mockDevices[j].battery, charging: false,
                           glyph: _glyph(_mockDevices[j].type), phone: false })
        return out
    }
    readonly property int maxEntries: isLarge ? 5 : 4
    readonly property var shownEntries: entries.slice(0, maxEntries)

    function levelColor(e: var): var {
        if (e.level <= 0.2 && !e.charging) return Theme.red
        if (e.phone && ShellState.lowPowerMode) return Theme.yellow
        return Theme.green
    }
    function percent(e: var): var { return Math.round(e.level * 100) + "%" }
    function detail(e: var): var {
        if (!e.phone || !Battery.present) return ""
        if (e.charging) return Battery.timeToFull > 0 ? qsTr("%1 until full").arg(WidgetStyle.duration(Battery.timeToFull)) : qsTr("Charging")
        if (Battery.timeToEmpty > 0) return qsTr("%1 remaining").arg(WidgetStyle.duration(Battery.timeToEmpty))
        return ShellState.lowPowerMode ? qsTr("Low Power Mode") : ""
    }

    // ---- ring with glyph/percent -------------------------------------------------
    component RingItem: Item {
        id: ri
        property var entry
        property real ringSize: 64
        property bool showPercent: false
        implicitWidth: ringSize
        implicitHeight: ringSize
        BatteryRing {
            objectName: "batteryRing"
            anchors.fill: parent
            value: ri.entry.level
            color: root.levelColor(ri.entry)
            Icon {
                anchors.centerIn: parent
                visible: !ri.showPercent
                name: ri.entry.glyph
                size: ri.ringSize * 0.36
                color: Theme.label
            }
            ShellText {
                anchors.centerIn: parent
                visible: ri.showPercent
                text: root.percent(ri.entry)
                font: WidgetStyle.font(ri.ringSize * 0.24, Font.Bold, 0)
                color: Theme.label
            }
            BoltGlyph {
                visible: ri.entry.charging
                size: ri.ringSize * 0.2
                color: root.levelColor(ri.entry)
                x: parent.width / 2 - width / 2
                y: parent.height - height * 1.5 - ri.ringSize * 0.04
            }
        }
    }

    // ---- small: one big ring, or a 2x2 of rings -------------------------------------
    Item {
        anchors.fill: parent
        visible: root.isSmall

        RingItem {
            visible: root.shownEntries.length <= 1
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2
            ringSize: Math.min(parent.width, parent.height - 24)
            entry: root.shownEntries[0]
            showPercent: true
        }
        ShellText {
            visible: root.shownEntries.length <= 1
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: root.shownEntries[0].charging ? qsTr("Charging") : qsTr("Battery")
            font: Theme.footnote
            color: Theme.secondaryLabel
        }
        Grid {
            visible: root.shownEntries.length > 1
            anchors.centerIn: parent
            columns: 2
            spacing: Theme.spacing.m
            Repeater {
                model: root.isSmall && root.shownEntries.length > 1 ? root.shownEntries : []
                RingItem {
                    required property var modelData
                    entry: modelData
                    ringSize: (root.innerWidth - Theme.spacing.m) / 2
                }
            }
        }
    }

    // ---- medium: a row of rings with names ------------------------------------------
    Row {
        visible: root.isMedium
        anchors.centerIn: parent
        spacing: (root.innerWidth - 4 * 64) / 3
        Repeater {
            model: root.isMedium ? root.shownEntries : []
            Column {
                required property var modelData
                spacing: Theme.spacing.xs
                RingItem {
                    anchors.horizontalCenter: parent.horizontalCenter
                    entry: modelData
                    ringSize: 64
                }
                ShellText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.percent(modelData)
                    font: WidgetStyle.font(15, Font.DemiBold, 0)
                    color: Theme.label
                }
                ShellText {
                    width: 64
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData.name
                    font: Theme.caption1
                    color: Theme.secondaryLabel
                }
            }
        }
    }

    // ---- large: list ---------------------------------------------------------------
    Column {
        visible: root.isLarge
        anchors.fill: parent
        spacing: 0
        ShellText {
            text: qsTr("Batteries")
            font: Theme.headline
            color: Theme.label
            height: 26
        }
        Repeater {
            model: root.isLarge ? root.shownEntries : []
            Item {
                required property var modelData
                required property int index
                width: root.innerWidth
                height: (root.innerHeight - 26) / Math.max(4, root.shownEntries.length)
                Rectangle {
                    visible: index > 0
                    width: parent.width; height: 0.5
                    color: Theme.separator
                }
                RingItem {
                    id: lr
                    anchors.verticalCenter: parent.verticalCenter
                    entry: modelData
                    ringSize: 44
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: lr.right
                    anchors.leftMargin: Theme.spacing.m
                    ShellText { text: modelData.name; font: Theme.headline; color: Theme.label }
                    ShellText {
                        visible: text.length > 0
                        text: root.detail(modelData)
                        font: Theme.footnote
                        color: Theme.secondaryLabel
                    }
                }
                ShellText {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    text: root.percent(modelData)
                    font: WidgetStyle.font(20, Font.DemiBold, 0)
                    color: Theme.label
                }
            }
        }
    }
}
