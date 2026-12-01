// SPDX-License-Identifier: GPL-3.0-or-later
#include "wifiservice.h"

#include "common.h"

#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSet>
#include <QTimer>
#include <algorithm>

#ifdef SETTINGS_HAVE_NETWORKMANAGERQT
#include <NetworkManagerQt/AccessPoint>
#include <NetworkManagerQt/ActiveConnection>
#include <NetworkManagerQt/Connection>
#include <NetworkManagerQt/ConnectionSettings>
#include <NetworkManagerQt/IpConfig>
#include <NetworkManagerQt/Manager>
#include <NetworkManagerQt/Settings>
#include <NetworkManagerQt/WirelessDevice>
#include <NetworkManagerQt/WirelessSecuritySetting>
#include <NetworkManagerQt/WirelessSetting>
#include <QDBusPendingCallWatcher>
#include <QSharedPointer>
#endif

using namespace settingsapp;

Q_LOGGING_CATEGORY(lcWifi, "tessera.settings.wifi")

namespace {

// ---------------------------------------------------------------- mock

class MockWifi : public WifiBackend
{
public:
    MockWifi()
    {
        m_nets = {
            {QStringLiteral("Fernweh 5G"), 92, true, true, true, true},
            {QStringLiteral("Cafe Lumen"), 71, false, false, false, true},
            {QStringLiteral("Hexagon-2G"), 58, true, true, false, true},
            // Saved, but the router's password changed since: the stored secret is stale.
            {QStringLiteral("Atelier-5G"), 63, true, true, false, true},
            {QStringLiteral("Guest Access"), 44, true, false, false, true},
            {QStringLiteral("Mesh-7F2A"), 27, true, false, false, true},
            {QStringLiteral("Office Mesh"), 0, true, true, false, false},
        };
    }
    bool available() const override { return true; }
    bool enabled() const override { return m_on; }
    void setEnabled(bool on) override
    {
        m_on = on;
        if (!on)
            for (auto &n : m_nets)
                n.connected = false;
        Q_EMIT changed();
    }
    bool scanning() const override { return m_scanning; }
    void scan() override
    {
        if (!m_on || m_scanning)
            return;
        m_scanning = true;
        Q_EMIT changed();
        QTimer::singleShot(900, this, [this] {
            m_scanning = false;
            Q_EMIT changed();
        });
    }
    QList<WifiNetwork> networks() const override
    {
        if (!m_on)
            return {};
        return m_nets;
    }
    void join(const QString &ssid, const QString &password) override
    {
        QTimer::singleShot(450, this, [this, ssid, password] {
            for (auto &n : m_nets) {
                if (n.ssid != ssid)
                    continue;
                const bool stale = n.ssid == QLatin1String("Atelier-5G") && !m_secretFixed;
                const bool ok = !n.secured
                    || (n.known && !stale && !password.startsWith(QLatin1String("wrong")))
                    || (!password.isEmpty() && !password.startsWith(QLatin1String("wrong")));
                if (!ok) {
                    Q_EMIT joinFinished(ssid, false, QStringLiteral("Incorrect password"));
                    return;
                }
                if (n.ssid == QLatin1String("Atelier-5G"))
                    m_secretFixed = true;
                for (auto &o : m_nets)
                    o.connected = false;
                n.connected = true;
                n.known = true;
                Q_EMIT changed();
                Q_EMIT joinFinished(ssid, true, QString());
                return;
            }
            Q_EMIT joinFinished(ssid, false, QStringLiteral("Network not found"));
        });
    }
    void disconnectFromNetwork() override
    {
        for (auto &n : m_nets)
            n.connected = false;
        Q_EMIT changed();
    }
    void forget(const QString &ssid) override
    {
        for (auto &n : m_nets)
            if (n.ssid == ssid) {
                n.known = false;
                n.connected = false;
            }
        m_nets.erase(std::remove_if(m_nets.begin(), m_nets.end(), [](const WifiNetwork &n) { return !n.inRange && !n.known; }),
                     m_nets.end());
        m_noAutoJoin.remove(ssid);
        Q_EMIT changed();
    }
    QVariantMap details(const QString &ssid) const override
    {
        QVariantMap d{{QStringLiteral("configureIp"), QStringLiteral("Automatic")},
                      {QStringLiteral("configureDns"), QStringLiteral("Automatic")},
                      {QStringLiteral("autoJoin"), !m_noAutoJoin.contains(ssid)}};
        for (const auto &n : m_nets)
            if (n.ssid == ssid && n.connected) {
                d.insert(QStringLiteral("ipv4Address"), QStringLiteral("192.168.178.42"));
                d.insert(QStringLiteral("subnetMask"), QStringLiteral("255.255.255.0"));
                d.insert(QStringLiteral("router"), QStringLiteral("192.168.178.1"));
                d.insert(QStringLiteral("dns"), QStringLiteral("192.168.178.1"));
            }
        return d;
    }
    void setAutoJoin(const QString &ssid, bool on) override
    {
        if (on)
            m_noAutoJoin.remove(ssid);
        else
            m_noAutoJoin.insert(ssid);
        Q_EMIT changed();
    }
    void joinHidden(const QString &ssid, const QString &password) override
    {
        // The mock knows one hidden network, "Studio Hidden" (password "hidden-pass").
        QTimer::singleShot(450, this, [this, ssid, password] {
            if (ssid != QLatin1String("Studio Hidden") || password != QLatin1String("hidden-pass")) {
                Q_EMIT joinFinished(ssid, false, QStringLiteral("Network not found"));
                return;
            }
            for (auto &o : m_nets)
                o.connected = false;
            m_nets.append({ssid, 66, true, true, true, true});
            Q_EMIT changed();
            Q_EMIT joinFinished(ssid, true, QString());
        });
    }

private:
    QSet<QString> m_noAutoJoin;
    bool m_on = true;
    bool m_secretFixed = false;
    bool m_scanning = false;
    QList<WifiNetwork> m_nets;
};

#ifdef SETTINGS_HAVE_NETWORKMANAGERQT

using namespace NetworkManager;

// ---------------------------------------------------------------- NetworkManager

class NmWifi : public WifiBackend
{
public:
    NmWifi()
    {
        auto *n = notifier();
        connect(n, &Notifier::wirelessEnabledChanged, this, [this] { schedule(); });
        connect(n, &Notifier::activeConnectionsChanged, this, [this] { schedule(); });
        connect(n, &Notifier::deviceAdded, this, [this] { hook(); schedule(); });
        connect(n, &Notifier::deviceRemoved, this, [this] { hook(); schedule(); });
        // NetworkManager can restart (or start after Settings): pick the device up again then.
        connect(n, &Notifier::serviceAppeared, this, [this] { hook(); schedule(); });
        connect(n, &Notifier::serviceDisappeared, this, [this] { hook(); schedule(); });
        connect(settingsNotifier(), &SettingsNotifier::connectionAdded, this, [this] { schedule(); });
        connect(settingsNotifier(), &SettingsNotifier::connectionRemoved, this, [this] { schedule(); });
        m_timer.setSingleShot(true);
        m_timer.setInterval(120);
        connect(&m_timer, &QTimer::timeout, this, [this] { rebuild(); });
        m_scanTimer.setSingleShot(true);
        connect(&m_scanTimer, &QTimer::timeout, this, [this] { endScan(); });
        hook();
        rebuild();
    }
    bool available() const override { return m_dev != nullptr; }
    bool enabled() const override { return isWirelessEnabled(); }
    void setEnabled(bool on) override { setWirelessEnabled(on); }
    bool scanning() const override { return m_scanning; }
    void scan() override
    {
        if (!m_dev || !isWirelessEnabled() || m_scanning)
            return;
        m_scanning = true;
        Q_EMIT changed();
        // The scan ends when NetworkManager bumps LastScan (lastScanChanged); the timer is the fallback for
        // a refused request (NM rate-limits scans) or an old daemon without LastScan.
        m_scanTimer.start(8000);
        auto *w = new QDBusPendingCallWatcher(m_dev->requestScan(), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            if (w->isError()) {
                qCInfo(lcWifi) << "scan request refused:" << w->error().name() << w->error().message();
                m_scanTimer.start(1500);
            }
        });
    }
    QList<WifiNetwork> networks() const override { return m_list; }

