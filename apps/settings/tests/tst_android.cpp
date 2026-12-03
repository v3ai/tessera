// SPDX-License-Identifier: GPL-3.0-or-later
// AndroidService: the mock, and the org.tessera.Android1 client against a fake service on a private
// session bus (its own dbus-daemon), including the service being absent, appearing and leaving.
#include "androidservice.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QProcess>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QtTest>

using namespace settingsapp;

struct FakeApp {
    QString package, label, desktopId;
};
Q_DECLARE_METATYPE(FakeApp)
QDBusArgument &operator<<(QDBusArgument &a, const FakeApp &app)
{
    a.beginStructure();
    a << app.package << app.label << app.desktopId;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, FakeApp &app)
{
    a.beginStructure();
    a >> app.package >> app.label >> app.desktopId;
    a.endStructure();
    return a;
}

// org.tessera.Android1 as modules/android exports it (interface from the task brief).
class FakeAndroid : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Android1")
    Q_PROPERTY(QString State READ state)
    Q_PROPERTY(QString Variant READ variant)
    Q_PROPERTY(QString Error READ error)
    Q_PROPERTY(bool Enabled READ enabled)
    Q_PROPERTY(bool Bundled READ bundled)
public:
    explicit FakeAndroid(QDBusConnection bus)
        : m_bus(bus)
    {
    }
    QString state() const { return m_state; }
    QString variant() const { return m_variant; }
    QString error() const { return m_error; }
    bool enabled() const { return m_enabled; }
    bool bundled() const { return m_bundled; }
    bool m_enabled = true;
    bool m_bundled = true;
    // Like the shell: StateChanged first, then PropertiesChanged with State and Error.
    void fail(const QString &why)
    {
        m_error = why;
        m_state = QStringLiteral("error");
        emitSignal(QStringLiteral("StateChanged"), {m_state});
        propsChanged({{QStringLiteral("State"), m_state}, {QStringLiteral("Error"), why}});
    }

    QStringList calls;
    QList<FakeApp> apps{{"org.fdroid.fdroid", "F-Droid", "waydroid.org.fdroid.fdroid.desktop"},
                        {"net.example.atlas", "Atlas", "waydroid.net.example.atlas.desktop"}};
    bool refuseRemove = false;

    void setState(const QString &s)
    {
        m_state = s;
        emitSignal(QStringLiteral("StateChanged"), {s});
        propsChanged({{QStringLiteral("State"), s}});
    }
    void setVariant(const QString &v)
    {
        m_variant = v;
        propsChanged({{QStringLiteral("Variant"), v}});
    }
    void progress(int p, const QString &msg) { emitSignal(QStringLiteral("SetupProgress"), {p, msg}); }
    void appsChanged() { emitSignal(QStringLiteral("AppsChanged"), {}); }

public Q_SLOTS:
    Q_SCRIPTABLE void Setup(const QString &variant) { calls << "Setup " + variant; }
    Q_SCRIPTABLE bool InstallApk(const QString &path, QString &message)
    {
        calls << "InstallApk " + path;
        message = QStringLiteral("installed");
        return true;
    }
    Q_SCRIPTABLE bool RemoveApp(const QString &package, QString &message)
    {
        calls << "RemoveApp " + package;
        if (refuseRemove) {
            message = QStringLiteral("Android is busy");
            return false;
        }
        apps.erase(std::remove_if(apps.begin(), apps.end(), [&](const FakeApp &a) { return a.package == package; }), apps.end());
        appsChanged();
        return true;
    }
    Q_SCRIPTABLE void StartSession()
    {
        calls << QStringLiteral("StartSession");
        if (m_enabled)
            setState(QStringLiteral("running"));
    }
    Q_SCRIPTABLE void SetEnabled(bool on)
    {
        calls << QStringLiteral("SetEnabled %1").arg(on ? "true" : "false");
        m_enabled = on;
        if (!on && m_state == QLatin1String("running"))
            setState(QStringLiteral("stopped"));
        propsChanged({{QStringLiteral("Enabled"), on}});
    }
    Q_SCRIPTABLE void StopSession()
    {
        calls << QStringLiteral("StopSession");
        setState(QStringLiteral("stopped"));
    }
    Q_SCRIPTABLE QList<FakeApp> ListApps()
    {
        calls << QStringLiteral("ListApps");
        return apps;
    }

