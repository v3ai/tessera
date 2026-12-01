import QtQuick
import Tessera.Kit
import "PhoneGlyphs.js" as Glyphs

// The dial pad: number display, 12 round keys, call button, delete (hold to repeat).
Item {
    id: page
    property var app: null
    property string number: ""
    readonly property string contactName: app ? app.nameFor(number) : ""

    function type(d) {
        page.number += d
    }
    function backspace() {
        if (page.number.length > 0) {
            page.number = page.number.slice(0, -1)
            KitHaptics.selection()
        }
    }
    function press(d) {
        if (app)
            app.engine.sendDtmf(d)          // plays the tone hook (and sends it if a call is up)
        type(d)
    }

    Rectangle {
        anchors.fill: parent
        color: KitTheme.background
    }

    // ----- number display
    Item {
        id: top
        x: 0
        y: Math.max(0, (page.height - 562) * 0.42)
        width: parent.width
        height: 112
        KitText {
            id: display
            objectName: "numberDisplay"
            text: page.number
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: nameLabel.top
            anchors.bottomMargin: 2
            width: parent.width - 2 * 64
            horizontalAlignment: Text.AlignHCenter
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 38
            font.weight: Font.Light
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 22
            elide: Text.ElideNone
            // Keep the end of long numbers visible instead of cutting it.
            wrapMode: Text.NoWrap
        }
        KitText {
            id: nameLabel
            objectName: "numberName"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: KitTheme.spacing.m
            width: parent.width - 2 * 64
            horizontalAlignment: Text.AlignHCenter
            height: 20
            readonly property bool offline: page.app && !page.app.engine.available
            text: page.contactName !== "" ? page.contactName : (offline ? "No cellular service" : "")
            font: KitTheme.callout
            color: page.contactName === "" && offline ? KitTheme.red : KitTheme.secondaryLabel
        }
    }

    // ----- keys
    readonly property real keySize: 78
    readonly property real gapX: 24
    readonly property real gapY: 15
    readonly property var layout: [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["*", "0", "#"]]

    Column {
        id: grid
        objectName: "keyGrid"
        anchors.horizontalCenter: parent.horizontalCenter
        y: top.y + top.height
        spacing: page.gapY
        Repeater {
            model: page.layout
            delegate: Row {
                id: keyRow
                required property var modelData
                spacing: page.gapX
                Repeater {
                    model: keyRow.modelData
                    delegate: DialKey {
                        required property string modelData
                        digit: modelData
                        size: page.keySize
                        alt: modelData === "0" ? "+" : ""
                        onPressedDown: page.press(modelData)
                        onLongPressed: {
                            if (modelData === "0") {
                                // The 0 typed by the press becomes a +.
                                if (page.number.endsWith("0"))
                                    page.number = page.number.slice(0, -1) + "+"
                                KitHaptics.impact(KitHaptics.Medium)
                            }
                        }
                    }
                }
            }
        }
    }

    // ----- call button + delete
    Item {
        id: actions
        anchors.horizontalCenter: parent.horizontalCenter
        y: grid.y + grid.height + page.gapY
        width: grid.width
        height: page.keySize

        Item {
            id: callButton
            objectName: "callButton"
            anchors.horizontalCenter: parent.horizontalCenter
            width: page.keySize
            height: page.keySize
            scale: callArea.pressed ? 0.94 : 1
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: KitTheme.green
            }
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: KitTheme.pressedFill
                opacity: callArea.pressed ? 1 : 0
            }
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.phone
                size: 34
                filled: true
                strokeWidth: 1.4
                color: "#FFFFFF"
            }
            MouseArea {
                id: callArea
                anchors.fill: parent
                onClicked: page.dial()
                onDoubleClicked: page.dial()
            }
        }

        Item {
            id: deleteButton
            objectName: "deleteButton"
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width - page.keySize
            width: page.keySize
            height: page.keySize
            opacity: page.number.length > 0 ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
            KitIcon {
                anchors.centerIn: parent
                path: Glyphs.backspace
                size: 28
                color: deleteArea.pressed ? KitTheme.secondaryLabel : KitTheme.label
            }
            MouseArea {
                id: deleteArea
                anchors.fill: parent
                enabled: page.number.length > 0
                onPressed: page.backspace()
                onPressAndHold: repeat.start()
                onReleased: repeat.stop()
                onCanceled: repeat.stop()
            }
            // Hold: delete repeatedly, faster the longer it is held.
            Timer {
                id: repeat
                property int ticks: 0
                interval: 110
                repeat: true
                onTriggered: {
                    ++ticks
                    interval = ticks > 12 ? 40 : 110
                    page.backspace()
                    if (page.number.length === 0)
                        stop()
                }
                onRunningChanged: if (running) { ticks = 0; interval = 110 }
            }
        }
    }

    function dial() {
        if (!app)
            return
        if (page.number === "") {
            // Recall: fill in the last number dialled (a second tap places the call).
            for (let i = 0; i < app.callLog.count; ++i) {
                const c = app.callLog.get(i)
                if (c.direction === "out") {
                    page.number = c.number
                    KitHaptics.selection()
                    return
                }
            }
            KitHaptics.notification(KitHaptics.Warning)
            return
        }
        if (app.call(page.number))
            page.number = ""
    }
}
