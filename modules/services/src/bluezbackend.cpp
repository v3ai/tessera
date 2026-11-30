// SPDX-License-Identifier: GPL-3.0-or-later
#include "bluezbackend.h"

#ifdef TESSERA_HAVE_BLUEZQT
#include <BluezQt/Adapter>
#include <BluezQt/Agent>
#include <BluezQt/Device>
#include <BluezQt/InitManagerJob>
#include <BluezQt/Manager>
#include <BluezQt/PendingCall>
#include <QDBusObjectPath>

using namespace BluezQt;

// Pairing agent: the user confirms the passkey in the shell UI.
class TesseraAgent : public Agent
{
public:
    explicit TesseraAgent(BluezBackend *b)
        : Agent(b)
        , m_b(b)
    {
    }
    QDBusObjectPath objectPath() const override { return QDBusObjectPath(QStringLiteral("/org/tessera/bluez/agent")); }
    Capability capability() const override { return DisplayYesNo; }

    void requestConfirmation(DevicePtr device, const QString &passkey, const Request<> &request) override
    {
        if (!m_b->m_pairing.contains(device->address())) { // someone else started pairing: not without the user
            request.reject();
            return;
        }
        m_b->m_answer = [request](bool ok) { ok ? request.accept() : request.reject(); };
        Q_EMIT m_b->pairingRequested(device->address(), label(device), passkey);
    }
    void requestAuthorization(DevicePtr device, const Request<> &request) override
    {
        // "Just works" pairing the user started needs no code; anything else is rejected.
        m_b->m_pairing.contains(device->address()) ? request.accept() : request.reject();
    }
    void authorizeService(DevicePtr device, const QString &, const Request<> &request) override
    {
        device->isPaired() ? request.accept() : request.reject();
    }
    void requestPinCode(DevicePtr device, const Request<QString> &request) override
    {
        // Legacy devices (older headsets, car kits) conventionally use 0000. Only for a pairing
        // the user started in the shell; remote-initiated requests are rejected.
        m_b->m_pairing.contains(device->address()) ? request.accept(QStringLiteral("0000")) : request.reject();
    }
    void cancel() override { m_b->m_answer = nullptr; }

private:
    static QString label(const DevicePtr &d) { return d->name().isEmpty() ? d->address() : d->name(); }
    BluezBackend *m_b;
};

namespace {
QString typeName(Device::Type t, const QString &icon)
{
    switch (t) {
    case Device::Headset:
    case Device::Headphones: return QStringLiteral("headphones");
    case Device::AudioVideo:
        return icon.contains(QLatin1String("car")) ? QStringLiteral("car") : QStringLiteral("speaker");
    case Device::Phone: case Device::Modem: case Device::Tablet: return QStringLiteral("phone");
    case Device::Computer: return QStringLiteral("computer");
    case Device::Keyboard: return QStringLiteral("keyboard");
    case Device::Mouse: return QStringLiteral("mouse");
    case Device::Joypad: return QStringLiteral("gamepad");
    case Device::Wearable: case Device::Health: return QStringLiteral("watch");
    default: return QStringLiteral("other");
    }
}

AdapterPtr adapterOf(Manager *m)
{
    if (!m)
        return {};
    if (auto a = m->usableAdapter())
        return a;
    const auto all = m->adapters();
    return all.isEmpty() ? AdapterPtr() : all.first();
}
} // namespace
#endif

BluezBackend::BluezBackend(QObject *parent)
    : BluetoothBackend(parent)
{
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(60);
    connect(&m_debounce, &QTimer::timeout, this, &BluezBackend::rebuild);
#ifdef TESSERA_HAVE_BLUEZQT
    m_manager = new Manager(this);
    m_agent = new TesseraAgent(this);
    auto schedule = [this] { m_debounce.start(); };
    connect(m_manager, &Manager::operationalChanged, this, [this, schedule](bool op) {
        if (op) {
            m_manager->registerAgent(m_agent);
            m_manager->requestDefaultAgent(m_agent);
        }
        schedule();
    });
    connect(m_manager, &Manager::usableAdapterChanged, this, schedule);
    connect(m_manager, &Manager::adapterAdded, this, schedule);
    connect(m_manager, &Manager::adapterRemoved, this, schedule);
    connect(m_manager, &Manager::adapterChanged, this, schedule);
    connect(m_manager, &Manager::deviceAdded, this, schedule);
    connect(m_manager, &Manager::deviceRemoved, this, schedule);
    connect(m_manager, &Manager::deviceChanged, this, schedule);
    connect(m_manager, &Manager::bluetoothBlockedChanged, this, schedule);
    InitManagerJob *job = m_manager->init();
    connect(job, &InitManagerJob::result, this, [this, schedule](Job *) {
        if (m_manager->isOperational()) {
            m_manager->registerAgent(m_agent);
            m_manager->requestDefaultAgent(m_agent);
        }
        schedule();
    });
    job->start();
#endif
}

BluezBackend::~BluezBackend() = default;

#ifdef TESSERA_HAVE_BLUEZQT

