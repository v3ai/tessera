// SPDX-License-Identifier: GPL-3.0-or-later
#include "callaudio.h"

#include "dbussignal.h"

#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDebug>

namespace {
const QString kService = QStringLiteral("org.mobian_project.CallAudio");
const QString kPath = QStringLiteral("/org/mobian_project/CallAudio");
const QString kIface = QStringLiteral("org.mobian_project.CallAudio");
constexpr uint kModeDefault = 0;
constexpr uint kModeCall = 1;
} // namespace

CallAudio::CallAudio(bool mock, const QString &busAddress, QObject *parent)
    : QObject(parent)
    , m_mock(mock)
    , m_bus(QStringLiteral("tessera-callaudio-%1").arg(quintptr(this)))
{
    if (m_mock)
        return;
    m_bus = busAddress.isEmpty()
        ? QDBusConnection::sessionBus()
        : QDBusConnection::connectToBus(busAddress, QStringLiteral("tessera-callaudio-%1").arg(quintptr(this)));
    if (!m_bus.isConnected())
        return;
    m_watcher = new QDBusServiceWatcher(kService, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceRegistered, this, [this] { setAvailable(true); refresh(); });
    connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] { setAvailable(false); });
    DBusSignal::connect(m_bus, kService, kPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                        QStringLiteral("PropertiesChanged"), this, SLOT(onPropertiesChanged(QDBusMessage)));
    if (m_bus.interface() && m_bus.interface()->isServiceRegistered(kService)) {
        setAvailable(true);
        refresh();
    } else {
        startService();
    }
}

// callaudiod is D-Bus-activated only (no systemd unit, no autostart): nothing
// else launches it, so ask the bus to. The watcher flips `available` once it
// owns its name.
void CallAudio::startService()
{
    if (m_mock || !m_bus.isConnected() || m_starting)
        return;
    m_starting = true;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("StartServiceByName"));
    msg << kService << uint(0);
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *self) {
        m_starting = false;
        if (self->isError())
            qWarning().noquote() << "callaudiod activation failed:" << self->error().message();
        self->deleteLater();
    });
}

void CallAudio::setAvailable(bool on)
{
    if (m_available == on)
        return;
    m_available = on;
    // A restarted daemon forgets our mode: reassert it.
    if (on && m_inCall)
        call(QStringLiteral("SelectMode"), kModeCall);
    Q_EMIT changed();
}

void CallAudio::call(const QString &method, const QVariant &arg)
{
    if (m_mock)
        return;
    if (!m_available) {
        // Not running (yet): launch it; setAvailable() reasserts the mode.
        startService();
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, kIface, method);
    msg << arg;
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [method](QDBusPendingCallWatcher *self) {
        if (self->isError())
            qWarning().noquote() << "callaudiod" << method << "failed:" << self->error().message();
        self->deleteLater();
    });
}

void CallAudio::refresh()
{
    if (m_mock || !m_available)
        return;
    QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath,
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << kIface;
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *self) {
        QDBusPendingReply<QVariantMap> r = *self;
        self->deleteLater();
        if (r.isError())
            return;
        applyState(r.value());
    });
}

// SpeakerState / MicState are enums (0 off, 1 on, 255 unknown), not booleans.
void CallAudio::applyState(const QVariantMap &p)
{
    bool ch = false;
    auto known = [&p](const char *key, uint &out) {
        const QVariant v = p.value(QLatin1String(key));
        if (!v.isValid())
            return false;
        out = v.toUInt();
        return out <= 1;
    };
    uint v = 0;
    if (known("SpeakerState", v)) {
        ch |= (v == 1) != m_speaker;
        m_speaker = v == 1;
    }
    if (m_inCall && known("MicState", v)) {   // MicState 1: microphone on
        ch |= (v == 0) != m_muted;
        m_muted = v == 0;
    }
    if (ch)
        Q_EMIT changed();
}

void CallAudio::onPropertiesChanged(const QDBusMessage &msg)
{
    const QList<QVariant> a = msg.arguments();
    if (a.size() < 2 || a.at(0).toString() != kIface)
        return;
    applyState(qdbus_cast<QVariantMap>(a.at(1).value<QDBusArgument>()));
}

void CallAudio::setInCall(bool on)
{
    if (m_inCall == on)
        return;
    m_inCall = on;
    if (!on) {
        // The daemon keeps these across calls: undo them before leaving call mode.
        if (m_muted)
            call(QStringLiteral("MuteMic"), false);
        if (m_speaker)
            call(QStringLiteral("EnableSpeaker"), false);
    }
    call(QStringLiteral("SelectMode"), on ? kModeCall : kModeDefault);
    if (!on) {
        // Back to the earpiece/unmuted defaults for the next call.
        m_speaker = false;
        m_muted = false;
    }
    Q_EMIT changed();
}

void CallAudio::setSpeaker(bool on)
{
    if (m_speaker == on)
        return;
    m_speaker = on;
    call(QStringLiteral("EnableSpeaker"), on);
    Q_EMIT changed();
}

void CallAudio::setMuted(bool on)
{
    if (m_muted == on)
        return;
    m_muted = on;
    call(QStringLiteral("MuteMic"), on);
    Q_EMIT changed();
}

void CallAudio::reset()
{
    m_inCall = false;
    m_speaker = false;
    m_muted = false;
    Q_EMIT changed();
}
