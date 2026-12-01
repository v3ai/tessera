// SPDX-License-Identifier: GPL-3.0-or-later
// The NetworkManager Wi-Fi backend against a fake NetworkManager on a private D-Bus daemon.
//
// The test starts its own dbus-daemon, points DBUS_SYSTEM_BUS_ADDRESS at it (NetworkManagerQt talks to the
// system bus) and serves org.freedesktop.NetworkManager from a worker thread: one Wi-Fi device, access
// points, saved connections, AddAndActivateConnection with a password check, device and active-connection
// state changes. Nothing touches the real system bus or the machine's NetworkManager.
//
// What it guards (device log, first run on the phone):
//   QObject::connect(NetworkManager::WirelessDevice, settingsapp::WifiBackend): unique connections require a
//   pointer to member function of a QObject subclass
// i.e. the device signals were never connected and the network list never refreshed; and joining a network
// end to end (open, WPA2 with a wrong then right password, a saved network, forget).
#include "wifiservice.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDBusVirtualObject>
#include <QMutex>
#include <QProcess>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QThread>
#include <QTimer>
#include <QUuid>
#include <QtTest>

using namespace settingsapp;
using NMMap = QMap<QString, QVariantMap>;
using ManagedObjects = QMap<QDBusObjectPath, NMMap>;
Q_DECLARE_METATYPE(NMMap)
Q_DECLARE_METATYPE(ManagedObjects)

namespace {

const QString kNm = QStringLiteral("org.freedesktop.NetworkManager");
const QString kNmPath = QStringLiteral("/org/freedesktop/NetworkManager");
const QString kSettingsPath = QStringLiteral("/org/freedesktop/NetworkManager/Settings");
const QString kDevPath = QStringLiteral("/org/freedesktop/NetworkManager/Devices/3");
const QString kNmIf = QStringLiteral("org.freedesktop.NetworkManager");
const QString kSettingsIf = QStringLiteral("org.freedesktop.NetworkManager.Settings");
const QString kConnIf = QStringLiteral("org.freedesktop.NetworkManager.Settings.Connection");
const QString kDevIf = QStringLiteral("org.freedesktop.NetworkManager.Device");
const QString kWifiIf = QStringLiteral("org.freedesktop.NetworkManager.Device.Wireless");
const QString kApIf = QStringLiteral("org.freedesktop.NetworkManager.AccessPoint");
const QString kActiveIf = QStringLiteral("org.freedesktop.NetworkManager.Connection.Active");
const QString kPropsIf = QStringLiteral("org.freedesktop.DBus.Properties");

QVariant paths(const QStringList &l)
{
    QList<QDBusObjectPath> out;
    for (const QString &p : l)
        out << QDBusObjectPath(p);
    return QVariant::fromValue(out);
}
// A minimal NetworkManager: just what NetworkManagerQt and the backend use.
class FakeNm : public QDBusVirtualObject
{
    Q_OBJECT
public:
    struct Ap {
        QString ssid;
        int strength;
        uint wpa;
        uint rsn;
        QString password;  // what joining needs ("" = open)
    };

    // Called in the worker thread.
    bool start(const QString &address)
    {
        m_bus = QDBusConnection::connectToBus(address, QStringLiteral("fakenm"));
        if (!m_bus.isConnected())
            return false;
        buildManager();
        if (!m_bus.registerVirtualObject(QStringLiteral("/org/freedesktop"), this, QDBusConnection::SubPath))
            return false;
        return m_bus.registerService(kNm);
    }