    void join(const QString &ssid, const QString &password) override
    {
        if (!m_dev) {
            Q_EMIT joinFinished(ssid, false, QStringLiteral("Wi-Fi unavailable"));
            return;
        }
        WirelessNetwork::Ptr net = m_dev->findNetwork(ssid);
        AccessPoint::Ptr ap = net ? net->referenceAccessPoint() : AccessPoint::Ptr();
        if (!ap) {
            Q_EMIT joinFinished(ssid, false, QStringLiteral("Network not found"));
            return;
        }
        const Sec sec = securityOf(ap);
        if (sec == Sec::Enterprise) {
            Q_EMIT joinFinished(ssid, false, QStringLiteral("This network needs a username and certificate, which Settings cannot set up yet."));
            return;
        }
        const Connection::List saved = savedFor(ssid);
        const quint64 id = begin(ssid);
        QDBusPendingCall call = [&]() -> QDBusPendingCall {
            if (!saved.isEmpty() && (password.isEmpty() || !securedSec(sec)))
                return activateConnection(saved.first()->path(), m_dev->uni(), ap->uni());
            // A new password for a saved network: replace the profile (its secret is what failed).
            for (const Connection::Ptr &c : saved)
                c->remove();
            ConnectionSettings cs(ConnectionSettings::Wireless);
            fillProfile(cs, ssid, sec, password, false);
            return addAndActivateConnection(cs.toMap(), m_dev->uni(), ap->uni());
        }();
        watch(call, id);
    }
    void disconnectFromNetwork() override
    {
        if (m_dev)
            m_dev->disconnectInterface();
    }
    void forget(const QString &ssid) override
    {
        for (const Connection::Ptr &c : savedFor(ssid))
            c->remove();
        schedule();
    }
    QVariantMap details(const QString &ssid) const override
    {
        QVariantMap d{{QStringLiteral("configureIp"), QStringLiteral("Automatic")},
                      {QStringLiteral("configureDns"), QStringLiteral("Automatic")}};
        const Connection::List saved = savedFor(ssid);
        d.insert(QStringLiteral("autoJoin"), saved.isEmpty() || saved.first()->settings()->autoconnect());
        if (!saved.isEmpty()) {
            const QVariantMap ip4 = saved.first()->settings()->toMap().value(QStringLiteral("ipv4"));
            if (ip4.value(QStringLiteral("method")).toString() == QLatin1String("manual"))
                d.insert(QStringLiteral("configureIp"), QStringLiteral("Manual"));
            if (ip4.value(QStringLiteral("ignore-auto-dns")).toBool())
                d.insert(QStringLiteral("configureDns"), QStringLiteral("Manual"));
        }
        AccessPoint::Ptr ap = m_dev ? m_dev->activeAccessPoint() : AccessPoint::Ptr();
        if (ap && ap->ssid() == ssid) {
            const IpConfig ip = m_dev->ipV4Config();
            if (!ip.addresses().isEmpty()) {
                const IpAddress a = ip.addresses().first();
                d.insert(QStringLiteral("ipv4Address"), a.ip().toString());
                d.insert(QStringLiteral("subnetMask"), a.netmask().toString());
                d.insert(QStringLiteral("router"), ip.gateway().isEmpty() ? a.gateway().toString() : ip.gateway());
            }
            QStringList dns;
            for (const QHostAddress &h : ip.nameservers())
                dns << h.toString();
            d.insert(QStringLiteral("dns"), dns.join(QStringLiteral(", ")));
        }
        return d;
    }
    void setAutoJoin(const QString &ssid, bool on) override
    {
        for (const Connection::Ptr &c : savedFor(ssid)) {
            ConnectionSettings::Ptr cs = c->settings();
            if (cs->autoconnect() != on) {
                cs->setAutoconnect(on);
                c->update(cs->toMap());
            }
        }
        schedule();
    }
    void joinHidden(const QString &ssid, const QString &password) override
    {
        if (!m_dev) {
            Q_EMIT joinFinished(ssid, false, QStringLiteral("Wi-Fi unavailable"));
            return;
        }
        ConnectionSettings cs(ConnectionSettings::Wireless);
        fillProfile(cs, ssid, password.isEmpty() ? Sec::Open : Sec::Psk, password, true);
        const quint64 id = begin(ssid);
        watch(addAndActivateConnection(cs.toMap(), m_dev->uni(), QStringLiteral("/")), id);
    }

private:
    // How a network is protected, from its access point's flags.
    enum class Sec { Open, Owe, Wep, Psk, Sae, Enterprise };
    static Sec securityOf(const AccessPoint::Ptr &ap)
    {
        if (!ap)
            return Sec::Open;
        const auto f = ap->wpaFlags() | ap->rsnFlags();
        if (f & AccessPoint::KeyMgmtPsk)
            return Sec::Psk;
        if (f & AccessPoint::KeyMgmtSAE)
            return Sec::Sae;
        if (f & (AccessPoint::KeyMgmt8021x | AccessPoint::KeyMgmtEapSuiteB192))
            return Sec::Enterprise;
        if (f & (AccessPoint::KeyMgmtOWE | AccessPoint::KeyMgmtOWETM))
            return Sec::Owe;        // "enhanced open": encrypted, but no password
        if (ap->capabilities() & AccessPoint::Privacy)
            return Sec::Wep;
        return Sec::Open;
    }
    static bool securedSec(Sec s) { return s != Sec::Open && s != Sec::Owe; }

