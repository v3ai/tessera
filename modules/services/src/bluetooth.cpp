// SPDX-License-Identifier: GPL-3.0-or-later
#include "bluetooth.h"

#include "bluezbackend.h"
#include "hardwarekeys.h"
#include "registry.h"
#include "session.h"

#include <QJSEngine>

Bluetooth *Bluetooth::instance()
{
    static Bluetooth *s = new Bluetooth;
    return s;
}

Bluetooth *Bluetooth::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Bluetooth::Bluetooth(QObject *parent)
    : QObject(parent)
    , m_model(new DeviceModel(this))
{
    m_discoveryTimeout.setSingleShot(true);
    m_discoveryTimeout.setInterval(120000);
    connect(&m_discoveryTimeout, &QTimer::timeout, this, &Bluetooth::stopDiscovery);
    Registry::instance()->registerObject(QStringLiteral("Bluetooth"), this);
    if (Session::instance()->mock())
        setBackend(new MockBluetoothBackend(this));
    else
        setBackend(new BluezBackend(this));
}

void Bluetooth::setBackend(BluetoothBackend *backend)
{
    if (m_backend == backend)
        return;
    const bool had = m_backend != nullptr;
    if (m_backend)
        m_backend->disconnect(this);
    m_backend = backend;
    if (backend) {
        connect(backend, &BluetoothBackend::changed, this, &Bluetooth::applySnapshot);
        connect(backend, &BluetoothBackend::pairingRequested, this, [this](const QString &a, const QString &n, const QString &k) {
            m_pairAddress = a;
            m_pairName = n;
            m_pairPasskey = k;
            Q_EMIT pairingChanged();
            Q_EMIT pairingRequested(a, n, k);
        });
        connect(backend, &BluetoothBackend::pairFinished, this, [this](const QString &a, bool ok, const QString &err) {
            if (!m_pairAddress.isEmpty()) {
                m_pairAddress.clear();
                m_pairName.clear();
                m_pairPasskey.clear();
                Q_EMIT pairingChanged();
            }
            setError(ok ? QString() : err);
            const QJSValue cb = std::exchange(m_pairCallback, QJSValue());
            m_pairingTarget.clear();
            if (ok && m_backend)
                m_backend->connectDevice(a);
            if (cb.isCallable())
                QJSValue(cb).call({QJSValue(ok), QJSValue(err)});
            Q_EMIT pairFinished(a, ok, err);
        });
        connect(backend, &BluetoothBackend::connectFinished, this, [this](const QString &, bool ok, const QString &err) { setError(ok ? QString() : err); });
    }
    if (had)
        Q_EMIT backendChanged();
    applySnapshot();
}

QString Bluetooth::backend() const
{
    return m_backend ? m_backend->name() : QStringLiteral("none");
}

void Bluetooth::setError(const QString &e)
{
    if (m_lastError == e)
        return;
    m_lastError = e;
    Q_EMIT lastErrorChanged();
}

void Bluetooth::applySnapshot()
{
    if (!m_backend)
        return;
    const BluetoothSnapshot s = m_backend->snapshot();
    auto set = [this](bool &field, bool v, void (Bluetooth::*sig)()) {
        if (field != v) {
            field = v;
            Q_EMIT(this->*sig)();
        }
    };
    set(m_available, s.available, &Bluetooth::availableChanged);
    set(m_enabled, s.available && s.powered, &Bluetooth::enabledChanged);
    set(m_discovering, s.discovering, &Bluetooth::discoveringChanged);
    bool any = false;
    for (const BtDeviceInfo &d : s.devices)
        any = any || d.connected;
    set(m_connected, any, &Bluetooth::connectedChanged);

    m_model->setDevices(s.devices);
    QVariantList list;
    for (const BtDeviceInfo &d : m_model->all())
        list.append(d.toMap());
    if (list != m_deviceList) {
        m_deviceList = list;
        Q_EMIT devicesChanged();
    }
    // A scan the UI asked for resumes after the adapter was switched off and on.
    // One retry per scan request: a failing startDiscovery (adapter busy) must not loop.
    if (s.discovering)
        m_resumeBudget = 1;
    else if (m_wantDiscovery && s.powered && m_resumeBudget > 0) {
        --m_resumeBudget;
        m_backend->startDiscovery();
    }
}

void Bluetooth::setEnabled(bool on)
{
    if (!m_backend || !m_available)
        return;
    if (m_enabled != on) {
        m_enabled = on;
        Q_EMIT enabledChanged();
    }
    m_backend->setPowered(on);
}

void Bluetooth::connectDevice(const QString &address)
{
    if (m_backend)
        m_backend->connectDevice(address);
}

void Bluetooth::disconnectDevice(const QString &address)
{
    if (m_backend)
        m_backend->disconnectDevice(address);
}

void Bluetooth::startDiscovery()
{
    m_wantDiscovery = true;
    m_resumeBudget = 1;
    m_discoveryTimeout.start(); // a scan left on drains the battery
    if (m_backend && m_enabled)
        m_backend->startDiscovery();
}

void Bluetooth::stopDiscovery()
{
    m_wantDiscovery = false;
    m_discoveryTimeout.stop();
    if (m_backend)
        m_backend->stopDiscovery();
}

void Bluetooth::pair(const QString &address, const QJSValue &callback)
{
    if (!m_backend || !m_enabled) {
        if (callback.isCallable())
            QJSValue(callback).call({QJSValue(false), QJSValue(QStringLiteral("Bluetooth is off"))});
        return;
    }
    if (!m_pairingTarget.isEmpty()) { // one pairing at a time; never drop the first caller's callback
        if (callback.isCallable())
            QJSValue(callback).call({QJSValue(false), QJSValue(QStringLiteral("Another pairing is in progress"))});
        return;
    }
    m_pairCallback = callback;
    m_pairingTarget = address;
    setError(QString());
    m_backend->pair(address);
}

void Bluetooth::confirmPairing(bool accept)
{
    if (m_backend)
        m_backend->confirmPairing(accept);
}

void Bluetooth::cancelPairing()
{
    if (m_backend && !m_pairingTarget.isEmpty())
        m_backend->cancelPairing(m_pairingTarget);
}

void Bluetooth::forget(const QString &address)
{
    if (m_backend)
        m_backend->forget(address);
}
