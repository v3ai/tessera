import QtQuick
import Tessera.Kit

// Accessibility > Display & Text Size: every option that changes how things look. Each switch
// writes its `accessibility.*` key in settings.json; the shell and the Kit apply them live.
Page {
    id: page
    objectName: "displayTextPage"
    title: "Display & Text Size"

    function flag(key) { return PrefsStore.value("accessibility." + key, false, PrefsStore.revision) }
    function setFlag(key, on) { PrefsStore.setValue("accessibility." + key, on) }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "boldText"
                title: "Bold Text"
                showSwitch: true
                checked: page.flag("boldText")
                onToggled: (on) => page.setFlag("boldText", on)
            }
            ListRow {
                objectName: "largerTextRow"
                title: "Larger Text"
                value: page.flag("largerText") ? "On" : "Off"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("TextSizePage.qml"), { accessibilitySizes: true })
            }
            ListRow {
                objectName: "buttonShapes"
                title: "Button Shapes"
                showSwitch: true
                checked: page.flag("buttonShapes")
                onToggled: (on) => page.setFlag("buttonShapes", on)
            }
            ListRow {
                objectName: "onOffLabels"
                title: "On/Off Labels"
                showSwitch: true
                checked: page.flag("onOffLabels")
                onToggled: (on) => page.setFlag("onOffLabels", on)
            }
        }

        ListSection {
            footer: "Makes the backgrounds of menus, bars and panels solid."
            ListRow {
                objectName: "reduceTransparency"
                title: "Reduce Transparency"
                showSwitch: true
                checked: page.flag("reduceTransparency")
                onToggled: (on) => page.setFlag("reduceTransparency", on)
            }
        }

        ListSection {
            footer: "Strengthens text, outlines and dividers against their backgrounds."
            ListRow {
                objectName: "increaseContrast"
                title: "Increase Contrast"
                showSwitch: true
                checked: page.flag("increaseContrast")
                onToggled: (on) => page.setFlag("increaseContrast", on)
            }
        }

        ListSection {
            footer: "Adds shapes and symbols wherever colour alone would show a state."
            ListRow {
                objectName: "differentiateWithoutColor"
                title: "Differentiate Without Colour"
                showSwitch: true
                checked: page.flag("differentiateWithoutColor")
                onToggled: (on) => page.setFlag("differentiateWithoutColor", on)
            }
        }
    }
}