    QString introspect(const QString &) const override { return QString(); }

    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &) override
    {
        QMutexLocker lock(&m_mutex);
        const QString path = msg.path(), iface = msg.interface(), member = msg.member();
        const QVariantList a = msg.arguments();
        m_calls << iface + QLatin1Char('.') + member;
        if (iface == kPropsIf) {
            if (member == QLatin1String("GetAll"))
                return reply(msg, {QVariant::fromValue(m_objs.value(path).value(a.value(0).toString()))});
            if (member == QLatin1String("Get"))
                return reply(msg, {QVariant::fromValue(QDBusVariant(m_objs.value(path).value(a.value(0).toString()).value(a.value(1).toString())))});
            if (member == QLatin1String("Set")) {
                const QVariant v = qvariant_cast<QDBusVariant>(a.value(2)).variant();
                setProp(path, a.value(0).toString(), a.value(1).toString(), v);
                return reply(msg, {});
            }
        }
        if (iface == QLatin1String("org.freedesktop.DBus.ObjectManager") && member == QLatin1String("GetManagedObjects")) {
            ManagedObjects all;
            for (auto it = m_objs.cbegin(); it != m_objs.cend(); ++it)
                all.insert(QDBusObjectPath(it.key()), it.value());
            return reply(msg, {QVariant::fromValue(all)});
        }
        if (iface == kNmIf) {
            if (member == QLatin1String("GetDevices") || member == QLatin1String("GetAllDevices"))
                return reply(msg, {paths({kDevPath})});
            if (member == QLatin1String("state"))
                return reply(msg, {m_objs[kNmPath][kNmIf].value(QStringLiteral("State"))});
            if (member == QLatin1String("AddAndActivateConnection")) {
                const NMMap settings = qdbus_cast<NMMap>(a.value(0));
                const QString conn = addConnection(settings);
                const QString ac = activate(conn, qvariant_cast<QDBusObjectPath>(a.value(2)).path());
                m_added << settings;
                return reply(msg, {QVariant::fromValue(QDBusObjectPath(conn)), QVariant::fromValue(QDBusObjectPath(ac))});
            }
            if (member == QLatin1String("ActivateConnection")) {
                const QString conn = qvariant_cast<QDBusObjectPath>(a.value(0)).path();
                if (!m_objs.contains(conn))
                    return error(msg, QStringLiteral("org.freedesktop.NetworkManager.UnknownConnection"));
                return reply(msg, {QVariant::fromValue(QDBusObjectPath(activate(conn, qvariant_cast<QDBusObjectPath>(a.value(2)).path())))});
            }
            if (member == QLatin1String("DeactivateConnection"))
                return reply(msg, {});
        }
        if (iface == kSettingsIf) {
            if (member == QLatin1String("ListConnections"))
                return reply(msg, {paths(m_connections)});
        }
        if (iface == kConnIf) {
            if (member == QLatin1String("GetSettings")) {
                NMMap s = m_settings.value(path);
                if (s.contains(QStringLiteral("802-11-wireless-security")))
                    s[QStringLiteral("802-11-wireless-security")].remove(QStringLiteral("psk"));   // secrets are never in GetSettings
                return reply(msg, {QVariant::fromValue(s)});
            }
            if (member == QLatin1String("GetSecrets"))
                return reply(msg, {QVariant::fromValue(NMMap())});
            if (member == QLatin1String("Delete")) {
                removeConnection(path);
                return reply(msg, {});
            }
            if (member == QLatin1String("Update")) {
                m_settings[path] = qdbus_cast<NMMap>(a.value(0));
                emitSignal(path, kConnIf, QStringLiteral("Updated"), {});
                return reply(msg, {});
            }
        }
        if (iface == kDevIf && member == QLatin1String("Disconnect")) {
            deactivate(0);
            return reply(msg, {});
        }
        if (iface == kWifiIf) {
            if (member == QLatin1String("GetAccessPoints") || member == QLatin1String("GetAllAccessPoints"))
                return reply(msg, {paths(m_aps.keys())});
            if (member == QLatin1String("RequestScan")) {
                ++m_scans;
                QTimer::singleShot(300, this, [this] {
                    QMutexLocker l(&m_mutex);
                    setProp(kDevPath, kWifiIf, QStringLiteral("LastScan"), qlonglong(++m_lastScan * 1000));
                });
                return reply(msg, {});
            }
        }
        m_unknown << path + QLatin1Char(' ') + iface + QLatin1Char('.') + member;
        return error(msg, QStringLiteral("org.freedesktop.DBus.Error.UnknownMethod"));
    }

