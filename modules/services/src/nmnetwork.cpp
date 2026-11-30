// SPDX-License-Identifier: GPL-3.0-or-later
#include "nmnetwork.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QRandomGenerator>
#include <QSettings>

#ifdef TESSERA_HAVE_NETWORKMANAGERQT
#include <NetworkManagerQt/AccessPoint>
#include <NetworkManagerQt/ActiveConnection>
#include <NetworkManagerQt/Connection>
#include <NetworkManagerQt/ConnectionSettings>
#include <NetworkManagerQt/Ipv4Setting>
#include <NetworkManagerQt/Manager>
#include <NetworkManagerQt/Settings>
#include <NetworkManagerQt/WirelessDevice>
#include <NetworkManagerQt/WirelessNetwork>
#include <NetworkManagerQt/WirelessSecuritySetting>
#include <NetworkManagerQt/WirelessSetting>

namespace {
using namespace NetworkManager;

const QString kHotspotId = QStringLiteral("Tessera Hotspot");

bool serviceRunning()
{
    auto *iface = QDBusConnection::systemBus().interface();
    return iface && iface->isServiceRegistered(QStringLiteral("org.freedesktop.NetworkManager"));
}

WirelessDevice::Ptr wifiDevice()
{
    const Device::List devs = networkInterfaces();
    for (const Device::Ptr &d : devs)
        if (d->type() == Device::Wifi)
            return d.staticCast<WirelessDevice>();
    return {};
}

Device::Ptr modemDevice()
{
    const Device::List devs = networkInterfaces();
    for (const Device::Ptr &d : devs)
        if (d->type() == Device::Modem)
            return d;
    return {};
}

QString ssidOf(const Connection::Ptr &c)
{
    if (!c)
        return {};
    auto ws = c->settings()->setting(Setting::Wireless).dynamicCast<WirelessSetting>();
    return ws ? QString::fromUtf8(ws->ssid()) : QString();
}

bool isAp(const Connection::Ptr &c)
{
    auto ws = c ? c->settings()->setting(Setting::Wireless).dynamicCast<WirelessSetting>() : nullptr;
    return ws && ws->mode() == WirelessSetting::Ap;
}

// Saved infrastructure-mode Wi-Fi connections for `ssid`.
Connection::List savedFor(const QString &ssid)
{
    Connection::List out;
    const Connection::List all = listConnections();
    for (const Connection::Ptr &c : all)
        if (c->settings()->connectionType() == ConnectionSettings::Wireless && !isAp(c) && ssidOf(c) == ssid)
            out.append(c);
    return out;
}

bool apSecured(const AccessPoint::Ptr &ap)
{
    return ap && ((ap->capabilities() & AccessPoint::Privacy) || ap->wpaFlags() || ap->rsnFlags());
}

QString randomString(int n, const QString &alphabet)
{
    QString s;
    for (int i = 0; i < n; ++i)
        s += alphabet.at(int(QRandomGenerator::system()->bounded(quint32(alphabet.size()))));
    return s;
}
} // namespace
#endif

NmNetworkBackend::NmNetworkBackend(QObject *parent)
    : NetworkBackend(parent)
{
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(120);
    connect(&m_debounce, &QTimer::timeout, this, &NmNetworkBackend::rebuild);
#ifdef TESSERA_HAVE_NETWORKMANAGERQT
    auto *n = notifier();
    for (auto sig : {&Notifier::deviceAdded, &Notifier::deviceRemoved})
        connect(n, sig, this, [this] { wireDevices(); scheduleRebuild(); });
    connect(n, &Notifier::wirelessEnabledChanged, this, [this] { scheduleRebuild(); });
    connect(n, &Notifier::wwanEnabledChanged, this, [this] { scheduleRebuild(); });
    connect(n, &Notifier::activeConnectionsChanged, this, [this] { scheduleRebuild(); });
    connect(n, &Notifier::serviceAppeared, this, [this] { wireDevices(); scheduleRebuild(); });
    connect(n, &Notifier::serviceDisappeared, this, [this] { scheduleRebuild(); });
    connect(settingsNotifier(), &SettingsNotifier::connectionAdded, this, [this] { scheduleRebuild(); });
    connect(settingsNotifier(), &SettingsNotifier::connectionRemoved, this, [this] { scheduleRebuild(); });
    wireDevices();
    rebuild();
#endif
}

#ifdef TESSERA_HAVE_NETWORKMANAGERQT