private:
    void emitSignal(const QString &name, const QVariantList &args)
    {
        QDBusMessage s = QDBusMessage::createSignal(QStringLiteral("/org/tessera/Android1"), QStringLiteral("org.tessera.Android1"), name);
        s.setArguments(args);
        m_bus.send(s);
    }
    void propsChanged(const QVariantMap &m)
    {
        QDBusMessage s = QDBusMessage::createSignal(QStringLiteral("/org/tessera/Android1"), QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("PropertiesChanged"));
        s.setArguments({QStringLiteral("org.tessera.Android1"), m, QStringList()});
        m_bus.send(s);
    }
    QDBusConnection m_bus;
    QString m_state = QStringLiteral("not-installed");
    QString m_variant;
    QString m_error;
};

static QStringList labels(const AndroidService &s)
{
    QStringList out;
    for (const QVariant &v : s.apps())
        out << v.toMap().value(QStringLiteral("label")).toString();
    return out;
}

class TstAndroid : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;

private Q_SLOTS:
    // ---- mock (what tests and screenshots use)
    void mockSetsUpStartsAndRemoves()
    {
        AndroidService s(makeMockAndroidBackend());
        QVERIFY(s.available());
        // Out of the box: set up from the system that came with the phone, on, not running.
        QCOMPARE(s.state(), QStringLiteral("stopped"));
        QCOMPARE(s.variant(), QStringLiteral("vanilla"));
        QVERIFY(s.installed());
        QVERIFY(s.enabled());
        QVERIFY(s.bundled());
        QVERIFY(labels(s).contains(QStringLiteral("F-Droid")));
        // Off stops Android and keeps it from starting; on again and it starts.
        s.start();
        QTRY_COMPARE(s.state(), QStringLiteral("running"));
        QTRY_COMPARE(s.busy(), QString());
        s.setEnabled(false);
        QVERIFY(!s.enabled());
        QCOMPARE(s.state(), QStringLiteral("stopped"));
        QTRY_COMPARE(s.busy(), QString());
        QSignalSpy refused(&s, &AndroidService::finished);
        s.start();
        QTRY_COMPARE(refused.count(), 1);
        QCOMPARE(refused.first().at(1).toBool(), false);
        QCOMPARE(s.state(), QStringLiteral("stopped"));
        s.setEnabled(true);
        QTRY_COMPARE(s.busy(), QString());
        QVERIFY(s.enabled());
        // Setting up again from the phone's own system is quick, says so, and keeps the apps.
        const int appsBefore = s.apps().size();
        QStringList messages;
        connect(&s, &AndroidService::progressChanged, &s, [&] { if (!s.progressMessage().isEmpty()) messages << s.progressMessage(); });
        s.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(s.state(), QStringLiteral("installing"));
        QTRY_COMPARE_WITH_TIMEOUT(s.state(), QStringLiteral("stopped"), 3000);
        QVERIFY(!messages.isEmpty());
        for (const QString &m : messages)
            QVERIFY2(!m.contains(QStringLiteral("Download")), qPrintable(m));
        QCOMPARE(s.apps().size(), appsBefore);
        QTRY_COMPARE(s.busy(), QString());

        // A phone without the bundled system: nothing is set up until the user asks (a download).
        s.mockReset(QStringLiteral("not-installed"));
        QVERIFY(s.available());
    }

    void mockDownloadSetup()
    {
        AndroidService s(makeMockAndroidBackend());
        s.backendForTests()->reset(QStringLiteral("not-installed"), QString());
        QCOMPARE(s.state(), QStringLiteral("not-installed"));
        QVERIFY(!s.bundled());
        QVERIFY(!s.installed());
        s.setup(QStringLiteral("nonsense"));          // only the two variants exist
        QCOMPARE(s.busy(), QString());
        QSignalSpy done(&s, &AndroidService::finished);
        s.setup(QStringLiteral("vanilla"));
        QCOMPARE(s.busy(), QStringLiteral("setup"));
        QTRY_COMPARE(s.state(), QStringLiteral("installing"));
        QTRY_VERIFY(s.progress() > 0);
        QVERIFY(!s.progressMessage().isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(s.state(), QStringLiteral("stopped"), 5000);
        QCOMPARE(s.variant(), QStringLiteral("vanilla"));
        QVERIFY(s.installed());
        QCOMPARE(s.progress(), 0);
        QCOMPARE(labels(s), QStringList{QStringLiteral("F-Droid")});
        s.start();
        QTRY_COMPARE(s.state(), QStringLiteral("running"));
        s.removeApp(QStringLiteral("org.fdroid.fdroid"));
        QTRY_VERIFY(s.apps().isEmpty());
        QCOMPARE(done.last().at(0).toString(), QStringLiteral("remove"));
        QVERIFY(done.last().at(1).toBool());
        s.stop();
        QTRY_COMPARE(s.state(), QStringLiteral("stopped"));
        s.mockReset(QStringLiteral("absent"));      // only works on the singleton built in mock mode
        QVERIFY(s.available());
    }

    // ---- the D-Bus client
    void initTestCase()
    {
        const QString daemon = QStandardPaths::findExecutable(QStringLiteral("dbus-daemon"));
        if (daemon.isEmpty())
            QSKIP("dbus-daemon not installed");
        qDBusRegisterMetaType<FakeApp>();
        qDBusRegisterMetaType<QList<FakeApp>>();
        m_daemon.start(daemon, {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--nopidfile"), QStringLiteral("--print-address=1")});
        QVERIFY(m_daemon.waitForStarted());
        QTRY_VERIFY(m_daemon.canReadLine());
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        // Before the session bus is first used: the client talks to this daemon only.
        qputenv("DBUS_SESSION_BUS_ADDRESS", m_address.toUtf8());
        QVERIFY(QDBusConnection::sessionBus().isConnected());
    }
    void cleanupTestCase()
    {
        m_daemon.kill();
        m_daemon.waitForFinished();
    }

    void clientWithoutTheServiceIsGraceful()
    {
        AndroidService s(makeDbusAndroidBackend());
        QTest::qWait(200);
        QVERIFY(!s.available());
        QCOMPARE(s.state(), QString());
        QVERIFY(!s.installed());
        QSignalSpy done(&s, &AndroidService::finished);
        s.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.first().at(1).toBool(), false);
        QCOMPARE(done.first().at(2).toString(), QStringLiteral("Android apps unavailable"));
        QCOMPARE(s.busy(), QString());
    }

    // Setup() answers at once; the download failing minutes later arrives as state "error" with
    // the reason in the Error property. The page gets it as a failed setup, with that reason.
    void setupFailureCarriesTheReason()
    {
        QDBusConnection bus = QDBusConnection::connectToBus(m_address, QStringLiteral("fakeandroid-fail"));
        QVERIFY(bus.isConnected());
        FakeAndroid fake(bus);
        QVERIFY(bus.registerObject(QStringLiteral("/org/tessera/Android1"), &fake,
                                   QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportAllProperties));
        QVERIFY(bus.registerService(QStringLiteral("org.tessera.Android1")));
        AndroidService s(makeDbusAndroidBackend());
        QTRY_VERIFY(s.available());
        QTRY_COMPARE(s.state(), QStringLiteral("not-installed"));
        QSignalSpy done(&s, &AndroidService::finished);
        s.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(done.count(), 1);
        fake.setState(QStringLiteral("installing"));
        fake.progress(2, QStringLiteral("Contacting the download server"));
        QTRY_COMPARE(s.state(), QStringLiteral("installing"));
        QVERIFY(!s.setupFailed());

        const QString why = QStringLiteral("Could not reach the Android download server. Check the internet connection.");
        fake.fail(why);
        QTRY_COMPARE(done.count(), 2);
        QCOMPARE(done.at(1).at(0).toString(), QStringLiteral("setup"));
        QVERIFY(!done.at(1).at(1).toBool());
        QCOMPARE(done.at(1).at(2).toString(), why);
        QCOMPARE(s.state(), QStringLiteral("error"));
        QVERIFY(s.setupFailed());
        QVERIFY(!s.installed());
        QCOMPARE(s.lastError(), why);
        QCOMPARE(s.busy(), QString());
        QTest::qWait(100);
        QCOMPARE(done.count(), 2); // reported once

        // Trying again clears it.
        s.setup(QStringLiteral("vanilla"));
        QTRY_COMPARE(done.count(), 3);
        fake.setState(QStringLiteral("installing"));
        QTRY_COMPARE(s.state(), QStringLiteral("installing"));
        QVERIFY(!s.setupFailed());
        QCOMPARE(s.lastError(), QString());
        bus.unregisterService(QStringLiteral("org.tessera.Android1"));
        bus.unregisterObject(QStringLiteral("/org/tessera/Android1"));
        QDBusConnection::disconnectFromBus(QStringLiteral("fakeandroid-fail"));
    }

    void clientFollowsTheService()
    {
        QDBusConnection bus = QDBusConnection::connectToBus(m_address, QStringLiteral("fakeandroid"));
        QVERIFY(bus.isConnected());
        FakeAndroid fake(bus);

        AndroidService s(makeDbusAndroidBackend());
        QTest::qWait(100);
        QVERIFY(!s.available());
        // The service shows up after Settings started (the shell restarted, or Android support was enabled).
        QVERIFY(bus.registerObject(QStringLiteral("/org/tessera/Android1"), &fake,
                                   QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportAllProperties));
        QVERIFY(bus.registerService(QStringLiteral("org.tessera.Android1")));
        QTRY_VERIFY(s.available());
        QTRY_COMPARE(s.state(), QStringLiteral("not-installed"));
        // What the shell says about on/off and the bundled system.
        QTRY_VERIFY(s.bundled());
        QVERIFY(s.enabled());
        {
            QSignalSpy toggled(&s, &AndroidService::finished);
            s.setEnabled(false);
            QTRY_COMPARE(toggled.count(), 1);
            QVERIFY(toggled.first().at(1).toBool());
            QCOMPARE(toggled.first().at(0).toString(), QStringLiteral("enable"));
            QTRY_VERIFY(!s.enabled());
            QVERIFY(fake.calls.contains(QStringLiteral("SetEnabled false")));
            s.setEnabled(true);
            QTRY_VERIFY(s.enabled());
            QTRY_COMPARE(s.busy(), QString());
        }

        // Setup: the call, then progress and state arrive as signals.
        QSignalSpy done(&s, &AndroidService::finished);
        s.setup(QStringLiteral("gapps"));
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.first().at(1).toBool());
        QCOMPARE(fake.calls.filter(QStringLiteral("Setup")), QStringList{QStringLiteral("Setup gapps")});
        fake.setState(QStringLiteral("installing"));
        fake.progress(40, QStringLiteral("Downloading"));
        QTRY_COMPARE(s.progress(), 40);
        QCOMPARE(s.progressMessage(), QStringLiteral("Downloading"));
        QTRY_COMPARE(s.state(), QStringLiteral("installing"));
        fake.setVariant(QStringLiteral("gapps"));
        fake.setState(QStringLiteral("stopped"));
        QTRY_COMPARE(s.state(), QStringLiteral("stopped"));
        QTRY_COMPARE(s.variant(), QStringLiteral("gapps"));
        QVERIFY(s.installed());
        QCOMPARE(s.progress(), 0);
        // ListApps (a(sss)) after the state change, sorted by label.
        QTRY_COMPARE(labels(s), (QStringList{QStringLiteral("Atlas"), QStringLiteral("F-Droid")}));
        QCOMPARE(s.apps().first().toMap().value("desktopId").toString(), QStringLiteral("waydroid.net.example.atlas.desktop"));

        // AppsChanged makes it fetch again.
        fake.apps.append({"org.example.maps", "Maps", "waydroid.org.example.maps.desktop"});
        fake.appsChanged();
        QTRY_COMPARE(s.apps().size(), 3);

        // Start / stop.
        s.start();
        QTRY_COMPARE(s.state(), QStringLiteral("running"));
        QVERIFY(fake.calls.contains(QStringLiteral("StartSession")));
        s.stop();
        QTRY_COMPARE(s.state(), QStringLiteral("stopped"));

        // RemoveApp answers (b ok, s message).
        s.removeApp(QStringLiteral("org.example.maps"));
        QTRY_VERIFY(done.count() >= 4);
        QTRY_COMPARE(s.apps().size(), 2);
        QVERIFY(fake.calls.contains(QStringLiteral("RemoveApp org.example.maps")));
        fake.refuseRemove = true;
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("RemoveApp.*refused")));
        const int before = done.count();
        s.removeApp(QStringLiteral("org.fdroid.fdroid"));
        QTRY_COMPARE(done.count(), before + 1);
        QCOMPARE(done.last().at(1).toBool(), false);
        QCOMPARE(done.last().at(2).toString(), QStringLiteral("Android is busy"));
        QCOMPARE(s.lastError(), QStringLiteral("Android is busy"));
        QCOMPARE(s.apps().size(), 2);

        // InstallApk passes the path through.
        s.installApk(QStringLiteral("/home/user/Downloads/app.apk"));
        QTRY_VERIFY(fake.calls.contains(QStringLiteral("InstallApk /home/user/Downloads/app.apk")));

        // The service leaves the bus (shell restart): the page falls back to "unavailable".
        QVERIFY(bus.unregisterService(QStringLiteral("org.tessera.Android1")));
        QTRY_VERIFY(!s.available());
        QCOMPARE(s.state(), QString());
        QVERIFY(s.apps().isEmpty());
        bus.unregisterObject(QStringLiteral("/org/tessera/Android1"));
        QDBusConnection::disconnectFromBus(QStringLiteral("fakeandroid"));
    }
};

QTEST_GUILESS_MAIN(TstAndroid)
#include "tst_android.moc"
