// SPDX-License-Identifier: GPL-3.0-or-later
// org.tessera.Launcher and org.tessera.Alerts round trips on a private dbus-daemon (mock apps).
#include <QDBusConnection>
#include <QDBusMessage>
#include <QProcess>
#include <QSignalSpy>
#include <QtTest>

#include "alertscheduler.h"
#include "appmodel.h"
#include "appwindowmodel.h"
#include "shelllauncher.h"

namespace {
const QString kService = QStringLiteral("org.tessera.Shell");
const QString kPath = QStringLiteral("/org/tessera/Launcher");
const QString kIface = QStringLiteral("org.tessera.Launcher");
} // namespace

class TestLauncherDBus : public QObject
{
    Q_OBJECT

    QProcess m_daemon;
    QString m_address;
    ShellLauncher *m_launcher = nullptr;

    QDBusMessage call(const QString &method, const QVariantList &args)
    {
        QDBusConnection client = QDBusConnection::connectToBus(m_address, QStringLiteral("launcher-client"));
        QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, kIface, method);
        msg.setArguments(args);
        return client.call(msg, QDBus::BlockWithGui, 5000); // the server object lives on this thread
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.setProgram(QStringLiteral("dbus-daemon"));
        m_daemon.setArguments({QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1")});
        m_daemon.start();
        if (!m_daemon.waitForStarted(3000) || !m_daemon.waitForReadyRead(3000))
            QSKIP("dbus-daemon is not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        if (m_address.isEmpty())
            QSKIP("dbus-daemon printed no address");
        QDBusConnection server = QDBusConnection::connectToBus(m_address, QStringLiteral("launcher-server"));
        QVERIFY(server.isConnected());
        m_launcher = new ShellLauncher;
        QVERIFY(m_launcher->registerOn(server));
        QVERIFY(m_launcher->registered());
        // A second shell cannot take the name.
        ShellLauncher other;
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("could not own org.tessera.Shell")));
        QDBusConnection second = QDBusConnection::connectToBus(m_address, QStringLiteral("launcher-second"));
        QVERIFY(!other.registerOn(second));
    }

    void cleanupTestCase()
    {
        delete m_launcher;
        m_launcher = nullptr;
        AppWindowModel::instance()->closeAll();
        if (m_daemon.state() != QProcess::NotRunning) {
            m_daemon.terminate();
            m_daemon.waitForFinished(3000);
        }
    }

    void launchStartsAnInstalledApp()
    {
        QVERIFY(AppModel::instance()->mock());
        AppWindowModel::instance()->closeAll();
        QSignalSpy requested(m_launcher, &ShellLauncher::launchRequested);
        const QDBusMessage r = call(QStringLiteral("Launch"), {QStringLiteral("org.tessera.mock.music")});
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QCOMPARE(requested.count(), 1);
        QVERIFY(AppWindowModel::instance()->findByAppId(QStringLiteral("org.tessera.mock.music")) >= 0);
        // Unknown ids are refused, nothing starts.
        const QDBusMessage bad = call(QStringLiteral("Launch"), {QStringLiteral("org.example.Nope")});
        QCOMPARE(bad.arguments().value(0).toBool(), false);
        QCOMPARE(requested.count(), 1);
    }

    void openUriWithPassesTheUri()
    {
        QSignalSpy requested(m_launcher, &ShellLauncher::launchRequested);
        const QDBusMessage r = call(QStringLiteral("OpenUriWith"),
                                    {QStringLiteral("org.tessera.mock.music"), QStringLiteral("/home/u/Music/a song.ogg")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QCOMPARE(requested.count(), 1);
        QCOMPARE(requested.at(0).at(1).toString(), QStringLiteral("file:///home/u/Music/a%20song.ogg"));
        // Option-looking "URIs" never reach a command line.
        const QDBusMessage bad = call(QStringLiteral("OpenUriWith"),
                                      {QStringLiteral("org.tessera.mock.music"), QStringLiteral("--help")});
        QCOMPARE(bad.arguments().value(0).toBool(), false);
        QCOMPARE(requested.count(), 1);
    }

    void openUriWithoutHandler()
    {
        // The mock app list declares no MIME types: no handler, nothing launched.
        const QDBusMessage h = call(QStringLiteral("HandlerFor"), {QStringLiteral("tel:+15550100")});
        QCOMPARE(h.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(h.arguments().value(0).toString(), QString());
        const QDBusMessage o = call(QStringLiteral("OpenUri"), {QStringLiteral("tel:+15550100")});
        QCOMPARE(o.arguments().value(0).toString(), QString());
    }

    void alertsOverTheBus()
    {
        QDBusConnection server = QDBusConnection::connectToBus(m_address, QStringLiteral("alerts-server"));
        AlertScheduler alerts;
        QVERIFY(alerts.registerOn(server));
        QDBusConnection client = QDBusConnection::connectToBus(m_address, QStringLiteral("launcher-client"));
        auto alertCall = [&](const QString &method, const QVariantList &args) {
            QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.Alerts"),
                                                              QStringLiteral("/org/tessera/Alerts"),
                                                              QStringLiteral("org.tessera.Alerts"), method);
            msg.setArguments(args);
            return client.call(msg, QDBus::BlockWithGui, 5000);
        };
        const QString when = QDateTime::currentDateTime().addSecs(3600).toString(Qt::ISODate);
        const QVariantMap opts{{QStringLiteral("title"), QStringLiteral("Stand-up")},
                               {QStringLiteral("repeat"), QStringLiteral("daily")}};
        QDBusMessage r = alertCall(QStringLiteral("Schedule"),
                                   {QStringLiteral("org.tessera.mock.music"), QStringLiteral("standup"), when,
                                    QVariant::fromValue(opts)});
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QCOMPARE(alerts.alert(QStringLiteral("org.tessera.mock.music"), QStringLiteral("standup"))
                     .value(QStringLiteral("title")).toString(),
                 QStringLiteral("Stand-up"));
        r = alertCall(QStringLiteral("Pending"), {QStringLiteral("org.tessera.mock.music")});
        QCOMPARE(r.arguments().value(0).toStringList(), QStringList{QStringLiteral("standup")});
        r = alertCall(QStringLiteral("Cancel"), {QStringLiteral("org.tessera.mock.music"), QStringLiteral("standup")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QCOMPARE(alerts.count(), 0);
    }
};

QTEST_GUILESS_MAIN(TestLauncherDBus)
#include "tst_launcher_dbus.moc"
