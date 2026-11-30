// SPDX-License-Identifier: GPL-3.0-or-later
// BlueZ backend (KF6 BluezQt). Without the library at build time, or without
// bluetoothd at runtime, the snapshot says available == false and every command
// is a no-op.
#pragma once

#include "bluetoothbackend.h"

#include <QSet>
#include <QTimer>
#include <functional>

#ifdef TESSERA_HAVE_BLUEZQT
namespace BluezQt {
class Manager;
class Agent;
}
#endif

class BluezBackend : public BluetoothBackend
{
    Q_OBJECT
public:
    explicit BluezBackend(QObject *parent = nullptr);
    ~BluezBackend() override;
    QString name() const override { return QStringLiteral("bluez"); }
    BluetoothSnapshot snapshot() const override { return m_snap; }

    void setPowered(bool on) override;
    void startDiscovery() override;
    void stopDiscovery() override;
    void connectDevice(const QString &address) override;
    void disconnectDevice(const QString &address) override;
    void pair(const QString &address) override;
    void cancelPairing(const QString &address) override;
    void confirmPairing(bool accept) override;
    void forget(const QString &address) override;

private:
    void rebuild();
    BluetoothSnapshot m_snap;
    QTimer m_debounce;
    QSet<QString> m_busy;    // addresses with a connect/pair in flight (UI "connecting" state)
    QSet<QString> m_pairing; // addresses whose pair() the user started: the only ones the agent answers
#ifdef TESSERA_HAVE_BLUEZQT
    friend class TesseraAgent;
    BluezQt::Manager *m_manager = nullptr;
    BluezQt::Agent *m_agent = nullptr;
    std::function<void(bool)> m_answer; // answers the pending confirmation
#endif
};
