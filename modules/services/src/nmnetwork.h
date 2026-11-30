// SPDX-License-Identifier: GPL-3.0-or-later
// NetworkManager backend (KF6 NetworkManagerQt). Without the library at build
// time, or without the service at runtime, it reports available() == false and
// every command is a no-op.
#pragma once

#include "networkbackend.h"

#include <QSet>
#include <QTimer>

class NmNetworkBackend : public NetworkBackend
{
    Q_OBJECT
public:
    explicit NmNetworkBackend(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("networkmanager"); }
    bool available() const override { return m_available; }
    NetworkSnapshot snapshot() const override { return m_snap; }

    void setWifiEnabled(bool on) override;
    void setWwanRadio(bool on) override;
    void setCellularData(bool on) override;
    void scan() override;
    void connectWifi(const QString &ssid, const QString &password) override;
    void disconnectWifi() override;
    void forgetWifi(const QString &ssid) override;
    void setHotspot(bool on) override;

private:
    void rebuild();
    void scheduleRebuild() { m_debounce.start(); }
    void wireDevices();
    void trackActivation(const QString &ssid, const QString &activePath, const QString &createdConnection);

    bool m_available = false;
    NetworkSnapshot m_snap;
    QTimer m_debounce;
    QSet<QString> m_wired; // device/network objects whose signals we already follow
};
