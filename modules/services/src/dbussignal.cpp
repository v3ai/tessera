// SPDX-License-Identifier: GPL-3.0-or-later
#include "dbussignal.h"

#include <QDBusMessage>
#include <QDBusMetaType>
#include <QMetaMethod>
#include <QMutex>
#include <QObject>

namespace {
QMutex g_lock;
QStringList g_failures;

QByteArray slotName(const char *slot)
{
    // SLOT(x) is "1x"; accept a bare signature too.
    if (slot && (slot[0] == '1' || slot[0] == '2'))
        ++slot;
    return QMetaObject::normalizedSignature(slot ? slot : "");
}
} // namespace

namespace DBusSignal {

bool connect(QDBusConnection bus, const QString &service, const QString &path, const QString &iface,
             const QString &name, QObject *receiver, const char *slot)
{
    if (!bus.isConnected() || !receiver || !slot)
        return false;
    if (bus.connect(service, path, iface, name, receiver, slot))
        return true;
    const QString what = QStringLiteral("%1::%2 <- %3.%4")
                             .arg(QLatin1String(receiver->metaObject()->className()),
                                  QString::fromLatin1(slotName(slot)), iface, name);
    qWarning().noquote() << "services: D-Bus signal not connected:" << what;
    QMutexLocker l(&g_lock);
    g_failures.append(what);
    return false;
}

QStringList failures()
{
    QMutexLocker l(&g_lock);
    return g_failures;
}

void clearFailures()
{
    QMutexLocker l(&g_lock);
    g_failures.clear();
}

bool slotUsable(const QObject *receiver, const char *slot)
{
    if (!receiver || !slot)
        return false;
    const QMetaObject *mo = receiver->metaObject();
    const int idx = mo->indexOfMethod(slotName(slot).constData());
    if (idx < 0)
        return false;
    const QMetaMethod m = mo->method(idx);
    if (m.methodType() != QMetaMethod::Slot)
        return false;
    const QMetaType msg = QMetaType::fromType<QDBusMessage>();
    for (int i = 0; i < m.parameterCount(); ++i) {
        const QMetaType t = m.parameterMetaType(i);
        if (t == msg)
            continue;
        if (!t.isValid() || !QDBusMetaType::typeToSignature(t))
            return false;
    }
    return true;
}

} // namespace DBusSignal