    // A profile NetworkManager can activate on its own later (autoconnect, secret stored with the profile:
    // there is no secret agent in the session, so an agent-owned secret could never be asked for).
    static void fillProfile(ConnectionSettings &cs, const QString &ssid, Sec sec, const QString &password, bool hidden)
    {
        cs.setId(ssid);
        cs.setUuid(ConnectionSettings::createNewUuid());
        cs.setAutoconnect(true);
        auto ws = cs.setting(Setting::Wireless).staticCast<WirelessSetting>();
        ws->setInitialized(true);
        ws->setSsid(ssid.toUtf8());
        ws->setMode(WirelessSetting::Infrastructure);
        if (hidden)
            ws->setHidden(true);
        if (sec == Sec::Open)
            return;
        auto s = cs.setting(Setting::WirelessSecurity).staticCast<WirelessSecuritySetting>();
        s->setInitialized(true);
        switch (sec) {
        case Sec::Owe:
            s->setKeyMgmt(WirelessSecuritySetting::OWE);
            break;
        case Sec::Wep: {
            s->setKeyMgmt(WirelessSecuritySetting::Wep);
            static const QRegularExpression hex(QStringLiteral("^([0-9A-Fa-f]{10}|[0-9A-Fa-f]{26})$"));
            // 5 or 13 characters (or 10 / 26 hex digits) are the key itself, anything else a passphrase.
            const bool key = hex.match(password).hasMatch() || password.size() == 5 || password.size() == 13;
            s->setWepKeyType(key ? WirelessSecuritySetting::Hex : WirelessSecuritySetting::Passphrase);
            s->setWepKey0(password);
            s->setWepKeyFlags(Setting::None);
            break;
        }
        default:
            s->setKeyMgmt(sec == Sec::Sae ? WirelessSecuritySetting::SAE : WirelessSecuritySetting::WpaPsk);
            s->setPsk(password);
            s->setPskFlags(Setting::None);
            break;
        }
    }

