// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Wi-Fi + cellular data + airplane mode (real backend: NetworkManagerQt; cellular data via ModemManagerQt).
// Registered in Registry as "Network".
class Network : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool airplaneMode MEMBER m_airplaneMode NOTIFY airplaneModeChanged)
    Q_PROPERTY(bool wifiEnabled MEMBER m_wifiEnabled NOTIFY wifiEnabledChanged)
    Q_PROPERTY(bool wifiConnected MEMBER m_wifiConnected NOTIFY wifiConnectedChanged)
    Q_PROPERTY(QString wifiSsid MEMBER m_wifiSsid NOTIFY wifiSsidChanged)
    Q_PROPERTY(qreal wifiStrength MEMBER m_wifiStrength NOTIFY wifiStrengthChanged) // 0..1
    Q_PROPERTY(bool cellularEnabled MEMBER m_cellularEnabled NOTIFY cellularEnabledChanged) // mobile data switch
    Q_PROPERTY(bool cellularConnected MEMBER m_cellularConnected NOTIFY cellularConnectedChanged) // data bearer up
    Q_PROPERTY(qreal cellularStrength MEMBER m_cellularStrength NOTIFY cellularStrengthChanged) // 0..1
    Q_PROPERTY(QString cellularTechnology MEMBER m_cellularTechnology NOTIFY cellularTechnologyChanged) // "2G" "3G" "LTE" "5G" or ""
    Q_PROPERTY(bool hotspotEnabled MEMBER m_hotspotEnabled NOTIFY hotspotEnabledChanged)
    Q_PROPERTY(bool vpnActive MEMBER m_vpnActive NOTIFY vpnActiveChanged)
    Q_PROPERTY(QVariantList accessPoints MEMBER m_accessPoints NOTIFY accessPointsChanged) // [{ssid, strength, secured, connected}]

public:
    static Network *instance();
    static Network *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }
    // Join a Wi-Fi network (mock: marks it connected).
    Q_INVOKABLE bool connectToNetwork(const QString &ssid, const QString &password = QString());
    // Request a Wi-Fi rescan.
    Q_INVOKABLE void scan();

Q_SIGNALS:
    void airplaneModeChanged();
    void wifiEnabledChanged();
    void wifiConnectedChanged();
    void wifiSsidChanged();
    void wifiStrengthChanged();
    void cellularEnabledChanged();
    void cellularConnectedChanged();
    void cellularStrengthChanged();
    void cellularTechnologyChanged();
    void hotspotEnabledChanged();
    void vpnActiveChanged();
    void accessPointsChanged();

private:
    explicit Network(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    bool m_airplaneMode;
    bool m_wifiEnabled;
    bool m_wifiConnected;
    QString m_wifiSsid;
    qreal m_wifiStrength;
    bool m_cellularEnabled;
    bool m_cellularConnected;
    qreal m_cellularStrength;
    QString m_cellularTechnology;
    bool m_hotspotEnabled;
    bool m_vpnActive;
    QVariantList m_accessPoints;
};
