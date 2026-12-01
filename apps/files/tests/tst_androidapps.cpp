// AndroidApps against a fake org.tessera.Android1 on a private dbus-daemon (state, signals,
// InstallApk answers, the service missing or going away) and the mock stand-in.
#include "androidapps.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QDBusVirtualObject>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <memory>

namespace {
const QString kSvc = QStringLiteral("org.tessera.Android1");
const QString kPath = QStringLiteral("/org/tessera/Android1");
const QString kIface = QStringLiteral("org.tessera.Android1");
const QString kIProps = QStringLiteral("org.freedesktop.DBus.Properties");
} // namespace

class FakeAndroid : public QDBusVirtualObject
{
public:
    explicit FakeAndroid(const QString &address)
        : m_name(QStringLiteral("fake-android-%1").arg(quintptr(this)))
        , m_bus(QDBusConnection::connectToBus(address, m_name))
    {
        m_bus.registerVirtualObject(kPath, this);
    }
    ~FakeAndroid() override
    {
        m_bus.unregisterObject(kPath);
        m_bus = QDBusConnection(QString());
        QDBusConnection::disconnectFromBus(m_name);
    }
    QString state = QStringLiteral("running");
    bool answerInstall = true;          // false: never answer (the test unregisters meanwhile)
    QStringList installed;

    bool registerService() { return m_bus.registerService(kSvc); }
    void unregisterService() { m_bus.unregisterService(kSvc); }
    void setState(const QString &s, bool viaProperties)
    {
        state = s;
        QDBusMessage sig = viaProperties
            ? QDBusMessage::createSignal(kPath, kIProps, QStringLiteral("PropertiesChanged"))
            : QDBusMessage::createSignal(kPath, kIface, QStringLiteral("StateChanged"));
        if (viaProperties)
            sig << kIface << QVariantMap{{QStringLiteral("State"), s}} << QStringList();
        else
            sig << s;
        m_bus.send(sig);
    }

    QString introspect(const QString &) const override { return QString(); }
    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &) override
    {
        if (msg.interface() == kIProps && msg.member() == QLatin1String("Get")) {
            QDBusMessage r = msg.createReply(QVariant::fromValue(QDBusVariant(state)));
            m_bus.send(r);
            return true;
        }
        if (msg.interface() == kIface && msg.member() == QLatin1String("InstallApk")) {
            const QString path = msg.arguments().value(0).toString();
            installed << path;
            if (!answerInstall)
                return true;
            const bool ok = !path.contains(QLatin1String("bad"));
            QDBusMessage r = msg.createReply(QVariantList{ok, ok ? QStringLiteral("Installed Trail Maps") : QStringLiteral("INSTALL_FAILED_INVALID_APK")});
            m_bus.send(r);
            return true;
        }
        return false;
    }

private:
    QString m_name;
    QDBusConnection m_bus;
};

