// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "keyedlistmodel.h"

#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

struct BtDeviceInfo {
    QString name;
    QString address;
    QString type; // "headphones" "phone" "computer" "keyboard" "mouse" "gamepad" "speaker" "car" "watch" "other"
    bool paired = false;
    bool connected = false;
    bool connecting = false; // connect or pair in flight
    int rssi = 0;            // dBm, 0 = unknown (only while discovering)
    bool operator==(const BtDeviceInfo &o) const
    {
        return name == o.name && address == o.address && type == o.type && paired == o.paired && connected == o.connected
               && connecting == o.connecting && rssi == o.rssi;
    }
    QVariantMap toMap() const;
};

// Paired and discovered Bluetooth devices: connected first, then paired, then
// nearby (strongest first). Exposed as Bluetooth.deviceModel.
class DeviceModel : public KeyedListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Bluetooth.deviceModel")
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles { NameRole = Qt::UserRole + 1, AddressRole, TypeRole, PairedRole, ConnectedRole, ConnectingRole, RssiRole };
    explicit DeviceModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const { return int(m_rows.size()); }

    void setDevices(QList<BtDeviceInfo> devices);
    const QList<BtDeviceInfo> &all() const { return m_rows; }
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE int indexOf(const QString &address) const;

Q_SIGNALS:
    void countChanged();

private:
    QList<BtDeviceInfo> m_rows;
};
