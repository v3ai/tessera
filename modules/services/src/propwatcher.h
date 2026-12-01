// SPDX-License-Identifier: GPL-3.0-or-later
// Mirrors the properties of one D-Bus interface of one object: GetAll on start,
// PropertiesChanged afterwards, and a retry when the service (re)appears.
// Missing service -> available() == false, never an error.
#pragma once

#include <QDBusConnection>
#include <QDBusMessage>
#include <QObject>
#include <QVariantMap>

class QDBusServiceWatcher;

class PropWatcher : public QObject
{
    Q_OBJECT
public:
    PropWatcher(const QDBusConnection &bus, const QString &service, const QString &path,
                const QString &iface, QObject *parent = nullptr);

    bool available() const { return m_available; }
    const QVariantMap &properties() const { return m_props; }
    QVariant value(const QString &name, const QVariant &fallback = {}) const { return m_props.value(name, fallback); }

    // Fire-and-forget method call on the watched object (default: watched interface).
    void call(const QString &method, const QVariantList &args = {}, const QString &iface = {});
    // Properties.Set on the watched interface.
    void setRemoteProperty(const QString &name, const QVariant &value);

    // Convert whatever a QDBusVariant/QDBusArgument carries into plain Qt types
    // (a{sv} -> QVariantMap, as -> QVariantList of strings).
    static QVariant plain(const QVariant &v);

public Q_SLOTS:
    void refresh();

Q_SIGNALS:
    // Emitted with the changed (after refresh: all) properties.
    void changed(const QVariantMap &props);
    void availableChanged();

private Q_SLOTS:
    void onPropertiesChanged(const QDBusMessage &msg);
    void onServiceOwner(const QString &service, const QString &oldOwner, const QString &newOwner);

private:
    void setAvailable(bool a);
    QDBusConnection m_bus;
    QString m_service, m_path, m_iface;
    QVariantMap m_props;
    bool m_available = false;
    int m_generation = 0;
    // Changes heard while a GetAll is in flight: they are newer than its answer.
    QVariantMap m_changedSinceFetch;
    QStringList m_invalidatedSinceFetch;
    QDBusServiceWatcher *m_watcher = nullptr;
};
