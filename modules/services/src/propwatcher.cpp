// SPDX-License-Identifier: GPL-3.0-or-later
#include "propwatcher.h"

#include "dbussignal.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>

namespace {
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");

QVariant plainArg(const QDBusArgument &a)
{
    switch (a.currentType()) {
    case QDBusArgument::MapType: {
        // Only a{sv} is understood; extracting a QDBusVariant from any other
        // element type makes QtDBus recurse into a basic type and crash.
        if (a.currentSignature() != QLatin1String("a{sv}"))
            return {};
        QVariantMap m;
        a.beginMap();
        while (!a.atEnd()) {
            a.beginMapEntry();
            QString k;
            QDBusVariant v;
            a >> k >> v;
            m.insert(k, PropWatcher::plain(v.variant()));
            a.endMapEntry();
        }
        a.endMap();
        return m;
    }
    case QDBusArgument::ArrayType: {
        if (a.currentSignature() != QLatin1String("as"))
            return {};
        QVariantList l;
        a.beginArray();
        while (!a.atEnd()) {
            // The only arrays the facades read are arrays of strings.
            QString s;
            a >> s;
            l << s;
        }
        a.endArray();
        return l;
    }
    default:
        return {};
    }
}
} // namespace

QVariant PropWatcher::plain(const QVariant &v)
{
    if (v.canConvert<QDBusVariant>())
        return plain(v.value<QDBusVariant>().variant());
    if (v.canConvert<QDBusArgument>())
        return plainArg(v.value<QDBusArgument>());
    return v;
}

PropWatcher::PropWatcher(const QDBusConnection &bus, const QString &service, const QString &path,
                         const QString &iface, QObject *parent)
    : QObject(parent), m_bus(bus), m_service(service), m_path(path), m_iface(iface)
{
    if (!m_bus.isConnected())
        return;
    m_watcher = new QDBusServiceWatcher(service, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceOwnerChanged, this, &PropWatcher::onServiceOwner);
    // QDBusMessage slot: the typed (QString, QVariantMap, QStringList) form was refused by
    // QtDBus on the device ("Could not connect ... to onPropertiesChanged(QString, QVariantMap,
    // QStringList)"), so property changes never arrived.
    DBusSignal::connect(m_bus, service, path, kProps, QStringLiteral("PropertiesChanged"), this,
                        SLOT(onPropertiesChanged(QDBusMessage)));
    refresh();
}

void PropWatcher::setAvailable(bool a)
{
    if (m_available == a)
        return;
    m_available = a;
    Q_EMIT availableChanged();
}

void PropWatcher::refresh()
{
    if (!m_bus.isConnected())
        return;
    const int gen = ++m_generation;
    m_changedSinceFetch.clear();
    m_invalidatedSinceFetch.clear();
    QDBusMessage m = QDBusMessage::createMethodCall(m_service, m_path, kProps, QStringLiteral("GetAll"));
    m << m_iface;
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 5000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, gen](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        if (gen != m_generation)
            return;
        QDBusPendingReply<QVariantMap> r = *w;
        if (r.isError()) {
            if (m_changedSinceFetch.isEmpty()) {
                m_props.clear();
                setAvailable(false);
            }
            // else: the object announced changes after the call left, so it exists now.
            return;
        }
        QVariantMap all;
        const QVariantMap raw = r.value();
        for (auto it = raw.begin(); it != raw.end(); ++it)
            all.insert(it.key(), plain(it.value()));
        for (const QString &k : std::as_const(m_invalidatedSinceFetch))
            all.remove(k);
        all.insert(m_changedSinceFetch); // newer than the GetAll answer
        m_changedSinceFetch.clear();
        m_invalidatedSinceFetch.clear();
        m_props = all;
        setAvailable(true);
        Q_EMIT changed(all);
    });
}

void PropWatcher::onServiceOwner(const QString &, const QString &, const QString &newOwner)
{
    if (newOwner.isEmpty()) {
        ++m_generation;
        m_props.clear();
        setAvailable(false);
    } else {
        refresh();
    }
}

void PropWatcher::onPropertiesChanged(const QDBusMessage &msg)
{
    const QList<QVariant> args = msg.arguments();
    if (args.size() < 2 || args.at(0).toString() != m_iface)
        return;
    const QVariantMap ch = plain(args.at(1)).toMap();
    const QStringList invalidated = plain(args.value(2)).toStringList();
    QVariantMap c;
    for (auto it = ch.begin(); it != ch.end(); ++it)
        c.insert(it.key(), plain(it.value()));
    for (const QString &k : invalidated)
        m_props.remove(k);
    m_props.insert(c);
    m_changedSinceFetch.insert(c);
    m_invalidatedSinceFetch.append(invalidated);
    if (!m_available)
        setAvailable(true);
    Q_EMIT changed(c);
}

void PropWatcher::call(const QString &method, const QVariantList &args, const QString &iface)
{
    if (!m_bus.isConnected())
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(m_service, m_path, iface.isEmpty() ? m_iface : iface, method);
    m.setArguments(args);
    m_bus.asyncCall(m, 5000);
}

void PropWatcher::setRemoteProperty(const QString &name, const QVariant &value)
{
    if (!m_bus.isConnected())
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(m_service, m_path, kProps, QStringLiteral("Set"));
    m << m_iface << name << QVariant::fromValue(QDBusVariant(value));
    m_bus.asyncCall(m, 5000);
}
