// SPDX-License-Identifier: GPL-3.0-or-later
// Checked QDBusConnection::connect for the service facades.
//
// QDBusConnection::connect() returns false (and Qt only logs a terse
// "qt.dbus.integration: Could not connect ..." line) when the receiver has no
// slot QtDBus accepts for the signal. The facade then silently never hears
// about changes. On the first device run that happened for
// PropWatcher's typed `onPropertiesChanged(QString, QVariantMap, QStringList)`.
//
// Rules for services code:
//  - receive D-Bus signals in a `Q_SLOTS` member that takes `const QDBusMessage &`
//    (or no argument at all) and decode the arguments by hand: QtDBus always
//    accepts that form, on every Qt version;
//  - connect through DBusSignal::connect(), which logs a warning naming the
//    receiver class and records the failure so tests can assert none happened
//    (`QVERIFY2(DBusSignal::failures().isEmpty(), ...)`).
#pragma once

#include <QDBusConnection>
#include <QString>
#include <QStringList>

class QObject;

namespace DBusSignal {

// Same arguments as QDBusConnection::connect. Returns its result. A failure on a
// connected bus is logged once and recorded in failures(); a disconnected bus
// just returns false (no service to listen to, not a bug).
bool connect(QDBusConnection bus, const QString &service, const QString &path, const QString &iface,
             const QString &name, QObject *receiver, const char *slot);

// "Class::slot <- iface.name" for every failed connect in this process.
QStringList failures();
void clearFailures();

// True when `receiver` has a slot QtDBus can deliver D-Bus signals to: it exists
// with exactly this (normalized) signature and every argument is either
// QDBusMessage or a type QtDBus can demarshal. Pure metaobject check, no bus.
bool slotUsable(const QObject *receiver, const char *slot);

} // namespace DBusSignal
