// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Bluetooth adapter + devices (real backend: BluezQt).
// Registered in Registry as "Bluetooth".
class Bluetooth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged) // adapter present
    Q_PROPERTY(bool enabled MEMBER m_enabled NOTIFY enabledChanged)
    Q_PROPERTY(bool connected MEMBER m_connected NOTIFY connectedChanged) // any device connected
    Q_PROPERTY(QVariantList devices MEMBER m_devices NOTIFY devicesChanged) // [{name, address, type, paired, connected}]

public:
    static Bluetooth *instance();
    static Bluetooth *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }
    Q_INVOKABLE void connectDevice(const QString &address);
    Q_INVOKABLE void disconnectDevice(const QString &address);

Q_SIGNALS:
    void availableChanged();
    void enabledChanged();
    void connectedChanged();
    void devicesChanged();

private:
    explicit Bluetooth(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    bool m_available;
    bool m_enabled;
    bool m_connected;
    QVariantList m_devices;
};
