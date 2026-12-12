import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "aboutPage"
    title: "About"

    readonly property real usedFraction: SystemInfo.storageTotal > 0 ? 1 - SystemInfo.storageFree / SystemInfo.storageTotal : 0

    Component.onCompleted: if (MobileService.available && EsimService.status === "idle") EsimService.refresh()   // the EID

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            Item {
                objectName: "productHeader"
                width: parent.width
                height: 88
                Row {
                    anchors.centerIn: parent
                    spacing: KitTheme.spacing.m
                    Image {
                        objectName: "productMark"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        sourceSize: Qt.size(96, 96)
                        source: "qrc:/qt/qml/TesseraApp/Settings/assets/vera-mark.svg"
                    }
                    KitText {
                        objectName: "productName"
                        anchors.verticalCenter: parent.verticalCenter
                        text: SystemInfo.productName
                        font: KitTheme.title2
                    }
                }
            }
            ListRow {
                objectName: "nameRow"
                title: "Name"
                value: SystemInfo.deviceName
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("RenamePage.qml"))
            }
            ListRow { objectName: "modelRow"; title: "Model"; value: SystemInfo.model; selectable: false }
            ListRow { objectName: "veraVersionRow"; title: "Vera version"; value: SystemInfo.veraVersion; visible: SystemInfo.veraVersion !== ""; selectable: false }
            ListRow { objectName: "osRow"; title: "Software"; value: SystemInfo.osName + " " + SystemInfo.osVersion; selectable: false }
            ListRow { objectName: "kernelRow"; title: "Kernel"; value: SystemInfo.kernel; selectable: false }
            ListRow { objectName: "deviceRow"; title: "Device"; value: KitDevice.tier; chevron: true; onClicked: page.stack.push(Qt.resolvedUrl("DevicePage.qml")) }
            ListRow { objectName: "serialRow"; title: "Serial Number"; value: SystemInfo.serial; visible: SystemInfo.serial !== ""; selectable: false }
        }

        ListSection {
            header: "Storage"
            Item {
                width: parent.width
                height: 76
                Column {
                    x: KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 2 * KitTheme.margin
                    spacing: KitTheme.spacing.s
                    KitText {
                        objectName: "storageSummary"
                        text: SystemInfo.formatBytes(SystemInfo.storageTotal - SystemInfo.storageFree) + " of " + SystemInfo.formatBytes(SystemInfo.storageTotal) + " used"
                    }
                    Rectangle {
                        width: parent.width
                        height: 8
                        radius: 4
                        color: KitTheme.fill
                        Rectangle {
                            width: Math.max(8, parent.width * page.usedFraction)
                            height: parent.height
                            radius: 4
                            color: page.usedFraction > 0.9 ? KitTheme.red : KitTheme.accent
                        }
                    }
                }
            }
            ListRow { objectName: "freeRow"; title: "Available"; value: SystemInfo.formatBytes(SystemInfo.storageFree); selectable: false }
            ListRow { objectName: "capacityRow"; title: "Capacity"; value: SystemInfo.formatBytes(SystemInfo.storageTotal); selectable: false }
        }

        Hint { visible: MobileService.available; mode: "header"; text: "Mobile" }
        ListSection {
            visible: MobileService.available
            ListRow { objectName: "imeiRow"; title: "IMEI"; value: MobileService.imei !== "" ? MobileService.imei : "Unavailable"; selectable: false }
            ListRow { objectName: "eidRow"; title: "EID"; subtitle: EsimService.eid; visible: EsimService.eid !== ""; selectable: false }
            ListRow { title: "Phone Number"; value: MobileService.number; visible: MobileService.number !== ""; selectable: false }
        }
    }
}
