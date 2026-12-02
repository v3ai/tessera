// FindBar - "Find on Page" (spec 5.9): replaces the address bar while active. A field, "N of M",
// previous / next chevrons and Done. The engine highlights the matches (WebEngineView.findText;
// the mock engine marks them in its text).
import QtQuick
import Tessera.Kit

Item {
    id: findBar

    property var tab: null                    // the current BrowserTab
    property bool active: false
    readonly property string text: field.text
    readonly property int matches: tab && tab.engine && tab.engine.findMatches !== undefined ? tab.engine.findMatches : 0
    readonly property int current: tab && tab.engine && tab.engine.findCurrent !== undefined ? tab.engine.findCurrent : 0
    signal done()

    // Local tokens (est.).
    readonly property real rowHeight: 44
    readonly property real fieldRadius: 10

    function open() {
        field.text = ""
        field.forceActiveFocus()
        Qt.inputMethod.show()
    }
    function find(backward) {
        if (tab)
            tab.findText(field.text, !!backward)
    }
    function close() {
        if (tab)
            tab.stopFind()
        field.focus = false
        Qt.inputMethod.hide()
        done()
    }

    height: rowHeight + 2 * KitTheme.spacing.s + KitTheme.safeBottom
    opacity: mix.value
    visible: opacity > 0.01
    enabled: active

    KitSpring {
        id: mix
        preset: KitMotion.snappy
        value: 0
    }
    onActiveChanged: mix.animateTo(active ? 1 : 0, 0)

    Rectangle {
        anchors.fill: parent
        color: KitTheme.background
        Rectangle { anchors.fill: parent; color: KitTheme.chromeFill }
        Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
    }

    Row {
        x: KitTheme.spacing.m
        y: KitTheme.spacing.s
        height: findBar.rowHeight
        spacing: KitTheme.spacing.xs

        Rectangle {
            id: box
            width: findBar.width - 2 * KitTheme.spacing.m - prev.width - next.width - doneButton.width - 3 * parent.spacing
            height: 36
            anchors.verticalCenter: parent.verticalCenter
            radius: findBar.fieldRadius
            color: KitTheme.tertiaryFill
            KitIcon {
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: 16
                color: KitTheme.secondaryLabel
            }
            TextInput {
                id: field
                objectName: "findField"
                x: 30
                width: parent.width - x - count.width - 12
                anchors.verticalCenter: parent.verticalCenter
                color: KitTheme.label
                font: KitTheme.body
                selectionColor: KitTheme.accent
                selectedTextColor: "#FFFFFF"
                clip: true
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                EnterKey.type: Qt.EnterKeySearch
                onTextEdited: findBar.find(false)
                onAccepted: findBar.find(false)
                Keys.onEscapePressed: findBar.close()
                KitText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: field.text === ""
                    text: "Find on Page"
                    color: KitTheme.tertiaryLabel
                }
            }
            KitText {
                id: count
                objectName: "findCount"
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                visible: field.text !== ""
                text: findBar.matches > 0 ? findBar.current + " of " + findBar.matches : "No matches"
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                elide: Text.ElideNone
            }
        }
        NavButton {
            id: prev
            objectName: "findPrevious"
            anchors.verticalCenter: parent.verticalCenter
            iconName: "chevron-up"
            enabled: findBar.matches > 1
            onClicked: findBar.find(true)
        }
        NavButton {
            id: next
            objectName: "findNext"
            anchors.verticalCenter: parent.verticalCenter
            iconName: "chevron-down"
            enabled: findBar.matches > 1
            onClicked: findBar.find(false)
        }
        NavButton {
            id: doneButton
            objectName: "findDone"
            anchors.verticalCenter: parent.verticalCenter
            text: "Done"
            bold: true
            onClicked: findBar.close()
        }
    }
}
