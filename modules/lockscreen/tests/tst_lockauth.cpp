// SPDX-License-Identifier: GPL-3.0-or-later
// LockAuth: the PAM conversation callback against a stub message list.
#include <QTest>

#include "lockauth.h"

#ifdef TESSERA_HAVE_PAM
#include <security/pam_appl.h>
#include <cstdlib>
#endif

static qint64 g_fake = 1000000;
static qint64 fakeClock() { return g_fake; }

class tst_LockAuth : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void lockoutSteps()
    {
        QCOMPARE(LockAuth::lockoutSecondsFor(4), 0);
        QCOMPARE(LockAuth::lockoutSecondsFor(5), 30);
        QCOMPARE(LockAuth::lockoutSecondsFor(99), 3600);
    }
    // A persisted lockout must never exceed its step, whatever the clocks did.
    void restoreClampsToStep()
    {
        // 9 failures = 3600 s step. A corrupt/huge saved end (clock stepped back
        // before it was written, or a stale epoch) is clamped to one step.
        const qint64 hour = 3600 * 1000;
        QCOMPARE(LockAuth::restoredRemainingMs(9, 1.0, "b1", "b1", 50 * hour, 0), hour);
        QCOMPARE(LockAuth::restoredRemainingMs(5, 1.0, "b1", "b1", 50 * hour, 0), 30 * 1000);
        // same boot: honest remaining time, expired -> 0
        QCOMPARE(LockAuth::restoredRemainingMs(5, 1.0, "b1", "b1", 10000, 4000), qint64(6000));
        QCOMPARE(LockAuth::restoredRemainingMs(5, 1.0, "b1", "b1", 3000, 4000), qint64(0));
        // new boot: the boottime end is meaningless and the wall clock untrusted
        // (stale RTC / spoofed NTP): restart the step, never read the wall clock.
        QCOMPARE(LockAuth::restoredRemainingMs(9, 1.0, "b1", "b2", 5000, 0), hour);
        QCOMPARE(LockAuth::restoredRemainingMs(3, 1.0, "b1", "b2", 5000, 0), qint64(0));
        QCOMPARE(LockAuth::restoredRemainingMs(9, 1.0, "b1", "b2", 0, 0), qint64(0));
    }
    // Running lockout follows the monotonic clock only; wall-clock steps are irrelevant.
    void lockoutUsesMonotonicClock()
    {
        LockAuth::setClockForTesting(&fakeClock);
        auto *a = LockAuth::instance();
        a->reset();
        for (int i = 0; i < 5; ++i) {
            a->verify(QStringLiteral("000000"));
            QTRY_VERIFY(!a->busy());
        }
        QVERIFY(a->lockedOut());
        QCOMPARE(a->lockoutRemaining(), 31);
        g_fake += 29 * 1000;
        QVERIFY(a->lockedOut());
        g_fake += 2 * 1000;
        QVERIFY(!a->lockedOut());
        a->reset();
        LockAuth::setClockForTesting(nullptr);
    }
    void variableLengthOffInMock()
    {
        QVERIFY(!LockAuth::instance()->variableLength());
    }
    void passcodeDefaultsOnWithPam()
    {
        QVERIFY(LockAuth::initialPasscodeSet(QStringLiteral("pam"), QVariant()));
        QVERIFY(!LockAuth::initialPasscodeSet(QStringLiteral("pam"), QVariant(false)));
        QVERIFY(LockAuth::initialPasscodeSet(QStringLiteral("pam"), QVariant(true)));
        QVERIFY(!LockAuth::initialPasscodeSet(QStringLiteral("unavailable"), QVariant()));
        QVERIFY(!LockAuth::initialPasscodeSet(QStringLiteral("mock"), QVariant()));
    }
#ifdef TESSERA_HAVE_PAM
    void conversationAnswersPromptsOnly()
    {
        QByteArray secret("123456");
        pam_message info{ PAM_TEXT_INFO, "hello" };
        pam_message pw{ PAM_PROMPT_ECHO_OFF, "Password:" };
        pam_message err{ PAM_ERROR_MSG, "oops" };
        const pam_message *msgs[] = { &info, &pw, &err };
        pam_response *resp = nullptr;
        QCOMPARE(LockAuth::pamConverse(3, msgs, &resp, &secret), int(PAM_SUCCESS));
        QVERIFY(resp);
        QVERIFY(!resp[0].resp);
        QCOMPARE(QByteArray(resp[1].resp), secret);
        QVERIFY(!resp[2].resp);
        free(resp[1].resp);
        free(resp);
    }
    void conversationRejectsUnknownStyle()
    {
        QByteArray secret("1");
        pam_message weird{ 99, "?" };
        const pam_message *msgs[] = { &weird };
        pam_response *resp = nullptr;
        QCOMPARE(LockAuth::pamConverse(1, msgs, &resp, &secret), int(PAM_CONV_ERR));
        QVERIFY(!resp);
    }
    void conversationRejectsBadArgs()
    {
        pam_response *resp = nullptr;
        QCOMPARE(LockAuth::pamConverse(0, nullptr, &resp, nullptr), int(PAM_CONV_ERR));
    }
#endif
};

QTEST_GUILESS_MAIN(tst_LockAuth)
#include "tst_lockauth.moc"
