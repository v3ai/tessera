// SPDX-License-Identifier: GPL-3.0-or-later
// Bus selection for the system-service facades (Battery, Display, Rotation,
// Media, Flashlight). Production: the real system/session bus. Tests point
// TESSERA_SYSTEM_BUS / TESSERA_SESSION_BUS at a private dbus-daemon address.
#pragma once

#include <QDBusConnection>
#include <QString>

namespace SysBus {

enum Kind { System, Session };

inline QDBusConnection connection(Kind kind, const QString &tag)
{
    const char *env = kind == System ? "TESSERA_SYSTEM_BUS" : "TESSERA_SESSION_BUS";
    const QString addr = qEnvironmentVariable(env);
    if (!addr.isEmpty())
        return QDBusConnection::connectToBus(addr, QStringLiteral("tessera-%1-%2").arg(tag, QString::fromLatin1(env)));
    return kind == System ? QDBusConnection::systemBus() : QDBusConnection::sessionBus();
}

// Root of /sys for backlight and LED lookups (overridable for tests).
inline QString sysfsRoot()
{
    const QString r = qEnvironmentVariable("TESSERA_SYSFS_ROOT");
    return r.isEmpty() ? QStringLiteral("/sys") : r;
}

} // namespace SysBus
