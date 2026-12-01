// SPDX-License-Identifier: GPL-3.0-or-later
// NetworkManager backend (KF6 NetworkManagerQt). Without the library at build
// time, or without the service at runtime, it reports available() == false and
// every command is a no-op.
#pragma once

#include "networkbackend.h"

#include <QMap>
#include <QSet>
#include <QVariantMap>
#include <QSharedPointer>
#include <QTimer>

#ifdef TESSERA_HAVE_NETWORKMANAGERQT
namespace NetworkManager {
class Connection; // not included here: its headers clash with MmIfaceMap's metatype
}
#endif

// Verdict on an NM activation state: `finished` once it is Activated (ok) or has failed.
struct ActivationOutcome
{
    bool finished = false;
    bool ok = false;
    QString error;
};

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

    // Pure mapping of an ActiveConnection state/reason (ints of the NM enums) to a verdict.
    static ActivationOutcome classifyActivation(int state, int reason);

    // Bookkeeping of objects whose signals we follow, keyed on object identity (NetworkManagerQt
    // recreates Device/WirelessNetwork objects with the same path/ssid after an NM restart or a
    // network reappearing). Returns true the first time a live object is seen; the entry is
    // dropped when the object is destroyed.
    bool claimWired(QObject *o);

    // Mobile data counts as on only when a GSM profile exists and autoconnects; with no
    // profile there is no bearer to bring up, so it must read off (and the toggle creates one).
    static bool cellularDataState(bool anyGsm, bool gsmAutoconnect) { return anyGsm && gsmAutoconnect; }
#ifdef TESSERA_HAVE_NETWORKMANAGERQT
    // Settings map for a new GSM profile with an automatic (empty) APN, for AddAndActivateConnection.
    static QMap<QString, QVariantMap> newGsmConnection();
#endif

private:
#ifdef TESSERA_HAVE_NETWORKMANAGERQT
    void recoverHotspotPsk(const QSharedPointer<NetworkManager::Connection> &c);
    bool m_pskRecovering = false;
#endif
    void rebuild();
    void scheduleRebuild() { m_debounce.start(); }
    void wireDevices();
    void trackActivation(const QString &ssid, const QString &activePath, const QString &createdConnection);

    bool m_available = false;
    NetworkSnapshot m_snap;
    QTimer m_debounce;
    QSet<QObject *> m_wired; // device/network objects whose signals we already follow
};
