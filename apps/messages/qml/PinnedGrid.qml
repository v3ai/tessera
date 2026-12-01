import QtQuick
import Tessera.Kit

// Pinned conversations as an avatar grid above the list (spec 5.2): 3 columns, 84 pt avatars
// for one row of pins, 72 pt when there are more, name below, accent dot for unread.
// `model` is MessagesService.pinnedConversations ([{key, name, known, unread, muted}]).
Item {
    id: root
    property var model: []
    readonly property int count: rep.count
    readonly property real avatarSize: count > 3 ? MessagesTokens.pinnedAvatarSmall : MessagesTokens.pinnedAvatarLarge
    // Keys already shown once: only a newly pinned conversation grows in (the grid is rebuilt on
    // every model change and must not replay the animation for the others).
    property var _seen: ({})
    property bool _primed: false
    Component.onCompleted: Qt.callLater(() => { for (const c of root.model) root._seen[c.key] = true; root._primed = true })
    signal opened(string key)
    signal longPressed(string key, Item cell, real x, real y)

    implicitHeight: count === 0 ? 0 : grid.height + KitTheme.spacing.l
    height: implicitHeight
    visible: count > 0

    Grid {
        id: grid
        x: KitTheme.margin
        y: KitTheme.spacing.s
        width: root.width - 2 * KitTheme.margin
        columns: 3
        rowSpacing: KitTheme.spacing.l
        readonly property real cell: width / 3
        Repeater {
            id: rep
            model: root.model.slice(0, 9)
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                objectName: "pinnedCell" + index
                width: grid.cell
                height: root.avatarSize + KitTheme.spacing.s - 2 + nameText.implicitHeight
                // Newly pinned cells grow in with a spring.
                scale: shown ? (tap.pressed ? 0.94 : 1) : 0.4
                opacity: shown ? 1 : 0
                readonly property bool fresh: root._primed && root._seen[modelData.key] !== true
                property bool shown: !fresh
                Component.onCompleted: {
                    root._seen[modelData.key] = true
                    if (fresh)
                        Qt.callLater(() => cell.shown = true)
                }
                Behavior on scale { KitSpringBehavior { preset: KitMotion.smooth } }
                Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.0005 } }

                PersonAvatar {
                    id: pic
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: root.avatarSize
                    name: cell.modelData.name
                    known: cell.modelData.known
                }
                // Unread: accent dot with a background ring at the avatar's top-left (45 deg).
                Rectangle {
                    objectName: "pinnedUnread"
                    visible: cell.modelData.unread > 0
                    readonly property real r: pic.width / 2
                    width: MessagesTokens.pinnedDot + 4
                    height: width
                    radius: width / 2
                    color: KitTheme.background
                    x: pic.x + r - r * Math.SQRT1_2 - width / 2
                    y: pic.y + r - r * Math.SQRT1_2 - height / 2
                    Rectangle {
                        anchors.centerIn: parent
                        width: MessagesTokens.pinnedDot
                        height: width
                        radius: width / 2
                        color: KitTheme.accent
                    }
                }
                KitText {
                    id: nameText
                    anchors.top: pic.bottom
                    anchors.topMargin: KitTheme.spacing.s - 2
                    width: parent.width - KitTheme.spacing.s
                    anchors.horizontalCenter: parent.horizontalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: cell.modelData.name
                    font: KitTheme.caption1
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: tap
                    anchors.fill: parent
                    Accessible.role: Accessible.Button
                    Accessible.name: cell.modelData.name + (cell.modelData.unread > 0 ? ", " + qsTr("unread") : "")
                    onClicked: root.opened(cell.modelData.key)
                    onPressAndHold: (m) => root.longPressed(cell.modelData.key, cell, m.x, m.y)
                }
            }
        }
    }
}
