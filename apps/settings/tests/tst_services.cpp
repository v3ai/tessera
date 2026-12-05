// SPDX-License-Identifier: GPL-3.0-or-later
#include "appcatalog.h"
#include "bluetoothservice.h"
#include "deeplink.h"
#include "displayservice.h"
#include "mobileservice.h"
#include "prefsstore.h"
#include "searchhistory.h"
#include "storageservice.h"
#include "systeminfo.h"
#include "timeservice.h"
#include "wifiservice.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTimeZone>
#include <QtTest>

using namespace settingsapp;

static void writeFile(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY2(f.open(QIODevice::WriteOnly), qPrintable(path));
    f.write(data);
}

class TstServices : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase() { PrefsStore::instance()->setMemoryOnly(true); }

    // ---- Wi-Fi (mock backend behind the same interface the NetworkManager one implements)
    void wifiListsConnectedFirst()
    {
        WifiService w(makeMockWifiBackend());
        QVERIFY(w.available());
        QCOMPARE(w.connectedSsid(), QString("Fernweh 5G"));
        const QVariantList nets = w.networks();
        QCOMPARE(nets.first().toMap().value("ssid").toString(), QString("Fernweh 5G"));
        for (int i = 2; i < nets.size(); ++i)   // the rest: strongest first
            QVERIFY(nets[i - 1].toMap().value("strength").toInt() >= nets[i].toMap().value("strength").toInt());
        QCOMPARE(w.knownNetworks().size(), 1);  // saved but out of range
        QCOMPARE(w.knownNetworks().first().toMap().value("ssid").toString(), QString("Office Mesh"));
    }

    void wifiJoinIgnoredWhileJoining()
    {
        WifiService w(makeMockWifiBackend());
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.join("Guest Access", "correct horse");
        w.join("Guest Access", "correct horse");   // double tap
        QTRY_COMPARE(done.count(), 1);
        QTest::qWait(700);
        QCOMPARE(done.count(), 1);
    }

    void wifiStaleSavedSecretFailsUntilANewOneIsGiven()
    {
        WifiService w(makeMockWifiBackend());
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.join("Atelier-5G");
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(!done.at(0).at(1).toBool());
        QCOMPARE(done.at(0).at(2).toString(), QString("Incorrect password"));
        w.join("Atelier-5G", "new-secret-1");
        QTRY_COMPARE(done.count(), 2);
        QVERIFY(done.at(1).at(1).toBool());
        QCOMPARE(w.connectedSsid(), QString("Atelier-5G"));
    }

    void wifiJoinNeedsAPasswordForNewSecuredNetworks()
    {
        WifiService w(makeMockWifiBackend());
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.join("Guest Access");                 // secured, never joined, no password
        QCOMPARE(w.joining(), QString("Guest Access"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.at(0).at(1).toBool(), false);
        QVERIFY(w.joining().isEmpty());
        QCOMPARE(w.lastError(), QString("Incorrect password"));

        done.clear();
        w.join("Guest Access", "wrong");
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.at(0).at(1).toBool(), false);

        done.clear();
        w.join("Guest Access", "correct horse");
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.at(0).at(1).toBool(), true);
        QCOMPARE(w.connectedSsid(), QString("Guest Access"));
        QVERIFY(w.lastError().isEmpty());
    }

    void wifiOpenAndKnownNetworksJoinWithoutPassword()
    {
        WifiService w(makeMockWifiBackend());
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.join("Cafe Lumen");
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.at(0).at(1).toBool());
        done.clear();
        w.join("Hexagon-2G");                   // known profile
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.at(0).at(1).toBool());
        QCOMPARE(w.connectedSsid(), QString("Hexagon-2G"));
    }

    void wifiForgetAndToggle()
    {
        WifiService w(makeMockWifiBackend());
        w.forget("Office Mesh");
        QCOMPARE(w.knownNetworks().size(), 0);
        w.forget("Fernweh 5G");                 // forgetting the current network disconnects it
        QVERIFY(w.connectedSsid().isEmpty());
        QVERIFY(w.networks().size() > 0);
        QSignalSpy spy(&w, &WifiService::changed);
        w.setEnabled(false);
        QVERIFY(spy.count() > 0);
        QVERIFY(!w.enabled());
        QCOMPARE(w.networks().size(), 0);
    }

    void wifiDetailsAutoJoinAndHiddenNetworks()
    {
        WifiService w(makeMockWifiBackend());
        const QVariantMap cur = w.details("Fernweh 5G");
        QCOMPARE(cur.value("ipv4Address").toString(), QString("192.168.178.42"));
        QCOMPARE(cur.value("configureIp").toString(), QString("Automatic"));
        QVERIFY(cur.value("autoJoin").toBool());
        QVERIFY(!w.details("Hexagon-2G").contains("ipv4Address"));    // not the current network
        w.setAutoJoin("Hexagon-2G", false);
        QVERIFY(!w.details("Hexagon-2G").value("autoJoin").toBool());
        // Every saved network, sorted by name, in range or not.
        QStringList known;
        for (const QVariant &v : w.known())
            known << v.toMap().value("ssid").toString();
        QCOMPARE(known, QStringList({"Atelier-5G", "Fernweh 5G", "Hexagon-2G", "Office Mesh"}));
        QSignalSpy done(&w, &WifiService::joinFinished);
        w.joinHidden("Nope", "whatever-1");
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(!done.at(0).at(1).toBool());
        w.joinHidden("Studio Hidden", "hidden-pass");
        QCOMPARE(w.joining(), QString("Studio Hidden"));
        QTRY_COMPARE(done.count(), 2);
        QVERIFY(done.at(1).at(1).toBool());
        QCOMPARE(w.connectedSsid(), QString("Studio Hidden"));
    }

    void wifiScanReportsProgress()
    {
        WifiService w(makeMockWifiBackend());
        QVERIFY(!w.scanning());
        w.scan();
        QVERIFY(w.scanning());
        QTRY_VERIFY_WITH_TIMEOUT(!w.scanning(), 3000);
    }

    // ---- Bluetooth
    void bluetoothPairMovesDeviceToMyDevices()
    {
        BluetoothService b(makeMockBluetoothBackend());
        QCOMPARE(b.myDevices().size(), 3);
        QCOMPARE(b.otherDevices().size(), 0);   // nothing nearby until discovery runs
        b.startDiscovery();
        QVERIFY(b.discovering());
        QCOMPARE(b.otherDevices().size(), 3);
        QSignalSpy done(&b, &BluetoothService::actionFinished);
        b.pair("BB:01");
        QCOMPARE(b.busyId(), QString("BB:01"));
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.at(0).at(2).toBool());
        QVERIFY(b.busyId().isEmpty());
        QCOMPARE(b.myDevices().size(), 4);
        QCOMPARE(b.otherDevices().size(), 2);
    }

    void bluetoothConnectUnpairAndToggle()
    {
        BluetoothService b(makeMockBluetoothBackend());
        QSignalSpy done(&b, &BluetoothService::actionFinished);
        b.connectDevice("AA:02");
        QTRY_COMPARE(done.count(), 1);
        bool connected = false;
        for (const QVariant &v : b.myDevices())
            if (v.toMap().value("id") == "AA:02")
                connected = v.toMap().value("connected").toBool();
        QVERIFY(connected);
        b.disconnectDevice("AA:02");
        b.unpair("AA:03");
        QCOMPARE(b.myDevices().size(), 2);
        b.setEnabled(false);
        QVERIFY(!b.enabled());
        QCOMPARE(b.myDevices().size(), 0);
        b.setEnabled(true);                     // turning it on starts a search
        QVERIFY(b.discovering());
    }

    void bluetoothDiscoverable()
    {
        BluetoothService b(makeMockBluetoothBackend());
        QSignalSpy changed(&b, &BluetoothService::changed);
        QVERIFY(!b.discoverable());
        b.setDiscoverable(true);
        QVERIFY(b.discoverable());
        QVERIFY(changed.count() > 0);
        b.setDiscoverable(false);
        QVERIFY(!b.discoverable());
    }

    // ---- Date & time (timedated behind TimeBackend; the mock records the calls)
    void timeServiceCallsAndRules()
    {
        TimeService t(makeMockTimeBackend());
        QVERIFY(t.available());
        QCOMPARE(t.timezone(), QString("Europe/Amsterdam"));
        QCOMPARE(t.timezoneCity(), QString("Amsterdam"));
        QVERIFY(t.ntp());
        QCOMPARE(t.clock().value("hour").toInt(), 10);

        // The network owns the clock while NTP is on: SetTime fails.
        QSignalSpy failed(&t, &TimeService::failed);
        t.setTimeOfDay(9, 15);
        QCOMPARE(failed.count(), 1);
        QCOMPARE(t.clock().value("hour").toInt(), 10);

        t.setNtp(false);
        QVERIFY(!t.ntp());
        t.setTimeOfDay(9, 15);
        QCOMPARE(t.clock().value("hour").toInt(), 9);
        QCOMPARE(t.clock().value("minute").toInt(), 15);
        t.setDate(2027, 2, 28);
        QCOMPARE(t.clock().value("year").toInt(), 2027);
        QCOMPARE(t.clock().value("day").toInt(), 28);
        QCOMPARE(t.clock().value("hour").toInt(), 9);          // date change keeps the time of day

        t.setTimezone("Europe/Lisbon");
        QCOMPARE(t.timezone(), QString("Europe/Lisbon"));
        QCOMPARE(t.clock().value("hour").toInt(), 8);          // same instant, one hour west
        t.setTimezone("Not/AZone");
        QCOMPARE(t.timezone(), QString("Europe/Lisbon"));
        QCOMPARE(failed.count(), 2);

        const QStringList calls = t.calls();
        QCOMPARE(calls.first(), QString("SetTime 2026-06-01T07:15:00Z"));
        QVERIFY(calls.contains("SetNTP false"));
        QVERIFY(calls.contains("SetTimezone Europe/Lisbon"));
    }

    // tessera-time-sync's state file: how and when the clock was last set from the network.
    void timeServiceReadsSyncState()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath("state");
        TimeService t(makeMockTimeBackend());
        t.setSyncStatePath(path);
        QCOMPARE(t.syncSource(), QString());                     // no file: not synced yet
        QVERIFY(!t.lastSync().isValid());
        QSignalSpy changed(&t, &TimeService::syncChanged);

        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("source=https\nepoch=1796000000\nzone=Europe/Lisbon\n");
        f.close();
        t.reloadSync();
        QCOMPARE(t.syncSource(), QString("https"));
        QCOMPARE(t.lastSync().toSecsSinceEpoch(), qint64(1796000000));
        QCOMPARE(t.networkZone(), QString("Europe/Lisbon"));
        QCOMPARE(changed.count(), 1);
        t.reloadSync();                                          // unchanged: no signal
        QCOMPARE(changed.count(), 1);

        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write("source=bogus\nepoch=abc\nzone=Not/AZone\n");  // garbage is ignored
        f.close();
        t.reloadSync();
        QCOMPARE(t.syncSource(), QString());
        QVERIFY(!t.lastSync().isValid());
        QCOMPARE(t.networkZone(), QString());
    }

    void timeZoneNamesAndSearch()
    {
        QCOMPARE(zoneCity("America/Argentina/Buenos_Aires"), QString("Buenos Aires"));
        QCOMPARE(zoneRegion("America/Argentina/Buenos_Aires"), QString("America, Argentina"));
        QCOMPARE(zoneOffsetText("Asia/Kolkata", QDateTime(QDate(2026, 1, 1), QTime(0, 0), QTimeZone::UTC)), QString("GMT+5:30"));
        QCOMPARE(zoneOffsetText("Europe/Lisbon", QDateTime(QDate(2026, 1, 1), QTime(0, 0), QTimeZone::UTC)), QString("GMT"));
        TimeService t(makeMockTimeBackend());
        const QVariantList lis = t.zones("Lis");
        QVERIFY(!lis.isEmpty());
        QCOMPARE(lis.first().toMap().value("id").toString(), QString("Europe/Lisbon"));
        QVERIFY(t.zones("Qwxz").isEmpty());
        for (const QVariant &z : t.zones(QString()))
            QVERIFY(!z.toMap().value("id").toString().startsWith("Etc/"));
    }

    void bluezNoiseIsIgnored()
    {
        QVERIFY(bluezChangeIsNoise({{"RSSI", -60}}, {}));
        QVERIFY(bluezChangeIsNoise({{"RSSI", -60}, {"TxPower", 4}}, {"ManufacturerData"}));
        QVERIFY(!bluezChangeIsNoise({{"RSSI", -60}, {"Connected", true}}, {}));
        QVERIFY(!bluezChangeIsNoise({{"Powered", true}}, {}));
        QVERIFY(!bluezChangeIsNoise({}, {"Alias"}));
    }

    // ---- Mobile (SIM PIN)
    void mobileSimPin()
    {
        MobileService m(makeMockModemBackend());
        QVERIFY(m.available() && m.simPresent());
        QVERIFY(!m.pinLockEnabled());
        QSignalSpy done(&m, &MobileService::operationFinished);
        m.setPinLock("0000", true);
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.at(0).at(1).toBool(), false);
        QCOMPARE(m.pinAttemptsLeft(), 2);
        QVERIFY(!m.pinLockEnabled());
        done.clear();
        m.setPinLock("1234", true);
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.at(0).at(1).toBool());
        QVERIFY(m.pinLockEnabled());
        QCOMPARE(m.pinAttemptsLeft(), 3);       // a correct PIN resets the counter
        done.clear();
        m.changePin("1234", "4321");
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.at(0).at(1).toBool());
        done.clear();
        m.setPinLock("1234", false);            // the old PIN no longer works
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(!done.at(0).at(1).toBool());
    }

    // Three wrong PINs block the SIM (PUK); the counter is reported, operations are serialised.
    void mobilePukAndBusy()
    {
        MobileService m(makeMockModemBackend());
        QCOMPARE(m.pinAttemptsLeft(), 3);
        QSignalSpy done(&m, &MobileService::operationFinished);
        m.setPinLock("0000", true);
        QVERIFY(m.busy());
        m.setPinLock("0000", true);             // double submit: ignored, uses no second attempt
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(!m.busy());
        QCOMPARE(m.pinAttemptsLeft(), 2);
        QCOMPARE(done.at(0).at(2).toString(), QString("Incorrect PIN"));
        m.setPinLock("0000", true);
        QTRY_COMPARE(done.count(), 2);
        QCOMPARE(m.pinAttemptsLeft(), 1);
        QVERIFY(!m.simBlocked());
        m.setPinLock("0000", true);
        QTRY_COMPARE(done.count(), 3);
        QVERIFY(m.simBlocked());
        QCOMPARE(done.at(2).at(2).toString(), QString("SIM blocked"));
        m.setPinLock("1234", true);             // even the right PIN no longer works
        QTRY_COMPARE(done.count(), 4);
        QVERIFY(!done.at(3).at(1).toBool());
        QVERIFY(!m.pinLockEnabled());
    }

    void simErrorNames()
    {
        const QString p = "org.freedesktop.ModemManager1.Error.MobileEquipment.";
        QCOMPARE(simErrorText(p + "IncorrectPassword"), QString("Incorrect PIN"));
        QCOMPARE(simErrorText(p + "SimPuk"), QString("SIM blocked"));
        QCOMPARE(simErrorText("org.freedesktop.ModemManager1.Error.Core.Retry"), QString("Try again"));
        QCOMPARE(simErrorText("org.freedesktop.ModemManager1.Error.Core.Unauthorized"), QString("Could not change the SIM"));
        QCOMPARE(simErrorText("org.freedesktop.DBus.Error.AccessDenied"), QString("Could not change the SIM"));
    }

    void mobileDataAndIdentity()
    {
        MobileService m(makeMockModemBackend());
        QVERIFY(m.dataEnabled());
        m.setDataEnabled(false);
        QVERIFY(!m.dataEnabled());
        QVERIFY(m.radioEnabled());              // Mobile Data off must not power the modem down (calls, SMS)
        QCOMPARE(m.imei().size(), 15);
        QVERIFY(!m.operatorName().isEmpty());
        QVERIFY(m.signal() > 0);
    }

    void modemRadioForAirplaneMode()
    {
        MobileService m(makeMockModemBackend());
        QSignalSpy changed(&m, &MobileService::changed);
        m.setRadioEnabled(false);
        QVERIFY(!m.radioEnabled());
        QVERIFY(m.dataEnabled());               // the data switch keeps its own state
        QCOMPARE(changed.count(), 1);
        m.setRadioEnabled(true);
        QVERIFY(m.radioEnabled());
    }

    // ---- Brightness through a fake sysfs backlight
    void brightnessWritesSysfs()
    {
        QTemporaryDir root;
        writeFile(root.filePath("panel/max_brightness"), "200\n");
        writeFile(root.filePath("panel/brightness"), "100\n");
        DisplayService d(makeSysfsBacklight(root.path(), /*useLogind*/ false));
        QVERIFY(d.available());
        QVERIFY(qAbs(d.brightness() - 0.5) < 0.01);
        d.setBrightness(0.8);
        QVERIFY(qAbs(d.brightness() - 0.8) < 0.01);   // the slider value is shown at once
        const auto raw = [&] {
            QFile f(root.filePath("panel/brightness"));
            return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed().toInt() : -1;
        };
        QTRY_COMPARE_WITH_TIMEOUT(raw(), 160, 2000);
        d.setBrightness(0.0);                          // never fully dark
        QTRY_VERIFY_WITH_TIMEOUT(raw() >= 5 && raw() < 160, 2000);
    }

    void brightnessWithoutBacklight()
    {
        QTemporaryDir root;
        DisplayService d(makeSysfsBacklight(root.path(), false));
        QVERIFY(!d.available());
        QCOMPARE(d.brightness(), 0.5);
    }

    // ---- System info
    void osReleaseParsing()
    {
        const auto m = SystemInfo::parseOsRelease("# comment\nNAME=\"postmarketOS\"\nVERSION_ID=v25.06\nPRETTY_NAME='postmarketOS v25.06'\n\nbad line\n");
        QCOMPARE(m.value("NAME"), QString("postmarketOS"));
        QCOMPARE(m.value("VERSION_ID"), QString("v25.06"));
        QCOMPARE(m.value("PRETTY_NAME"), QString("postmarketOS v25.06"));
        QVERIFY(!m.contains("bad line"));
    }

    void batteryFromPowerSupply()
    {
        QTemporaryDir root;
        writeFile(root.filePath("AC/type"), "Mains\n");
        writeFile(root.filePath("bat0/type"), "Battery\n");
        writeFile(root.filePath("bat0/capacity"), "63\n");
        writeFile(root.filePath("bat0/status"), "Charging\n");
        bool present = false, charging = false;
        int level = 0;
        SystemInfo::readBattery(root.path(), &present, &level, &charging);
        QVERIFY(present && charging);
        QCOMPARE(level, 63);
        QTemporaryDir empty;
        SystemInfo::readBattery(empty.path(), &present, &level, &charging);
        QVERIFY(!present);
    }

    void mockSystemInfoIsDeterministic()
    {
        qputenv("TESSERA_MOCK", "1");
        SystemInfo s;
        QCOMPARE(s.model(), QString("Reference Phone"));
        QCOMPARE(s.formatBytes(83500000000LL), QString("83.5 GB"));
        QCOMPARE(s.formatBytes(128000000000LL), QString("128 GB"));
        QCOMPARE(s.formatBytes(420000000), QString("420 MB"));
        QVERIFY(s.batteryPresent());
        QVERIFY(s.now().isValid());
    }

    // The model row: the shell's device profile, then the board's own name, never a fixed phone.
    void modelNameFallbacks()
    {
        const QString host = QStringLiteral("host");
        QCOMPARE(SystemInfo::modelName(QStringLiteral("Profile Phone"), QStringLiteral("DT Model"), QStringLiteral("DMI"), host),
                 QStringLiteral("Profile Phone"));
        QCOMPARE(SystemInfo::modelName(QString(), QStringLiteral("Vendor Board Rev 2") + QChar(0), QStringLiteral("DMI"), host),
                 QStringLiteral("Vendor Board Rev 2"));
        QCOMPARE(SystemInfo::modelName(QStringLiteral("  "), QString(QChar(0)), QStringLiteral("Laptop 13\n"), host),
                 QStringLiteral("Laptop 13"));
        QCOMPARE(SystemInfo::modelName(QString(), QString(), QString(), host), host);
        qputenv("TESSERA_MOCK", "1");
        qputenv("TESSERA_DEVICE_MODEL", "Profile Phone");
        SystemInfo s;
        QCOMPARE(s.model(), QStringLiteral("Profile Phone"));
        qunsetenv("TESSERA_DEVICE_MODEL");
    }

    // ---- App catalog and per-app notification preferences
    void catalogScansVisibleDesktopFiles()
    {
        QTemporaryDir dir;
        auto desktop = [&](const QString &id, const QString &extra) {
            writeFile(dir.filePath(id + ".desktop"), QByteArray("[Desktop Entry]\nType=Application\n") + extra.toUtf8());
        };
        desktop("org.t.Zeta", "Name=Zeta\n");
        desktop("org.t.Alpha", "Name=Alpha\n");
        desktop("org.t.Hidden", "Name=Hidden\nNoDisplay=true\n");
        desktop("org.tessera.Settings", "Name=Settings\n");
        desktop("org.t.Nameless", "");
        desktop("org.t.Comma", "Name=Foo, Bar\nName[xx]=Oops\n");        // a comma must not eat the name
        const QVariantList apps = AppCatalog::scan({dir.path()}, "org.tessera.Settings");
        QCOMPARE(apps.size(), 3);
        QCOMPARE(apps[1].toMap().value("name").toString(), QString("Foo, Bar"));
        QCOMPARE(apps[0].toMap().value("name").toString(), QString("Alpha"));
        QCOMPARE(apps[2].toMap().value("id").toString(), QString("org.t.Zeta"));
    }

    void catalogResolvesIconsAndMocksOnlyShippedApps()
    {
        QTemporaryDir dir;
        QDir().mkpath(dir.filePath("icons/hicolor/48x48/apps"));
        QDir().mkpath(dir.filePath("icons/hicolor/scalable/apps"));
        QDir().mkpath(dir.filePath("pixmaps"));
        writeFile(dir.filePath("icons/hicolor/48x48/apps/org.t.A.png"), "png");
        writeFile(dir.filePath("icons/hicolor/scalable/apps/org.t.A.svg"), "<svg/>");
        writeFile(dir.filePath("pixmaps/org.t.B.png"), "png");
        QCOMPARE(AppCatalog::resolveIcon("org.t.A", {dir.path()}), dir.filePath("icons/hicolor/scalable/apps/org.t.A.svg"));
        QCOMPARE(AppCatalog::resolveIcon("org.t.B", {dir.path()}), dir.filePath("pixmaps/org.t.B.png"));
        QCOMPARE(AppCatalog::resolveIcon("org.t.C", {dir.path()}), QString());
        QCOMPARE(AppCatalog::resolveIcon(dir.filePath("pixmaps/org.t.B.png"), {}), dir.filePath("pixmaps/org.t.B.png"));
        // Every mock id is an app this tree builds (its .desktop file is generated next to the binaries).
        const QStringList ids = AppCatalog::mockIds();
        QVERIFY(!ids.isEmpty());
        const QString built = QCoreApplication::applicationDirPath() + "/../share/applications/";
        for (const QString &id : ids)
            QVERIFY2(QFile::exists(built + id + ".desktop"), qPrintable(id));
        QVERIFY(!ids.contains("org.tessera.Mail"));
    }

    void storageCategoriesAndPerAppData()
    {
        QTemporaryDir home;
        writeFile(home.filePath("Pictures/a.jpg"), QByteArray(3000, 'x'));
        writeFile(home.filePath("DCIM/b.jpg"), QByteArray(2000, 'x'));
        writeFile(home.filePath("Music/c.ogg"), QByteArray(1500, 'x'));
        writeFile(home.filePath("Documents/d.txt"), QByteArray(700, 'x'));
        writeFile(home.filePath(".local/share/org.t.Notes/db"), QByteArray(400, 'x'));
        writeFile(home.filePath(".cache/Notes/thumbs"), QByteArray(100, 'x'));
        writeFile(home.filePath(".config/Other/x"), QByteArray(50, 'x'));
        StorageService::Input in;
        in.home = home.path();
        in.root = home.path();
        in.apps = {QVariantMap{{"id", "org.t.Notes"}, {"name", "Notes"}, {"icon", ""}},
                   QVariantMap{{"id", "org.t.Empty"}, {"name", "Empty"}, {"icon", ""}}};
        const StorageService::Result r = StorageService::compute(in);
        QVERIFY(r.total > 0);
        QHash<QString, qint64> cat;
        for (const QVariant &v : r.categories)
            cat.insert(v.toMap().value("id").toString(), v.toMap().value("bytes").toLongLong());
        QCOMPARE(cat.value("photos"), 5000);
        QCOMPARE(cat.value("media"), 1500);
        QCOMPARE(cat.value("documents"), 700);
        QCOMPARE(cat.value("apps"), 500);                 // both data folders of Notes
        QCOMPARE(r.apps.size(), 2);
        QCOMPARE(r.apps[0].toMap().value("name").toString(), QString("Notes"));   // largest first
        QCOMPARE(r.apps[0].toMap().value("bytes").toLongLong(), 500);
        QCOMPARE(StorageService::treeBytes(home.filePath("nothing")), 0);
    }

    void storageRefreshRunsOnAWorker()
    {
        QTemporaryDir home;
        writeFile(home.filePath("Videos/v.mp4"), QByteArray(1234, 'x'));
        StorageService s;
        StorageService::Input in;
        in.home = home.path();
        in.root = home.path();
        s.setInput(in);
        QSignalSpy changed(&s, &StorageService::changed);
        s.refresh();
        QVERIFY(!s.ready());
        QTRY_VERIFY(s.ready());
        QCOMPARE(s.categories().at(2).toMap().value("bytes").toLongLong(), 1234);   // media
    }

    void searchHistoryKeepsTheNewestSix()
    {
        QTemporaryDir dir;
        const QString file = dir.filePath("sub/search.json");
        {
            SearchHistory h;
            h.setFile(file);
            for (int i = 0; i < 8; ++i)
                h.add({{"title", QString("T%1").arg(i)}, {"panel", "display"}, {"rank", 3}});
            h.add({{"title", "T4"}, {"panel", "display"}});              // again: moves to the front
            QCOMPARE(h.recents().size(), 6);
            QCOMPARE(h.recents().at(0).toMap().value("title").toString(), QString("T4"));
            QCOMPARE(h.recents().at(1).toMap().value("title").toString(), QString("T7"));
            QVERIFY(!h.recents().at(1).toMap().contains("rank"));
            h.removeAt(1);
            QCOMPARE(h.recents().size(), 5);
        }
        SearchHistory again;
        again.setFile(file);                                             // persisted
        QCOMPARE(again.recents().size(), 5);
        again.clear();
        SearchHistory third;
        third.setFile(file);
        QCOMPARE(third.recents().size(), 0);
    }

    void deviceNameAndPowerOffInMockMode()
    {
        QCOMPARE(SystemInfo::hostnameFor("  Rhea's Phone (2) "), QString("rhea-s-phone-2"));
        QCOMPARE(SystemInfo::hostnameFor(QString(80, 'a')).size(), 63);
        qputenv("TESSERA_MOCK", "1");
        SystemInfo s;
        QSignalSpy named(&s, &SystemInfo::deviceNameChanged);
        QVERIFY(s.setDeviceName("Work Phone"));
        QCOMPARE(s.deviceName(), QString("Work Phone"));
        QCOMPARE(named.count(), 1);
        QVERIFY(!s.setDeviceName(""));
        QVERIFY(!s.powerOffRequested());
        s.powerOff();
        QVERIFY(s.powerOffRequested());
    }

    void notificationPrefsKeepDottedIdsWhole()
    {
        AppCatalog c;
        QVariantMap p = c.prefs("org.t.Mail");
        QVERIFY(p.value("allow").toBool() && p.value("banners").toBool() && p.value("sounds").toBool());
        c.setPref("org.t.Mail", "sounds", false);
        c.setPref("org.t.Notes", "allow", false);
        QVERIFY(!c.prefs("org.t.Mail").value("sounds").toBool());
        QVERIFY(c.prefs("org.t.Mail").value("banners").toBool());
        QVERIFY(!c.prefs("org.t.Notes").value("allow").toBool());
        // Stored as one map under one key (a dotted id as a path segment would nest objects).
        const QVariantMap all = PrefsStore::instance()->value("notifications.apps").toMap();
        QVERIFY(all.contains("org.t.Mail"));
        QVERIFY(!PrefsStore::instance()->document().contains("org"));
    }

    // ---- Deep links
    void deepLinkForms()
    {
        QCOMPARE(DeepLink::panelOf("tessera-settings://wifi"), QString("wifi"));
        QCOMPARE(DeepLink::panelOf("tessera-settings:bluetooth"), QString("bluetooth"));
        QCOMPARE(DeepLink::panelOf("tessera-settings:/display"), QString("display"));
        QCOMPARE(DeepLink::panelOf("TESSERA-SETTINGS://Battery/usage?x=1"), QString("battery"));
        QCOMPARE(DeepLink::panelOf("sound"), QString("sound"));
        QCOMPARE(DeepLink::panelOf("tessera-settings://"), QString());
        QCOMPARE(DeepLink::panelOf("tessera-settings://a b"), QString());
        QCOMPARE(DeepLink::panelFromArguments({"app", "--flag", "tessera-settings://about"}), QString("about"));
        QCOMPARE(DeepLink::panelFromArguments({"app", "https://example.org"}), QString());
    }

    void deepLinkRequestEmits()
    {
        qputenv("TESSERA_MOCK", "1");
        DeepLink d;
        QSignalSpy spy(&d, &DeepLink::panelRequested);
        d.request("tessera-settings://mobile");
        d.request("not a link");
        QCOMPARE(spy.count(), 1);
        QCOMPARE(spy.at(0).at(0).toString(), QString("mobile"));
    }
};

QTEST_GUILESS_MAIN(TstServices)
#include "tst_services.moc"
