import QtQuick
import QtTest
import Tessera.Core
import Tessera.AppLibrary

Item {
    width: 393
    height: 851

    AppLibrary { id: library; anchors.fill: parent }
    SignalSpy { id: spy; target: library; signalName: "launchRequested" }

    TestCase {
        name: "AppLibrary"
        when: windowShown

        function test_contract() {
            verify(library.visible)
            verify(spy.valid) // launchRequested(appId) exists
        }
    }
}
