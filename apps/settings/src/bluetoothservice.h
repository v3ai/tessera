// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QStringList>
#include <QVariantMap>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

struct BtDevice {
    QString id;        // object path (real) or address (mock)
    QString name;
    QString address;
    QString kind;      // "phone", "headphones", "computer", "watch", "keyboard", "other"
    bool paired = false;
    bool connected = false;
};

class BluetoothBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    virtual bool enabled() const = 0;
    virtual void setEnabled(bool on) = 0;
    virtual bool discovering() const = 0;
    virtual void setDiscovering(bool on) = 0;
    virtual QList<BtDevice> devices() const = 0;
    virtual void pair(const QString &id) = 0;       // pairs and connects; result as actionFinished
    virtual void connectDevice(const QString &id) = 0;
    virtual void disconnectDevice(const QString &id) = 0;
    virtual void unpair(const QString &id) = 0;
    // Visible to other devices (Adapter1.Discoverable, no timeout) while the Bluetooth page is open.
    virtual bool discoverable() const = 0;
    virtual void setDiscoverable(bool on) = 0;
Q_SIGNALS:
    void changed();
    void actionFinished(const QString &id, const QString &action, bool ok, const QString &error);
};

std::unique_ptr<BluetoothBackend> makeMockBluetoothBackend();
std::unique_ptr<BluetoothBackend> makeBluezBackend();
// True when a PropertiesChanged only carries signal-strength style noise (RSSI, TxPower, ManufacturerData...)
// that does not change what the lists show; the Bluez backend skips a refresh for those.
bool bluezChangeIsNoise(const QVariantMap &changed, const QStringList &invalidated);

} // namespace settingsapp

class BluetoothService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(bool discovering READ discovering NOTIFY changed)
    Q_PROPERTY(QVariantList myDevices READ myDevices NOTIFY changed)
    Q_PROPERTY(QVariantList otherDevices READ otherDevices NOTIFY changed)
    Q_PROPERTY(QString busyId READ busyId NOTIFY changed)
    Q_PROPERTY(bool discoverable READ discoverable NOTIFY changed)

public:
    explicit BluetoothService(QObject *parent = nullptr);
    explicit BluetoothService(std::unique_ptr<settingsapp::BluetoothBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->available(); }
    bool enabled() const { return m_b->enabled(); }
    void setEnabled(bool on);
    bool discovering() const { return m_b->discovering(); }
    QVariantList myDevices() const;
    QVariantList otherDevices() const;
    QString busyId() const { return m_busy; }
    bool discoverable() const { return m_b->discoverable(); }

    Q_INVOKABLE void startDiscovery() { m_b->setDiscovering(true); }
    Q_INVOKABLE void stopDiscovery() { m_b->setDiscovering(false); }
    Q_INVOKABLE void pair(const QString &id);
    Q_INVOKABLE void connectDevice(const QString &id);
    Q_INVOKABLE void disconnectDevice(const QString &id) { m_b->disconnectDevice(id); }
    Q_INVOKABLE void unpair(const QString &id) { m_b->unpair(id); }
    Q_INVOKABLE void setDiscoverable(bool on) { m_b->setDiscoverable(on); }

Q_SIGNALS:
    void changed();
    void actionFinished(const QString &id, const QString &action, bool ok, const QString &error);

private:
    void init();
    std::unique_ptr<settingsapp::BluetoothBackend> m_b;
    QString m_busy;
};