    void hook()
    {
        WirelessDevice::Ptr dev;
        for (const Device::Ptr &d : networkInterfaces()) {
            if (d->type() == Device::Wifi) {
                dev = d.objectCast<WirelessDevice>();
                break;
            }
        }
        if (dev == m_dev)
            return;
        // Device signals go to plain lambdas: Qt::UniqueConnection cannot work with functors (Qt refuses the
        // connection outright: "unique connections require a pointer to member function"), so a device is
        // connected exactly once here and disconnected when it goes away.
        if (m_dev)
            QObject::disconnect(m_dev.data(), nullptr, this, nullptr);
        m_dev = dev;
        if (!m_dev)
            return;
        WirelessDevice *d = m_dev.data();
        connect(d, &WirelessDevice::networkAppeared, this, [this] { schedule(); });
        connect(d, &WirelessDevice::networkDisappeared, this, [this] { schedule(); });
        connect(d, &WirelessDevice::accessPointAppeared, this, [this] { schedule(); });
        connect(d, &WirelessDevice::accessPointDisappeared, this, [this] { schedule(); });
        connect(d, &WirelessDevice::activeAccessPointChanged, this, [this] { schedule(); });
        connect(d, &WirelessDevice::lastScanChanged, this, [this] { endScan(); });
        connect(d, &Device::stateChanged, this, [this](Device::State now, Device::State, Device::StateChangeReason reason) {
            onDeviceState(now, reason);
            schedule();
        });
    }
    void schedule() { m_timer.start(); }
    void endScan()
    {
        m_scanTimer.stop();
        if (m_scanning) {
            m_scanning = false;
            Q_EMIT changed();
        }
        schedule();
    }
    static QString ssidOf(const Connection::Ptr &c)
    {
        auto ws = c->settings()->setting(Setting::Wireless).dynamicCast<WirelessSetting>();
        return ws ? QString::fromUtf8(ws->ssid()) : QString();
    }
    static bool isAp(const Connection::Ptr &c)
    {
        auto ws = c->settings()->setting(Setting::Wireless).dynamicCast<WirelessSetting>();
        return ws && ws->mode() == WirelessSetting::Ap;
    }
    Connection::List savedFor(const QString &ssid) const
    {
        Connection::List out;
        for (const Connection::Ptr &c : listConnections())
            if (c->settings()->connectionType() == ConnectionSettings::Wireless && !isAp(c) && ssidOf(c) == ssid)
                out << c;
        return out;
    }
    void rebuild()
    {
        QList<WifiNetwork> out;
        QSet<QString> seen;
        QString active;
        if (m_dev) {
            if (AccessPoint::Ptr ap = m_dev->activeAccessPoint())
                if (m_dev->state() == Device::Activated)
                    active = ap->ssid();
            QSet<QString> known;
            for (const Connection::Ptr &c : listConnections())
                if (c->settings()->connectionType() == ConnectionSettings::Wireless && !isAp(c))
                    known.insert(ssidOf(c));
            for (const WirelessNetwork::Ptr &n : m_dev->networks()) {
                if (n->ssid().isEmpty() || seen.contains(n->ssid()))
                    continue;
                seen.insert(n->ssid());
                WifiNetwork w;
                w.ssid = n->ssid();
                w.strength = n->signalStrength();
                w.secured = securedSec(securityOf(n->referenceAccessPoint()));
                w.known = known.contains(w.ssid);
                w.connected = w.ssid == active;
                out << w;
            }
            for (const QString &k : known) {
                if (seen.contains(k) || k.isEmpty())
                    continue;
                WifiNetwork w;
                w.ssid = k;
                w.known = true;
                w.secured = true;
                w.inRange = false;
                out << w;
            }
        }
        m_list = out;
        Q_EMIT changed();
    }