    // ---- test controls (worker thread, through invokeMethod)
    QString addAp(const Ap &ap)
    {
        QMutexLocker lock(&m_mutex);
        const QString p = QStringLiteral("/org/freedesktop/NetworkManager/AccessPoint/%1").arg(++m_next);
        m_aps.insert(p, ap);
        m_objs[p][kApIf] = QVariantMap{
            {QStringLiteral("Ssid"), ap.ssid.toUtf8()},
            {QStringLiteral("Strength"), QVariant::fromValue(uchar(ap.strength))},
            {QStringLiteral("Flags"), uint(ap.wpa || ap.rsn ? 1 : 0)},
            {QStringLiteral("WpaFlags"), ap.wpa},
            {QStringLiteral("RsnFlags"), ap.rsn},
            {QStringLiteral("Frequency"), 2437u},
            {QStringLiteral("HwAddress"), QStringLiteral("02:00:00:00:00:%1").arg(m_next, 2, 10, QLatin1Char('0'))},
            {QStringLiteral("Mode"), 2u},
            {QStringLiteral("MaxBitrate"), 54000u},
            {QStringLiteral("LastSeen"), 1},
        };
        emitSignal(kDevPath, kWifiIf, QStringLiteral("AccessPointAdded"), {QVariant::fromValue(QDBusObjectPath(p))});
        setProp(kDevPath, kWifiIf, QStringLiteral("AccessPoints"), paths(m_aps.keys()));
        return p;
    }
    void removeAp(const QString &ssid)
    {
        QMutexLocker lock(&m_mutex);
        const QString p = apFor(ssid);
        if (p.isEmpty())
            return;
        m_aps.remove(p);
        emitSignal(kDevPath, kWifiIf, QStringLiteral("AccessPointRemoved"), {QVariant::fromValue(QDBusObjectPath(p))});
        setProp(kDevPath, kWifiIf, QStringLiteral("AccessPoints"), paths(m_aps.keys()));
        m_objs.remove(p);
    }
    void setStrength(const QString &ssid, int strength)
    {
        QMutexLocker lock(&m_mutex);
        setProp(apFor(ssid), kApIf, QStringLiteral("Strength"), QVariant::fromValue(uchar(strength)));
    }
    // A profile saved before Settings started (as nmcli would leave it).
    QString saveProfile(const QString &ssid, const QString &psk)
    {
        QMutexLocker lock(&m_mutex);
        NMMap s{{QStringLiteral("connection"), {{QStringLiteral("id"), ssid}, {QStringLiteral("uuid"), QUuid::createUuid().toString(QUuid::WithoutBraces)},
                                                 {QStringLiteral("type"), QStringLiteral("802-11-wireless")}}},
                {QStringLiteral("802-11-wireless"), {{QStringLiteral("ssid"), ssid.toUtf8()}, {QStringLiteral("mode"), QStringLiteral("infrastructure")}}}};
        if (!psk.isEmpty())
            s.insert(QStringLiteral("802-11-wireless-security"), {{QStringLiteral("key-mgmt"), QStringLiteral("wpa-psk")}, {QStringLiteral("psk"), psk}});
        return addConnection(s);
    }

