// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "bluetoothbackend.h"

#include <QJSValue>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Bluetooth adapter + paired/nearby devices. Backend "mock" (TESSERA_MOCK=1) or
// "bluez" (BluezQt). Without bluetoothd `available` is false and everything
// is inert. Registered in Registry as "Bluetooth".
//
// Pairing: `pair(address, cb)` starts it. When the remote shows a passkey the
// facade sets pairingAddress/pairingName/pairingPasskey and emits
// pairingRequested(address, name, passkey); the UI answers with
// confirmPairing(true|false). `cb(ok, error)` runs when pairing ends. A device
// that paired successfully is connected right away.
class Bluetooth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged) // adapter present
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged) // any device connected
    Q_PROPERTY(bool discovering READ discovering NOTIFY discoveringChanged)
    // [{name, address, type, paired, connected, connecting, rssi}] (kept for simple consumers).
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    Q_PROPERTY(DeviceModel *deviceModel READ deviceModel CONSTANT)
    Q_PROPERTY(QString pairingAddress READ pairingAddress NOTIFY pairingChanged) // empty: no confirmation pending
    Q_PROPERTY(QString pairingName READ pairingName NOTIFY pairingChanged)
    Q_PROPERTY(QString pairingPasskey READ pairingPasskey NOTIFY pairingChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)

public:
    static Bluetooth *instance();
    static Bluetooth *create(QQmlEngine *, QJSEngine *);

    QString backend() const;
    bool available() const { return m_available; }
    bool enabled() const { return m_enabled; }
    bool connected() const { return m_connected; }
    bool discovering() const { return m_discovering; }
    QVariantList devices() const { return m_deviceList; }
    DeviceModel *deviceModel() const { return m_model; }
    QString pairingAddress() const { return m_pairAddress; }
    QString pairingName() const { return m_pairName; }
    QString pairingPasskey() const { return m_pairPasskey; }
    QString lastError() const { return m_lastError; }
    void setEnabled(bool on);

    Q_INVOKABLE void connectDevice(const QString &address);
    Q_INVOKABLE void disconnectDevice(const QString &address);
    // Scan for nearby devices (the Bluetooth settings page starts it while visible).
    Q_INVOKABLE void startDiscovery();
    Q_INVOKABLE void stopDiscovery();
    Q_INVOKABLE void pair(const QString &address, const QJSValue &callback = QJSValue());
    Q_INVOKABLE void confirmPairing(bool accept);
    Q_INVOKABLE void cancelPairing();
    // Unpair and remove.
    Q_INVOKABLE void forget(const QString &address);

    void setBackend(BluetoothBackend *backend); // tests
    BluetoothBackend *backendObject() const { return m_backend; }

Q_SIGNALS:
    void backendChanged();
    void availableChanged();
    void enabledChanged();
    void connectedChanged();
    void discoveringChanged();
    void devicesChanged();
    void pairingChanged();
    void lastErrorChanged();
    void pairingRequested(const QString &address, const QString &name, const QString &passkey);
    void pairFinished(const QString &address, bool ok, const QString &error);

private:
    explicit Bluetooth(QObject *parent = nullptr);
    void applySnapshot();
    void setError(const QString &e);

    BluetoothBackend *m_backend = nullptr;
    DeviceModel *m_model;
    bool m_available = false;
    bool m_enabled = false;
    bool m_connected = false;
    bool m_discovering = false;
    bool m_wantDiscovery = false;
    int m_resumeBudget = 1;
    QTimer m_discoveryTimeout; // auto-stops a scan the UI forgot to stop
    QVariantList m_deviceList;
    QString m_pairAddress, m_pairName, m_pairPasskey;
    QString m_lastError;
    QJSValue m_pairCallback;
    QString m_pairingTarget; // device whose pair() is in flight
};