class TstAndroidApps : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    QTemporaryDir m_tmp;
    QString m_apk, m_bad, m_text;

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_apk = m_tmp.filePath(QStringLiteral("Trail Maps.apk"));
        m_bad = m_tmp.filePath(QStringLiteral("bad.apk"));
        m_text = m_tmp.filePath(QStringLiteral("notes.txt"));
        for (const QString &p : {m_apk, m_bad, m_text}) {
            QFile f(p);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("PK\x03\x04");
        }
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(m_address.startsWith(QLatin1String("unix:")));
    }
    void init()
    {
        QTest::failOnWarning(QRegularExpression(QStringLiteral("(?i)could not (connect|subscribe)")));
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void recognisesPackages()
    {
        AndroidApps a(true, QString());
        QVERIFY(a.isApk(m_apk));
        QVERIFY(!a.isApk(m_text));
        QVERIFY(!a.isApk(m_tmp.path()));
        QVERIFY(!a.isApk(QString()));
    }

    void absentServiceIsUnavailable()
    {
        AndroidApps a(false, m_address);
        QTest::qWait(100);
        QCOMPARE(a.state(), QString());
        QVERIFY(!a.available());
        QVERIFY(!a.canInstall());
        QCOMPARE(a.statusText(), QStringLiteral("Android apps unavailable"));
        QVERIFY(!a.install(m_apk));
        QVERIFY(!a.installing());
    }

    void stateFollowsTheService()
    {
        FakeAndroid fake(m_address);
        fake.state = QStringLiteral("not-installed");
        AndroidApps a(false, m_address);
        QSignalSpy changed(&a, &AndroidApps::stateChanged);
        QVERIFY(fake.registerService());
        QTRY_COMPARE(a.state(), QStringLiteral("not-installed"));
        QVERIFY(a.available());
        QVERIFY(!a.canInstall());
        QVERIFY(a.statusText().contains(QLatin1String("Settings")));
        fake.setState(QStringLiteral("stopped"), false);          // StateChanged(s)
        QTRY_COMPARE(a.state(), QStringLiteral("stopped"));
        QVERIFY(a.canInstall());
        QCOMPARE(a.statusText(), QString());
        fake.setState(QStringLiteral("running"), true);           // PropertiesChanged
        QTRY_COMPARE(a.state(), QStringLiteral("running"));
        fake.setState(QStringLiteral("unsupported"), false);
        QTRY_VERIFY(!a.available());
        QCOMPARE(a.statusText(), QStringLiteral("Android apps unavailable"));
        fake.setState(QStringLiteral("running"), false);
        QTRY_VERIFY(a.canInstall());
        fake.unregisterService();
        QTRY_COMPARE(a.state(), QString());
        QVERIFY(changed.count() >= 5);
    }

    void installAnswers()
    {
        FakeAndroid fake(m_address);
        QVERIFY(fake.registerService());
        AndroidApps a(false, m_address);
        QTRY_VERIFY(a.canInstall());
        QSignalSpy done(&a, &AndroidApps::installFinished);
        QVERIFY(!a.install(m_text));                                // not a package
        QVERIFY(a.install(m_apk));
        QVERIFY(a.installing());
        QVERIFY(!a.install(m_bad));                                 // one at a time
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(!a.installing());
        QCOMPARE(done.at(0).at(0).toString(), m_apk);
        QVERIFY(done.at(0).at(1).toBool());
        QCOMPARE(done.at(0).at(2).toString(), QStringLiteral("Installed Trail Maps"));
        QCOMPARE(fake.installed, QStringList{m_apk});
        QVERIFY(a.install(m_bad));
        QTRY_COMPARE(done.count(), 2);
        QVERIFY(!done.at(1).at(1).toBool());
        QCOMPARE(done.at(1).at(2).toString(), QStringLiteral("INSTALL_FAILED_INVALID_APK"));
    }

    void serviceGoingAwayMidInstall()
    {
        auto fake = std::make_unique<FakeAndroid>(m_address);
        fake->answerInstall = false;
        QVERIFY(fake->registerService());
        AndroidApps a(false, m_address);
        QTRY_VERIFY(a.canInstall());
        QSignalSpy done(&a, &AndroidApps::installFinished);
        QVERIFY(a.install(m_apk));
        QTRY_COMPARE(fake->installed.size(), 1);
        fake.reset();                                               // the shell went away
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(!done.at(0).at(1).toBool());
        QVERIFY(!done.at(0).at(2).toString().isEmpty());
        QVERIFY(!a.installing());
        QTRY_VERIFY(!a.available());
    }

    void mockStandIn()
    {
        AndroidApps a(true, QString());
        QCOMPARE(a.state(), QStringLiteral("running"));
        QVERIFY(a.canInstall());
        a.mockDelayMs = 50;
        QSignalSpy done(&a, &AndroidApps::installFinished);
        QVERIFY(a.install(m_apk));
        QTRY_COMPARE(done.count(), 1);
        QVERIFY(done.at(0).at(1).toBool());
        QCOMPARE(done.at(0).at(2).toString(), QStringLiteral("Trail Maps is installed."));
        a.setMockState(QStringLiteral("unsupported"));
        QVERIFY(!a.available());
        QVERIFY(!a.install(m_apk));
    }
};

QTEST_GUILESS_MAIN(TstAndroidApps)
#include "tst_androidapps.moc"
