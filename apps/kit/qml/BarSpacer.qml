// BarSpacer - separates groups of bar items (Page.leading / trailing / toolbar).
//   trailing: [NavButton { iconName: "share" }, BarSpacer {}, NavButton { iconName: "plus" }]
// Consecutive icon buttons otherwise share one capsule. `flexible: true` in a toolbar takes the
// remaining width (pushes the following groups to the trailing end).
import QtQuick

Item {
    property bool flexible: false
    readonly property bool _barSpacer: true
    implicitWidth: 0
    implicitHeight: 0
}
