// HelloPage — step 0: the multilingual greeting with a drifting glow behind it.
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_hello"
    showBack: false
    primaryName: "getStarted"
    primaryText: qsTr("Get Started")

    readonly property alias greeting: word

    // Greetings in several languages. Tints come from the theme palette.
    readonly property var words: [
        { text: "Hello", tint: Theme.blue },
        { text: "Hola", tint: Theme.pink },
        { text: "Bonjour", tint: Theme.orange },
        { text: "こんにちは", tint: Theme.purple },
        { text: "Hallo", tint: Theme.teal },
        { text: "Ciao", tint: Theme.green },
        { text: "안녕하세요", tint: Theme.indigo },
        { text: "Olá", tint: Theme.red },
        { text: "你好", tint: Theme.blue },
        { text: "Привет", tint: Theme.pink },
        { text: "नमस्ते", tint: Theme.orange },
        { text: "Merhaba", tint: Theme.teal },
        { text: "Hej", tint: Theme.purple },
        { text: "مرحبا", tint: Theme.green },
    ]

    backdrop: [
        // Background glows follow the word's tint and drift with springs.
        Item {
            id: glows
            anchors.fill: parent
            clip: true
            property color tint: word.currentTint
            Behavior on tint { ColorAnimation { duration: Motion.verySlow * 2 } }

            SpringValue { id: gx; preset: Motion.gentle }
            SpringValue { id: gy; preset: Motion.gentle }
            Connections {
                target: word
                function onIndexChanged() {
                    const a = word.index * 2.399 // golden angle: never repeats the same spot
                    gx.animateTo(Math.cos(a) * 60)
                    gy.animateTo(Math.sin(a) * 50)
                }
            }
            Glow {
                width: page.width * 1.5
                height: width
                x: (page.width - width) / 2 + gx.value
                y: page.height * 0.30 - height / 2 + gy.value
                color: glows.tint
                peak: Theme.dark ? 0.34 : 0.26
            }
            Glow {
                width: page.width * 1.1
                height: width
                x: (page.width - width) / 2 - gx.value * 1.4
                y: page.height * 0.62 - height / 2 - gy.value
                color: Theme.indigo
                peak: Theme.dark ? 0.2 : 0.14
            }
        },

        GreetingWord {
            id: word
            objectName: "greeting"
            anchors.horizontalCenter: parent.horizontalCenter
            y: page.height * 0.30 - height / 2
            words: page.words
            running: page.current
            maxWidth: page.width - Theme.margin * 4
        },

        Image {
            objectName: "brandMark"
            anchors.horizontalCenter: parent.horizontalCenter
            y: page.height * 0.30 + 52 + 40
            width: 56
            height: 56
            sourceSize: Qt.size(width * 2, height * 2)
            source: "qrc:/qt/qml/Tessera/Setup/assets/vera-mark.svg"
            opacity: page.current ? 1 : 0
            Behavior on opacity { SpringBehavior { preset: Motion.smooth } }
        },

        ShellText {
            objectName: "brand"
            anchors.horizontalCenter: parent.horizontalCenter
            y: page.height * 0.30 + 52
            text: Session.productName
            font: Theme.title3
            color: Theme.secondaryLabel
        }
    ]
}
