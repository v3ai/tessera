// SPDX-License-Identifier: GPL-3.0-or-later
// Backend contract for the Bluetooth facade (same shape as NetworkBackend: the
// backend owns the truth and pushes complete snapshots).
#pragma once

#include "devicemodel.h"

#include <QObject>

struct BluetoothSnapshot {
    bool available = false; // an adapter exists and the service answers
    bool powered = false;
    bool discovering = false;
    QList<BtDeviceInfo> devices; // paired + (while discovering) nearby
};

class BluetoothBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual QString name() const = 0;
    virtual BluetoothSnapshot snapshot() const = 0;

    virtual void setPowered(bool on) = 0;
    virtual void startDiscovery() = 0;
    virtual void stopDiscovery() = 0;
    virtual void connectDevice(const QString &address) = 0;
    virtual void disconnectDevice(const QString &address) = 0;
    // Start pairing; the backend answers with pairingRequested (if the remote needs
    // a confirmation) and finally pairFinished.
    virtual void pair(const QString &address) = 0;
    virtual void cancelPairing(const QString &address) = 0;
    // Answer the outstanding pairingRequested.
    virtual void confirmPairing(bool accept) = 0;
    // Unpair and remove the device.
    virtual void forget(const QString &address) = 0;

Q_SIGNALS:
    void changed();
    // The remote shows `passkey` (6 digits); the user must confirm it matches.
    void pairingRequested(const QString &address, const QString &name, const QString &passkey);
    void pairFinished(const QString &address, bool ok, const QString &error);
    void connectFinished(const QString &address, bool ok, const QString &error);
};

class MockBluetoothBackend : public BluetoothBackend
{
    Q_OBJECT
public:
    explicit MockBluetoothBackend(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("mock"); }
    BluetoothSnapshot snapshot() const override { return m_s; }

    void setPowered(bool on) override;
    void startDiscovery() override;
    void stopDiscovery() override;
    void connectDevice(const QString &address) override;
    void disconnectDevice(const QString &address) override;
    void pair(const QString &address) override;
    void cancelPairing(const QString &address) override;
    void confirmPairing(bool accept) override;
    void forget(const QString &address) override;

    // Test hook: a device becomes visible while discovering (immediately, no timer).
    void addNearby(const BtDeviceInfo &d);
    void setAvailable(bool on);

private:
    BtDeviceInfo *find(const QString &address);
    BluetoothSnapshot m_s;
    QList<BtDeviceInfo> m_nearby; // what discovery would find
    QString m_pairing;            // address awaiting confirmation
};
