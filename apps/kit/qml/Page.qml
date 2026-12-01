// Page - one screen of a NavigationStack, with a navigation bar whose large title
// collapses into an inline title while the content scrolls.
//
//   Page {
//       title: "Settings"
//       trailing: NavButton { iconName: "plus" }
//       InsetGroupedList { anchors.fill: parent; ... }     // found automatically
//   }
//
// The first Flickable among the children (or `flickable`) gets topMargin = headerHeight
// so content starts below the bar and scrolls underneath it. Without a Flickable the
// content area simply starts below the bar (`contentTop`).
import QtQuick

Item {
    id: page
    property string title
    property bool largeTitle: true
    property string backTitle: ""            // default: previous page title, else "Back"
    property bool showBackButton: true
    property Flickable flickable: null
    property color backgroundColor: KitTheme.bg("grouped", page.Elevation.elevated)
    // Set by NavigationStack; null when the page is used on its own.
    property var stack: null
    default property alias content: body.data
    property alias leading: leadingRow.data
    property alias trailing: trailingRow.data

    readonly property real headerHeight: KitTheme.navBarHeight + (largeTitle ? KitTheme.largeTitleHeight : 0)
    readonly property real contentTop: headerHeight
    // Scroll distance from rest (0) downwards; negative while overscrolled at the top.
    readonly property real scrollOffset: flickable ? flickable.contentY - flickable.originY + flickable.topMargin : 0
    // 0 = large title fully shown, 1 = collapsed into the bar.
    readonly property real collapse: largeTitle ? KitMotion.clamp(scrollOffset / (KitTheme.largeTitleHeight * 0.85), 0, 1) : 1
    readonly property bool canGoBack: showBackButton && stack !== null && stack.depth > 1
    readonly property string effectiveBackTitle: backTitle !== "" ? backTitle : (stack && stack.previousTitle ? stack.previousTitle(page) : "Back")

    function _detect() {
        if (flickable)
            return
        for (let i = 0; i < body.children.length; ++i) {
            const c = body.children[i]
            if (c.contentY !== undefined && c.topMargin !== undefined && c.flickableDirection !== undefined) {
                flickable = c
                return
            }
        }
    }
    function scrollToTop() {
        if (flickable)
            flickable.contentY = flickable.originY - flickable.topMargin
    }
    Component.onCompleted: {
        _detect()
        if (flickable)
            Qt.callLater(scrollToTop)
    }

    Rectangle {
        anchors.fill: parent
        color: page.backgroundColor
    }
    Item {
        id: body
        anchors.fill: parent
    }
    Binding {
        target: page.flickable
        property: "topMargin"
        value: page.headerHeight
        when: page.flickable !== null
        restoreMode: Binding.RestoreNone
    }

    // ---------------------------------------------------------------- bar
    Item {
        id: bar
        objectName: "navBar"
        width: parent.width
        height: page.headerHeight
        z: 10
        // Pull-down overscroll stretches the large title instead of moving the bar.
        clip: false

        Rectangle {
            id: barBackground
            objectName: "navBarBackground"
            width: parent.width
            height: KitTheme.navBarHeight
            color: KitTheme.chromeFill
            opacity: page.largeTitle ? KitMotion.clamp((page.collapse - 0.85) / 0.15, 0, 1)
                                     : KitMotion.clamp(page.scrollOffset / 6, 0, 1)
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: KitTheme.hairline
                color: KitTheme.separator
            }
        }

        // Large title: scrolls away with the content.
        Item {
            id: largeTitleBox
            objectName: "largeTitle"
            visible: page.largeTitle
            y: KitTheme.navBarHeight - Math.max(0, page.scrollOffset)
            width: parent.width
            height: KitTheme.largeTitleHeight
            opacity: 1 - KitMotion.clamp(page.collapse * 1.6, 0, 1)
            KitText {
                id: largeTitleText
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                anchors.verticalCenter: parent.verticalCenter
                text: page.title
                font: KitTheme.largeTitle
                transformOrigin: Item.Left
                scale: 1 + KitMotion.clamp(-page.scrollOffset / 400, 0, 0.12)
            }
        }

        // Inline title: fades in once the large title is gone.
        KitText {
            id: inlineTitle
            objectName: "inlineTitle"
            anchors.horizontalCenter: parent.horizontalCenter
            y: (KitTheme.navBarHeight - height) / 2
            width: Math.min(implicitWidth, parent.width - 2 * 100)
            horizontalAlignment: Text.AlignHCenter
            text: page.title
            font: KitTheme.headline
            opacity: page.largeTitle ? KitMotion.clamp((page.collapse - 0.6) / 0.4, 0, 1) : 1
        }

        Row {
            id: leadingRow
            x: KitTheme.spacing.xs
            height: KitTheme.navBarHeight
            spacing: KitTheme.spacing.xs
            visible: !backButton.visible
        }
        NavButton {
            id: backButton
            objectName: "navBack"
            x: KitTheme.spacing.xs
            visible: page.canGoBack
            iconName: "chevron-left"
            text: page.effectiveBackTitle
            onClicked: page.stack.pop()
        }
        Row {
            id: trailingRow
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.spacing.xs
            height: KitTheme.navBarHeight
            spacing: KitTheme.spacing.xs
        }
    }
}
