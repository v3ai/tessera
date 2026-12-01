// SPDX-License-Identifier: GPL-3.0-or-later
// LockAuth: the PAM conversation callback against a stub message list.
#include <QSignalSpy>
#include <QTest>

#include "lockauth.h"

#include <iterator>

#ifdef TESSERA_HAVE_PAM
#include <security/pam_appl.h>
#include <cstdlib>
#endif

static qint64 g_fake = 1000000;
static qint64 fakeClock() { return g_fake; }

// Stand-in for services' PasscodeAuth (docs/specs/biometrics.md 3.6): only the names matter.
class FakePasscodeAuth : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool passcodeSet MEMBER m_set NOTIFY changed)
    Q_PROPERTY(QString backend MEMBER m_backend NOTIFY changed)
    Q_PROPERTY(QString kind MEMBER m_kind NOTIFY changed)
    Q_PROPERTY(int digits MEMBER m_digits NOTIFY changed)
    Q_PROPERTY(bool formatKnown MEMBER m_known NOTIFY changed)
    Q_PROPERTY(bool busy MEMBER m_busy NOTIFY changed)
    Q_PROPERTY(int failedAttempts MEMBER m_failed NOTIFY changed)
    Q_PROPERTY(bool lockedOut MEMBER m_lockedOut NOTIFY changed)
    Q_PROPERTY(int lockoutRemaining MEMBER m_remaining NOTIFY changed)
public:
    bool m_set = true;
    QString m_backend = QStringLiteral("pam");
    QString m_kind = QStringLiteral("digits");
    int m_digits = 4;
    bool m_known = true;
    bool m_busy = false;
    int m_failed = 0;
    bool m_lockedOut = false;
    int m_remaining = 0;
    QStringList calls;
    Q_INVOKABLE void verify(const QString &code)
    {
        calls << QStringLiteral("verify:") + code;
        const bool ok = code == QLatin1String("2468");
        m_failed = ok ? 0 : m_failed + 1;
        Q_EMIT changed();
        Q_EMIT verified(ok);
    }
    Q_INVOKABLE void reset()
    {
        calls << QStringLiteral("reset");
        m_failed = 0;
        Q_EMIT changed();
    }
    Q_INVOKABLE void learnFormat(const QString &code)
    {
        calls << QStringLiteral("learn:") + code;
        m_known = true;
        Q_EMIT changed();
    }
Q_SIGNALS:
    void changed();
    void verified(bool ok);
};