    // ---- one join at a time (WifiService enforces it): its outcome comes from whichever NetworkManager
    // reports first, the active connection's state or the device's state (the device carries the precise
    // reason: a wrong WPA password ends as NoSecrets / supplicant disconnect on the device, while the active
    // connection only says "device disconnected").
    quint64 begin(const QString &ssid)
    {
        m_pend = Pending{};
        m_pend.ssid = ssid;
        m_pend.id = ++m_seq;
        m_pend.open = true;
        m_pend.secured = true;
        if (m_dev)
            if (WirelessNetwork::Ptr n = m_dev->findNetwork(ssid))
                m_pend.secured = securedSec(securityOf(n->referenceAccessPoint()));
        const quint64 id = m_pend.id;
        QTimer::singleShot(45000, this, [this, id] { finish(id, false, QStringLiteral("Connection timed out")); });
        return id;
    }
    void watch(const QDBusPendingCall &call, quint64 id)
    {
        auto *w = new QDBusPendingCallWatcher(call, this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, id] {
            w->deleteLater();
            if (w->isError()) {
                qCWarning(lcWifi) << "joining" << m_pend.ssid << "failed:" << w->error().name() << w->error().message();
                finish(id, false, describe(w->error()));
                return;
            }
            // AddAndActivateConnection answers (path, active connection), ActivateConnection (active connection).
            const auto args = w->reply().arguments();
            const QString active = args.isEmpty() ? QString() : qvariant_cast<QDBusObjectPath>(args.last()).path();
            const QString created = args.size() > 1 ? qvariant_cast<QDBusObjectPath>(args.first()).path() : QString();
            if (m_pend.id != id)
                return;
            m_pend.created = created;
            if (!m_pend.open) {
                // The device already failed before the reply arrived: drop the profile we just made.
                if (!m_pend.ok && !created.isEmpty())
                    if (auto c = findConnection(created))
                        c->remove();
                return;
            }
            trackActive(id, active);
        });
    }
    void trackActive(quint64 id, const QString &path)
    {
        if (path.isEmpty() || path == QLatin1String("/"))
            return;
        m_pend.ac = QSharedPointer<ActiveConnection>::create(path);
        connect(m_pend.ac.data(), &ActiveConnection::stateChangedReason, this,
                [this, id](ActiveConnection::State st, ActiveConnection::Reason reason) { onActiveState(id, st, reason); });
        onActiveState(id, m_pend.ac->state(), ActiveConnection::None);
    }
    void onActiveState(quint64 id, ActiveConnection::State st, ActiveConnection::Reason reason)
    {
        if (st == ActiveConnection::Activated) {
            finish(id, true, QString());
        } else if (st == ActiveConnection::Deactivated || st == ActiveConnection::Deactivating) {
            const bool pw = reason == ActiveConnection::NoSecrets || reason == ActiveConnection::LoginFailed
                || isPasswordReason(m_pend.deviceReason);
            finish(id, false, pw && m_pend.secured ? QStringLiteral("Incorrect password") : reasonText(m_pend.deviceReason));
        }
    }
    void onDeviceState(Device::State now, Device::StateChangeReason reason)
    {
        if (!m_pend.open)
            return;
        if (reason != Device::NoReason && reason != Device::UnknownReason)
            m_pend.deviceReason = reason;
        if (now == Device::Failed) {
            finish(m_pend.id, false, isPasswordReason(reason) && m_pend.secured ? QStringLiteral("Incorrect password") : reasonText(reason));
        } else if (now == Device::Activated && m_dev) {
            AccessPoint::Ptr ap = m_dev->activeAccessPoint();
            if (ap && ap->ssid() == m_pend.ssid)
                finish(m_pend.id, true, QString());
        }
    }
    void finish(quint64 id, bool ok, const QString &err)
    {
        if (!m_pend.open || m_pend.id != id)
            return;
        m_pend.open = false;
        m_pend.ok = ok;
        if (!ok) {
            qCWarning(lcWifi) << "could not join" << m_pend.ssid << ":" << err << "(device reason" << int(m_pend.deviceReason) << ")";
            if (!m_pend.created.isEmpty())
                if (auto c = findConnection(m_pend.created))
                    c->remove();
        }
        m_pend.ac.reset();
        Q_EMIT joinFinished(m_pend.ssid, ok, err);
        schedule();
    }
    static bool isPasswordReason(Device::StateChangeReason r)
    {
        return r == Device::NoSecretsReason || r == Device::AuthSupplicantDisconnectReason || r == Device::AuthSupplicantFailedReason
            || r == Device::AuthSupplicantTimeoutReason;
    }
    static QString reasonText(Device::StateChangeReason r)
    {
        switch (r) {
        case Device::SsidNotFound:
            return QStringLiteral("Network not found");
        case Device::DhcpStartFailedReason:
        case Device::DhcpErrorReason:
        case Device::DhcpFailedReason:
        case Device::ConfigUnavailableReason:
            return QStringLiteral("The network did not hand out an address");
        default:
            return QStringLiteral("Could not connect");
        }
    }
    static QString describe(const QDBusError &e)
    {
        const QString n = e.name();
        if (n.contains(QLatin1String("PermissionDenied")) || n.contains(QLatin1String("NotAuthorized")) || n.contains(QLatin1String("AccessDenied")))
            return QStringLiteral("Not allowed to change Wi-Fi networks");
        if (n.contains(QLatin1String("InvalidProperty")) || n.contains(QLatin1String("InvalidSetting")) || n.contains(QLatin1String("MissingProperty")))
            return QStringLiteral("Incorrect password");
        return QStringLiteral("Could not connect");
    }

    struct Pending {
        QString ssid;
        QString created;
        QSharedPointer<ActiveConnection> ac;
        Device::StateChangeReason deviceReason = Device::NoReason;
        quint64 id = 0;
        bool open = false;
        bool ok = false;
        bool secured = true;
    };
    Pending m_pend;
    quint64 m_seq = 0;
    WirelessDevice::Ptr m_dev;
    QList<WifiNetwork> m_list;
    QTimer m_timer;
    QTimer m_scanTimer;
    bool m_scanning = false;
};