void NmNetworkBackend::wireDevices()
{
    if (!serviceRunning())
        return;
    if (auto dev = wifiDevice(); dev && !m_wired.contains(dev->uni())) {
        m_wired.insert(dev->uni());
        connect(dev.data(), &WirelessDevice::networkAppeared, this, [this] { wireDevices(); scheduleRebuild(); });
        connect(dev.data(), &WirelessDevice::networkDisappeared, this, [this] { scheduleRebuild(); });
        connect(dev.data(), &WirelessDevice::activeAccessPointChanged, this, [this] { scheduleRebuild(); });
        connect(dev.data(), &Device::stateChanged, this, [this] { scheduleRebuild(); });
        connect(dev.data(), &WirelessDevice::lastScanChanged, this, [this] { Q_EMIT scanFinished(); });
    }
    if (auto dev = wifiDevice()) {
        const auto nets = dev->networks();
        for (const WirelessNetwork::Ptr &net : nets) {
            const QString key = dev->uni() + QLatin1Char('|') + net->ssid();
            if (m_wired.contains(key))
                continue;
            m_wired.insert(key);
            connect(net.data(), &WirelessNetwork::signalStrengthChanged, this, [this] { scheduleRebuild(); });
            connect(net.data(), &WirelessNetwork::referenceAccessPointChanged, this, [this] { scheduleRebuild(); });
        }
    }
}

void NmNetworkBackend::rebuild()
{
    NetworkSnapshot s;
    m_available = serviceRunning();
    if (m_available) {
        s.wifiEnabled = isWirelessEnabled();
        s.wwanRadio = isWwanEnabled();

        QSet<QString> known;
        bool anyGsm = false, gsmAuto = false;
        QString hotspotSsid;
        const Connection::List conns = listConnections();
        for (const Connection::Ptr &c : conns) {
            ConnectionSettings::Ptr cs = c->settings();
            if (cs->connectionType() == ConnectionSettings::Wireless) {
                if (isAp(c)) {
                    if (cs->id() == kHotspotId)
                        hotspotSsid = ssidOf(c);
                } else {
                    known.insert(ssidOf(c));
                }
            } else if (cs->connectionType() == ConnectionSettings::Gsm) {
                anyGsm = true;
                gsmAuto = gsmAuto || cs->autoconnect();
            }
        }
        s.cellularData = anyGsm ? gsmAuto : true;
        s.hotspotSsid = hotspotSsid;
        s.hotspotPassword = QSettings().value(QStringLiteral("network/hotspotPsk")).toString();
        s.cellularAvailable = bool(modemDevice());

        const ActiveConnection::List actives = activeConnections();
        QString activeApSsid;
        for (const ActiveConnection::Ptr &ac : actives) {
            if (ac->vpn() || ac->type() == ConnectionSettings::Vpn || ac->type() == ConnectionSettings::WireGuard)
                s.vpnActive = s.vpnActive || ac->state() == ActiveConnection::Activated;
            if (ac->type() == ConnectionSettings::Gsm && ac->state() == ActiveConnection::Activated)
                s.cellularConnected = true;
            if (ac->type() == ConnectionSettings::Wireless && ac->state() == ActiveConnection::Activated) {
                if (isAp(ac->connection()))
                    s.hotspotEnabled = true;
                else
                    activeApSsid = ssidOf(ac->connection());
            }
        }

        if (auto dev = wifiDevice()) {
            s.wifiAvailable = true;
            AccessPoint::Ptr active = dev->activeAccessPoint();
            const bool wifiUp = !activeApSsid.isEmpty() && active;
            const QString activeSsid = wifiUp ? active->ssid() : QString();
            const auto nets = dev->networks();
            for (const WirelessNetwork::Ptr &net : nets) {
                AccessPointInfo a;
                a.ssid = net->ssid();
                a.strength = qBound(0, net->signalStrength(), 100) / 100.0;
                a.secured = apSecured(net->referenceAccessPoint());
                a.known = known.contains(a.ssid);
                a.connected = wifiUp && a.ssid == activeSsid;
                if (a.connected) {
                    s.wifiConnected = true;
                    s.wifiSsid = a.ssid;
                    s.wifiStrength = a.strength;
                }
                s.accessPoints.append(a);
            }
        }
    }
    m_snap = s;
    Q_EMIT changed();
}

void NmNetworkBackend::setWifiEnabled(bool on)
{
    if (m_available)
        setWirelessEnabled(on);
}

void NmNetworkBackend::setWwanRadio(bool on)
{
    if (m_available)
        setWwanEnabled(on);
}

