// SPDX-License-Identifier: GPL-3.0-or-later
#include "network.h"

#include "bluetooth.h"
#include "hardwarekeys.h"
#include "nmnetwork.h"
#include "registry.h"
#include "session.h"
#include "telephony.h"

#include <QDir>
#include <QFile>
#include <QJSEngine>
#include <QSettings>
#include <QStandardPaths>

namespace {
// Mock/ephemeral sessions (dev runs, screenshots) leave no state behind; unit tests opt in
// through QStandardPaths test mode, which redirects the directory away from the real home.
bool persistent()
{
    return !Session::instance()->ephemeral() || QStandardPaths::isTestModeEnabled();
}

QString confPath()
{
    return Session::instance()->configDir() + QStringLiteral("/connectivity.conf");
}
} // namespace

Network *Network::instance()
{
    static Network *s = new Network;
    return s;
}

Network *Network::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Network::Network(QObject *parent)
    : QObject(parent)
    , m_model(new AccessPointModel(this))
{
    Registry::instance()->registerObject(QStringLiteral("Network"), this);
    if (Session::instance()->mock()) {
        setBackend(new MockNetworkBackend(this));
    } else {
        setBackend(new NmNetworkBackend(this));
        // The modem's own signal and radio technology come from Telephony.
        Telephony *t = Telephony::instance();
        auto sync = [this, t] {
            assign(m_cellularStrength, t->signalStrength(), &Network::cellularStrengthChanged);
            assign(m_cellularTechnology, t->technology(), &Network::cellularTechnologyChanged);
        };
        connect(t, &Telephony::signalStrengthChanged, this, sync);
        connect(t, &Telephony::technologyChanged, this, sync);
        sync();
    }
    reloadPersisted();
    // Bluetooth comes up asynchronously (bluetoothd); finish the airplane restore when it does.
    Bluetooth *bt = Bluetooth::instance();
    connect(bt, &Bluetooth::availableChanged, this, [this, bt] {
        if (m_airplaneMode && m_enforceBtOff && bt->available()) {
            m_enforceBtOff = false;
            bt->setEnabled(false);
        }
    });
}

