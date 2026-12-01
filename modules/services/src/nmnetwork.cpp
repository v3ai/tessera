// SPDX-License-Identifier: GPL-3.0-or-later
#include "nmnetwork.h"

#include "session.h"

#include <QDBusConnection>
#include <QDir>
#include <QFile>
#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QRandomGenerator>
#include <QSettings>

#ifdef TESSERA_HAVE_NETWORKMANAGERQT
#include <NetworkManagerQt/AccessPoint>
#include <NetworkManagerQt/ActiveConnection>
#include <NetworkManagerQt/Connection>
#include <NetworkManagerQt/GsmSetting>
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

// The hotspot PSK also lives in the NM profile; this is a 0600 cache so the UI can show it
// without a secrets round trip (and so the profile can be told apart from a lost cache).
QSettings pskStore()
{
    QDir().mkpath(Session::instance()->configDir());
    return QSettings(Session::instance()->configDir() + QStringLiteral("/hotspot.conf"), QSettings::IniFormat);
}

void storePsk(const QString &psk)
{
    {
        QSettings st = pskStore();
        st.setValue(QStringLiteral("hotspot/psk"), psk);
        st.sync();
    }
    QFile::setPermissions(Session::instance()->configDir() + QStringLiteral("/hotspot.conf"), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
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

bool NmNetworkBackend::claimWired(QObject *o)
{
    if (!o || m_wired.contains(o))
        return false;
    m_wired.insert(o);
    connect(o, &QObject::destroyed, this, [this](QObject *gone) { m_wired.remove(gone); });
    return true;
}

#ifdef TESSERA_HAVE_NETWORKMANAGERQT

void NmNetworkBackend::wireDevices()
{
    if (!serviceRunning())
        return;
    if (auto dev = wifiDevice(); dev && claimWired(dev.data())) {
        connect(dev.data(), &WirelessDevice::networkAppeared, this, [this] { wireDevices(); scheduleRebuild(); });
        connect(dev.data(), &WirelessDevice::networkDisappeared, this, [this] { scheduleRebuild(); });
        connect(dev.data(), &WirelessDevice::activeAccessPointChanged, this, [this] { scheduleRebuild(); });
        connect(dev.data(), &Device::stateChanged, this, [this] { scheduleRebuild(); });
        connect(dev.data(), &WirelessDevice::lastScanChanged, this, [this] { Q_EMIT scanFinished(); });
    }
    if (auto dev = wifiDevice()) {
        const auto nets = dev->networks();
        for (const WirelessNetwork::Ptr &net : nets) {
            if (!claimWired(net.data()))
                continue;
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
        Connection::Ptr hotspotConn;
        const Connection::List conns = listConnections();
        for (const Connection::Ptr &c : conns) {
            ConnectionSettings::Ptr cs = c->settings();
            if (cs->connectionType() == ConnectionSettings::Wireless) {
                if (isAp(c)) {
                    if (cs->id() == kHotspotId) {
                        hotspotSsid = ssidOf(c);
                        hotspotConn = c;
                    }
                } else {
                    known.insert(ssidOf(c));
                }
            } else if (cs->connectionType() == ConnectionSettings::Gsm) {
                anyGsm = true;
                gsmAuto = gsmAuto || cs->autoconnect();
            }
        }
        s.cellularData = cellularDataState(anyGsm, gsmAuto);
        s.hotspotSsid = hotspotSsid;
        s.hotspotPassword = pskStore().value(QStringLiteral("hotspot/psk")).toString();
        if (hotspotConn && s.hotspotPassword.isEmpty())
            recoverHotspotPsk(hotspotConn);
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

QMap<QString, QVariantMap> NmNetworkBackend::newGsmConnection()
{
    ConnectionSettings cs(ConnectionSettings::Gsm);
    cs.setId(QStringLiteral("Mobile data"));
    cs.setUuid(ConnectionSettings::createNewUuid());
    cs.setAutoconnect(true);
    auto gsm = cs.setting(Setting::Gsm).staticCast<GsmSetting>();
    gsm->setInitialized(true);
    gsm->setNumber(QStringLiteral("*99#"));
    gsm->setApn(QString()); // empty: ModemManager picks the APN from mobile-broadband-provider-info
    return cs.toMap();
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
        bool found = false;
        for (const Connection::Ptr &c : conns)
            if (c->settings()->connectionType() == ConnectionSettings::Gsm) {
                activateConnection(c->path(), modem->uni(), QString());
                found = true;
                break;
            }
        if (!found) // fresh install: nothing created a GSM profile yet
            addAndActivateConnection(newGsmConnection(), modem->uni(), QString());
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

ActivationOutcome NmNetworkBackend::classifyActivation(int state, int reason)
{
    using AC = ActiveConnection;
    if (state == AC::Activated)
        return {true, true, QString()};
    if (state == AC::Deactivated || state == AC::Deactivating) {
        const bool pw = reason == AC::NoSecrets || reason == AC::LoginFailed;
        return {true, false, pw ? QStringLiteral("Incorrect password") : QStringLiteral("Could not connect")};
    }
    return {};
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
    connect(ac.data(), &ActiveConnection::stateChangedReason, this, [finish](ActiveConnection::State st, ActiveConnection::Reason reason) {
        const ActivationOutcome o = classifyActivation(st, reason);
        if (o.finished)
            finish(o.ok, o.error);
    });
    // The state may already have moved on before we subscribed (a fast failure such as a
    // wrong password on a cached secret): look at it now instead of waiting for the timeout.
    // The reason is unknown here, so a failure at this point reads as a generic one.
    const ActivationOutcome now = classifyActivation(ac->state(), ActiveConnection::UknownReason);
    if (now.finished)
        finish(now.ok, now.error);
    QTimer::singleShot(45000, this, [finish] { finish(false, QStringLiteral("Connection timed out")); });
}

// The hotspot profile exists but its PSK is not cached (cache lost, or profile from an
// earlier install): ask NM for the secret, and if that fails give the profile a new one.
void NmNetworkBackend::recoverHotspotPsk(const Connection::Ptr &c)
{
    if (m_pskRecovering)
        return;
    m_pskRecovering = true;
    const QString sec = QStringLiteral("802-11-wireless-security");
    auto *w = new QDBusPendingCallWatcher(c->secrets(sec), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, c, sec] {
        w->deleteLater();
        QString psk;
        if (!w->isError()) {
            const NMVariantMapMap m = QDBusPendingReply<NMVariantMapMap>(*w).value();
            psk = m.value(sec).value(QStringLiteral("psk")).toString();
        }
        if (psk.isEmpty()) {
            psk = randomString(12, QStringLiteral("abcdefghjkmnpqrstuvwxyz23456789"));
            ConnectionSettings::Ptr cs = c->settings();
            auto ws = cs->setting(Setting::WirelessSecurity).staticCast<WirelessSecuritySetting>();
            ws->setInitialized(true);
            ws->setKeyMgmt(WirelessSecuritySetting::WpaPsk);
            ws->setPsk(psk);
            ws->setPskFlags(Setting::None);
            c->update(cs->toMap());
        }
        storePsk(psk);
        scheduleRebuild(); // m_pskRecovering stays set: one attempt per run, no retry loop
    });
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
        const QString ssid = QStringLiteral("Tessera-") + randomString(4, QStringLiteral("0123456789ABCDEF"));
        const QString psk = randomString(12, QStringLiteral("abcdefghjkmnpqrstuvwxyz23456789"));
        storePsk(psk);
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
ActivationOutcome NmNetworkBackend::classifyActivation(int, int) { return {}; }

#endif
