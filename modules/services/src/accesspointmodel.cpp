// SPDX-License-Identifier: GPL-3.0-or-later
#include "accesspointmodel.h"

#include <algorithm>

QVariantMap AccessPointInfo::toMap() const
{
    return {{QStringLiteral("ssid"), ssid},           {QStringLiteral("strength"), strength},
            {QStringLiteral("secured"), secured},     {QStringLiteral("known"), known},
            {QStringLiteral("connected"), connected}, {QStringLiteral("connecting"), connecting}};
}

AccessPointModel::AccessPointModel(QObject *parent)
    : KeyedListModel(parent)
{
}

int AccessPointModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant AccessPointModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const AccessPointInfo &a = m_rows.at(index.row());
    switch (role) {
    case SsidRole: case Qt::DisplayRole: return a.ssid;
    case StrengthRole: return a.strength;
    case SecuredRole: return a.secured;
    case KnownRole: return a.known;
    case ConnectedRole: return a.connected;
    case ConnectingRole: return a.connecting;
    }
    return {};
}

QHash<int, QByteArray> AccessPointModel::roleNames() const
{
    return {{SsidRole, "ssid"},           {StrengthRole, "strength"},   {SecuredRole, "secured"},
            {KnownRole, "known"},         {ConnectedRole, "connected"}, {ConnectingRole, "connecting"}};
}

QVariantMap AccessPointModel::get(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows.at(row).toMap() : QVariantMap();
}

void AccessPointModel::setAccessPoints(QList<AccessPointInfo> aps)
{
    // Hidden networks (empty ssid) are not listed; duplicates keep the best entry.
    QList<AccessPointInfo> out;
    for (const AccessPointInfo &a : std::as_const(aps)) {
        if (a.ssid.isEmpty())
            continue;
        auto it = std::find_if(out.begin(), out.end(), [&](const AccessPointInfo &o) { return o.ssid == a.ssid; });
        if (it == out.end())
            out.append(a);
        else if (a.connected || (!it->connected && a.strength > it->strength))
            *it = a;
    }
    std::stable_sort(out.begin(), out.end(), [](const AccessPointInfo &a, const AccessPointInfo &b) {
        if (a.connected != b.connected)
            return a.connected;
        if (a.strength != b.strength)
            return a.strength > b.strength;
        return a.ssid < b.ssid;
    });
    const int before = count();
    reconcile(
        m_rows, out, [](const AccessPointInfo &a) { return a.ssid; },
        [](const AccessPointInfo &a, const AccessPointInfo &b) { return a == b; });
    if (before != count())
        Q_EMIT countChanged();
}
