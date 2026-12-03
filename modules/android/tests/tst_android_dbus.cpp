// SPDX-License-Identifier: GPL-3.0-or-later
// org.tessera.Android1 on a private bus: properties, methods (including the
// delayed InstallApk/RemoveApp replies), signals, and AndroidClient coping with
// the service being absent ("Android apps unavailable").
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QDBusVariant>
#include <QGuiApplication>
#include <QProcess>
#include <QSignalSpy>
#include <QTest>

#include "androidadaptor.h"
#include "androidclient.h"
#include "androidservice.h"
#include "appwindowmodel.h"
#include "mockandroidbackend.h"

static const QString kName = QStringLiteral("org.tessera.Android1");
static const QString kPath = QStringLiteral("/org/tessera/Android1");

// Listens to the service's signals as another process would.
class Listener : public QObject
{
    Q_OBJECT
public:
    QStringList states;
    QList<int> percents;
    int appsChanged = 0;
    int propsChanged = 0;
    bool listen(const QDBusConnection &c)
    {
        QDBusConnection conn = c;
        return conn.connect(QString(), kPath, kName, QStringLiteral("StateChanged"), this, SLOT(onState(QString)))
            && conn.connect(QString(), kPath, kName, QStringLiteral("SetupProgress"), this, SLOT(onProgress(int, QString)))
            && conn.connect(QString(), kPath, kName, QStringLiteral("AppsChanged"), this, SLOT(onApps()))
            && conn.connect(QString(), kPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                            QStringLiteral("PropertiesChanged"), this, SLOT(onProps(QString, QVariantMap, QStringList)));
    }
public Q_SLOTS:
    void onState(const QString &s) { states << s; }
    void onProgress(int p, const QString &) { percents << p; }
    void onApps() { ++appsChanged; }
    void onProps(const QString &iface, const QVariantMap &changed, const QStringList &)
    {
        if (iface == kName && changed.contains(QStringLiteral("State")))
            ++propsChanged;
        if (iface == kName && changed.contains(QStringLiteral("Enabled")))
            enabled << changed.value(QStringLiteral("Enabled")).toBool();
    }

public:
    QList<bool> enabled;
};

class TestAndroidDBus : public QObject
{
    Q_OBJECT

    QProcess m_daemon;
    QString m_address;
    AndroidService *m_service = nullptr;
    MockAndroidBackend *m_mock = nullptr;