void NmNetworkBackend::setCellularData(bool on)
{
    if (!m_available)
        return;
    const Connection::List conns = listConnections();
    for (const Connection::Ptr &c : conns) {
        ConnectionSettings::Ptr cs = c->settings();
        if (cs->connectionType() != ConnectionSettings::Gsm)
            continue;
        if (cs->autoconnect() != on) {
            cs->setAutoconnect(on);
            c->update(cs->toMap());
        }
    }
    const ActiveConnection::List actives = activeConnections();
    if (!on) {
        for (const ActiveConnection::Ptr &ac : actives)
            if (ac->type() == ConnectionSettings::Gsm)
                deactivateConnection(ac->path());
    } else if (auto modem = modemDevice()) {
        for (const Connection::Ptr &c : conns)
            if (c->settings()->connectionType() == ConnectionSettings::Gsm) {
                activateConnection(c->path(), modem->uni(), QString());
                break;
            }
    }
    scheduleRebuild();
}

void NmNetworkBackend::scan()
{
    auto dev = wifiDevice();
    if (!m_available || !dev) {
        Q_EMIT scanFinished();
        return;
    }
    auto *w = new QDBusPendingCallWatcher(dev->requestScan(), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
        w->deleteLater();
        if (w->isError()) // scanning too often is rejected by NM; that is fine
            Q_EMIT scanFinished();
    });
    QTimer::singleShot(8000, this, &NetworkBackend::scanFinished); // never leave the spinner up
}

void NmNetworkBackend::connectWifi(const QString &ssid, const QString &password)
{
    auto dev = wifiDevice();
    if (!m_available || !dev) {
        Q_EMIT connectFinished(ssid, false, QStringLiteral("Wi-Fi unavailable"));
        return;
    }
    WirelessNetwork::Ptr net = dev->findNetwork(ssid);
    if (!net) {
        Q_EMIT connectFinished(ssid, false, QStringLiteral("Network not found"));
        return;
    }
    AccessPoint::Ptr ap = net->referenceAccessPoint();
    const QString apPath = ap ? ap->uni() : QString();

    const Connection::List saved = savedFor(ssid);
    QDBusPendingCall call = [&]() -> QDBusPendingCall {
        if (!saved.isEmpty() && password.isEmpty())
            return activateConnection(saved.first()->path(), dev->uni(), apPath);
        // New connection (or a saved one whose password the user is retyping: replace it).
        for (const Connection::Ptr &c : saved)
            c->remove();
        ConnectionSettings cs(ConnectionSettings::Wireless);
        cs.setId(ssid);
        cs.setUuid(ConnectionSettings::createNewUuid());
        cs.setAutoconnect(true);
        auto ws = cs.setting(Setting::Wireless).staticCast<WirelessSetting>();
        ws->setInitialized(true);
        ws->setSsid(ssid.toUtf8());
        if (apSecured(ap)) {
            ws->setSecurity(QStringLiteral("802-11-wireless-security"));
            auto sec = cs.setting(Setting::WirelessSecurity).staticCast<WirelessSecuritySetting>();
            sec->setInitialized(true);
            const bool saeOnly = ap && (ap->rsnFlags() & AccessPoint::KeyMgmtSAE) && !(ap->rsnFlags() & AccessPoint::KeyMgmtPsk);
            sec->setKeyMgmt(saeOnly ? WirelessSecuritySetting::SAE : WirelessSecuritySetting::WpaPsk);
            sec->setPsk(password);
            sec->setPskFlags(Setting::None);
        }
        return addAndActivateConnection(cs.toMap(), dev->uni(), apPath);
    }();

    auto *w = new QDBusPendingCallWatcher(call, this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, ssid] {
        w->deleteLater();
        if (w->isError()) {
            Q_EMIT connectFinished(ssid, false, QStringLiteral("Could not connect"));
            return;
        }
        // addAndActivate returns (connection, active); activate returns (active).
        const auto args = w->reply().arguments();
        const QString activePath = qvariant_cast<QDBusObjectPath>(args.last()).path();
        const QString created = args.size() > 1 ? qvariant_cast<QDBusObjectPath>(args.first()).path() : QString();
        trackActivation(ssid, activePath, created);
    });
}

