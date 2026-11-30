// SPDX-License-Identifier: GPL-3.0-or-later
#include "devicemodel.h"

#include <algorithm>

QVariantMap BtDeviceInfo::toMap() const
{
    return {{QStringLiteral("name"), name},           {QStringLiteral("address"), address},
            {QStringLiteral("type"), type},           {QStringLiteral("paired"), paired},
            {QStringLiteral("connected"), connected}, {QStringLiteral("connecting"), connecting},
            {QStringLiteral("rssi"), rssi}};
}

DeviceModel::DeviceModel(QObject *parent)
    : KeyedListModel(parent)
{
}

int DeviceModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant DeviceModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const BtDeviceInfo &d = m_rows.at(index.row());
    switch (role) {
    case NameRole: case Qt::DisplayRole: return d.name;
    case AddressRole: return d.address;
    case TypeRole: return d.type;
    case PairedRole: return d.paired;
    case ConnectedRole: return d.connected;
    case ConnectingRole: return d.connecting;
    case RssiRole: return d.rssi;
    }
    return {};
}

QHash<int, QByteArray> DeviceModel::roleNames() const
{
    return {{NameRole, "name"},           {AddressRole, "address"},       {TypeRole, "type"},   {PairedRole, "paired"},
            {ConnectedRole, "connected"}, {ConnectingRole, "connecting"}, {RssiRole, "rssi"}};
}

QVariantMap DeviceModel::get(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows.at(row).toMap() : QVariantMap();
}

int DeviceModel::indexOf(const QString &address) const
{
    for (int i = 0; i < m_rows.size(); ++i)
        if (m_rows.at(i).address.compare(address, Qt::CaseInsensitive) == 0)
            return i;
    return -1;
}

void DeviceModel::setDevices(QList<BtDeviceInfo> devices)
{
    std::stable_sort(devices.begin(), devices.end(), [](const BtDeviceInfo &a, const BtDeviceInfo &b) {
        if (a.connected != b.connected)
            return a.connected;
        if (a.paired != b.paired)
            return a.paired;
        // Paired devices keep a stable alphabetical order (rssi jitters); nearby ones sort by signal.
        if (a.paired)
            return a.name.localeAwareCompare(b.name) < 0;
        if (a.rssi != b.rssi)
            return a.rssi > b.rssi;
        return a.name.localeAwareCompare(b.name) < 0;
    });
    const int before = count();
    reconcile(
        m_rows, devices, [](const BtDeviceInfo &d) { return d.address; },
        [](const BtDeviceInfo &a, const BtDeviceInfo &b) { return a == b; });
    if (before != count())
        Q_EMIT countChanged();
}
