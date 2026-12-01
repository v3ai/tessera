// SPDX-License-Identifier: GPL-3.0-or-later
// Network and Bluetooth: list models, facades on the mock backends (switches,
// airplane mode restore, join with password, forget, scan, pairing flow).
#include <QAbstractItemModelTester>
#include <QJSEngine>
#include <QSettings>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTest>

#include "accesspointmodel.h"
#include "bluetooth.h"
#include "bluetoothbackend.h"
#include "devicemodel.h"
#include "network.h"
#include "networkbackend.h"
#include "nmnetwork.h"
#include "session.h"
#ifdef TESSERA_HAVE_NETWORKMANAGERQT
#include <NetworkManagerQt/ActiveConnection>
#endif

namespace {
AccessPointInfo ap(const QString &ssid, qreal strength, bool secured = true, bool known = false, bool connected = false)
{
    AccessPointInfo a;
    a.ssid = ssid;
    a.strength = strength;
    a.secured = secured;
    a.known = known;
    a.connected = connected;
    return a;
}
BtDeviceInfo dev(const QString &name, const QString &addr, bool paired, bool connected = false, int rssi = 0)
{
    BtDeviceInfo d;
    d.name = name;
    d.address = addr;
    d.type = QStringLiteral("other");
    d.paired = paired;
    d.connected = connected;
    d.rssi = rssi;
    return d;
}
QStringList ssids(const AccessPointModel &m)
{
    QStringList l;
    for (int i = 0; i < m.rowCount(); ++i)
        l << m.data(m.index(i), AccessPointModel::SsidRole).toString();
    return l;
}
} // namespace

