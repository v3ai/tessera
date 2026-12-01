// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QObject>
#include <QVariantMap>

class QDBusServiceWatcher;
class QDBusMessage;

// Audio routing during calls through callaudiod (org.mobian_project.CallAudio,
// session bus). Optional: while the service is absent `available` is false and
// every request only updates the local speaker/muted flags. In mock mode the
// bus is never touched.
class CallAudio : public QObject
{
    Q_OBJECT
public:
    // `busAddress` empty: the session bus; otherwise connect to that address (tests).
    // `mock`: no D-Bus at all.
    CallAudio(bool mock, const QString &busAddress, QObject *parent = nullptr);

    bool available() const { return m_available; }
    bool speaker() const { return m_speaker; }
    bool muted() const { return m_muted; }
    bool inCall() const { return m_inCall; }

    void setInCall(bool on);   // SelectMode(call) / SelectMode(default)
    void setSpeaker(bool on);
    void setMuted(bool on);
    void reset();

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void onPropertiesChanged(const QDBusMessage &msg);

private:
    void setAvailable(bool on);
    void refresh();
    void startService();
    void applyState(const QVariantMap &p);
    void call(const QString &method, const QVariant &arg);

    bool m_mock;
    QDBusConnection m_bus;
    QDBusServiceWatcher *m_watcher = nullptr;
    bool m_available = false;
    bool m_starting = false;
    bool m_speaker = false;
    bool m_muted = false;
    bool m_inCall = false;
};
