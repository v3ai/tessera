import QtQuick
import Tessera.Kit

// About > Device: what Vera found out about this phone, for bug reports and tester feedback
// (docs/PORTING.md "Device status and testers"). "Copy Device Report" puts the same facts on the
// clipboard as plain text; it holds no serial number, IMEI or name of the owner.
Page {
    id: page
    objectName: "devicePage"
    title: "Device"

    property bool copied: false
    readonly property var capabilityKeys: ["camera", "modem", "haptics", "ambientLight", "proximity", "accelerometer"]

    function copyReport() {
        KitClipboard.text = SystemInfo.deviceReport()
        copied = true
        resetCopied.restart()
        KitHaptics.selection()
    }
    function has(key) { return KitDevice.capabilities.indexOf(KitDevice.capabilityLabel(key)) >= 0 }

    Timer { id: resetCopied; interval: 2500; onTriggered: page.copied = false }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Profile"
            ListRow { objectName: "profileRow"; title: "Profile"; value: KitDevice.profile !== "" ? KitDevice.profile : "Unknown"; selectable: false }
            ListRow { objectName: "tierRow"; title: "Performance Tier"; value: KitDevice.tier; selectable: false }
        }
        Hint {
            objectName: "tierWhyRow"
            mode: "footer"
            text: "Tier " + KitDevice.tier + ": " + KitDevice.tierWhy + ". The profile describes this phone's screen and quirks; the tier sets how many visual effects and background helpers Vera uses by default."
        }

        ListSection {
            header: "Hardware"
            ListRow { objectName: "gpuRow"; title: "GPU"; value: KitDevice.gpu !== "" ? KitDevice.gpu : "Unknown"; selectable: false }
            ListRow { objectName: "ramRow"; title: "Memory"; value: KitDevice.ramMb > 0 ? KitDevice.ramMb + " MiB" : "Unknown"; selectable: false }
            ListRow { objectName: "bigCoresRow"; title: "Big Cores"; value: KitDevice.bigCores !== "" ? KitDevice.bigCores : "None"; selectable: false }
        }

        ListSection {
            objectName: "capabilitySection"
            header: "Sensors & Features"
            Repeater {
                model: page.capabilityKeys
                delegate: ListRow {
                    required property string modelData
                    objectName: "cap-" + modelData
                    title: {
                        const t = KitDevice.capabilityLabel(modelData)
                        return t.charAt(0).toUpperCase() + t.slice(1)
                    }
                    value: page.has(modelData) ? "Present" : "Not found"
                    selectable: false
                }
            }
        }

        ListSection {
            footer: "Paste the report into a bug report or tester feedback so the phone can be identified."
            ButtonRow {
                objectName: "copyReport"
                text: page.copied ? "Copied" : "Copy Device Report"
                onClicked: page.copyReport()
            }
        }
    }
}
