// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: calls answered or placed by the shell show up in the Phone app, over ModemManager.
//
// A fake org.freedesktop.ModemManager1 (its own process: ModemManagerQt makes blocking calls) runs on a
// private bus used as the "system" bus. The shell's
// Telephony facade (MmTelephony) and Phone's CallEngine (ModemManagerQt through ModemCallBackend)
// both attach to it, as they would to the real daemon. The shell answers / hangs up / dials, and
// the Phone app must follow with the right number, direction and a finished-call record for
// Recents; the Phone app's own dial must show in the shell's in-call state too.
#include <QProcess>
#include <QSignalSpy>
#include <QtTest>

#include "callengine.h"
#include "mmtelephony.h"
#include "telephony.h"

namespace {
}

class TstSeamCalls : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QProcess m_mm;
    CallEngine *m_phone = nullptr;

    // One command to the fake modem, one line back.
    QString mm(const QString &cmd)
    {
        m_mm.write(cmd.toUtf8() + '\n');
        if (!m_mm.waitForReadyRead(8000))
            return QStringLiteral("<no answer>");
        return QString::fromUtf8(m_mm.readLine()).trimmed();
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        const QString addr = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(addr.startsWith(QLatin1String("unix:")));
        qputenv("DBUS_SYSTEM_BUS_ADDRESS", addr.toUtf8());   // ModemManagerQt (Phone) uses the system bus
        qputenv("DBUS_SESSION_BUS_ADDRESS", addr.toUtf8());  // callaudiod is looked up on the session bus
        m_mm.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        m_mm.start(QStringLiteral(TESSERA_TESTS_DIR "/tessera_seam_fakemm"));
        QVERIFY(m_mm.waitForStarted());
        QVERIFY2(m_mm.waitForReadyRead(8000), "fake ModemManager did not start");
        QCOMPARE(QString::fromUtf8(m_mm.readLine()).trimmed(), QStringLiteral("ready"));

        // The shell side.
        Telephony *shell = Telephony::instance();
        shell->setBackend(new MmTelephony(addr));
        QCOMPARE(shell->backend(), QStringLiteral("modemmanager"));
        QTRY_VERIFY_WITH_TIMEOUT(shell->available(), 5000);

        // The Phone app side (not mock: TESSERA_MOCK is unset for this test).
        m_phone = new CallEngine;
        QTRY_VERIFY_WITH_TIMEOUT(m_phone->available(), 5000);
    }
    void cleanupTestCase()
    {
        delete m_phone;
        // initTestCase skips without dbus-daemon: then the fake ModemManager never started.
        if (m_mm.state() == QProcess::Running) {
            m_mm.write("quit\n");
            m_mm.waitForFinished(3000);
            m_mm.kill();
        }
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void incomingCallRingsInTheShellAndIsAnsweredThere()
    {
        Telephony *shell = Telephony::instance();
        QSignalSpy finished(m_phone, &CallEngine::callFinished);
        QCOMPARE(mm(QStringLiteral("ring 10 +4915155501")), QStringLiteral("ok"));
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("ringing"), 5000);
        // Phone does not take over a ringing call: that is the shell's lock-screen / banner UI.
        QTest::qWait(200);
        QVERIFY(!m_phone->present());

        shell->accept();   // the user slides to answer in the shell
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("active"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(m_phone->state(), CallEngine::Active, 5000);
        QCOMPARE(m_phone->number(), QStringLiteral("+4915155501"));
        QVERIFY(m_phone->incoming());
        QVERIFY(m_phone->present());   // the call screen is up

        shell->hangup();   // ended from the shell's in-call screen
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("idle"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(finished.size(), 1, 5000);   // one record for Recents
        QCOMPARE(finished.first().at(0).toString(), QStringLiteral("+4915155501"));
        QVERIFY(finished.first().at(1).toBool());   // incoming
        QVERIFY(finished.first().at(2).toBool());   // answered
        mm(QStringLiteral("drop 10"));
        QTRY_VERIFY_WITH_TIMEOUT(!m_phone->present(), 8000);
    }

    void rejectedCallIsALoggedMissedCall()
    {
        Telephony *shell = Telephony::instance();
        QSignalSpy finished(m_phone, &CallEngine::callFinished);
        QCOMPARE(mm(QStringLiteral("ring 11 +4915155502")), QStringLiteral("ok"));
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("ringing"), 5000);
        shell->hangup();   // declined in the shell
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("idle"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(finished.size(), 1, 5000);
        QCOMPARE(finished.first().at(0).toString(), QStringLiteral("+4915155502"));
        QVERIFY(finished.first().at(1).toBool());    // incoming
        QVERIFY(!finished.first().at(2).toBool());   // never answered: Recents shows it as missed
        mm(QStringLiteral("drop 11"));
    }

    void callPlacedInPhoneIsInTheShellsInCallState()
    {
        Telephony *shell = Telephony::instance();
        QVERIFY(m_phone->dial(QStringLiteral("+4930901820")));
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("dialing"), 5000);   // the pill shows
        QCOMPARE(shell->currentNumber(), QStringLiteral("+4930901820"));
        QCOMPARE(mm(QStringLiteral("state 1 4")), QStringLiteral("ok"));   // the far end picks up (the dial made Call/1)
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("active"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(m_phone->state(), CallEngine::Active, 5000);
        QVERIFY(!m_phone->incoming());
        shell->hangup();   // hung up from the shell's side (pill -> in-call screen)
        QTRY_COMPARE_WITH_TIMEOUT(shell->callState(), QStringLiteral("idle"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(m_phone->state() == CallEngine::Ended || m_phone->state() == CallEngine::Idle, 5000);
    }
};

QTEST_MAIN(TstSeamCalls)
#include "tst_seam_calls.moc"
