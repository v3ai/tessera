// PredictiveBar - three candidate slots above the keys (docs/specs/keyboard.md 2.11).
// Touches are handled by KeyboardEngine (the keyboard's single touch area); this only draws.
import QtQuick
import Tessera.Core

Item {
    id: bar
    objectName: "predictiveBar"
    property KeyboardEngine engine
    property real contentOpacity: 1

    readonly property real slotWidth: width / 3

    Repeater {
        model: 3
        Item {
            id: slot
            required property int index
            readonly property string value: bar.engine ? bar.engine.candidates[index] || "" : ""
            readonly property bool highlighted: bar.engine && bar.engine.highlightedCandidate === index && value !== ""
            readonly property bool pressed: bar.engine && bar.engine.pressedCandidate === index && value !== ""
            readonly property bool typed: value.length > 1 && value.charAt(0) === "“"
            x: index * bar.slotWidth
            width: bar.slotWidth
            height: bar.height
            opacity: bar.contentOpacity

            Rectangle {
                anchors.fill: parent
                anchors.margins: KbStyle.candidateHighlightInset
                radius: KbStyle.candidateHighlightRadius
                color: slot.pressed ? KbStyle.keyFillPressed : KbStyle.keyFill
                visible: slot.highlighted || slot.pressed
            }
            Text {
                id: label
                objectName: "candidate_" + slot.index
                anchors.centerIn: parent
                // Long words shrink down to 0.8, then elide.
                readonly property real avail: parent.width - 2 * Theme.spacing.s
                readonly property real fit: implicitWidth > avail ? Math.max(KbStyle.candidateMinScale, avail / implicitWidth) : 1
                width: Math.min(implicitWidth, avail / fit)
                scale: fit
                text: slot.value
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                font.family: Theme.fontFamily
                font.pixelSize: KbStyle.candidateSize
                font.weight: KbStyle.labelWeight
                color: slot.typed ? KbStyle.candidateTyped : KbStyle.candidateText
                Accessible.role: Accessible.Button
                Accessible.name: "Suggestion: " + slot.value

                // Crossfade when the content changes (no movement).
                onTextChanged: { fade.stop(); opacity = 0; fade.start() }
                NumberAnimation on opacity { id: fade; running: false; to: 1; duration: KbMotion.candidateFade }
            }
        }
    }
    // Separators between slots, hidden next to a highlighted slot.
    Repeater {
        model: 2
        Rectangle {
            required property int index
            x: (index + 1) * bar.slotWidth - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: KbStyle.separatorHeight
            color: KbStyle.separator
            opacity: bar.contentOpacity
            visible: bar.engine && bar.engine.highlightedCandidate !== index && bar.engine.highlightedCandidate !== index + 1
        }
    }
}
