// STUB — Tessera.Notifications / NotificationStore (singleton). See ../README.md.
// The real implementation is a C++ org.freedesktop.Notifications server with the
// same QML API; this stub keeps an in-memory list (seeded in mock mode).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    id: store

    // Roles: id, appId, appName, summary, body, iconName, time (Date), urgency (0..2), group
    property ListModel model: ListModel {}
    readonly property int count: model.count
    property int _nextId: 1

    // Emitted for every new notification (banners listen to this).
    signal posted(int id)

    function notify(appName, summary, body, iconName, appId) {
        var id = _nextId++
        model.insert(0, { id: id, appId: appId || "", appName: appName, summary: summary, body: body || "",
                          iconName: iconName || "", time: new Date(), urgency: 1, group: appId || appName })
        posted(id)
        return id
    }
    function dismiss(id) {
        for (var i = 0; i < model.count; ++i) {
            if (model.get(i).id === id) {
                model.remove(i)
                return
            }
        }
    }
    function clear() { model.clear() }

    Component.onCompleted: {
        if (Session.mock) {
            notify("Messages", "Alex", "Running 5 min late, save me a seat!", "mail-send-symbolic", "org.tessera.mock.messages")
            notify("Calendar", "Team sync", "In 15 minutes - Room 2", "x-office-calendar-symbolic", "org.tessera.mock.calendar")
        }
    }
}
