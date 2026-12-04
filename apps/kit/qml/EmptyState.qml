// EmptyState - centred icon, title, message and optional actions for "nothing here",
// "no results" and "can't load" situations.
//   EmptyState { iconName: "tray"; title: "No notes"; message: "Tap + to add one."; actionText: "New note" }
//   EmptyState { kind: "search"; query: field.text }           // No Results for "<query>"
//   EmptyState { kind: "loading" }                             // spinner + "Loading..."
//   EmptyState { kind: "error"; message: err; onAction: reload() }   // "Try Again"
// iconStyle "plain" (tertiary glyph) or "platter" (tinted circle). Title and message are
// secondary text; the block sits a little above the centre. It fades in when it is shown again
// after the first display. Parts: "emptyIcon", "emptyTitle", "emptyMessage", "emptyAction",
// "emptySecondaryAction".
import QtQuick

Item {
    id: root
    property string iconName: kind === "search" ? "search" : kind === "error" ? "info" : "tray"
    property string iconStyle: "plain"        // "plain" | "platter"
    property color tint: KitTheme.accent
    property string kind: ""                  // "" | "search" | "loading" | "error"
    property string query                     // kind "search": the text searched for
    property string title
    property string message
    property string actionText
    property string secondaryActionText
    signal action()
    signal secondaryAction()

    readonly property string effectiveTitle: title !== "" ? title
        : kind === "search" ? (query !== "" ? qsTr("No Results for “%1”").arg(query) : qsTr("No Results"))
        : kind === "loading" ? qsTr("Loading…")
        : kind === "error" ? qsTr("Couldn’t Load")
        : ""
    readonly property string effectiveMessage: message !== "" ? message
        : kind === "search" ? qsTr("Check the spelling or try a new search.") : ""
    readonly property string effectiveActionText: actionText !== "" ? actionText
        : kind === "error" ? qsTr("Try Again") : ""

    implicitWidth: 320
    implicitHeight: col.implicitHeight

    // Fade in when shown again (not on first display).
    property bool _shownOnce: false
    onVisibleChanged: {
        if (visible && _shownOnce) {
            fade.snapTo(0)
            fade.animateTo(1)
        }
        if (visible) {
            _shownOnce = true
            _built = true
        }
    }
    Component.onCompleted: {
        _shownOnce = visible
        if (visible)
            _built = true
    }
    KitSpring {
        id: fade
        preset: KitMotion.smooth
        epsilon: 0.002
        value: 1
    }

    // The content is built when the state is first shown: most are declared next to a list that
    // is not empty and never appear (about 70 items each).
    property bool _built: false
    Loader {
        id: col
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -0.05 * root.height
        width: Math.min(root.width - 2 * KitTheme.margin * 2, 300)
        active: root._built
        sourceComponent: Column {
            width: col.width
            spacing: 0
            opacity: fade.value

            Item {
                objectName: "emptyIcon"
                anchors.horizontalCenter: parent.horizontalCenter
                width: 48
                height: 48
                Rectangle {
                    visible: root.iconStyle === "platter" && root.kind !== "loading"
                    anchors.fill: parent
                    radius: width / 2
                    color: Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.18)
                }
                KitIcon {
                    visible: root.kind !== "loading"
                    anchors.centerIn: parent
                    name: root.iconName
                    size: root.iconStyle === "platter" ? 24 : 48
                    strokeWidth: root.iconStyle === "platter" ? 2 : 1.5
                    color: root.iconStyle === "platter" ? root.tint : KitTheme.tertiaryLabel
                }
                Spinner {
                    visible: root.kind === "loading"
                    running: visible
                    anchors.centerIn: parent
                    size: 28
                }
            }
            Item { width: 1; height: KitTheme.spacing.m }
            KitText {
                objectName: "emptyTitle"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.effectiveTitle
                font: KitTheme.headline
                color: KitTheme.secondaryLabel
                visible: text !== ""
                wrapMode: Text.WordWrap
            }
            Item { width: 1; height: 2; visible: root.effectiveMessage !== "" }
            KitText {
                objectName: "emptyMessage"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.effectiveMessage
                font: KitTheme.body
                color: KitTheme.secondaryLabel
                visible: text !== ""
                wrapMode: Text.WordWrap
            }
            Item { width: 1; height: KitTheme.spacing.m; visible: root.effectiveActionText !== "" }
            KitButton {
                objectName: "emptyAction"
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.effectiveActionText !== ""
                text: root.effectiveActionText
                style: "tinted"
                compact: true
                onClicked: root.action()
            }
            Item { width: 1; height: KitTheme.spacing.s; visible: root.secondaryActionText !== "" }
            KitButton {
                objectName: "emptySecondaryAction"
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.secondaryActionText !== ""
                text: root.secondaryActionText
                style: "plain"
                compact: true
                onClicked: root.secondaryAction()
            }
        }
    }
}
