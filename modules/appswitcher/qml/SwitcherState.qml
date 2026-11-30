// SwitcherState (singleton) - private hand-off between AppSwitcher (which draws
// the app as a transformable card during gestures/zooms) and AppWindowLayer
// (which draws the live window at rest).
pragma Singleton
import QtQuick

QtObject {
    // True while AppSwitcher owns the app pixels (any gesture, zoom or the
    // switcher itself). AppWindowLayer hides its windows then, so the app is
    // never drawn twice.
    property bool overlay: false
}