    QDBusConnection client() const { return QDBusConnection::connectToBus(m_address, QStringLiteral("android-client")); }
    // Not QDBusInterface: its constructor introspects with a blocking call the
    // in-process server could only answer after a timeout.
    QDBusMessage call(const QString &method, const QVariantList &args = {}, const QString &iface = kName) const
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kName, kPath, iface, method);
        m.setArguments(args);
        return client().call(m, QDBus::BlockWithGui, 10000);
    }
    QString property(const QString &name) const
    {
        const QDBusMessage r = call(QStringLiteral("Get"), {kName, name}, QStringLiteral("org.freedesktop.DBus.Properties"));
        if (r.type() != QDBusMessage::ReplyMessage || r.arguments().isEmpty())
            return QStringLiteral("<error>");
        return qvariant_cast<QDBusVariant>(r.arguments().at(0)).variant().toString();
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(client().isConnected());
    }
    void cleanupTestCase()
    {
        delete m_service;
        QDBusConnection::disconnectFromBus(QStringLiteral("android-client"));
        QDBusConnection::disconnectFromBus(QStringLiteral("android-server"));
        QDBusConnection::disconnectFromBus(QStringLiteral("android-ui"));
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    // Runs first: the client side before anyone owns the name.
    void clientWithoutServiceIsUnavailable()
    {
        AndroidClient ui;
        ui.setConnection(QDBusConnection::connectToBus(m_address, QStringLiteral("android-ui")));
        QTest::qWait(100);
        QVERIFY(!ui.available());
        QCOMPARE(ui.state(), QString());
        QCOMPARE(ui.statusText(), QStringLiteral("Android apps unavailable"));
        QSignalSpy done(&ui, &AndroidClient::operationFinished);
        ui.installApk(QStringLiteral("/x/a.apk"));
        QCOMPARE(done.size(), 1);
        QVERIFY(!done.at(0).at(2).toBool());
        QCOMPARE(done.at(0).at(3).toString(), QStringLiteral("Android apps unavailable"));
        ui.startSession(); // harmless
    }

    void serviceRegisters()
    {
        m_mock = new MockAndroidBackend;
        m_mock->stepMs = 5;
        m_mock->bootMs = 30;
        m_service = new AndroidService(m_mock);
        m_service->setIdleStopMs(0);
        QDBusConnection server = QDBusConnection::connectToBus(m_address, QStringLiteral("android-server"));
        QVERIFY(m_service->registerOnBus(server));
        QVERIFY(m_service->onBus());
        QCOMPARE(property(QStringLiteral("State")), QStringLiteral("stopped"));
        QCOMPARE(property(QStringLiteral("Variant")), QStringLiteral("vanilla"));
    }

    void listAppsIsArrayOfTriples()
    {
        const QDBusMessage r = call(QStringLiteral("ListApps"));
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(r.signature(), QStringLiteral("a(sss)"));
        AndroidAppEntryList apps;
        qvariant_cast<QDBusArgument>(r.arguments().at(0)) >> apps;
        QCOMPARE(apps.size(), 4);
        QCOMPARE(apps.at(0).packageName, QStringLiteral("org.fdroid.fdroid"));
        QCOMPARE(apps.at(0).label, QStringLiteral("F-Droid"));
        QCOMPARE(apps.at(0).desktopId, QStringLiteral("waydroid.org.fdroid.fdroid"));
    }

    void sessionStartStopSignals()
    {
        Listener l;
        QVERIFY(l.listen(client()));
        QCOMPARE(call(QStringLiteral("StartSession")).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(l.states, QStringList({QStringLiteral("starting"), QStringLiteral("running")}));
        QCOMPARE(property(QStringLiteral("State")), QStringLiteral("running"));
        QTRY_COMPARE(l.propsChanged, 2);
        QCOMPARE(call(QStringLiteral("StopSession")).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(l.states.size(), 3);
        QCOMPARE(l.states.last(), QStringLiteral("stopped"));
    }

    void installAndRemoveReplyWhenDone()
    {
        Listener l;
        QVERIFY(l.listen(client()));
        // Stopped: InstallApk boots Android first and only then replies.
        QCOMPARE(m_service->state(), QStringLiteral("stopped"));
        QDBusReply<bool> ok = call(QStringLiteral("InstallApk"), {QStringLiteral("/home/user/Weather.apk")});
        const QDBusMessage r = call(QStringLiteral("InstallApk"), {QStringLiteral("/home/user/Radio.apk")});
        QVERIFY2(ok.isValid(), qPrintable(ok.error().message()));
        QVERIFY(ok.value());
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(r.signature(), QStringLiteral("bs"));
        QCOMPARE(r.arguments().at(0).toBool(), true);
        QCOMPARE(r.arguments().at(1).toString(), QStringLiteral("Installed Radio"));
        QCOMPARE(m_service->state(), QStringLiteral("running"));
        QTRY_VERIFY(l.appsChanged >= 2);

        const QDBusMessage bad = call(QStringLiteral("InstallApk"), {QStringLiteral("/home/user/notes.txt")});
        QCOMPARE(bad.arguments().at(0).toBool(), false);
        QCOMPARE(bad.arguments().at(1).toString(), QStringLiteral("No such APK: /home/user/notes.txt"));

        const QDBusMessage rm = call(QStringLiteral("RemoveApp"), {QStringLiteral("com.example.radio")});
        QCOMPARE(rm.arguments().at(0).toBool(), true);
        QCOMPARE(rm.arguments().at(1).toString(), QStringLiteral("Removed Radio"));
        const QDBusMessage rm2 = call(QStringLiteral("RemoveApp"), {QStringLiteral("not a package")});
        QCOMPARE(rm2.arguments().at(0).toBool(), false);
        m_service->stopSession();
    }

    void setupValidatesAndReportsProgress()
    {
        const QDBusMessage bad = call(QStringLiteral("Setup"), {QStringLiteral("deluxe")});
        QCOMPARE(bad.type(), QDBusMessage::ErrorMessage);
        QCOMPARE(bad.errorName(), QStringLiteral("org.freedesktop.DBus.Error.InvalidArgs"));

        m_service->mockReset(QStringLiteral("not-installed"));
        m_mock->stepMs = 5;
        Listener l;
        QVERIFY(l.listen(client()));
        QCOMPARE(call(QStringLiteral("Setup"), {QStringLiteral("gapps")}).type(), QDBusMessage::ReplyMessage);
        const QDBusMessage busy = call(QStringLiteral("Setup"), {QStringLiteral("gapps")});
        QCOMPARE(busy.errorName(), QStringLiteral("org.tessera.Android1.Error.Busy"));
        QTRY_COMPARE(property(QStringLiteral("State")), QStringLiteral("stopped"));
        QCOMPARE(property(QStringLiteral("Variant")), QStringLiteral("gapps"));
        QTRY_VERIFY(!l.percents.isEmpty() && l.percents.last() == 100);
        QCOMPARE(l.states.first(), QStringLiteral("installing"));

        m_service->mockReset(QStringLiteral("unsupported"));
        const QDBusMessage unsupported = call(QStringLiteral("Setup"), {QStringLiteral("vanilla")});
        QCOMPARE(unsupported.errorName(), QStringLiteral("org.tessera.Android1.Error.Unsupported"));
        m_service->mockReset(QStringLiteral("stopped"));
        m_mock->stepMs = 5;
        m_mock->bootMs = 30;
        m_service->setIdleStopMs(0);
    }

    // Settings turns Android apps off and on, and learns that "vanilla" needs no download.
    void enabledAndBundledOverTheBus()
    {
        QCOMPARE(property(QStringLiteral("Enabled")), QStringLiteral("true"));
        QCOMPARE(property(QStringLiteral("Bundled")), QStringLiteral("false"));
        m_mock->bundled = true;
        QCOMPARE(property(QStringLiteral("Bundled")), QStringLiteral("true"));
        m_mock->bundled = false;

        Listener l;
        QVERIFY(l.listen(client()));
        QCOMPARE(call(QStringLiteral("StartSession")).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(property(QStringLiteral("State")), QStringLiteral("running"));
        QCOMPARE(call(QStringLiteral("SetEnabled"), {false}).type(), QDBusMessage::ReplyMessage);
        QCOMPARE(property(QStringLiteral("Enabled")), QStringLiteral("false"));
        QTRY_COMPARE(property(QStringLiteral("State")), QStringLiteral("stopped")); // off stops Android
        QTRY_VERIFY(!l.enabled.isEmpty() && l.enabled.last() == false); // PropertiesChanged carries it
        // Off: nothing starts, operations are refused with the reason.
        QCOMPARE(call(QStringLiteral("StartSession")).type(), QDBusMessage::ReplyMessage);
        const QDBusMessage refused = call(QStringLiteral("InstallApk"), {QStringLiteral("/tmp/Maps.apk")});
        QCOMPARE(refused.arguments().value(0).toBool(), false);
        QCOMPARE(refused.arguments().value(1).toString(), QStringLiteral("Android apps are turned off in Settings"));
        QCOMPARE(property(QStringLiteral("State")), QStringLiteral("stopped"));
        QCOMPARE(call(QStringLiteral("SetEnabled"), {true}).type(), QDBusMessage::ReplyMessage);
        QCOMPARE(property(QStringLiteral("Enabled")), QStringLiteral("true"));
        QTRY_VERIFY(l.enabled.last() == true);
        QCOMPARE(call(QStringLiteral("StartSession")).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(property(QStringLiteral("State")), QStringLiteral("running"));
        QCOMPARE(call(QStringLiteral("StopSession")).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(property(QStringLiteral("State")), QStringLiteral("stopped"));
    }

    void clientFollowsService()
    {
        AndroidClient ui;
        ui.setConnection(QDBusConnection::connectToBus(m_address, QStringLiteral("android-ui")));
        QTRY_VERIFY(ui.available());
        QCOMPARE(ui.state(), QStringLiteral("stopped"));
        QCOMPARE(ui.variant(), QStringLiteral("vanilla"));
        QTRY_COMPARE(ui.apps().size(), m_service->appCount());
        QCOMPARE(ui.statusText(), QStringLiteral("Android is not running"));

        ui.startSession();
        QTRY_COMPARE(ui.state(), QStringLiteral("running"));
        QCOMPARE(ui.statusText(), QStringLiteral("Android is running"));

        QSignalSpy done(&ui, &AndroidClient::operationFinished);
        ui.installApk(QStringLiteral("/x/Clock.apk"));
        QTRY_COMPARE(done.size(), 1);
        QVERIFY(done.at(0).at(2).toBool());
        QCOMPARE(done.at(0).at(3).toString(), QStringLiteral("Installed Clock"));
        QTRY_COMPARE(ui.apps().size(), m_service->appCount());

        // The service goes away (shell restarting): back to unavailable.
        m_service->unregisterFromBus();
        QTRY_VERIFY(!ui.available());
        QCOMPARE(ui.statusText(), QStringLiteral("Android apps unavailable"));
        QVERIFY(ui.apps().isEmpty());
        // ...and comes back.
        QVERIFY(m_service->registerOnBus(QDBusConnection::connectToBus(m_address, QStringLiteral("android-server"))));
        QTRY_VERIFY(ui.available());
        QCOMPARE(ui.state(), QStringLiteral("running"));
        m_service->stopSession();
        QTRY_COMPARE(ui.state(), QStringLiteral("stopped"));
        AppWindowModel::instance()->closeAll();
    }
};

QTEST_MAIN(TestAndroidDBus)
#include "tst_android_dbus.moc"
