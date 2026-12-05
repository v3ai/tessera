// SPDX-License-Identifier: GPL-3.0-or-later
// Locking the phone (every screen-off) must not start tessera-faced unless face unlock is turned
// on: any D-Bus call to org.tessera.FaceEngine1 activates the daemon, and libcamera then
// enumerates every sensor. A fake engine on a private bus counts the calls.
#include <QDBusConnection>
#include <QProcess>
#include <QTest>

#include "faceauth.h"
#include "fakedbusobject.h"
#include "shellstate.h"

class TestFaceWake : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    FakeObject *m_engine = nullptr;

    void lockCycle()
    {
        auto *s = ShellState::instance();
        s->lock();
        QTest::qWait(150);
        s->setProperty("locked", false);
        QTest::qWait(150);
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
        m_engine = new FakeObject(QStringLiteral("org.tessera.FaceEngine1"), QStringLiteral("/org/tessera/FaceEngine1"),
                                  m_address);
        QVERIFY(m_engine->start());
        FaceAuth::instance()->setBackendForTesting(QStringLiteral("engine"));
        FaceAuth::instance()->setBus(QDBusConnection::connectToBus(m_address, QStringLiteral("facewake-client")));
    }
    void cleanupTestCase()
    {
        FaceAuth::instance()->setBackendForTesting(QString());
        FaceAuth::instance()->resetForTesting();
        delete m_engine;
        QDBusConnection::disconnectFromBus(QStringLiteral("facewake-client"));
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }
    void init()
    {
        ShellState::instance()->reset();
        FaceAuth::instance()->resetForTesting();
        m_engine->m_calls.clear();
    }

    void wakeAction_data()
    {
        QTest::addColumn<bool>("enabled");
        QTest::addColumn<bool>("haveInfo");
        QTest::addColumn<bool>("enrolled");
        QTest::addColumn<bool>("prewarm");
        QTest::addColumn<int>("action");
        QTest::newRow("off") << false << false << false << true << int(FaceAuth::EngineNothing);
        QTest::newRow("off, enrolled") << false << true << true << true << int(FaceAuth::EngineNothing);
        QTest::newRow("on, unknown") << true << false << false << true << int(FaceAuth::EngineGetInfo);
        QTest::newRow("on, not enrolled") << true << true << false << true << int(FaceAuth::EngineNothing);
        QTest::newRow("on, enrolled") << true << true << true << true << int(FaceAuth::EnginePrepare);
        // face.prewarm off (lite/minimal tier default): nothing at lock, the first scan starts the engine
        QTest::newRow("on, enrolled, no prewarm") << true << true << true << false << int(FaceAuth::EngineNothing);
        QTest::newRow("on, unknown, no prewarm") << true << false << false << false << int(FaceAuth::EngineGetInfo);
    }
    void wakeAction()
    {
        QFETCH(bool, enabled);
        QFETCH(bool, haveInfo);
        QFETCH(bool, enrolled);
        QFETCH(bool, prewarm);
        QFETCH(int, action);
        QCOMPARE(int(FaceAuth::wakeAction(enabled, haveInfo, enrolled, prewarm)), action);
    }

    void notEnabledNeverTouchesTheEngine()
    {
        QVERIFY(!FaceAuth::instance()->enabled());
        for (int i = 0; i < 3; ++i)
            lockCycle();
        QCOMPARE(m_engine->m_calls.size(), 0);
    }

    void enabledAsksTheEngine()
    {
        FaceAuth::instance()->setEnabled(true);
        lockCycle();
        QVERIFY(m_engine->count(QStringLiteral("GetInfo")) + m_engine->count(QStringLiteral("Prepare")) >= 1);
        FaceAuth::instance()->setEnabled(false);
    }
};

QTEST_GUILESS_MAIN(TestFaceWake)
#include "tst_facewake.moc"
