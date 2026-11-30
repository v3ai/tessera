// DonePage — last step; "Start" completes the setup.
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_done"
    title: qsTr("You're All Set")
    subtitle: qsTr("Swipe up from the bottom edge of the screen to go home.")
    primaryName: "finish"
    primaryText: qsTr("Start")
    onPrimaryClicked: assistant.finish()

    Item {
        anchors.centerIn: parent
        width: 120
        height: 120
        // Pops in when the page becomes current.
        property bool shown: page.current
        scale: shown ? 1 : 0.5
        opacity: shown ? 1 : 0
        Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
        Behavior on opacity { SpringBehavior { preset: Motion.smooth } }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Theme.green
        }
        Checkmark {
            anchors.centerIn: parent
            scale: 3
            color: "white"
            thickness: 2.4
        }
    }
}
