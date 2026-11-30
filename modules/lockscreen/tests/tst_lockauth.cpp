// SPDX-License-Identifier: GPL-3.0-or-later
// LockAuth: the PAM conversation callback against a stub message list.
#include <QTest>

#include "lockauth.h"

#ifdef TESSERA_HAVE_PAM
#include <security/pam_appl.h>
#include <cstdlib>
#endif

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
