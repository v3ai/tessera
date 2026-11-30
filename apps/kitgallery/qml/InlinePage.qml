import QtQuick
import Tessera.Kit

Page {
    title: "Details"
    largeTitle: false

    EmptyState {
        anchors.fill: parent
        iconName: "info"
        title: "Inline title"
        message: "Pages without a large title show a compact bar from the start."
    }
}