void BluezBackend::rebuild()
{
    BluetoothSnapshot s;
    AdapterPtr ad = adapterOf(m_manager);
    s.available = m_manager->isOperational() && ad;
    if (s.available) {
        s.powered = ad->isPowered() && !m_manager->isBluetoothBlocked();
        s.discovering = ad->isDiscovering();
        const auto devices = m_manager->devices();
        for (const DevicePtr &d : devices) {
            if (!d->isPaired() && !(s.discovering && !d->name().isEmpty() && d->rssi() != 0))
                continue; // stale cache entries of unpaired devices stay hidden
            BtDeviceInfo i;
            i.address = d->address();
            i.name = d->name().isEmpty() ? d->address() : d->name();
            i.type = typeName(d->type(), d->icon());
            i.paired = d->isPaired();
            i.connected = d->isConnected();
            i.connecting = m_busy.contains(i.address);
            i.rssi = d->isPaired() ? 0 : int(d->rssi());
            s.devices.append(i);
        }
    }
    m_snap = s;
    Q_EMIT changed();
}

void BluezBackend::setPowered(bool on)
{
    AdapterPtr ad = adapterOf(m_manager);
    if (!ad)
        return;
    if (on && m_manager->isBluetoothBlocked())
        m_manager->setBluetoothBlocked(false);
    auto *c = ad->setPowered(on);
    connect(c, &PendingCall::finished, this, [this] { m_debounce.start(); });
}

void BluezBackend::startDiscovery()
{
    if (AdapterPtr ad = adapterOf(m_manager); ad && ad->isPowered())
        ad->startDiscovery();
}

void BluezBackend::stopDiscovery()
{
    if (AdapterPtr ad = adapterOf(m_manager); ad && ad->isDiscovering())
        ad->stopDiscovery();
}

void BluezBackend::connectDevice(const QString &address)
{
    DevicePtr d = m_manager ? m_manager->deviceForAddress(address) : DevicePtr();
    if (!d) {
        Q_EMIT connectFinished(address, false, QStringLiteral("Device not found"));
        return;
    }
    m_busy.insert(address);
    m_debounce.start();
    auto *c = d->connectToDevice();
    connect(c, &PendingCall::finished, this, [this, address](PendingCall *call) {
        m_busy.remove(address);
        const bool ok = call->error() == 0;
        Q_EMIT connectFinished(address, ok, ok ? QString() : QStringLiteral("Could not connect"));
        m_debounce.start();
    });
}

void BluezBackend::disconnectDevice(const QString &address)
{
    if (DevicePtr d = m_manager ? m_manager->deviceForAddress(address) : DevicePtr())
        d->disconnectFromDevice();
}

void BluezBackend::pair(const QString &address)
{
    DevicePtr d = m_manager ? m_manager->deviceForAddress(address) : DevicePtr();
    if (!d) {
        Q_EMIT pairFinished(address, false, QStringLiteral("Device not found"));
        return;
    }
    m_pairing.insert(address);
    m_busy.insert(address);
    m_debounce.start();
    auto *c = d->pair();
    connect(c, &PendingCall::finished, this, [this, address, d](PendingCall *call) {
        m_pairing.remove(address);
        m_busy.remove(address);
        m_answer = nullptr;
        const bool ok = call->error() == 0;
        if (ok)
            d->setTrusted(true); // reconnect automatically next time
        Q_EMIT pairFinished(address, ok, ok ? QString() : QStringLiteral("Pairing failed"));
        m_debounce.start();
    });
}

void BluezBackend::cancelPairing(const QString &address)
{
    if (m_answer) {
        auto answer = std::move(m_answer);
        m_answer = nullptr;
        answer(false);
    }
    if (DevicePtr d = m_manager ? m_manager->deviceForAddress(address) : DevicePtr())
        d->cancelPairing();
}

void BluezBackend::confirmPairing(bool accept)
{
    if (!m_answer)
        return;
    auto answer = std::move(m_answer);
    m_answer = nullptr;
    answer(accept);
}

void BluezBackend::forget(const QString &address)
{
    DevicePtr d = m_manager ? m_manager->deviceForAddress(address) : DevicePtr();
    if (!d)
        return;
    if (AdapterPtr ad = d->adapter())
        ad->removeDevice(d);
}

#else // built without BluezQt

void BluezBackend::rebuild() {}
void BluezBackend::setPowered(bool) {}
void BluezBackend::startDiscovery() {}
void BluezBackend::stopDiscovery() {}
void BluezBackend::connectDevice(const QString &address) { Q_EMIT connectFinished(address, false, QStringLiteral("Bluetooth unavailable")); }
void BluezBackend::disconnectDevice(const QString &) {}
void BluezBackend::pair(const QString &address) { Q_EMIT pairFinished(address, false, QStringLiteral("Bluetooth unavailable")); }
void BluezBackend::cancelPairing(const QString &) {}
void BluezBackend::confirmPairing(bool) {}
void BluezBackend::forget(const QString &) {}

#endif
