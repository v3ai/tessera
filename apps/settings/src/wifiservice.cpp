// SPDX-License-Identifier: GPL-3.0-or-later
#include "wifiservice.h"

#include "common.h"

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
        connect(settingsNotifier(), &SettingsNotifier::connectionAdded, this, [this] { schedule(); });
        connect(settingsNotifier(), &SettingsNotifier::connectionRemoved, this, [this] { schedule(); });
        m_timer.setSingleShot(true);
        m_timer.setInterval(120);
        connect(&m_timer, &QTimer::timeout, this, [this] { rebuild(); });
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
        auto *w = new QDBusPendingCallWatcher(m_dev->requestScan(), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QTimer::singleShot(2500, this, [this] {
                m_scanning = false;
                rebuild();
            });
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
        const Connection::List saved = savedFor(ssid);
        QDBusPendingCall call = [&]() -> QDBusPendingCall {
            if (!saved.isEmpty() && password.isEmpty())
                return activateConnection(saved.first()->path(), m_dev->uni(), ap->uni());
            for (const Connection::Ptr &c : saved)
                c->remove();
            ConnectionSettings cs(ConnectionSettings::Wireless);
            cs.setId(ssid);
            cs.setUuid(ConnectionSettings::createNewUuid());
            cs.setAutoconnect(true);
            auto ws = cs.setting(Setting::Wireless).staticCast<WirelessSetting>();
            ws->setInitialized(true);
            ws->setSsid(ssid.toUtf8());
            if (secured(ap)) {
                ws->setSecurity(QStringLiteral("802-11-wireless-security"));
                auto sec = cs.setting(Setting::WirelessSecurity).staticCast<WirelessSecuritySetting>();
                sec->setInitialized(true);
                const bool saeOnly = (ap->rsnFlags() & AccessPoint::KeyMgmtSAE) && !(ap->rsnFlags() & AccessPoint::KeyMgmtPsk);
                sec->setKeyMgmt(saeOnly ? WirelessSecuritySetting::SAE : WirelessSecuritySetting::WpaPsk);
                sec->setPsk(password);
                sec->setPskFlags(Setting::None);
            }
            return addAndActivateConnection(cs.toMap(), m_dev->uni(), ap->uni());
        }();
        auto *w = new QDBusPendingCallWatcher(call, this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, ssid] {
            w->deleteLater();
            if (w->isError()) {
                Q_EMIT joinFinished(ssid, false, QStringLiteral("Could not connect"));
                return;
            }
            const auto args = w->reply().arguments();
            const QString active = qvariant_cast<QDBusObjectPath>(args.last()).path();
            const QString created = args.size() > 1 ? qvariant_cast<QDBusObjectPath>(args.first()).path() : QString();
            track(ssid, active, created);
        });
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
        cs.setId(ssid);
        cs.setUuid(ConnectionSettings::createNewUuid());
        cs.setAutoconnect(true);
        auto ws = cs.setting(Setting::Wireless).staticCast<WirelessSetting>();
        ws->setInitialized(true);
        ws->setSsid(ssid.toUtf8());
        ws->setHidden(true);
        if (!password.isEmpty()) {
            ws->setSecurity(QStringLiteral("802-11-wireless-security"));
            auto sec = cs.setting(Setting::WirelessSecurity).staticCast<WirelessSecuritySetting>();
            sec->setInitialized(true);
            sec->setKeyMgmt(WirelessSecuritySetting::WpaPsk);
            sec->setPsk(password);
            sec->setPskFlags(Setting::None);
        }
        auto *w = new QDBusPendingCallWatcher(addAndActivateConnection(cs.toMap(), m_dev->uni(), QStringLiteral("/")), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, ssid] {
            w->deleteLater();
            if (w->isError()) {
                Q_EMIT joinFinished(ssid, false, QStringLiteral("Could not connect"));
                return;
            }
            const auto args = w->reply().arguments();
            const QString active = qvariant_cast<QDBusObjectPath>(args.last()).path();
            const QString created = args.size() > 1 ? qvariant_cast<QDBusObjectPath>(args.first()).path() : QString();
            track(ssid, active, created);
        });
    }

private:
    static bool secured(const AccessPoint::Ptr &ap)
    {
        return ap && (ap->capabilities() & AccessPoint::Privacy || ap->wpaFlags() || ap->rsnFlags());
    }
    void hook()
    {
        m_dev.clear();
        for (const Device::Ptr &d : networkInterfaces()) {
            if (d->type() == Device::Wifi) {
                m_dev = d.objectCast<WirelessDevice>();
                break;
            }
        }
        if (m_dev) {
            connect(m_dev.data(), &WirelessDevice::networkAppeared, this, [this] { schedule(); }, Qt::UniqueConnection);
            connect(m_dev.data(), &WirelessDevice::networkDisappeared, this, [this] { schedule(); }, Qt::UniqueConnection);
            connect(m_dev.data(), &WirelessDevice::activeAccessPointChanged, this, [this] { schedule(); }, Qt::UniqueConnection);
        }
    }
    void schedule() { m_timer.start(); }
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
                w.secured = secured(n->referenceAccessPoint());
                w.known = known.contains(w.ssid);
                w.connected = w.ssid == active;
                out << w;
            }
            for (const QString &k : known) {
                if (seen.contains(k))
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
    void track(const QString &ssid, const QString &activePath, const QString &created)
    {
        auto ac = QSharedPointer<ActiveConnection>::create(activePath);
        auto done = QSharedPointer<bool>::create(false);
        auto finish = [this, ssid, ac, done, created](bool ok, const QString &err) {
            if (*done)
                return;
            *done = true;
            if (!ok && !created.isEmpty())
                if (auto c = findConnection(created))
                    c->remove();
            Q_EMIT joinFinished(ssid, ok, err);
            schedule();
        };
        connect(ac.data(), &ActiveConnection::stateChangedReason, this, [finish](ActiveConnection::State st, ActiveConnection::Reason reason) {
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

    WirelessDevice::Ptr m_dev;
    QList<WifiNetwork> m_list;
    QTimer m_timer;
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
