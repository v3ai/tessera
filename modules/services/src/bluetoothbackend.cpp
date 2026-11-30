// SPDX-License-Identifier: GPL-3.0-or-later
#include "bluetoothbackend.h"

#include <QTimer>

MockBluetoothBackend::MockBluetoothBackend(QObject *parent)
    : BluetoothBackend(parent)
{
    auto dev = [](const char *name, const char *addr, const char *type, bool paired, int rssi) {
        BtDeviceInfo d;
        d.name = QString::fromUtf8(name);
        d.address = QString::fromUtf8(addr);
        d.type = QString::fromUtf8(type);
        d.paired = paired;
        d.rssi = rssi;
        return d;
    };
    m_s.available = true;
    m_s.powered = true;
    m_s.devices = {dev("Earbuds", "00:11:22:33:44:55", "headphones", true, 0), dev("Car Kit", "66:77:88:99:AA:BB", "car", true, 0)};
    m_nearby = {dev("Desk Keyboard", "AA:BB:CC:00:00:01", "keyboard", false, -48), dev("Kitchen Speaker", "AA:BB:CC:00:00:02", "speaker", false, -63),
                dev("Fitness Band", "AA:BB:CC:00:00:03", "watch", false, -78)};
}

BtDeviceInfo *MockBluetoothBackend::find(const QString &address)
{
    for (BtDeviceInfo &d : m_s.devices)
        if (d.address == address)
            return &d;
    return nullptr;
}

void MockBluetoothBackend::setAvailable(bool on)
{
    m_s.available = on;
    if (!on) {
        m_s.powered = false;
        m_s.discovering = false;
    }
    Q_EMIT changed();
}

void MockBluetoothBackend::setPowered(bool on)
{
    if (!m_s.available || m_s.powered == on)
        return;
    m_s.powered = on;
    if (!on) {
        m_s.discovering = false;
        m_s.devices.removeIf([](const BtDeviceInfo &d) { return !d.paired; });
        for (BtDeviceInfo &d : m_s.devices) {
            d.connected = false;
            d.connecting = false;
        }
    }
    Q_EMIT changed();
}

void MockBluetoothBackend::addNearby(const BtDeviceInfo &d)
{
    if (!m_s.discovering || find(d.address))
        return;
    m_s.devices.append(d);
    Q_EMIT changed();
}

void MockBluetoothBackend::startDiscovery()
{
    if (!m_s.powered || m_s.discovering)
        return;
    m_s.discovering = true;
    Q_EMIT changed();
    // Devices trickle in like a real scan.
    int i = 0;
    for (const BtDeviceInfo &d : std::as_const(m_nearby))
        QTimer::singleShot(150 * ++i, this, [this, d] { addNearby(d); });
}

void MockBluetoothBackend::stopDiscovery()
{
    if (!m_s.discovering)
        return;
    m_s.discovering = false;
    m_s.devices.removeIf([](const BtDeviceInfo &d) { return !d.paired && !d.connecting; });
    Q_EMIT changed();
}

void MockBluetoothBackend::connectDevice(const QString &address)
{
    BtDeviceInfo *d = find(address);
    if (!m_s.powered || !d || !d->paired) {
        Q_EMIT connectFinished(address, false, QStringLiteral("Not available"));
        return;
    }
    d->connected = true;
    Q_EMIT changed();
    Q_EMIT connectFinished(address, true, QString());
}

void MockBluetoothBackend::disconnectDevice(const QString &address)
{
    if (BtDeviceInfo *d = find(address); d && d->connected) {
        d->connected = false;
        Q_EMIT changed();
    }
}

void MockBluetoothBackend::pair(const QString &address)
{
    BtDeviceInfo *d = find(address);
    if (!m_s.powered || !d || d->paired) {
        Q_EMIT pairFinished(address, false, QStringLiteral("Cannot pair"));
        return;
    }
    d->connecting = true;
    m_pairing = address;
    Q_EMIT changed();
    Q_EMIT pairingRequested(address, d->name, QStringLiteral("123456"));
}

void MockBluetoothBackend::confirmPairing(bool accept)
{
    const QString address = m_pairing;
    BtDeviceInfo *d = find(address);
    if (address.isEmpty() || !d)
        return;
    m_pairing.clear();
    d->connecting = false;
    d->paired = accept;
    Q_EMIT changed();
    Q_EMIT pairFinished(address, accept, accept ? QString() : QStringLiteral("Pairing rejected"));
}

void MockBluetoothBackend::cancelPairing(const QString &address)
{
    if (m_pairing != address)
        return;
    m_pairing.clear();
    if (BtDeviceInfo *d = find(address))
        d->connecting = false;
    Q_EMIT changed();
    Q_EMIT pairFinished(address, false, QStringLiteral("Pairing cancelled"));
}

void MockBluetoothBackend::forget(const QString &address)
{
    BtDeviceInfo *d = find(address);
    if (!d)
        return;
    // A device still in range reappears as an unpaired, nearby one while scanning.
    const bool nearby = m_s.discovering && std::any_of(m_nearby.cbegin(), m_nearby.cend(), [&](const BtDeviceInfo &n) { return n.address == address; });
    if (nearby) {
        d->paired = false;
        d->connected = false;
    } else {
        m_s.devices.removeIf([&](const BtDeviceInfo &x) { return x.address == address; });
    }
    Q_EMIT changed();
}