class TstConnectivity : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void initTestCase()
    {
        qputenv("TESSERA_MOCK", "1");
        QStandardPaths::setTestModeEnabled(true); // airplane state is written under a throwaway config dir
    }

    // ---------------------------------------------------------------- models
    void accessPointModelSortsAndDedups()
    {
        AccessPointModel m;
        QAbstractItemModelTester tester(&m);
        m.setAccessPoints({ap("B", 0.4), ap("A", 0.9), ap("", 1.0), ap("B", 0.7), ap("C", 0.2, true, true, true)});
        QCOMPARE(ssids(m), (QStringList{"C", "A", "B"})); // connected first, then strongest; hidden dropped
        QCOMPARE(m.data(m.index(2), AccessPointModel::StrengthRole).toDouble(), 0.7);
    }

    void accessPointModelUpdatesInPlace()
    {
        AccessPointModel m;
        QAbstractItemModelTester tester(&m);
        m.setAccessPoints({ap("A", 0.9), ap("B", 0.5), ap("C", 0.3)});
        QSignalSpy ins(&m, &QAbstractItemModel::rowsInserted);
        QSignalSpy rem(&m, &QAbstractItemModel::rowsRemoved);
        QSignalSpy mov(&m, &QAbstractItemModel::rowsMoved);
        QSignalSpy chg(&m, &QAbstractItemModel::dataChanged);
        QSignalSpy cnt(&m, &AccessPointModel::countChanged);

        m.setAccessPoints({ap("A", 0.9), ap("B", 0.5), ap("C", 0.3)}); // identical: silent
        QCOMPARE(ins.size() + rem.size() + mov.size() + chg.size(), 0);

        m.setAccessPoints({ap("A", 0.9), ap("B", 0.45), ap("C", 0.3)}); // strength jitter: one dataChanged
        QCOMPARE(chg.size(), 1);
        QCOMPARE(mov.size(), 0);

        m.setAccessPoints({ap("C", 0.95), ap("A", 0.9), ap("B", 0.45)}); // C overtakes: a move, not a reset
        QVERIFY(mov.size() >= 1);
        QCOMPARE(ssids(m), (QStringList{"C", "A", "B"}));

        m.setAccessPoints({ap("C", 0.95), ap("D", 0.6)}); // A, B gone, D new
        QCOMPARE(ssids(m), (QStringList{"C", "D"}));
        QVERIFY(rem.size() >= 1);
        QVERIFY(ins.size() >= 1);
        QCOMPARE(cnt.size(), 1); // 3 -> 2
        QCOMPARE(m.get(1).value("ssid").toString(), QString("D"));
    }

    void deviceModelOrdersConnectedPairedNearby()
    {
        DeviceModel m;
        QAbstractItemModelTester tester(&m);
        m.setDevices({dev("Zed", "01", false, false, -40), dev("Beta", "02", true), dev("Alpha", "03", true), dev("Gamma", "04", true, true),
                      dev("Yak", "05", false, false, -70)});
        QStringList names;
        for (int i = 0; i < m.rowCount(); ++i)
            names << m.get(i).value("name").toString();
        QCOMPARE(names, (QStringList{"Gamma", "Alpha", "Beta", "Zed", "Yak"}));
        QCOMPARE(m.indexOf("04"), 0);
        QCOMPARE(m.indexOf("nope"), -1);
    }

    // --------------------------------------------------------------- network
    void networkSwitchesAndAirplane()
    {
        auto *be = new MockNetworkBackend;
        auto *bt = new MockBluetoothBackend;
        Network *n = Network::instance();
        Bluetooth *b = Bluetooth::instance();
        n->setBackend(be);
        b->setBackend(bt);
        QCOMPARE(n->backend(), QString("mock"));
        QVERIFY(n->wifiEnabled() && n->wifiConnected() && n->cellularEnabled());
        QCOMPARE(n->wifiSsid(), QString("Home Network"));
        QVERIFY(b->enabled());
        QVERIFY(n->accessPointModel()->count() >= 3);

        // Cellular data off with Wi-Fi staying on.
        n->setCellularEnabled(false);
        QVERIFY(!n->cellularEnabled());
        QVERIFY(n->wifiEnabled());
        n->setCellularEnabled(true);

        // Airplane mode: everything off, then back to exactly what it was.
        n->setWifiEnabled(false); // user had Wi-Fi off before airplane mode
        n->setAirplaneMode(true);
        QVERIFY(n->airplaneMode());
        QVERIFY(!n->wifiEnabled() && !n->cellularEnabled() && !b->enabled());
        QVERIFY(!n->wifiConnected());
        QCOMPARE(n->accessPointModel()->count(), 0);
        n->setAirplaneMode(false);
        QVERIFY(!n->airplaneMode());
        QVERIFY(!n->wifiEnabled()); // was off before: stays off
        QVERIFY(n->cellularEnabled());
        QVERIFY(b->enabled());

        // And the all-on case reconnects to the remembered network.
        n->setWifiEnabled(true);
        QVERIFY(n->wifiConnected());
        n->setAirplaneMode(true);
        QVERIFY(!n->wifiEnabled());
        // Wi-Fi switched on during airplane mode (allowed) survives leaving it.
        n->setWifiEnabled(true);
        n->setAirplaneMode(false);
        QVERIFY(n->wifiEnabled() && n->wifiConnected() && b->enabled() && n->cellularEnabled());
    }

    void networkJoinForgetAndScan()
    {
        auto *be = new MockNetworkBackend;
        Network *n = Network::instance();
        n->setBackend(be);
        be->setPassword("Neighbour 5G", "hunter22");

        QSignalSpy fin(n, &Network::connectFinished);
        // Wrong password: stays on the old network, error is reported.
        QVERIFY(n->connectToNetwork("Neighbour 5G", "wrong"));
        QCOMPARE(fin.size(), 1);
        QCOMPARE(fin.last().at(1).toBool(), false);
        QCOMPARE(n->lastError(), QString("Incorrect password"));
        QCOMPARE(n->wifiSsid(), QString("Home Network"));
        QVERIFY(n->connectingSsid().isEmpty());

        // Right password: joins, becomes known, model reflects it.
        QVERIFY(n->connectToNetwork("Neighbour 5G", "hunter22"));
        QCOMPARE(fin.last().at(1).toBool(), true);
        QVERIFY(n->lastError().isEmpty());
        QCOMPARE(n->wifiSsid(), QString("Neighbour 5G"));
        QCOMPARE(n->accessPointModel()->get(0).value("ssid").toString(), QString("Neighbour 5G")); // connected sorts first
        QVERIFY(n->accessPointModel()->get(0).value("known").toBool());

        // Open network needs no password.
        QVERIFY(n->connectToNetwork("Cafe Guest"));
        QCOMPARE(n->wifiSsid(), QString("Cafe Guest"));

        // Forget a known network: no longer known; forgetting the connected one disconnects.
        n->forget("Cafe Guest");
        QVERIFY(!n->wifiConnected());
        for (const QVariant &v : n->accessPoints())
            if (v.toMap().value("ssid") == "Cafe Guest")
                QVERIFY(!v.toMap().value("known").toBool());

        // wifiConnected = true rejoins a known network (not an unknown secured one).
        n->setWifiConnected(true);
        QVERIFY(n->wifiConnected());
        n->setWifiConnected(false);
        QVERIFY(!n->wifiConnected());

        // Can't join with Wi-Fi off.
        n->setWifiEnabled(false);
        QVERIFY(!n->connectToNetwork("Home Network"));
        n->setWifiEnabled(true);

        // Scan: flag up until the backend says done.
        QSignalSpy sc(n, &Network::scanningChanged);
        n->scan();
        QVERIFY(n->scanning());
        QCOMPARE(be->scanCount(), 1);
        QTRY_VERIFY(!n->scanning());
        QCOMPARE(sc.size(), 2);
    }

    void networkJoinCallback()
    {
        auto *be = new MockNetworkBackend;
        Network *n = Network::instance();
        n->setBackend(be);
        QJSEngine js;
        QJSValue cb = js.evaluate("(function(ok, err) { res = [ok, err]; })");
        QVERIFY(n->connectToNetwork("Neighbour 5G", "", cb)); // secured + unknown + empty password
        QCOMPARE(js.globalObject().property("res").property(0).toBool(), false);
        QCOMPARE(js.globalObject().property("res").property(1).toString(), QString("Incorrect password"));
        QVERIFY(n->connectToNetwork("Cafe Guest", "", cb));
        QCOMPARE(js.globalObject().property("res").property(0).toBool(), true);
    }

    void networkWithoutService()
    {
        // A backend that is not available: facade is inert, never crashes.
        class Dead : public MockNetworkBackend
        {
        public:
            bool available() const override { return false; }
        };
        auto *be = new Dead;
        Network *n = Network::instance();
        n->setBackend(be);
        QVERIFY(!n->available());
        QVERIFY(!n->connectToNetwork("Home Network"));
        n->setBackend(new MockNetworkBackend); // back to normal for the other tests
        QVERIFY(n->available());
    }

    // ------------------------------------------------------------- bluetooth
    void bluetoothPowerConnect()
    {
        auto *be = new MockBluetoothBackend;
        Bluetooth *b = Bluetooth::instance();
        b->setBackend(be);
        QVERIFY(b->available() && b->enabled());
        QVERIFY(!b->connected());
        QCOMPARE(b->deviceModel()->count(), 2);

        b->connectDevice("00:11:22:33:44:55");
        QVERIFY(b->connected());
        QCOMPARE(b->deviceModel()->get(0).value("name").toString(), QString("Earbuds")); // connected first
        b->disconnectDevice("00:11:22:33:44:55");
        QVERIFY(!b->connected());

        b->connectDevice("00:11:22:33:44:55");
        b->setEnabled(false);
        QVERIFY(!b->enabled() && !b->connected());
        b->connectDevice("00:11:22:33:44:55"); // off: refused
        QVERIFY(!b->connected());
        QVERIFY(!b->lastError().isEmpty());
        b->setEnabled(true);
        QVERIFY(b->enabled());
    }

    void bluetoothDiscoveryAndPairing()
    {
        auto *be = new MockBluetoothBackend;
        Bluetooth *b = Bluetooth::instance();
        b->setBackend(be);
        QJSEngine js;
        QJSValue cb = js.evaluate("(function(ok, err) { pres = [ok, err]; })");

        b->startDiscovery();
        QVERIFY(b->discovering());
        QTRY_COMPARE(b->deviceModel()->count(), 5); // 2 paired + 3 nearby trickle in
        QCOMPARE(b->deviceModel()->get(2).value("name").toString(), QString("Desk Keyboard")); // strongest nearby first

        // Reject the passkey: not paired.
        QSignalSpy req(b, &Bluetooth::pairingRequested);
        b->pair("AA:BB:CC:00:00:01", cb);
        QCOMPARE(req.size(), 1);
        QCOMPARE(b->pairingAddress(), QString("AA:BB:CC:00:00:01"));
        QCOMPARE(b->pairingPasskey(), QString("123456"));
        QVERIFY(b->deviceModel()->get(b->deviceModel()->indexOf("AA:BB:CC:00:00:01")).value("connecting").toBool());
        b->confirmPairing(false);
        QVERIFY(b->pairingAddress().isEmpty());
        QCOMPARE(js.globalObject().property("pres").property(0).toBool(), false);
        QVERIFY(!b->deviceModel()->get(b->deviceModel()->indexOf("AA:BB:CC:00:00:01")).value("paired").toBool());

        // Accept: paired and connected.
        b->pair("AA:BB:CC:00:00:01", cb);
        b->confirmPairing(true);
        QCOMPARE(js.globalObject().property("pres").property(0).toBool(), true);
        const QVariantMap kb = b->deviceModel()->get(b->deviceModel()->indexOf("AA:BB:CC:00:00:01"));
        QVERIFY(kb.value("paired").toBool() && kb.value("connected").toBool());
        QCOMPARE(b->deviceModel()->indexOf("AA:BB:CC:00:00:01"), 0); // connected sorts first

        // Cancel from the UI side.
        b->pair("AA:BB:CC:00:00:02", cb);
        b->cancelPairing();
        QCOMPARE(js.globalObject().property("pres").property(0).toBool(), false);

        // Forget removes pairing; a device in range stays listed as nearby while scanning.
        b->forget("AA:BB:CC:00:00:01");
        QVERIFY(!b->deviceModel()->get(b->deviceModel()->indexOf("AA:BB:CC:00:00:01")).value("paired").toBool());
        b->forget("66:77:88:99:AA:BB"); // out of range: gone
        QCOMPARE(b->deviceModel()->indexOf("66:77:88:99:AA:BB"), -1);

        // Stopping the scan hides unpaired devices.
        b->stopDiscovery();
        QVERIFY(!b->discovering());
        QCOMPARE(b->deviceModel()->indexOf("AA:BB:CC:00:00:03"), -1);
    }

    // ------------------------------------------------- persistence / robustness
    void airplaneModeSurvivesRestart()
    {
        const QString conf = Session::instance()->configDir() + QStringLiteral("/connectivity.conf");
        QFile::remove(conf);
        auto *be = new MockNetworkBackend;
        auto *bt = new MockBluetoothBackend;
        Network *n = Network::instance();
        Bluetooth *b = Bluetooth::instance();
        n->setBackend(be);
        b->setBackend(bt);
        n->setAirplaneMode(false);
        QVERIFY(n->wifiEnabled() && n->cellularEnabled() && b->enabled());

        n->setAirplaneMode(true);
        QVERIFY(QFile::exists(conf));
        const auto perm = QFile::permissions(conf);
        QVERIFY(perm & QFileDevice::ReadOwner);
        QVERIFY(!(perm & (QFileDevice::ReadGroup | QFileDevice::WriteGroup | QFileDevice::ReadOther | QFileDevice::WriteOther)));

        // "Restart": a fresh backend whose radios came up, and the flag lost from memory.
        n->setAirplaneMode(false); // clears the file too, so write the on-state by hand below
        {
            QSettings st(conf, QSettings::IniFormat);
            st.setValue("airplane/on", true);
            st.setValue("airplane/wifi", true);
            st.setValue("airplane/wwan", true);
            st.setValue("airplane/bluetooth", true);
        }
        n->setBackend(new MockNetworkBackend);
        b->setBackend(new MockBluetoothBackend);
        QVERIFY(!n->airplaneMode());
        n->reloadPersisted();
        QVERIFY(n->airplaneMode());
        QVERIFY(!n->wifiEnabled() && !n->cellularEnabled() && !b->enabled()); // radios forced off again
        QCOMPARE(n->accessPointModel()->count(), 0);

        // Leaving airplane mode brings back what was on before the restart.
        n->setAirplaneMode(false);
        QVERIFY(n->wifiEnabled() && n->wifiConnected() && n->cellularEnabled() && b->enabled());
        QSettings after(conf, QSettings::IniFormat);
        QVERIFY(!after.value("airplane/on").toBool());
        QFile::remove(conf);
    }

    void wifiConnectedPicksStrongestKnown()
    {
        auto *be = new MockNetworkBackend;
        Network *n = Network::instance();
        n->setBackend(be);
        n->setAirplaneMode(false);
        n->setWifiEnabled(true);
        n->disconnectWifi();
        QVERIFY(!n->wifiConnected());
        // Mock list: connected-first/strongest-first model; the join must land on the strongest
        // known-or-open entry that is not secured-unknown.
        qreal best = -1;
        QString want;
        for (const AccessPointInfo &a : n->accessPointModel()->all())
            if ((a.known || !a.secured) && a.strength > best) {
                best = a.strength;
                want = a.ssid;
            }
        QVERIFY(!want.isEmpty());
        n->setWifiConnected(true);
        QTRY_VERIFY(n->wifiConnected());
        QCOMPARE(n->wifiSsid(), want);
    }

    void secondPairIsRefusedNotDropped()
    {
        auto *be = new MockBluetoothBackend;
        Bluetooth *b = Bluetooth::instance();
        b->setBackend(be);
        b->startDiscovery();
        QTRY_VERIFY(b->deviceModel()->count() >= 5);
        QJSEngine js;
        QJSValue first = js.evaluate("(function(ok, err) { r1 = [ok, err]; })");
        QJSValue second = js.evaluate("(function(ok, err) { r2 = [ok, err]; })");
        b->pair("AA:BB:CC:00:00:01", first);
        b->pair("AA:BB:CC:00:00:02", second); // while the first is awaiting confirmation
        QCOMPARE(js.globalObject().property("r2").property(0).toBool(), false);
        QVERIFY(!js.globalObject().property("r2").property(1).toString().isEmpty());
        QVERIFY(js.globalObject().property("r1").isUndefined()); // first still pending
        QCOMPARE(b->pairingAddress(), QString("AA:BB:CC:00:00:01"));
        b->confirmPairing(true);
        QCOMPARE(js.globalObject().property("r1").property(0).toBool(), true);
        b->stopDiscovery();
    }

    void discoveryRetriesOnceThenStops()
    {
        class Stubborn : public MockBluetoothBackend
        {
        public:
            using MockBluetoothBackend::MockBluetoothBackend;
            int starts = 0;
            void startDiscovery() override { ++starts; } // never starts: adapter busy
            void poke() { Q_EMIT changed(); }
        };
        auto *be = new Stubborn;
        Bluetooth *b = Bluetooth::instance();
        b->setBackend(be);
        QVERIFY(b->enabled());
        b->startDiscovery();
        QCOMPARE(be->starts, 1);
        for (int i = 0; i < 5; ++i)
            be->poke(); // snapshots keep arriving
        QCOMPARE(be->starts, 2); // exactly one retry
        b->stopDiscovery();
        b->setBackend(new MockBluetoothBackend);
    }

