// KbSettings - the keyboard.* keys of settings.json (docs/specs/keyboard.md 2.23), live.
// Read through SettingsStore until core adds them to LiveSettings (core-request K12).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    function _b(key: var, dflt: var, revision: var): var {
        var v = SettingsStore.value(key, dflt)
        return v === undefined || v === null ? dflt : !!v
    }
    readonly property int _rev: SettingsStore.revision

    readonly property bool autoCapitalization: _b("keyboard.autoCapitalization", true, _rev)
    readonly property bool autoCorrection: _b("keyboard.autoCorrection", true, _rev)
    readonly property bool checkSpelling: _b("keyboard.checkSpelling", true, _rev)
    readonly property bool capsLock: _b("keyboard.capsLock", true, _rev)
    readonly property bool predictive: _b("keyboard.predictive", true, _rev)
    readonly property bool smartPunctuation: _b("keyboard.smartPunctuation", true, _rev)
    readonly property bool characterPreview: _b("keyboard.characterPreview", true, _rev)
    readonly property bool periodShortcut: _b("keyboard.periodShortcut", true, _rev)
    // Key haptics and key click sounds (LiveSettings.keyboardClicks) are both off by default.
    readonly property bool haptics: _b("keyboard.haptics", false, _rev)
    readonly property bool clicks: LiveSettings.keyboardClicks
    readonly property var languages: {
        var r = _rev
        var v = SettingsStore.value("keyboard.languages", ["en_US"])
        return Array.isArray(v) && v.length > 0 ? v : ["en_US"]
    }
}
