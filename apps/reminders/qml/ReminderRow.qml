import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// One reminder: round checkbox, title, detail line (due date, list, subtasks), flag.
// `model` is a flat row from ReminderStore.query().
Item {
    id: row
    property var model
    property bool showList: false
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    // The list view hands in null while it tears a delegate down; read through `d`.
    readonly property var d: model ? model : emptyRow
    readonly property var emptyRow: ({ id: "", title: "", listColor: "", listName: "", completed: false, priority: 0,
                                       dueText: "", overdue: false, hasNotes: false, subtaskCount: 0,
                                       subtaskDone: 0, flagged: false })
    readonly property color tint: KitTheme[d.listColor] !== undefined ? KitTheme[d.listColor] : KitTheme.accent
    // Optimistic state: the dot grows at once, the store follows after `commitDelay` (the list
    // sets 1.5 s where completed rows are hidden: the row stays that long, a second tap within
    // the window takes it back and nothing is written).
    property int commitDelay: KitMotion.slow + KitMotion.fast
    readonly property bool pending: _pending >= 0
    property int _pending: -1
    readonly property bool visualDone: _pending >= 0 ? _pending === 1 : !!d.completed
    // Inline title editing (driven by the list: `editing` follows its editingId).
    property bool editing: false
    signal clicked(real x, real y)          // in row coordinates
    signal longPressed(real x, real y)
    signal titleCommitted(string text, bool keepsFocus)   // inline edit finished (Return: keepsFocus, blur)
    signal infoClicked()

    // Starts editing with the caret nearest to (x, y) in row coordinates.
    property bool _session: false
    function focusTitle(x, y) {
        titleInput.text = d.title
        _session = true
        titleInput.forceActiveFocus()
        const p = mapToItem(titleInput, x, y)
        titleInput.cursorPosition = (x < 0) ? titleInput.length : titleInput.positionAt(p.x, p.y)
    }
    function _finish() {
        if (!_session)
            return
        _session = false
        titleCommitted(titleInput.text, titleInput.activeFocus)
    }

    implicitWidth: parent ? parent.width : 320
    width: implicitWidth
    implicitHeight: Math.max(56, textCol.implicitHeight + 22)
    height: implicitHeight

    function toggleDone() {
        const target = !visualDone
        KitHaptics.selection()
        if (target === !!d.completed) {     // back to what the store has: cancel
            commit.stop()
            _pending = -1
            return
        }
        _pending = target ? 1 : 0
        commit.restart()
    }
    function _esc(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    Timer {
        id: commit
        interval: row.commitDelay
        onTriggered: {
            Reminders.setCompleted(row.d.id, row._pending === 1)
            row._pending = -1
        }
    }

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: area.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: area.pressed ? 0 : KitMotion.normal } }
    }

    MouseArea {
        id: area
        objectName: "rowArea"
        anchors.fill: parent
        onClicked: (m) => row.clicked(m.x, m.y)
        onDoubleClicked: (m) => row.clicked(m.x, m.y)
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); row.longPressed(m.x, m.y) }
    }

    CheckCircle {
        id: check
        objectName: "check"
        x: 5
        y: textCol.y + 11 - height / 2      // centred on the first title line
        width: 44
        height: 44
        checked: row.visualDone
        tint: row.tint
        onToggled: row.toggleDone()
    }

    Column {
        id: textCol
        x: 52
        y: 11
        width: parent.width - x - ((flag.visible || row.editing) ? 44 : KitTheme.margin)
        spacing: 2
        TextInput {
            id: titleInput
            objectName: "titleInput"
            visible: row.editing
            width: parent.width
            height: visible ? implicitHeight : 0
            font: KitTheme.body
            color: KitTheme.label
            selectionColor: Qt.alpha(row.tint, 0.4)
            selectedTextColor: KitTheme.label
            wrapMode: TextInput.Wrap
            EnterKey.type: Qt.EnterKeyDone
            onAccepted: row._finish()
            onActiveFocusChanged: if (!activeFocus) row._finish()
        }
        KitText {
            objectName: "rowTitle"
            visible: !row.editing
            height: visible ? implicitHeight : 0
            width: parent.width
            // priority marks in the list colour, then the title
            readonly property string plain: (row.d.priority > 0 ? "!".repeat(row.d.priority) + " " : "") + row.d.title
            textFormat: Text.StyledText
            text: (row.d.priority > 0 ? "<font color=\"" + (row.visualDone ? KitTheme.secondaryLabel : row.tint) + "\">"
                                        + "!".repeat(row.d.priority) + "</font> " : "") + row._esc(row.d.title)
            color: row.visualDone ? KitTheme.secondaryLabel : KitTheme.label
            font: KitTheme.body
            maximumLineCount: 3
            elide: Text.ElideRight
            wrapMode: Text.Wrap
            Behavior on color { ColorAnimation { duration: KitMotion.fast } }
        }
        Row {
            objectName: "rowDetail"
            width: parent.width
            spacing: 6
            visible: detailText.text !== "" || (row.d.subtaskCount > 0) || row.d.hasNotes
            KitText {
                id: detailText
                text: {
                    const parts = []
                    if (row.d.dueText !== "")
                        parts.push(row.d.dueText)
                    if (row.showList)
                        parts.push(row.d.listName)
                    return parts.join("  ·  ")
                }
                font: KitTheme.subheadline
                color: row.d.overdue && !row.visualDone ? KitTheme.red : KitTheme.secondaryLabel
                visible: text !== ""
                width: Math.min(implicitWidth, parent.width - extras.width - (extras.visible ? 6 : 0))
            }
            Row {
                id: extras
                spacing: 8
                visible: row.d.subtaskCount > 0 || row.d.hasNotes
                KitIcon {
                    visible: row.d.hasNotes
                    anchors.verticalCenter: parent.verticalCenter
                    name: "list"
                    size: 12
                    strokeWidth: 2.4
                    color: KitTheme.secondaryLabel
                }
                KitText {
                    visible: row.d.subtaskCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.d.subtaskDone + "/" + row.d.subtaskCount
                    font: KitTheme.subheadline
                    color: KitTheme.secondaryLabel
                }
            }
        }
    }

    // Info button while the title is edited inline: opens Details.
    Item {
        objectName: "infoButton"
        visible: row.editing
        x: parent.width - width
        y: textCol.y + 11 - height / 2
        width: 44
        height: 44
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Details")
        KitIcon {
            anchors.centerIn: parent
            name: "info"
            size: 22
            color: row.tint
        }
        MouseArea {
            anchors.fill: parent
            onClicked: {
                row._finish()
                row.infoClicked()
            }
        }
    }

    KitIcon {
        id: flag
        objectName: "rowFlag"
        visible: row.d.flagged && !row.editing
        anchors.verticalCenter: parent.verticalCenter
        x: parent.width - width - KitTheme.margin
        path: Dates.flagPath
        size: 15
        strokeWidth: 2.2
        filled: true
        color: KitTheme.orange
    }

    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: 52
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
}