// Airplane mode survives a restart: the flag and the radios' previous state live in
// connectivity.conf. On startup the flag is trusted and the radios are forced off again.
void Network::persist()
{
    if (!persistent())
        return;
    QDir().mkpath(Session::instance()->configDir());
    QSettings st(confPath(), QSettings::IniFormat);
    st.setValue(QStringLiteral("airplane/on"), m_airplaneMode);
    st.setValue(QStringLiteral("airplane/wifi"), m_saved.wifi);
    st.setValue(QStringLiteral("airplane/wwan"), m_saved.wwan);
    st.setValue(QStringLiteral("airplane/bluetooth"), m_saved.bluetooth);
    st.sync();
    QFile::setPermissions(confPath(), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

void Network::reloadPersisted()
{
    if (!persistent())
        return;
    QSettings st(confPath(), QSettings::IniFormat);
    const bool on = st.value(QStringLiteral("airplane/on"), false).toBool();
    m_saved.wifi = st.value(QStringLiteral("airplane/wifi"), false).toBool();
    m_saved.wwan = st.value(QStringLiteral("airplane/wwan"), false).toBool();
    m_saved.bluetooth = st.value(QStringLiteral("airplane/bluetooth"), false).toBool();
    if (!on) {
        if (m_airplaneMode) {
            m_airplaneMode = false;
            Q_EMIT airplaneModeChanged();
        }
        return;
    }
    Bluetooth *bt = Bluetooth::instance();
    if (m_backend) {
        m_backend->setWifiEnabled(false);
        m_backend->setWwanRadio(false);
    }
    if (bt->available())
        bt->setEnabled(false);
    else
        m_enforceBtOff = true;
    if (!m_airplaneMode) {
        m_airplaneMode = true;
        Q_EMIT airplaneModeChanged();
    }
    applySnapshot();
}

template<class T>
void Network::assign(T &field, const T &value, void (Network::*sig)())
{
    if (field == value)
        return;
    field = value;
    Q_EMIT(this->*sig)();
}

void Network::setBackend(NetworkBackend *backend)
{
    if (m_backend == backend)
        return;
    if (m_backend)
        m_backend->disconnect(this);
    const bool hadBackend = m_backend != nullptr;
    m_backend = backend;
    if (backend) {
        connect(backend, &NetworkBackend::changed, this, &Network::applySnapshot);
        connect(backend, &NetworkBackend::connectFinished, this, &Network::onConnectFinished);
        connect(backend, &NetworkBackend::scanFinished, this, [this] { assign(m_scanning, false, &Network::scanningChanged); });
    }
    if (hadBackend)
        Q_EMIT backendChanged();
    applySnapshot();
}

QString Network::backend() const
{
    return m_backend ? m_backend->name() : QStringLiteral("none");
}

bool Network::available() const
{
    return m_backend && m_backend->available();
}

void Network::applySnapshot()
{
    if (!m_backend)
        return;
    const NetworkSnapshot s = m_backend->snapshot();
    const bool avail = m_backend->available();

    assign(m_wifiAvailable, avail && s.wifiAvailable, &Network::wifiAvailableChanged);
    assign(m_cellularAvailable, avail && s.cellularAvailable, &Network::cellularAvailableChanged);
    assign(m_wifiEnabled, s.wifiEnabled, &Network::wifiEnabledChanged);
    assign(m_wifiConnected, s.wifiConnected, &Network::wifiConnectedChanged);
    assign(m_wifiSsid, s.wifiConnected ? s.wifiSsid : QString(), &Network::wifiSsidChanged);
    assign(m_wifiStrength, s.wifiConnected ? s.wifiStrength : 0.0, &Network::wifiStrengthChanged);
    m_wwanRadio = s.wwanRadio;
    assign(m_cellularEnabled, s.cellularAvailable && s.wwanRadio && s.cellularData, &Network::cellularEnabledChanged);
    assign(m_cellularConnected, s.cellularConnected, &Network::cellularConnectedChanged);
    assign(m_hotspotEnabled, s.hotspotEnabled, &Network::hotspotEnabledChanged);
    if (m_hotspotSsid != s.hotspotSsid || m_hotspotPassword != s.hotspotPassword) {
        m_hotspotSsid = s.hotspotSsid;
        m_hotspotPassword = s.hotspotPassword;
        Q_EMIT hotspotChanged();
    }
    assign(m_vpnActive, s.vpnActive, &Network::vpnActiveChanged);

    QList<AccessPointInfo> aps = s.accessPoints;
    for (AccessPointInfo &a : aps)
        a.connecting = !m_connectingSsid.isEmpty() && a.ssid == m_connectingSsid && !a.connected;
    m_model->setAccessPoints(aps);
    QVariantList list;
    for (const AccessPointInfo &a : m_model->all())
        list.append(a.toMap());
    if (list != m_apList) {
        m_apList = list;
        Q_EMIT accessPointsChanged();
    }
    if (m_availableShown != avail) {
        m_availableShown = avail;
        Q_EMIT availableChanged();
    }
}

QVariantList Network::accessPoints() const
{
    return m_apList;
}

// ------------------------------------------------------------------ switches

void Network::setAirplaneMode(bool on)
{
    if (on == m_airplaneMode)
        return;
    Bluetooth *bt = Bluetooth::instance();
    m_airplaneMode = on;
    if (on) {
        m_saved = {m_wifiEnabled, m_wwanRadio, bt->enabled()};
        if (m_backend) {
            m_backend->setWifiEnabled(false);
            m_backend->setWwanRadio(false);
        }
        bt->setEnabled(false);
    } else {
        // Restore what was on before; a radio the user switched on meanwhile stays on.
        if (m_backend) {
            if (m_saved.wifi)
                m_backend->setWifiEnabled(true);
            if (m_saved.wwan)
                m_backend->setWwanRadio(true);
        }
        if (m_saved.bluetooth)
            bt->setEnabled(true);
    }
    m_enforceBtOff = false;
    persist();
    Q_EMIT airplaneModeChanged();
    applySnapshot();
}

void Network::setWifiEnabled(bool on)
{
    if (!m_backend)
        return;
    assign(m_wifiEnabled, on, &Network::wifiEnabledChanged);
    m_backend->setWifiEnabled(on);
    if (on && m_airplaneMode) {
        m_saved.wifi = true; // keeps its meaning if airplane mode ends later
        persist();
    }
}

void Network::setWifiConnected(bool on)
{
    if (!m_backend)
        return;
    if (!on) {
        m_backend->disconnectWifi();
        return;
    }
    if (m_wifiConnected)
        return;
    // Strongest known or open network in range.
    const AccessPointInfo *best = nullptr;
    for (const AccessPointInfo &a : m_model->all())
        if ((a.known || !a.secured) && (!best || a.strength > best->strength))
            best = &a;
    if (best)
        connectToNetwork(best->ssid);
}

void Network::setCellularEnabled(bool on)
{
    if (!m_backend)
        return;
    assign(m_cellularEnabled, on && m_cellularAvailable, &Network::cellularEnabledChanged);
    if (on)
        m_backend->setWwanRadio(true); // turning data on from airplane mode brings the radio back
    m_backend->setCellularData(on);
}

void Network::setHotspotEnabled(bool on)
{
    if (!m_backend)
        return;
    assign(m_hotspotEnabled, on, &Network::hotspotEnabledChanged);
    m_backend->setHotspot(on);
}

// ---------------------------------------------------------------- operations

bool Network::connectToNetwork(const QString &ssid, const QString &password, const QJSValue &callback)
{
    if (!m_backend || !m_backend->available() || !m_wifiEnabled || ssid.isEmpty())
        return false;
    if (callback.isCallable()) {
        m_callbacks.append(callback);
        m_callbackSsids.append(ssid);
    }
    if (m_connectingSsid != ssid) {
        m_connectingSsid = ssid;
        Q_EMIT connectingSsidChanged();
    }
    if (!m_lastError.isEmpty()) {
        m_lastError.clear();
        Q_EMIT lastErrorChanged();
    }
    m_backend->connectWifi(ssid, password);
    applySnapshot();
    return true;
}

void Network::onConnectFinished(const QString &ssid, bool ok, const QString &error)
{
    if (m_connectingSsid == ssid) {
        m_connectingSsid.clear();
        Q_EMIT connectingSsidChanged();
    }
    if (!ok) {
        m_lastError = error;
        Q_EMIT lastErrorChanged();
    }
    applySnapshot();
    for (int i = 0; i < m_callbackSsids.size(); ++i) {
        if (m_callbackSsids.at(i) != ssid)
            continue;
        QJSValue cb = m_callbacks.takeAt(i);
        m_callbackSsids.removeAt(i);
        cb.call({QJSValue(ok), QJSValue(error)});
        break;
    }
    Q_EMIT connectFinished(ssid, ok, error);
}

void Network::disconnectWifi()
{
    if (m_backend)
        m_backend->disconnectWifi();
}

void Network::forget(const QString &ssid)
{
    if (m_backend)
        m_backend->forgetWifi(ssid);
}

void Network::scan()
{
    if (!m_backend || !m_wifiEnabled)
        return;
    if (!m_scanning) {
        m_scanning = true;
        Q_EMIT scanningChanged();
    }
    m_backend->scan();
}
