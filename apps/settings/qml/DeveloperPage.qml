import QtQuick
import Tessera.Kit

// Developer: switches for people who build or test the shell. Today two: Show Touches (developer.showTouches) and the performance overlay,
// a small pill under the status bar with fps, frame time, dropped frames and GPU load, for judging
// smoothness on a phone nobody can open a terminal on. Stored as developer.perfOverlay.
Page {
    id: page
    objectName: "developerPage"
    title: "Developer"

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Performance"
            footer: "Shows frames per second, frame time (median / worst, in ms), dropped frames and GPU load and clock "
                    + "for the last second, in a small pill under the status bar. It ignores touches. The last minutes are "
                    + "also saved to perf.log in the tessera folder under .local/state in your home folder, so you can share them from Files."
            SRow {
                objectName: "perfOverlayRow"
                glyph: "developer"; tint: KitTheme.gray
                title: "Performance Overlay"
                showSwitch: true
                checked: PrefsStore.value("developer.perfOverlay", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("developer.perfOverlay", on)
            }
        }

        ListSection {
            header: "Input"
            footer: "Draws a ring under every finger, so you can see where the screen registers a touch: at the very "
                    + "bottom edge, on the bezel below the glass, or near a corner. It ignores touches. Useful when a "
                    + "swipe from the bottom does not do what you expect."
            SRow {
                objectName: "showTouchesRow"
                glyph: "developer"; tint: KitTheme.gray
                title: "Show Touches"
                showSwitch: true
                checked: PrefsStore.value("developer.showTouches", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("developer.showTouches", on)
            }
        }
    }
}
