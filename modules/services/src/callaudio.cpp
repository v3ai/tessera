// SPDX-License-Identifier: GPL-3.0-or-later
#include "callaudio.h"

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
    if (m_bus.interface() && m_bus.interface()->isServiceRegistered(kService)) {
        setAvailable(true);
        refresh();
    }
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
    if (m_mock || !m_available)
        return;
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
        const QVariantMap p = r.value();
        bool ch = false;
        // SpeakerState / MicState: only trust the daemon when no call is ours to control.
        if (!m_inCall) {
            if (p.contains(QStringLiteral("SpeakerState"))) {
                const bool s = p.value(QStringLiteral("SpeakerState")).toBool();
                ch |= s != m_speaker;
                m_speaker = s;
            }
        }
        if (ch)
            Q_EMIT changed();
    });
}

void CallAudio::setInCall(bool on)
{
    if (m_inCall == on)
        return;
    m_inCall = on;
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
