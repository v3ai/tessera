// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "networkbackend.h"

#include <QJSValue>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Wi-Fi + cellular data + airplane mode + hotspot. Backend "mock"
// (TESSERA_MOCK=1) or "networkmanager" (NetworkManagerQt). Without
// NetworkManager the facade stays up with `available: false` and inert
// switches. Registered in Registry as "Network".
//
// Switch properties (wifiEnabled, cellularEnabled, airplaneMode, hotspotEnabled)
// are writable and optimistic: the property flips at once and is reconciled
// with what the system reports.
class Network : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged) // NetworkManager reachable
    Q_PROPERTY(bool wifiAvailable READ wifiAvailable NOTIFY wifiAvailableChanged) // a Wi-Fi device exists
    Q_PROPERTY(bool cellularAvailable READ cellularAvailable NOTIFY cellularAvailableChanged)
    Q_PROPERTY(bool airplaneMode READ airplaneMode WRITE setAirplaneMode NOTIFY airplaneModeChanged)
    Q_PROPERTY(bool wifiEnabled READ wifiEnabled WRITE setWifiEnabled NOTIFY wifiEnabledChanged)
    // Writing false disconnects; true joins the best known network in range.
    Q_PROPERTY(bool wifiConnected READ wifiConnected WRITE setWifiConnected NOTIFY wifiConnectedChanged)
    Q_PROPERTY(QString wifiSsid MEMBER m_wifiSsid NOTIFY wifiSsidChanged)
    Q_PROPERTY(qreal wifiStrength MEMBER m_wifiStrength NOTIFY wifiStrengthChanged) // 0..1
    Q_PROPERTY(bool cellularEnabled READ cellularEnabled WRITE setCellularEnabled NOTIFY cellularEnabledChanged) // mobile data switch
    Q_PROPERTY(bool cellularConnected MEMBER m_cellularConnected NOTIFY cellularConnectedChanged) // data bearer up
    Q_PROPERTY(qreal cellularStrength MEMBER m_cellularStrength NOTIFY cellularStrengthChanged) // 0..1
    Q_PROPERTY(QString cellularTechnology MEMBER m_cellularTechnology NOTIFY cellularTechnologyChanged) // "2G" "3G" "LTE" "5G" or ""
    Q_PROPERTY(bool hotspotEnabled READ hotspotEnabled WRITE setHotspotEnabled NOTIFY hotspotEnabledChanged)
    Q_PROPERTY(QString hotspotSsid READ hotspotSsid NOTIFY hotspotChanged)
    Q_PROPERTY(QString hotspotPassword READ hotspotPassword NOTIFY hotspotChanged)
    Q_PROPERTY(bool vpnActive MEMBER m_vpnActive NOTIFY vpnActiveChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(QString connectingSsid READ connectingSsid NOTIFY connectingSsidChanged) // join in flight
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)                // of the last failed join
    // Visible networks: [{ssid, strength, secured, known, connected, connecting}] (kept for simple consumers).
    Q_PROPERTY(QVariantList accessPoints READ accessPoints NOTIFY accessPointsChanged)
    Q_PROPERTY(AccessPointModel *accessPointModel READ accessPointModel CONSTANT)

public:
    static Network *instance();
    static Network *create(QQmlEngine *, QJSEngine *);

    QString backend() const;
    bool available() const;
    bool wifiAvailable() const { return m_wifiAvailable; }
    bool cellularAvailable() const { return m_cellularAvailable; }
    bool airplaneMode() const { return m_airplaneMode; }
    bool wifiEnabled() const { return m_wifiEnabled; }
    bool wifiConnected() const { return m_wifiConnected; }
    bool cellularEnabled() const { return m_cellularEnabled; }
    QString wifiSsid() const { return m_wifiSsid; }
    qreal wifiStrength() const { return m_wifiStrength; }
    bool hotspotEnabled() const { return m_hotspotEnabled; }
    QString hotspotSsid() const { return m_hotspotSsid; }
    QString hotspotPassword() const { return m_hotspotPassword; }
    bool scanning() const { return m_scanning; }
    QString connectingSsid() const { return m_connectingSsid; }
    QString lastError() const { return m_lastError; }
    QVariantList accessPoints() const;
    AccessPointModel *accessPointModel() const { return m_model; }

    void setAirplaneMode(bool on);
    void setWifiEnabled(bool on);
    void setWifiConnected(bool on);
    void setCellularEnabled(bool on);
    void setHotspotEnabled(bool on);

    // Join a Wi-Fi network. Known networks and open ones need no password. Returns
    // false when it cannot even start (Wi-Fi off, no backend). `callback(ok, error)`
    // is optional and runs when the attempt ends (also reported by connectFinished).
    Q_INVOKABLE bool connectToNetwork(const QString &ssid, const QString &password = QString(), const QJSValue &callback = QJSValue());
    Q_INVOKABLE void disconnectWifi();
    // Delete the saved connection(s) for `ssid`.
    Q_INVOKABLE void forget(const QString &ssid);
    // Request a Wi-Fi rescan.
    Q_INVOKABLE void scan();

    // Re-read the persisted airplane-mode state (connectivity.conf in Session::configDir())
    // and re-assert it: the radios are switched off again if they came up. Called once at
    // startup; public for tests.
    void reloadPersisted();

    // Replace the backend (tests); the facade does not take ownership beyond QObject parenting.
    void setBackend(NetworkBackend *backend);
    NetworkBackend *backendObject() const { return m_backend; }

Q_SIGNALS:
    void backendChanged();
    void availableChanged();
    void wifiAvailableChanged();
    void cellularAvailableChanged();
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
    void hotspotChanged();
    void vpnActiveChanged();
    void scanningChanged();
    void connectingSsidChanged();
    void lastErrorChanged();
    void accessPointsChanged();
    void connectFinished(const QString &ssid, bool ok, const QString &error);

private:
    explicit Network(QObject *parent = nullptr);
    void applySnapshot();
    void persist();
    void onConnectFinished(const QString &ssid, bool ok, const QString &error);
    template<class T> void assign(T &field, const T &value, void (Network::*sig)());

    NetworkBackend *m_backend = nullptr;
    AccessPointModel *m_model;
    bool m_airplaneMode = false;
    bool m_wifiAvailable = false;
    bool m_wifiEnabled = false;
    bool m_wifiConnected = false;
    QString m_wifiSsid;
    qreal m_wifiStrength = 0;
    bool m_cellularAvailable = false;
    bool m_cellularEnabled = false;
    bool m_cellularConnected = false;
    qreal m_cellularStrength = 0.75;
    QString m_cellularTechnology = QStringLiteral("LTE");
    bool m_hotspotEnabled = false;
    QString m_hotspotSsid;
    QString m_hotspotPassword;
    bool m_vpnActive = false;
    bool m_scanning = false;
    bool m_availableShown = false;
    QString m_connectingSsid;
    QString m_lastError;
    QVariantList m_apList;

    // Radios as they were when airplane mode went on.
    struct Saved { bool wifi = false, wwan = false, bluetooth = false; } m_saved;
    bool m_wwanRadio = true;
    bool m_enforceBtOff = false; // airplane mode restored at startup; Bluetooth may not be up yet
    QList<QJSValue> m_callbacks; // pending connectToNetwork callbacks (FIFO per ssid below)
    QList<QString> m_callbackSsids;
};