#endif // SETTINGS_HAVE_NETWORKMANAGERQT

// Stand-in for a device without a Wi-Fi stack: the page shows "unavailable".
class NoWifi : public WifiBackend
{
public:
    bool available() const override { return false; }
    bool enabled() const override { return false; }
    void setEnabled(bool) override {}
    bool scanning() const override { return false; }
    void scan() override {}
    QList<WifiNetwork> networks() const override { return {}; }
    void join(const QString &ssid, const QString &) override { Q_EMIT joinFinished(ssid, false, QStringLiteral("Wi-Fi unavailable")); }
    void disconnectFromNetwork() override {}
    void forget(const QString &) override {}
    QVariantMap details(const QString &) const override { return {}; }
    void setAutoJoin(const QString &, bool) override {}
    void joinHidden(const QString &ssid, const QString &) override { Q_EMIT joinFinished(ssid, false, QStringLiteral("Wi-Fi unavailable")); }
};

} // namespace

namespace settingsapp {
std::unique_ptr<WifiBackend> makeMockWifiBackend() { return std::make_unique<MockWifi>(); }
std::unique_ptr<WifiBackend> makeNmWifiBackend()
{
#ifdef SETTINGS_HAVE_NETWORKMANAGERQT
    return std::make_unique<NmWifi>();
#else
    return std::make_unique<NoWifi>();
#endif
}
} // namespace settingsapp

