import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Controls"
    property Item gallery: null

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Toggle"
            Item {
                width: parent.width
                height: 44
                KitText { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "Notifications" }
                Toggle { objectName: "toggle"; anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; checked: true }
            }
        }
        ListSection {
            header: "Segmented control"
            Item {
                width: parent.width
                height: 52
                SegmentedControl {
                    id: seg
                    objectName: "segmented"
                    anchors.centerIn: parent
                    width: parent.width - 32
                    model: ["Day", "Week", "Month", "Year"]
                    currentIndex: 1
                }
            }
        }
        ListSection {
            header: "Slider"
            footer: "Stepped sliders tick with haptic feedback."
            Item {
                width: parent.width
                height: 56
                Slider { id: slider; objectName: "slider"; anchors.centerIn: parent; width: parent.width - 32; from: 0; to: 100; value: 40 }
            }
            Item {
                width: parent.width
                height: 56
                Slider { objectName: "stepSlider"; anchors.centerIn: parent; width: parent.width - 32; from: 0; to: 10; stepSize: 1; value: 3 }
            }
        }
        ListSection {
            header: "Stepper"
            Item {
                width: parent.width
                height: 48
                KitText { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "Guests: " + stepper.value }
                Stepper { id: stepper; objectName: "stepper"; anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; from: 1; to: 8; value: 2 }
            }
        }
        ListSection {
            header: "Buttons"
            Item {
                width: parent.width
                height: 240
                Column {
                    anchors.centerIn: parent
                    spacing: 10
                    KitButton { objectName: "filledButton"; anchors.horizontalCenter: parent.horizontalCenter; text: "Continue" }
                    KitButton { anchors.horizontalCenter: parent.horizontalCenter; text: "Add to library"; style: "tinted"; iconName: "plus" }
                    KitButton { anchors.horizontalCenter: parent.horizontalCenter; text: "Not now"; style: "plain" }
                    KitButton { anchors.horizontalCenter: parent.horizontalCenter; text: "Delete"; style: "tinted"; destructive: true; compact: true }
                }
            }
        }
        ListSection {
            header: "Search field"
            Item {
                width: parent.width
                height: 56
                SearchField { objectName: "searchField"; anchors.centerIn: parent; width: parent.width - 32 }
            }
        }
        ListSection {
            header: "Activity"
            Item {
                width: parent.width
                height: 56
                Spinner { anchors.centerIn: parent; size: 28 }
            }
        }
    }
}
