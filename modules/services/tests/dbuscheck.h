// SPDX-License-Identifier: GPL-3.0-or-later
// Test helpers for D-Bus signal connections (device bug M1: a connect() that QtDBus refuses
// fails silently and the facade never hears about changes).
//
//   QVERIFY_DBUS_CONNECT(bus, service, path, iface, name, receiver, SLOT(onX(QDBusMessage)));
//       connects exactly like production code and fails the test when QtDBus refuses it
//   QVERIFY_NO_DBUS_CONNECT_FAILURES();
//       no DBusSignal::connect() in this process has failed so far
#pragma once

#include <QDBusConnection>
#include <QTest>

#include "dbussignal.h"

namespace DBusCheck {
inline bool connectOk(QDBusConnection bus, const QString &service, const QString &path, const QString &iface,
                      const QString &name, QObject *receiver, const char *slot)
{
    if (!bus.isConnected())
        return false;
    const bool ok = bus.connect(service, path, iface, name, receiver, slot);
    if (ok)
        bus.disconnect(service, path, iface, name, receiver, slot);
    return ok && DBusSignal::slotUsable(receiver, slot);
}
} // namespace DBusCheck

#define QVERIFY_DBUS_CONNECT(bus, service, path, iface, name, receiver, slot)                                   \
    QVERIFY2(DBusCheck::connectOk(bus, service, path, iface, name, receiver, slot),                             \
             qPrintable(QStringLiteral("QDBusConnection::connect refused %1 for %2.%3")                         \
                            .arg(QLatin1String(slot), QString(iface), QString(name))))

#define QVERIFY_NO_DBUS_CONNECT_FAILURES()                                                                       \
    QVERIFY2(DBusSignal::failures().isEmpty(), qPrintable(DBusSignal::failures().join(QLatin1String("; "))))