void NmNetworkBackend::trackActivation(const QString &ssid, const QString &activePath, const QString &createdConnection)
{
    auto ac = QSharedPointer<ActiveConnection>::create(activePath);
    auto done = QSharedPointer<bool>::create(false);
    auto finish = [this, ssid, ac, done, createdConnection](bool ok, const QString &err) {
        if (*done)
            return;
        *done = true;
        if (!ok && !createdConnection.isEmpty()) // do not keep a profile that never worked
            if (auto c = findConnection(createdConnection))
                c->remove();
        Q_EMIT connectFinished(ssid, ok, err);
        scheduleRebuild();
    };
    connect(ac.data(), &ActiveConnection::stateChangedReason, this,
            [finish](ActiveConnection::State st, ActiveConnection::Reason reason) {
                if (st == ActiveConnection::Activated)
                    finish(true, QString());
                else if (st == ActiveConnection::Deactivated || st == ActiveConnection::Deactivating) {
                    const bool pw = reason == ActiveConnection::NoSecrets || reason == ActiveConnection::LoginFailed;
                    finish(false, pw ? QStringLiteral("Incorrect password") : QStringLiteral("Could not connect"));
                }
            });
    if (ac->state() == ActiveConnection::Activated)
        finish(true, QString());
    QTimer::singleShot(45000, this, [finish] { finish(false, QStringLiteral("Connection timed out")); });
}

void NmNetworkBackend::disconnectWifi()
{
    if (!m_available)
        return;
    const ActiveConnection::List actives = activeConnections();
    for (const ActiveConnection::Ptr &ac : actives)
        if (ac->type() == ConnectionSettings::Wireless && !isAp(ac->connection())) {
            // Also stop autoconnect from instantly rejoining.
            if (auto dev = wifiDevice())
                dev->disconnectInterface();
            return;
        }
}

void NmNetworkBackend::forgetWifi(const QString &ssid)
{
    if (!m_available)
        return;
    const Connection::List saved = savedFor(ssid);
    for (const Connection::Ptr &c : saved)
        c->remove();
    scheduleRebuild();
}

void NmNetworkBackend::setHotspot(bool on)
{
    auto dev = wifiDevice();
    if (!m_available || !dev)
        return;
    Connection::Ptr hot;
    const Connection::List all = listConnections();
    for (const Connection::Ptr &c : all)
        if (c->settings()->id() == kHotspotId && isAp(c))
            hot = c;

    if (!on) {
        const ActiveConnection::List actives = activeConnections();
        for (const ActiveConnection::Ptr &ac : actives)
            if (ac->type() == ConnectionSettings::Wireless && isAp(ac->connection()))
                deactivateConnection(ac->path());
        scheduleRebuild();
        return;
    }
    if (!hot) {
        QSettings st;
        const QString ssid = QStringLiteral("Tessera-") + randomString(4, QStringLiteral("0123456789ABCDEF"));
        const QString psk = randomString(12, QStringLiteral("abcdefghjkmnpqrstuvwxyz23456789"));
        st.setValue(QStringLiteral("network/hotspotPsk"), psk);
        ConnectionSettings cs(ConnectionSettings::Wireless);
        cs.setId(kHotspotId);
        cs.setUuid(ConnectionSettings::createNewUuid());
        cs.setAutoconnect(false);
        auto ws = cs.setting(Setting::Wireless).staticCast<WirelessSetting>();
        ws->setInitialized(true);
        ws->setSsid(ssid.toUtf8());
        ws->setMode(WirelessSetting::Ap);
        ws->setSecurity(QStringLiteral("802-11-wireless-security"));
        auto sec = cs.setting(Setting::WirelessSecurity).staticCast<WirelessSecuritySetting>();
        sec->setInitialized(true);
        sec->setKeyMgmt(WirelessSecuritySetting::WpaPsk);
        sec->setPsk(psk);
        sec->setPskFlags(Setting::None);
        auto ip4 = cs.setting(Setting::Ipv4).staticCast<Ipv4Setting>();
        ip4->setInitialized(true);
        ip4->setMethod(Ipv4Setting::Shared);
        auto *w = new QDBusPendingCallWatcher(addAndActivateConnection(cs.toMap(), dev->uni(), QStringLiteral("/")), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            scheduleRebuild();
        });
        return;
    }
    activateConnection(hot->path(), dev->uni(), QStringLiteral("/"));
    scheduleRebuild();
}

#else // built without NetworkManagerQt

void NmNetworkBackend::rebuild() {}
void NmNetworkBackend::wireDevices() {}
void NmNetworkBackend::setWifiEnabled(bool) {}
void NmNetworkBackend::setWwanRadio(bool) {}
void NmNetworkBackend::setCellularData(bool) {}
void NmNetworkBackend::scan() { Q_EMIT scanFinished(); }
void NmNetworkBackend::connectWifi(const QString &ssid, const QString &) { Q_EMIT connectFinished(ssid, false, QStringLiteral("Wi-Fi unavailable")); }
void NmNetworkBackend::disconnectWifi() {}
void NmNetworkBackend::forgetWifi(const QString &) {}
void NmNetworkBackend::setHotspot(bool) {}
void NmNetworkBackend::trackActivation(const QString &, const QString &, const QString &) {}

#endif
