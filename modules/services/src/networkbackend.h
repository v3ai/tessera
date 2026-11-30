// SPDX-License-Identifier: GPL-3.0-or-later
// Backend contract for the Network facade. A backend owns the truth: it pushes
// a complete NetworkSnapshot whenever anything changes, the facade only
// translates that into properties and the access point model.
#pragma once

#include "accesspointmodel.h"

#include <QObject>

struct NetworkSnapshot {
    bool wifiAvailable = false; // a Wi-Fi device exists
    bool wifiEnabled = false;   // radio on
    bool wifiConnected = false;
    QString wifiSsid;
    qreal wifiStrength = 0;
    bool cellularAvailable = false; // a modem exists
    bool wwanRadio = false;         // modem radio on (off in airplane mode)
    bool cellularData = false;      // mobile data allowed
    bool cellularConnected = false; // data bearer up
    bool hotspotEnabled = false;
    QString hotspotSsid;
    QString hotspotPassword;
    bool vpnActive = false;
    QList<AccessPointInfo> accessPoints;
};

class NetworkBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual QString name() const = 0;
    // Whether the underlying service exists (NetworkManager running).
    virtual bool available() const = 0;
    virtual NetworkSnapshot snapshot() const = 0;

    virtual void setWifiEnabled(bool on) = 0;
    virtual void setWwanRadio(bool on) = 0;
    virtual void setCellularData(bool on) = 0;
    virtual void scan() = 0;
    // Join `ssid`: activates a saved connection, or creates one (PSK `password` for secured networks).
    virtual void connectWifi(const QString &ssid, const QString &password) = 0;
    virtual void disconnectWifi() = 0;
    // Remove saved connections for `ssid` (and disconnect if active).
    virtual void forgetWifi(const QString &ssid) = 0;
    virtual void setHotspot(bool on) = 0;

Q_SIGNALS:
    void changed();
    void scanFinished();
    // Result of connectWifi (error is a short human readable reason when !ok).
    void connectFinished(const QString &ssid, bool ok, const QString &error);
};

// In-memory network with the historical mock values; also the test double.
class MockNetworkBackend : public NetworkBackend
{
    Q_OBJECT
public:
    explicit MockNetworkBackend(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("mock"); }
    bool available() const override { return true; }
    NetworkSnapshot snapshot() const override { return m_s; }

    void setWifiEnabled(bool on) override;
    void setWwanRadio(bool on) override;
    void setCellularData(bool on) override;
    void scan() override;
    void connectWifi(const QString &ssid, const QString &password) override;
    void disconnectWifi() override;
    void forgetWifi(const QString &ssid) override;
    void setHotspot(bool on) override;

    // Test hooks.
    void setPassword(const QString &ssid, const QString &psk) { m_psk[ssid] = psk; } // network requires this PSK
    void setVisible(const QList<AccessPointInfo> &aps);
    int scanCount() const { return m_scans; }

private:
    void refreshAps();
    NetworkSnapshot m_s;
    QHash<QString, QString> m_psk; // ssid -> required PSK for secured nets
    QList<AccessPointInfo> m_visible;
    int m_scans = 0;
};
