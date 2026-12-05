// Clock — the one wall clock every module uses (status bar, lock screen, widgets).
// Frozen at Session.fakeTime (TESSERA_FAKE_TIME, set by tests and tessera-shot)
// so screenshots are deterministic.
// While the screen is off (ShellState.screenOn false) the 1 s tick stops: each tick
// changes text somewhere (status bar, clock widgets) and so renders a full frame of the
// dark panel. `now` is refreshed the moment the screen comes back on.
pragma Singleton
import QtQuick

QtObject {
    id: clock

    readonly property bool frozen: Session.fakeTime.length > 0
    property date now: frozen ? new Date(Session.fakeTime) : new Date()
    // 24h unless the locale's short time format uses AM/PM.
    // Settings > Date & Time > 24-Hour Time (LiveSettings.use24hOverride) wins once the user has chosen.
    readonly property bool use24h: LiveSettings.use24hOverride >= 0 ? LiveSettings.use24hOverride === 1
        : Session.locale.length >= 0 && Qt.locale().timeFormat(Locale.ShortFormat).toUpperCase().indexOf("AP") < 0
    // Bumped by refresh() when the system time zone changed: the formatted strings depend on it
    // (Qt.formatTime converts to local time) although `now` may be the same instant.
    property int tzRevision: 0
    readonly property string time: tzRevision >= 0 ? Qt.formatTime(now, use24h ? "H:mm" : "h:mm") : ""
    readonly property string longDate: tzRevision >= 0 ? Qt.formatDate(now, "dddd d MMMM") : ""
    readonly property string shortDate: tzRevision >= 0 ? Qt.formatDate(now, "ddd d MMM") : ""

    // The system time zone changed (services' TimeZoneWatcher has already called
    // Date.timeZoneUpdated() and tzset()): re-read the time and reformat everything at once.
    // A frozen clock re-parses its fake time, which is a local time without a zone suffix.
    function refresh(): void {
        now = frozen ? new Date(Session.fakeTime) : new Date()
        tzRevision++
    }

    property Timer _timer: Timer {
        interval: 1000
        repeat: true
        running: !clock.frozen && ShellState.screenOn
        onTriggered: clock.now = new Date()
    }
    property Connections _wake: Connections {
        target: ShellState
        function onScreenOnChanged() {
            if (ShellState.screenOn && !clock.frozen)
                clock.now = new Date()
        }
    }
    onFrozenChanged: now = frozen ? new Date(Session.fakeTime) : new Date()
}
