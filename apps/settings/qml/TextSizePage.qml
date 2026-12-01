import QtQuick
import Tessera.Kit
import "TextSteps.js" as TextSteps

// Text Size (Display & Brightness) and Larger Text (Accessibility > Display & Text Size).
// A preview paragraph above a detented slider: 7 standard steps, or 12 when the larger
// accessibility sizes are switched on. The preview follows the thumb live; the step is written to
// `display.textSize` (0..11) when the finger lifts. Turning the accessibility sizes off clamps a
// stored 7..11 back to 6.
Page {
    id: page
    objectName: "textSizePage"
    title: accessibilitySizes ? "Larger Text" : "Text Size"

    // Shown from Accessibility: offers the "Larger Accessibility Sizes" switch.
    property bool accessibilitySizes: false

    readonly property bool largerText: PrefsStore.value("accessibility.largerText", false, PrefsStore.revision)
    readonly property int maxStep: largerText ? TextSteps.count - 1 : TextSteps.standardMax
    readonly property int storedStep: Math.min(PrefsStore.value("display.textSize", TextSteps.defaultStep, PrefsStore.revision), maxStep)
    property int draftStep: -1           // while the slider is held
    readonly property int step: draftStep >= 0 ? draftStep : storedStep

    function setLarger(on) {
        PrefsStore.setValue("accessibility.largerText", on)
        if (!on && PrefsStore.value("display.textSize", TextSteps.defaultStep) > TextSteps.standardMax)
            PrefsStore.setValue("display.textSize", TextSteps.standardMax)
    }

    function setStep(s) { PrefsStore.setValue("display.textSize", Math.max(0, Math.min(maxStep, Math.round(s)))) }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            visible: page.accessibilitySizes
            ListRow {
                objectName: "largerText"
                title: "Larger Accessibility Sizes"
                showSwitch: true
                checked: page.largerText
                onToggled: (on) => page.setLarger(on)
            }
        }

        ListSection {
            footer: "Apps that follow the system text size adjust to the size you choose."
            Item {
                width: parent.width
                height: Math.max(120, previewText.implicitHeight + 2 * KitTheme.spacing.xl)
                KitText {
                    id: previewText
                    objectName: "textPreview"
                    x: KitTheme.margin
                    width: parent.width - 2 * KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    horizontalAlignment: Text.AlignHCenter
                    font.family: KitTheme.fontFamily
                    font.pixelSize: TextSteps.body[page.step]
                    lineHeightMode: Text.FixedHeight
                    lineHeight: TextSteps.bodyLeading[page.step]
                    text: "Drag the slider below until this text is comfortable to read."
                }
            }
            SliderRow {
                objectName: "textSizeRow"
                leftText: "A"
                rightText: "A"
                from: 0
                to: page.maxStep
                stepSize: 1
                value: page.storedStep
                onMoved: (v) => page.draftStep = Math.round(v)
                onReleased: (v) => { page.setStep(v); page.draftStep = -1 }
            }
            ListRow {
                objectName: "textStepName"
                selectable: false
                title: "Size"
                value: TextSteps.names[page.step]
            }
        }
    }
}
