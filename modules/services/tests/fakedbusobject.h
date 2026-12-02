// SPDX-License-Identifier: GPL-3.0-or-later
// A tiny D-Bus object for backend tests: properties per interface (GetAll, Get,
// PropertiesChanged), and a record of every other method call.
#pragma once

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QDBusVirtualObject>
#include <QMap>
#include <QStringList>
#include <QVariantMap>

#include <functional>

class FakeObject : public QDBusVirtualObject
{
public:
    struct Call {
        QString iface, member;
        QVariantList args;
    };
    // Each fake owns a private connection to the test bus (like a separate process).
    FakeObject(const QString &service, const QString &path, const QString &address, QObject *parent = nullptr)
        : QDBusVirtualObject(parent), m_service(service), m_path(path),
          m_bus(QDBusConnection::connectToBus(address, service))
    {
    }
    ~FakeObject() override
    {
        m_bus.unregisterObject(m_path);
        m_bus.unregisterService(m_service);
    }
    bool start()
    {
        return m_bus.registerService(m_service) && m_bus.registerVirtualObject(m_path, this, QDBusConnection::SingleNode);
    }
    void stop() { m_bus.unregisterService(m_service); }
    QString introspect(const QString &) const override { return QString(); }
    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &conn) override
    {
        static const QString props = QStringLiteral("org.freedesktop.DBus.Properties");
        if (msg.interface() == props) {
            if (msg.member() == QLatin1String("GetAll")) {
                QDBusMessage r = msg.createReply();
                r << m_props.value(msg.arguments().value(0).toString());
                return conn.send(r);
            }
            if (msg.member() == QLatin1String("Get")) {
                const QVariantMap p = m_props.value(msg.arguments().value(0).toString());
                if (!p.contains(msg.arguments().value(1).toString()))
                    return conn.send(msg.createErrorReply(QDBusError::InvalidArgs, QStringLiteral("no such property")));
                QDBusMessage r = msg.createReply();
                r << QVariant::fromValue(QDBusVariant(p.value(msg.arguments().value(1).toString())));
                return conn.send(r);
            }
        }
        m_calls.append({msg.interface(), msg.member(), msg.arguments()});
        if (m_onCall)
            m_onCall(msg);
        return conn.send(msg.createReply());
    }
    void setProps(const QString &iface, const QVariantMap &p)
    {
        QVariantMap &mine = m_props[iface];
        for (auto it = p.begin(); it != p.end(); ++it)
            mine.insert(it.key(), it.value());
        QDBusMessage s = QDBusMessage::createSignal(m_path, QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("PropertiesChanged"));
        s << iface << p << QStringList();
        m_bus.send(s);
    }
    void init(const QString &iface, const QVariantMap &p) { m_props[iface] = p; }
    int count(const QString &member) const
    {
        int n = 0;
        for (const Call &c : m_calls)
            n += c.member == member;
        return n;
    }
    QString m_service, m_path;
    QDBusConnection m_bus;
    QMap<QString, QVariantMap> m_props;
    QList<Call> m_calls;
    std::function<void(const QDBusMessage &)> m_onCall;
};