WifiService::WifiService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockWifiBackend() : makeNmWifiBackend())
{
    init();
}

WifiService::WifiService(std::unique_ptr<WifiBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void WifiService::init()
{
    m_b->setParent(this);
    connect(m_b.get(), &WifiBackend::changed, this, &WifiService::changed);
    connect(m_b.get(), &WifiBackend::joinFinished, this, [this](const QString &ssid, bool ok, const QString &err) {
        m_joining.clear();
        m_error = ok ? QString() : err;
        Q_EMIT changed();
        Q_EMIT joinFinished(ssid, ok, err);
    });
}

static QVariantMap toMap(const WifiNetwork &n)
{
    return {{QStringLiteral("ssid"), n.ssid},         {QStringLiteral("strength"), n.strength},
            {QStringLiteral("secured"), n.secured},   {QStringLiteral("known"), n.known},
            {QStringLiteral("connected"), n.connected}, {QStringLiteral("inRange"), n.inRange}};
}

QVariantList WifiService::networks() const
{
    QList<WifiNetwork> l = m_b->networks();
    l.erase(std::remove_if(l.begin(), l.end(), [](const WifiNetwork &n) { return !n.inRange; }), l.end());
    std::stable_sort(l.begin(), l.end(), [](const WifiNetwork &a, const WifiNetwork &b) {
        if (a.connected != b.connected)
            return a.connected;
        return a.strength > b.strength;
    });
    QVariantList out;
    for (const auto &n : l)
        out << toMap(n);
    return out;
}

QVariantList WifiService::knownNetworks() const
{
    QVariantList out;
    for (const auto &n : m_b->networks())
        if (n.known && !n.inRange)
            out << toMap(n);
    return out;
}

QVariantList WifiService::known() const
{
    QVariantList out;
    for (const auto &n : m_b->networks())
        if (n.known)
            out << toMap(n);
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("ssid")).toString().localeAwareCompare(b.toMap().value(QStringLiteral("ssid")).toString()) < 0;
    });
    return out;
}

QString WifiService::connectedSsid() const
{
    for (const auto &n : m_b->networks())
        if (n.connected)
            return n.ssid;
    return {};
}

void WifiService::join(const QString &ssid, const QString &password)
{
    // One join at a time: a double tap would add-and-activate twice and the second call deletes the
    // profile the first one just created.
    if (!m_joining.isEmpty())
        return;
    m_joining = ssid;
    m_error.clear();
    Q_EMIT changed();
    m_b->join(ssid, password);
}

void WifiService::joinHidden(const QString &ssid, const QString &password)
{
    if (!m_joining.isEmpty() || ssid.trimmed().isEmpty())
        return;
    m_joining = ssid.trimmed();
    m_error.clear();
    Q_EMIT changed();
    m_b->joinHidden(m_joining, password);
}