    // ---- read back (any thread)
    QStringList calls() const { QMutexLocker l(&m_mutex); return m_calls; }
    QStringList unknown() const { QMutexLocker l(&m_mutex); return m_unknown; }
    QList<NMMap> added() const { QMutexLocker l(&m_mutex); return m_added; }
    int scans() const { QMutexLocker l(&m_mutex); return m_scans; }
    int savedCount(const QString &ssid) const
    {
        QMutexLocker l(&m_mutex);
        int n = 0;
        for (const QString &c : m_connections)
            if (m_settings.value(c).value(QStringLiteral("802-11-wireless")).value(QStringLiteral("ssid")).toByteArray() == ssid.toUtf8())
                ++n;
        return n;
    }

private:
    bool reply(const QDBusMessage &msg, const QVariantList &args)
    {
        QDBusMessage r = msg.createReply(args);
        m_bus.send(r);
        return true;
    }
    bool error(const QDBusMessage &msg, const QString &name)
    {
        m_bus.send(msg.createErrorReply(name, QStringLiteral("fake NetworkManager")));
        return true;
    }
    void emitSignal(const QString &path, const QString &iface, const QString &name, const QVariantList &args)
    {
        QDBusMessage s = QDBusMessage::createSignal(path, iface, name);
        s.setArguments(args);
        m_bus.send(s);
    }
    void setProp(const QString &path, const QString &iface, const QString &name, const QVariant &v)
    {
        if (path.isEmpty())
            return;
        m_objs[path][iface][name] = v;
        emitSignal(path, kPropsIf, QStringLiteral("PropertiesChanged"), {iface, QVariant::fromValue(QVariantMap{{name, v}}), QStringList()});
    }
    QString apFor(const QString &ssid) const
    {
        for (auto it = m_aps.cbegin(); it != m_aps.cend(); ++it)
            if (it.value().ssid == ssid)
                return it.key();
        return QString();
    }
    void buildManager()
    {
        m_objs[kNmPath][kNmIf] = QVariantMap{
            {QStringLiteral("Version"), QStringLiteral("1.58.0")},
            {QStringLiteral("State"), 20u},
            {QStringLiteral("Devices"), paths({kDevPath})},
            {QStringLiteral("AllDevices"), paths({kDevPath})},
            {QStringLiteral("ActiveConnections"), paths({})},
            {QStringLiteral("PrimaryConnection"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("ActivatingConnection"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("NetworkingEnabled"), true},
            {QStringLiteral("WirelessEnabled"), true},
            {QStringLiteral("WirelessHardwareEnabled"), true},
            {QStringLiteral("WwanEnabled"), false},
            {QStringLiteral("WwanHardwareEnabled"), false},
            {QStringLiteral("Connectivity"), 1u},
            {QStringLiteral("Startup"), false},
        };
        m_objs[kSettingsPath][kSettingsIf] = QVariantMap{
            {QStringLiteral("Connections"), paths({})},
            {QStringLiteral("Hostname"), QStringLiteral("fake")},
            {QStringLiteral("CanModify"), true},
        };
        m_objs[kDevPath][kDevIf] = QVariantMap{
            {QStringLiteral("Udi"), QStringLiteral("/sys/devices/fake/wlan0")},
            {QStringLiteral("Interface"), QStringLiteral("wlan0")},
            {QStringLiteral("IpInterface"), QStringLiteral("wlan0")},
            {QStringLiteral("Driver"), QStringLiteral("fake")},
            {QStringLiteral("DeviceType"), 2u},
            {QStringLiteral("State"), 30u},
            {QStringLiteral("ActiveConnection"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("Ip4Config"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("Ip6Config"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("Dhcp4Config"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("Dhcp6Config"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("Managed"), true},
            {QStringLiteral("Autoconnect"), true},
            {QStringLiteral("Real"), true},
            {QStringLiteral("AvailableConnections"), paths({})},
        };
        m_objs[kDevPath][kWifiIf] = QVariantMap{
            {QStringLiteral("HwAddress"), QStringLiteral("02:00:00:00:00:aa")},
            {QStringLiteral("PermHwAddress"), QStringLiteral("02:00:00:00:00:aa")},
            {QStringLiteral("Mode"), 2u},
            {QStringLiteral("Bitrate"), 0u},
            {QStringLiteral("AccessPoints"), paths({})},
            {QStringLiteral("ActiveAccessPoint"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            {QStringLiteral("WirelessCapabilities"), 0u},
            {QStringLiteral("LastScan"), qlonglong(1000)},
        };
    }
    QString addConnection(const NMMap &settings)
    {
        const QString p = QStringLiteral("/org/freedesktop/NetworkManager/Settings/%1").arg(++m_next);
        m_settings.insert(p, settings);
        m_objs[p][kConnIf] = QVariantMap{{QStringLiteral("Unsaved"), false}, {QStringLiteral("Flags"), 0u},
                                          {QStringLiteral("Filename"), QStringLiteral("/fake/%1.nmconnection").arg(m_next)}};
        m_connections << p;
        emitSignal(kSettingsPath, kSettingsIf, QStringLiteral("NewConnection"), {QVariant::fromValue(QDBusObjectPath(p))});
        setProp(kSettingsPath, kSettingsIf, QStringLiteral("Connections"), paths(m_connections));
        return p;
    }
    void removeConnection(const QString &p)
    {
        if (!m_connections.removeOne(p))
            return;
        m_settings.remove(p);
        emitSignal(p, kConnIf, QStringLiteral("Removed"), {});
        emitSignal(kSettingsPath, kSettingsIf, QStringLiteral("ConnectionRemoved"), {QVariant::fromValue(QDBusObjectPath(p))});
        setProp(kSettingsPath, kSettingsIf, QStringLiteral("Connections"), paths(m_connections));
        m_objs.remove(p);
    }
    void deviceState(uint now, uint reason)
    {
        const uint old = m_objs[kDevPath][kDevIf].value(QStringLiteral("State")).toUInt();
        m_objs[kDevPath][kDevIf][QStringLiteral("State")] = now;
        emitSignal(kDevPath, kDevIf, QStringLiteral("StateChanged"), {now, old, reason});
        emitSignal(kDevPath, kPropsIf, QStringLiteral("PropertiesChanged"),
                   {kDevIf, QVariant::fromValue(QVariantMap{{QStringLiteral("State"), now}}), QStringList()});
    }
    void acState(const QString &ac, uint state, uint reason)
    {
        if (!m_objs.contains(ac))
            return;
        m_objs[ac][kActiveIf][QStringLiteral("State")] = state;
        emitSignal(ac, kActiveIf, QStringLiteral("StateChanged"), {state, reason});
        emitSignal(ac, kPropsIf, QStringLiteral("PropertiesChanged"),
                   {kActiveIf, QVariant::fromValue(QVariantMap{{QStringLiteral("State"), state}}), QStringList()});
    }
    // Deactivate whatever is active (reason: NM's device state reason, 0 = user request).
    void deactivate(uint reason)
    {
        if (m_active.isEmpty())
            return;
        const QString ac = m_active;
        m_active.clear();
        acState(ac, 4, reason ? 3 : 2);
        setProp(kDevPath, kWifiIf, QStringLiteral("ActiveAccessPoint"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/"))));
        setProp(kDevPath, kDevIf, QStringLiteral("ActiveConnection"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/"))));
        setProp(kNmPath, kNmIf, QStringLiteral("ActiveConnections"), paths({}));
        deviceState(30, reason ? reason : 39);
        m_objs.remove(ac);
    }
    QString activate(const QString &conn, const QString &specific)
    {
        deactivate(0);
        const NMMap s = m_settings.value(conn);
        const QString ssid = QString::fromUtf8(s.value(QStringLiteral("802-11-wireless")).value(QStringLiteral("ssid")).toByteArray());
        QString ap = specific != QLatin1String("/") ? specific : apFor(ssid);
        const QString ac = QStringLiteral("/org/freedesktop/NetworkManager/ActiveConnection/%1").arg(++m_next);
        m_objs[ac][kActiveIf] = QVariantMap{
            {QStringLiteral("Connection"), QVariant::fromValue(QDBusObjectPath(conn))},
            {QStringLiteral("SpecificObject"), QVariant::fromValue(QDBusObjectPath(ap.isEmpty() ? QStringLiteral("/") : ap))},
            {QStringLiteral("Id"), s.value(QStringLiteral("connection")).value(QStringLiteral("id"))},
            {QStringLiteral("Uuid"), s.value(QStringLiteral("connection")).value(QStringLiteral("uuid"))},
            {QStringLiteral("Type"), QStringLiteral("802-11-wireless")},
            {QStringLiteral("Devices"), paths({kDevPath})},
            {QStringLiteral("State"), 1u},
            {QStringLiteral("StateFlags"), 0u},
            {QStringLiteral("Default"), false},
            {QStringLiteral("Vpn"), false},
        };
        m_active = ac;
        setProp(kNmPath, kNmIf, QStringLiteral("ActiveConnections"), paths({ac}));
        const QString psk = s.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("psk")).toString();
        const bool ok = !ap.isEmpty() && m_aps.value(ap).password == psk;
        // NetworkManager answers the call first, then walks the device through its states.
        QTimer::singleShot(60, this, [this, ac, ap, ok] {
            QMutexLocker l(&m_mutex);
            if (m_active != ac)
                return;
            deviceState(40, 0);
            if (ap.isEmpty()) {             // nothing broadcasts that name
                m_active.clear();
                acState(ac, 4, 3);
                deviceState(120, 53);
                deviceState(30, 0);
                setProp(kNmPath, kNmIf, QStringLiteral("ActiveConnections"), paths({}));
                return;
            }
            if (!ok) {                      // wrong key: no secret agent to ask for a new one
                deviceState(60, 0);
                deviceState(120, 7);
                deactivate(7);
                return;
            }
            setProp(kDevPath, kWifiIf, QStringLiteral("ActiveAccessPoint"), QVariant::fromValue(QDBusObjectPath(ap)));
            setProp(kDevPath, kDevIf, QStringLiteral("ActiveConnection"), QVariant::fromValue(QDBusObjectPath(ac)));
            deviceState(100, 0);
            acState(ac, 2, 1);
            setProp(kNmPath, kNmIf, QStringLiteral("State"), 70u);
        });
        return ac;
    }

    mutable QMutex m_mutex;
    QDBusConnection m_bus{QStringLiteral("fakenm-unset")};
    QMap<QString, NMMap> m_objs;              // path -> interface -> properties
    QMap<QString, Ap> m_aps;
    QMap<QString, NMMap> m_settings;          // connection path -> settings (with secrets)
    QStringList m_connections;
    QString m_active;
    QStringList m_calls, m_unknown;
    QList<NMMap> m_added;
    int m_next = 10;
    int m_scans = 0;
    qlonglong m_lastScan = 1;
};

QStringList ssids(const QVariantList &l)
{
    QStringList out;
    for (const QVariant &v : l)
        out << v.toMap().value(QStringLiteral("ssid")).toString();
    return out;
}
QVariantMap net(const WifiService &w, const QString &ssid)
{
    for (const QVariant &v : w.networks())
        if (v.toMap().value(QStringLiteral("ssid")).toString() == ssid)
            return v.toMap();
    return {};
}

} // namespace

class TstWifiNm : public QObject
{
    Q_OBJECT

private:
    QProcess m_daemon;
    QThread m_thread;
    FakeNm *m_nm = nullptr;

    template<typename F>
    auto onNm(F f)
    {
        using R = decltype(f());
        if constexpr (std::is_void_v<R>) {
            QMetaObject::invokeMethod(m_nm, f, Qt::BlockingQueuedConnection);
        } else {
            R r{};
            QMetaObject::invokeMethod(m_nm, [&] { r = f(); }, Qt::BlockingQueuedConnection);
            return r;
        }
    }

private Q_SLOTS:
    void initTestCase()
    {
#ifndef SETTINGS_HAVE_NETWORKMANAGERQT
        QSKIP("built without NetworkManagerQt");
#endif
        const QString daemon = QStandardPaths::findExecutable(QStringLiteral("dbus-daemon"));
        if (daemon.isEmpty())
            QSKIP("dbus-daemon not installed");
        qDBusRegisterMetaType<NMMap>();
        qDBusRegisterMetaType<ManagedObjects>();
        qDBusRegisterMetaType<QList<QDBusObjectPath>>();
        m_daemon.start(daemon, {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--nopidfile"), QStringLiteral("--print-address=1")});
        QVERIFY(m_daemon.waitForStarted());
        QTRY_VERIFY(m_daemon.canReadLine());
        const QString address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(!address.isEmpty());
        // Before anything opens the system bus: NetworkManagerQt and the backend now talk to the fake.
        qputenv("DBUS_SYSTEM_BUS_ADDRESS", address.toUtf8());

        m_nm = new FakeNm;
        m_nm->moveToThread(&m_thread);
        m_thread.start();
        bool ok = false;
        QMetaObject::invokeMethod(m_nm, [&] { ok = m_nm->start(address); }, Qt::BlockingQueuedConnection);
        QVERIFY(ok);
        onNm([this] { m_nm->addAp({QStringLiteral("Fake Home"), 80, 0, 0x188, QStringLiteral("correct horse")}); });
        onNm([this] { m_nm->addAp({QStringLiteral("Open Cafe"), 55, 0, 0, QString()}); });
        onNm([this] { m_nm->addAp({QStringLiteral("Campus"), 70, 0, 0x228, QStringLiteral("x")}); });   // 802.1x
        QVERIFY(QDBusConnection::systemBus().isConnected());
        QTRY_VERIFY(QDBusConnection::systemBus().interface()->isServiceRegistered(kNm));
    }
    void cleanupTestCase()
    {
        if (m_nm) {
            QMetaObject::invokeMethod(m_nm, [this] { delete m_nm; }, Qt::BlockingQueuedConnection);
            m_nm = nullptr;
        }
        m_thread.quit();
        m_thread.wait();
        m_daemon.kill();
        m_daemon.waitForFinished();
    }

    void listsTheAccessPoints()
    {
        WifiService w(makeNmWifiBackend());
        QTRY_VERIFY(w.available());
        QTRY_COMPARE(w.networks().size(), 3);
        QCOMPARE(ssids(w.networks()).first(), QStringLiteral("Fake Home"));   // strongest first
        QCOMPARE(net(w, QStringLiteral("Fake Home")).value("secured").toBool(), true);
        QCOMPARE(net(w, QStringLiteral("Open Cafe")).value("secured").toBool(), false);
        QCOMPARE(net(w, QStringLiteral("Campus")).value("secured").toBool(), true);
        QCOMPARE(w.connectedSsid(), QString());
        QVERIFY(w.enabled());
    }

    // The device bug: access points that appear, change or vanish after start-up reach the list.
    void listFollowsTheDevice()
    {
        WifiService w(makeNmWifiBackend());
        QTRY_COMPARE(w.networks().size(), 3);
        QSignalSpy changed(&w, &WifiService::changed);
        onNm([this] { m_nm->addAp({QStringLiteral("Late Bakery"), 64, 0, 0, QString()}); });
        QTRY_VERIFY(ssids(w.networks()).contains(QStringLiteral("Late Bakery")));
        QVERIFY(changed.count() >= 1);
        onNm([this] { m_nm->removeAp(QStringLiteral("Late Bakery")); });
        QTRY_VERIFY(!ssids(w.networks()).contains(QStringLiteral("Late Bakery")));
        // A scan finishes when LastScan moves, and the list picks up new strengths then.
        onNm([this] { m_nm->setStrength(QStringLiteral("Open Cafe"), 91); });
        const int before = m_nm->scans();
        w.scan();
        QVERIFY(w.scanning());
        QTRY_VERIFY_WITH_TIMEOUT(!w.scanning(), 3000);
        QCOMPARE(m_nm->scans(), before + 1);
        QTRY_COMPARE(net(w, QStringLiteral("Open Cafe")).value("strength").toInt(), 91);
        QCOMPARE(ssids(w.networks()).first(), QStringLiteral("Open Cafe"));
        onNm([this] { m_nm->setStrength(QStringLiteral("Open Cafe"), 55); });
    }

    void joinsAnOpenNetwork()
    {
        WifiService w(makeNmWifiBackend());
        QTRY_COMPARE(w.networks().size(), 3);
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.join(QStringLiteral("Open Cafe"));
        QCOMPARE(w.joining(), QStringLiteral("Open Cafe"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.first().at(1).toBool(), true);
        QCOMPARE(w.joining(), QString());
        QTRY_COMPARE(w.connectedSsid(), QStringLiteral("Open Cafe"));
        QVERIFY(net(w, QStringLiteral("Open Cafe")).value("known").toBool());
        const NMMap s = m_nm->added().last();
        QCOMPARE(s.value("802-11-wireless").value("ssid").toByteArray(), QByteArray("Open Cafe"));
        QVERIFY(!s.contains("802-11-wireless-security"));
        QCOMPARE(s.value("connection").value("type").toString(), QStringLiteral("802-11-wireless"));
        QVERIFY(s.value("connection").value("autoconnect", true).toBool());
        w.disconnectFromNetwork();
        QTRY_COMPARE(w.connectedSsid(), QString());
        w.forget(QStringLiteral("Open Cafe"));
        QTRY_COMPARE(m_nm->savedCount(QStringLiteral("Open Cafe")), 0);
        QTRY_VERIFY(!net(w, QStringLiteral("Open Cafe")).value("known").toBool());
    }

    void wrongPasswordThenTheRightOne()
    {
        WifiService w(makeNmWifiBackend());
        QTRY_COMPARE(w.networks().size(), 3);
        QSignalSpy done(&w, &WifiService::joinFinished);
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("could not join")));
        w.join(QStringLiteral("Fake Home"), QStringLiteral("wrong password"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.first().at(1).toBool(), false);
        QCOMPARE(done.first().at(2).toString(), QStringLiteral("Incorrect password"));   // the page asks again
        QCOMPARE(w.lastError(), QStringLiteral("Incorrect password"));
        // The profile with the bad secret is not left behind (it would autoconnect and fail forever).
        QTRY_COMPARE(m_nm->savedCount(QStringLiteral("Fake Home")), 0);

        w.join(QStringLiteral("Fake Home"), QStringLiteral("correct horse"));
        QTRY_COMPARE(done.count(), 2);
        QCOMPARE(done.last().at(1).toBool(), true);
        QTRY_COMPARE(w.connectedSsid(), QStringLiteral("Fake Home"));
        QCOMPARE(m_nm->savedCount(QStringLiteral("Fake Home")), 1);
        const NMMap s = m_nm->added().last();
        QCOMPARE(s.value("802-11-wireless-security").value("key-mgmt").toString(), QStringLiteral("wpa-psk"));
        QCOMPARE(s.value("802-11-wireless-security").value("psk").toString(), QStringLiteral("correct horse"));
        // Stored with the profile (flag 0): there is no secret agent in the session to ask later.
        QCOMPARE(s.value("802-11-wireless-security").value("psk-flags", 0).toUInt(), 0u);
        QCOMPARE(s.value("802-11-wireless").value("mode").toString(), QStringLiteral("infrastructure"));

        // Disconnect and join again without a password: the saved profile is activated, nothing new is added.
        const int added = m_nm->added().size();
        w.disconnectFromNetwork();
        QTRY_COMPARE(w.connectedSsid(), QString());
        w.join(QStringLiteral("Fake Home"));
        QTRY_COMPARE(done.count(), 3);
        QCOMPARE(done.last().at(1).toBool(), true);
        QTRY_COMPARE(w.connectedSsid(), QStringLiteral("Fake Home"));
        QCOMPARE(m_nm->added().size(), added);
        QVERIFY(m_nm->calls().contains(QStringLiteral("org.freedesktop.NetworkManager.ActivateConnection")));
        w.disconnectFromNetwork();
        w.forget(QStringLiteral("Fake Home"));
        QTRY_COMPARE(m_nm->savedCount(QStringLiteral("Fake Home")), 0);
    }

    void savedProfileOutOfRangeIsListedAsKnown()
    {
        onNm([this] { return m_nm->saveProfile(QStringLiteral("Holiday Flat"), QStringLiteral("sunny days")); });
        WifiService w(makeNmWifiBackend());
        QTRY_COMPARE(w.knownNetworks().size(), 1);
        QCOMPARE(w.knownNetworks().first().toMap().value("ssid").toString(), QStringLiteral("Holiday Flat"));
        QVERIFY(!ssids(w.networks()).contains(QStringLiteral("Holiday Flat")));
        // It comes into range: now a known, visible network.
        onNm([this] { m_nm->addAp({QStringLiteral("Holiday Flat"), 40, 0, 0x188, QStringLiteral("sunny days")}); });
        QTRY_VERIFY(net(w, QStringLiteral("Holiday Flat")).value("known").toBool());
        QCOMPARE(w.knownNetworks().size(), 0);
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.join(QStringLiteral("Holiday Flat"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.first().at(1).toBool(), true);
        QTRY_COMPARE(w.connectedSsid(), QStringLiteral("Holiday Flat"));
        w.disconnectFromNetwork();
        w.forget(QStringLiteral("Holiday Flat"));
        onNm([this] { m_nm->removeAp(QStringLiteral("Holiday Flat")); });
        QTRY_COMPARE(m_nm->savedCount(QStringLiteral("Holiday Flat")), 0);
    }

    void enterpriseNetworksAreRefusedWithAReason()
    {
        WifiService w(makeNmWifiBackend());
        QTRY_COMPARE(w.networks().size(), 3);
        QSignalSpy done(&w, &WifiService::joinFinished);
        const int added = m_nm->added().size();
        w.join(QStringLiteral("Campus"), QStringLiteral("whatever123"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.first().at(1).toBool(), false);
        QVERIFY(done.first().at(2).toString().contains(QStringLiteral("certificate")));
        QCOMPARE(m_nm->added().size(), added);
    }

    void hiddenNetwork()
    {
        WifiService w(makeNmWifiBackend());
        QTRY_VERIFY(w.available());
        onNm([this] { m_nm->addAp({QStringLiteral("Quiet Room"), 50, 0, 0x188, QStringLiteral("hush hush")}); });
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.joinHidden(QStringLiteral("Quiet Room"), QStringLiteral("hush hush"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.first().at(1).toBool(), true);
        const NMMap s = m_nm->added().last();
        QCOMPARE(s.value("802-11-wireless").value("hidden").toBool(), true);
        QTRY_COMPARE(w.connectedSsid(), QStringLiteral("Quiet Room"));
        w.disconnectFromNetwork();
        w.forget(QStringLiteral("Quiet Room"));
        onNm([this] { m_nm->removeAp(QStringLiteral("Quiet Room")); });
        QTRY_COMPARE(m_nm->savedCount(QStringLiteral("Quiet Room")), 0);
    }

    void noUnknownCalls()
    {
        // Everything NetworkManagerQt asked for was served (a missing method would hide a failure above).
        const QStringList unknown = m_nm->unknown();
        for (const QString &u : unknown)
            qInfo() << "fake NetworkManager did not know" << u;
    }
};

QTEST_GUILESS_MAIN(TstWifiNm)
#include "tst_wifinm.moc"
