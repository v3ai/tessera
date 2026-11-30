// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "keyedlistmodel.h"

#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

struct AccessPointInfo {
    QString ssid;
    qreal strength = 0; // 0..1
    bool secured = false;
    bool known = false; // a saved connection exists
    bool connected = false;
    bool connecting = false;
    bool operator==(const AccessPointInfo &o) const
    {
        return ssid == o.ssid && qFuzzyCompare(strength + 1, o.strength + 1) && secured == o.secured && known == o.known
               && connected == o.connected && connecting == o.connecting;
    }
    QVariantMap toMap() const;
};

// Visible Wi-Fi networks, connected one first, then strongest first.
// Exposed as Network.accessPointModel.
class AccessPointModel : public KeyedListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Network.accessPointModel")
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles { SsidRole = Qt::UserRole + 1, StrengthRole, SecuredRole, KnownRole, ConnectedRole, ConnectingRole };
    explicit AccessPointModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const { return int(m_rows.size()); }

    // Replace the contents (any order; duplicates by ssid keep the best entry).
    void setAccessPoints(QList<AccessPointInfo> aps);
    const QList<AccessPointInfo> &all() const { return m_rows; }
    Q_INVOKABLE QVariantMap get(int row) const;

Q_SIGNALS:
    void countChanged();

private:
    QList<AccessPointInfo> m_rows;
};
