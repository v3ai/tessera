// SPDX-License-Identifier: GPL-3.0-or-later
#include "appbus.h"

#include "appwindowmodel.h"
#include "session.h"

#include <QDBusConnectionInterface>
#include <QDBusReply>
#include <QDBusMessage>

namespace {
const QString kPath = QStringLiteral("/org/tessera/Shell1");
} // namespace

AppBus::AppBus(QObject *parent)
    : QObject(parent)
{
}

AppBus::~AppBus()
{
    unregister();
}

void AppBus::setExported(bool on)
{
    if (m_exported == on)
        return;
    m_exported = on;
    Q_EMIT exportedChanged();
    updateRegistration();
}

void AppBus::updateRegistration()
{
    // Mock runs (tests, screenshots, dev) never touch the developer's real bus.
    const bool want = m_exported && !Session::instance()->mock();
    if (want && !m_registered)
        registerOn(QDBusConnection::sessionBus());
    else if (!want && m_registered)
        unregister();
}

bool AppBus::registerOn(const QDBusConnection &connection)
{
    unregister();
    QDBusConnection bus(connection);
    if (!bus.isConnected())
        return false;
    if (!bus.registerObject(kPath, this, QDBusConnection::ExportScriptableSlots)) {
        qWarning("tessera: could not export %s", qPrintable(kPath));
        return false;
    }
    m_busName = bus.name();
    m_registered = true;
    Q_EMIT registeredChanged();
    return true;
}

void AppBus::unregister()
{
    if (!m_registered)
        return;
    QDBusConnection bus(m_busName);
    if (bus.isConnected())
        bus.unregisterObject(kPath);
    m_busName.clear();
    m_registered = false;
    Q_EMIT registeredChanged();
}

QString AppBus::SafeArea(const QString &appId)
{
    return AppWindowModel::instance()->safeAreaInsetsFor(appId.left(256));
}

void AppBus::SetStatusBarStyle(const QString &style)
{
    if (!calledFromDBus())
        return;
    const QString sender = message().service();
    qint64 pid = 0;
    if (m_pidLookup) {
        pid = m_pidLookup(sender);
    } else if (QDBusConnectionInterface *iface = connection().interface()) {
        const QDBusReply<uint> reply = iface->servicePid(sender);
        if (reply.isValid())
            pid = reply.value();
    }
    if (pid <= 0)
        return;
    const int n = AppWindowModel::instance()->setStatusBarStyle(pid, style.left(16));
    Q_EMIT statusBarStyleReported(pid, style.left(16), n);
}