class tst_LockAuth : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void lockoutSteps()
    {
        // docs/specs/biometrics.md 4.6
        const int table[] = { 0, 0, 0, 0, 0, 60, 300, 900, 900, 3600, 3600 };
        for (int n = 0; n < int(std::size(table)); ++n)
            QCOMPARE(LockAuth::lockoutSecondsFor(n), table[n]);
        QCOMPARE(LockAuth::lockoutSecondsFor(99), 3600);
    }
    // A persisted lockout must never exceed its step, whatever the clocks did.
    void restoreClampsToStep()
    {
        // 9 failures = 3600 s step. A corrupt/huge saved end (clock stepped back
        // before it was written, or a stale epoch) is clamped to one step.
        const qint64 hour = 3600 * 1000;
        QCOMPARE(LockAuth::restoredRemainingMs(9, 1.0, "b1", "b1", 50 * hour, 0), hour);
        QCOMPARE(LockAuth::restoredRemainingMs(5, 1.0, "b1", "b1", 50 * hour, 0), 60 * 1000);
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
        QCOMPARE(a->lockoutRemaining(), 61);
        g_fake += 59 * 1000;
        QVERIFY(a->lockedOut());
        g_fake += 2 * 1000;
        QVERIFY(!a->lockedOut());
        a->reset();
        LockAuth::setClockForTesting(nullptr);
    }
    void variableLengthOffInMock()
    {
        QVERIFY(!LockAuth::instance()->variableLength());
        // mock: digits / 6, known (spec 10.1)
        QCOMPARE(LockAuth::instance()->kind(), QStringLiteral("digits"));
        QCOMPARE(LockAuth::instance()->digits(), 6);
        QVERIFY(LockAuth::instance()->formatKnown());
    }
    // 4.1: only the length is stored; 4 or 6 digits -> digits, anything else -> custom.
    void formatLearnedFromLength()
    {
        QCOMPARE(LockAuth::formatForLength(4).value("kind").toString(), QStringLiteral("digits"));
        QCOMPARE(LockAuth::formatForLength(4).value("length").toInt(), 4);
        QCOMPARE(LockAuth::formatForLength(6).value("length").toInt(), 6);
        QCOMPARE(LockAuth::formatForLength(5).value("kind").toString(), QStringLiteral("custom"));
        QVERIFY(!LockAuth::formatForLength(5).contains("length"));
        QCOMPARE(LockAuth::formatForLength(8).value("kind").toString(), QStringLiteral("custom"));
        QVERIFY(LockAuth::formatForLength(6).value("learned").toBool());
    }
    // Assumed format -> "Passcode Options" choice for the session -> a correct code teaches it.
    void sessionChoiceAndLearning()
    {
        auto *a = LockAuth::instance();
        QSignalSpy spy(a, &LockAuth::formatChanged);
        a->setFormatKnown(false);
        QVERIFY(!a->formatKnown());
        QCOMPARE(a->digits(), 6);
        a->chooseFormat(QStringLiteral("digits"), 4);
        QCOMPARE(a->digits(), 4);
        QCOMPARE(a->sessionFormat(), QStringLiteral("digits4"));
        QVERIFY(!a->formatKnown());
        a->chooseFormat(QStringLiteral("custom"));
        QVERIFY(a->variableLength());
        a->learnFormat(QStringLiteral("12345678"));
        QVERIFY(a->formatKnown());
        QCOMPARE(a->kind(), QStringLiteral("custom"));
        QVERIFY(a->sessionFormat().isEmpty());
        QVERIFY(spy.count() >= 3);
        // back to the mock's own format
        a->setFormatKnown(false);
        a->learnFormat(QStringLiteral("123456"));
        QCOMPARE(a->kind(), QStringLiteral("digits"));
        QCOMPARE(a->digits(), 6);
        QVERIFY(a->formatKnown());
    }
    // With services' PasscodeAuth present LockAuth forwards everything (spec 3.6, LS-1).
    void forwardsToPasscodeAuth()
    {
        auto *a = LockAuth::instance();
        FakePasscodeAuth fake;
        QSignalSpy verified(a, &LockAuth::verified);
        QSignalSpy failures(a, &LockAuth::failedAttemptsChanged);
        a->setDelegate(&fake);
        QVERIFY(a->delegated());
        QCOMPARE(a->backend(), QStringLiteral("pam"));
        QVERIFY(a->passcodeSet());
        QCOMPARE(a->digits(), 4);
        a->verify(QStringLiteral("1111"));
        QCOMPARE(verified.count(), 1);
        QCOMPARE(verified.at(0).at(0).toBool(), false);
        QCOMPARE(a->failedAttempts(), 1);
        QVERIFY(failures.count() >= 1);
        a->verify(QStringLiteral("2468"));
        QCOMPARE(verified.at(1).at(0).toBool(), true);
        QCOMPARE(a->failedAttempts(), 0);
        // lockout and busy come from the delegate; verify is not passed on while delayed
        fake.m_lockedOut = true;
        fake.m_remaining = 300;
        Q_EMIT fake.changed();
        QVERIFY(a->lockedOut());
        QCOMPARE(a->lockoutRemaining(), 300);
        a->verify(QStringLiteral("2468"));
        QCOMPARE(fake.calls.count(), 2);
        fake.m_lockedOut = false;
        // format: the test hook and learning reach the delegate
        a->setFormatKnown(false);
        QVERIFY(!a->formatKnown());
        a->learnFormat(QStringLiteral("2468"));
        QVERIFY(fake.calls.contains(QStringLiteral("learn:2468")));
        QVERIFY(a->formatKnown());
        a->reset();
        QVERIFY(fake.calls.contains(QStringLiteral("reset")));
        a->setDelegate(nullptr);
        QVERIFY(!a->delegated());
        QCOMPARE(a->backend(), QStringLiteral("mock"));
        QCOMPARE(a->digits(), 6);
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