#ifdef TESSERA_HAVE_NETWORKMANAGERQT
    void activationOutcomeClassification()
    {
        using AC = NetworkManager::ActiveConnection;
        QVERIFY(NmNetworkBackend::classifyActivation(AC::Activated, AC::None).ok);
        QVERIFY(!NmNetworkBackend::classifyActivation(AC::Activating, AC::None).finished);
        const auto pw = NmNetworkBackend::classifyActivation(AC::Deactivated, AC::NoSecrets);
        QVERIFY(pw.finished && !pw.ok);
        QCOMPARE(pw.error, QString("Incorrect password"));
        const auto gone = NmNetworkBackend::classifyActivation(AC::Deactivating, AC::ConnectTimeout);
        QVERIFY(gone.finished && !gone.ok);
        QCOMPARE(gone.error, QString("Could not connect"));
        // Already failed when we first look (no reason known): finishes at once, not after 45 s.
        QVERIFY(NmNetworkBackend::classifyActivation(AC::Deactivated, AC::UknownReason).finished);
    }

    void cellularDataNeedsProfile()
    {
        QVERIFY(!NmNetworkBackend::cellularDataState(false, false)); // no GSM profile: off, not "on"
        QVERIFY(!NmNetworkBackend::cellularDataState(false, true));
        QVERIFY(!NmNetworkBackend::cellularDataState(true, false));
        QVERIFY(NmNetworkBackend::cellularDataState(true, true));
    }

    void newGsmProfileHasAutoApn()
    {
        const auto m = NmNetworkBackend::newGsmConnection();
        QCOMPARE(m.value("connection").value("type").toString(), QString("gsm"));
        QVERIFY(m.contains("gsm"));
        QVERIFY(m.value("gsm").value("apn").toString().isEmpty());
        QVERIFY(m.value("connection").value("autoconnect", true).toBool()); // NM omits the default (true)
    }
#endif

    void wiredBookkeepingSurvivesObjectRecreation()
    {
        // NM restart / network reappearing: a new object (possibly at the same address) must be wired again.
        NmNetworkBackend be;
        auto *a = new QObject;
        QVERIFY(be.claimWired(a));
        QVERIFY(!be.claimWired(a));
        delete a;
        for (int i = 0; i < 20; ++i) {
            auto *b = new QObject;
            QVERIFY(be.claimWired(b));
            delete b;
        }
    }

    void bluetoothUnavailable()
    {
        auto *be = new MockBluetoothBackend;
        Bluetooth *b = Bluetooth::instance();
        b->setBackend(be);
        be->setAvailable(false);
        QVERIFY(!b->available() && !b->enabled());
        b->setEnabled(true); // inert
        QVERIFY(!b->enabled());
        QJSEngine js;
        b->pair("x", js.evaluate("(function(ok, err) { r = ok; })"));
        QCOMPARE(js.globalObject().property("r").toBool(), false);
        be->setAvailable(true);
        b->setBackend(new MockBluetoothBackend); // restore a sane state
    }
};

QTEST_MAIN(TstConnectivity)
#include "tst_connectivity.moc"
