// SetupPage — frame of one assistant step: back button, title, subtitle, content area,
// bottom buttons. Positions itself from the assistant's animated page position
// (push transition: incoming page slides over, the outgoing one parallaxes at 30 %).
import QtQuick
import Tessera.Core

Item {
    id: page

    property Item assistant
    property int index: 0
    property string title
    property string subtitle
    property string primaryText: qsTr("Continue")
    property string primaryName: "primary"
    property bool primaryEnabled: true
    property string secondaryText
    property bool showBack: true
    // False while something covers the page (an action sheet): its content, back button and
    // bottom buttons take no touches.
    property bool interactive: true
    property bool fadeBottom: true
    // Height the subtitle area keeps at least, so content below does not move when the
    // subtitle changes between short and long texts.
    property real subtitleReserve: 0
    // True while this is the settled, visible step.
    readonly property bool current: assistant && assistant.step === index
    readonly property real offset: assistant ? index - assistant.position : 0
    readonly property alias contentArea: area
    default property alias content: area.data
    // Full-page layer between the background and the controls (used by the greeting).
    property alias backdrop: backdropArea.data
    signal primaryClicked()
    signal secondaryClicked()

    width: assistant ? assistant.width : 0
    height: assistant ? assistant.height : 0
    x: offset >= 0 ? offset * width : offset * width * 0.3
    visible: Math.abs(offset) < 1
    enabled: Math.abs(offset) < 0.5

    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }
    Item {
        id: backdropArea
        anchors.fill: parent
    }
    // Edge shadow of the incoming page, dim on the outgoing one.
    Rectangle {
        x: -width
        width: 14
        height: parent.height
        opacity: page.offset > 0 ? Math.min(1, page.offset * 3) * 0.18 : 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: "black" }
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: page.offset < 0 ? Math.min(1, -page.offset) * 0.14 : 0
    }

    Item {
        id: backButton
        objectName: "back"
        enabled: page.interactive
        visible: page.showBack && page.index > 0
        x: 6
        y: Theme.safeArea.top + 4
        width: backRow.width + 20
        height: 44
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Back")
        Accessible.onPressAction: { Haptics.selection(); page.assistant.back() }
        Row {
            id: backRow
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacing.xs + 2
            Chevron { anchors.verticalCenter: parent.verticalCenter; opacity: backTap.pressed ? 0.4 : 1 }
            ShellText {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Back")
                font: Theme.body
                color: Theme.accent
                opacity: backTap.pressed ? 0.4 : 1
            }
        }
        TapHandler {
            id: backTap
            onTapped: {
                Haptics.selection()
                page.assistant.back()
            }
        }
    }

    ShellText {
        id: titleText
        objectName: "title"
        x: Theme.margin + Theme.spacing.s
        y: Theme.safeArea.top + 56
        width: page.width - x * 2
        text: page.title
        font: Theme.title1
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }
    ShellText {
        id: subtitleText
        objectName: "subtitle"
        x: titleText.x
        y: titleText.y + titleText.height + Theme.spacing.s
        width: titleText.width
        visible: text.length > 0
        text: page.subtitle
        font: Theme.callout
        color: Theme.secondaryLabel
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }

    Item {
        id: area
        enabled: page.interactive
        y: (subtitleText.visible ? subtitleText.y + Math.max(subtitleText.height, page.subtitleReserve)
                                 : titleText.y + titleText.height) + Theme.spacing.l
        width: page.width
        height: buttons.y - y - Theme.spacing.s
    }
    // Scrolling lists fade out above the buttons instead of ending abruptly.
    Rectangle {
        visible: page.fadeBottom
        x: 0
        width: page.width
        height: 28
        y: area.y + area.height - height
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, 0) }
            GradientStop { position: 1; color: Theme.background }
        }
    }

    Column {
        id: buttons
        enabled: page.interactive
        x: Theme.margin + Theme.spacing.s
        width: page.width - x * 2
        y: page.height - Theme.safeArea.bottom - Theme.spacing.m - height
        spacing: Theme.spacing.xs
        SetupButton {
            objectName: page.primaryName
            width: parent.width
            visible: page.primaryText.length > 0
            height: visible ? implicitHeight : 0
            text: page.primaryText
            enabled: page.primaryEnabled
            onClicked: page.primaryClicked()
        }
        SetupButton {
            objectName: "secondary"
            width: parent.width
            prominent: false
            visible: page.secondaryText.length > 0
            height: visible ? implicitHeight : 0
            text: page.secondaryText
            onClicked: page.secondaryClicked()
        }
    }
}
