// SPDX-License-Identifier: GPL-3.0-or-later
// PasscodeAuth (docs/specs/biometrics.md 3.6, 4, 10.2): delay table, persisted delays across a
// restart in the same boot and in a new boot, format learning, code change (mock and through a fake
// tessera-chauthtok), legacy record precedence, the PAM conversation and the fail-delay callback.
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "authstate.h"
#include "passcode.h"
#include "passcodeauth.h"
#include "settingsstore.h"

#ifdef TESSERA_HAVE_PAM
#include "pamconv.h"
#include <security/pam_appl.h>
#endif

#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

class TestPasscodeAuth : public QObject
{
    Q_OBJECT
    QTemporaryDir m_tmp;

    static PasscodeAuth *pa() { return PasscodeAuth::instance(); }

    static void verifyAndWait(const QString &code, bool expected)
    {
        QSignalSpy spy(pa(), &PasscodeAuth::verified);
        pa()->verify(code);
        QTRY_COMPARE(spy.size(), 1);
        QCOMPARE(spy.at(0).at(0).toBool(), expected);
    }

    static QPair<bool, QString> change(const QString &old, const QString &neu, const QString &kind)
    {
        QSignalSpy spy(pa(), &PasscodeAuth::changeFinished);
        pa()->changeCode(old, neu, kind);
        if (spy.isEmpty() && !spy.wait(10000))
            return {false, QStringLiteral("timeout")};
        return {spy.at(0).at(0).toBool(), spy.at(0).at(1).toString()};
    }

    QString writeFakeHelper(int exitCode)
    {
        const QString path = m_tmp.filePath(QStringLiteral("fake-chauthtok-%1").arg(exitCode));
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly))
            return {};
        f.write("#!/bin/sh\ncat > \"$FAKE_CHAUTHTOK_OUT\"\nexit " + QByteArray::number(exitCode) + "\n");
        f.close();
        f.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        return path;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        QCOMPARE(pa()->backend(), QStringLiteral("mock"));
    }

    void init()
    {
        AuthClock::setOverride(-1, QString());
        AuthState::instance()->setPath(QString());
        AuthState::instance()->clear();
        pa()->setLockoutScale(1.0);
        pa()->reset();
        pa()->setSessionFormat(QString());
        pa()->setBackendForTesting(QStringLiteral("mock"));
        pa()->setHelperPathForTesting(QString());
        SettingsStore::instance()->setValue(QStringLiteral("passcodeFormat"),
                                            QVariantMap{{QStringLiteral("kind"), QStringLiteral("digits")},
                                                        {QStringLiteral("length"), 6}});
    }

    void lockoutTable()
    {
        const int expected[] = {0, 0, 0, 0, 0, 60, 300, 900, 900, 3600, 3600, 3600};
        for (int n = 0; n < 12; ++n)
            QCOMPARE(PasscodeAuth::lockoutSecondsFor(n), expected[n]);
    }

    void delaysEscalateAndBlockInput()
    {
        pa()->setLockoutScale(0.01); // 5 failures -> 600 ms
        for (int i = 0; i < 4; ++i)
            verifyAndWait(QStringLiteral("000000"), false);
        QVERIFY(!pa()->lockedOut());
        verifyAndWait(QStringLiteral("000000"), false);
        QCOMPARE(pa()->failedAttempts(), 5);
        QVERIFY(pa()->lockedOut());
        QVERIFY(pa()->lockoutRemaining() >= 1);
        // While delayed nothing is checked, not even the right code.
        QSignalSpy spy(pa(), &PasscodeAuth::verified);
        bool ran = true;
        pa()->verifyWith(QStringLiteral("123456"), [&](bool, bool r) { ran = r; });
        QVERIFY(!ran);
        QTest::qWait(20);
        QCOMPARE(spy.size(), 0);
        QTRY_VERIFY_WITH_TIMEOUT(!pa()->lockedOut(), 3000);
        QCOMPARE(pa()->failedAttempts(), 5); // the delay ending does not forget the failures
        verifyAndWait(QStringLiteral("123456"), true);
        QCOMPARE(pa()->failedAttempts(), 0);
    }

    void restoredDelayPureRules()
    {
        // Same boot: the remaining time, clamped to the step.
        QCOMPARE(PasscodeAuth::restoredRemainingMs(5, 1.0, QStringLiteral("a"), QStringLiteral("a"), 50000, 20000), 30000);
        QCOMPARE(PasscodeAuth::restoredRemainingMs(5, 1.0, QStringLiteral("a"), QStringLiteral("a"), 999999999, 0), 60000);
        QCOMPARE(PasscodeAuth::restoredRemainingMs(5, 1.0, QStringLiteral("a"), QStringLiteral("a"), 10000, 20000), 0);
        // New boot (or no boot id): the full step again.
        QCOMPARE(PasscodeAuth::restoredRemainingMs(6, 1.0, QStringLiteral("a"), QStringLiteral("b"), 1, 0), 300000);
        QCOMPARE(PasscodeAuth::restoredRemainingMs(9, 1.0, QString(), QStringLiteral("b"), 1, 0), 3600000);
        // No delay for fewer than 5 failures, or when it had ended.
        QCOMPARE(PasscodeAuth::restoredRemainingMs(4, 1.0, QStringLiteral("a"), QStringLiteral("b"), 99, 0), 0);
        QCOMPARE(PasscodeAuth::restoredRemainingMs(5, 1.0, QStringLiteral("a"), QStringLiteral("b"), 0, 0), 0);
    }

    void delayPersistsSameBootAndNewBoot()
    {
        const QString file = m_tmp.filePath(QStringLiteral("state/tessera/auth-state.json"));
        AuthClock::setOverride(100000, QStringLiteral("boot-1"));
        AuthState::instance()->setPath(file);
        pa()->reloadState();
        pa()->setLockoutScale(1.0);
        for (int i = 0; i < 5; ++i)
            verifyAndWait(QStringLiteral("000000"), false);
        QCOMPARE(pa()->lockoutRemaining(), 60);
        AuthClock::setOverride(170000, QStringLiteral("boot-1")); // the minute is over
        QVERIFY(!pa()->lockedOut());
        verifyAndWait(QStringLiteral("000000"), false);
        QCOMPARE(pa()->lockoutRemaining(), 300);

        // The file: 0600 in a 0700 directory, boot id + CLOCK_BOOTTIME end, never wall-clock time.
        struct stat st;
        QCOMPARE(::stat(QFile::encodeName(file).constData(), &st), 0);
        QCOMPARE(int(st.st_mode & 0777), 0600);
        QCOMPARE(::stat(QFile::encodeName(QFileInfo(file).absolutePath()).constData(), &st), 0);
        QCOMPARE(int(st.st_mode & 0777), 0700);
        QFile f(file);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
        QCOMPARE(o.value(QStringLiteral("bootId")).toString(), QStringLiteral("boot-1"));
        QCOMPARE(o.value(QStringLiteral("failed")).toInt(), 6);
        QCOMPARE(o.value(QStringLiteral("lockoutEndMs")).toDouble(), 470000.0);

        // Shell restart 100 s later in the same boot: 200 s left.
        AuthClock::setOverride(270000, QStringLiteral("boot-1"));
        AuthState::instance()->setPath(file);
        pa()->reloadState();
        QCOMPARE(pa()->failedAttempts(), 6);
        QCOMPARE(pa()->lockoutRemaining(), 200);

        // Reboot: CLOCK_BOOTTIME restarted near 0, the wall clock is not trusted: the full 5 min again.
        AuthClock::setOverride(5000, QStringLiteral("boot-2"));
        AuthState::instance()->setPath(file);
        pa()->reloadState();
        QCOMPARE(pa()->lockoutRemaining(), 300);

        // A correct code clears everything, on disk too.
        AuthClock::setOverride(5000 + 301000, QStringLiteral("boot-2"));
        verifyAndWait(QStringLiteral("123456"), true);
        AuthState::instance()->setPath(file);
        pa()->reloadState();
        QCOMPARE(pa()->failedAttempts(), 0);
        QVERIFY(!pa()->lockedOut());
    }

    void formatIsLearnedFromTheLength()
    {
        QVERIFY(pa()->formatKnown()); // mock: 123456
        QCOMPARE(pa()->kind(), QStringLiteral("digits"));
        QCOMPARE(pa()->digits(), 6);

        pa()->clearFormat(); // fresh install: assumed digits/6
        QVERIFY(!pa()->formatKnown());
        QCOMPARE(pa()->digits(), 6);
        QVERIFY(!pa()->variableLength());

        pa()->learnFormat(QStringLiteral("1234"));
        QVERIFY(pa()->formatKnown());
        QCOMPARE(pa()->digits(), 4);
        const QVariantMap stored = SettingsStore::instance()->value(QStringLiteral("passcodeFormat")).toMap();
        QCOMPARE(stored.value(QStringLiteral("kind")).toString(), QStringLiteral("digits"));
        QCOMPARE(stored.value(QStringLiteral("length")).toInt(), 4);
        QVERIFY(stored.value(QStringLiteral("learned")).toBool());
        QVERIFY(!stored.contains(QStringLiteral("code")));

        pa()->learnFormat(QStringLiteral("123456")); // known: no-op
        QCOMPARE(pa()->digits(), 4);

        pa()->clearFormat();
        pa()->learnFormat(QStringLiteral("12345"));
        QCOMPARE(pa()->kind(), QStringLiteral("custom"));
        QVERIFY(pa()->variableLength());

        pa()->clearFormat();
        pa()->learnFormat(QStringLiteral("123456"));
        QCOMPARE(pa()->kind(), QStringLiteral("digits"));
        QCOMPARE(pa()->digits(), 6);
    }

    void sessionFormatFromTheOptionsSheet()
    {
        pa()->clearFormat();
        pa()->setSessionFormat(QStringLiteral("digits"), 4);
        QCOMPARE(pa()->digits(), 4);
        QVERIFY(!pa()->formatKnown()); // only chosen for this session
        pa()->setSessionFormat(QStringLiteral("custom"));
        QVERIFY(pa()->variableLength());
        pa()->learnFormat(QStringLiteral("98765432")); // a correct code in session-chosen mode is learned
        QVERIFY(pa()->formatKnown());
        QCOMPARE(pa()->kind(), QStringLiteral("custom"));
        pa()->setVariableLength(false);
    }

    void changeCodeInMock()
    {
        QCOMPARE(change(QStringLiteral("123456"), QStringLiteral("1234"), QStringLiteral("digits")),
                 qMakePair(true, QString()));
        QCOMPARE(pa()->mockCode(), QStringLiteral("1234"));
        QCOMPARE(pa()->digits(), 4);
        QVERIFY(pa()->formatKnown());

        // Wrong old code: an attempt is counted (same counter as the lock screen).
        QCOMPARE(change(QStringLiteral("9999"), QStringLiteral("123456"), QStringLiteral("digits")),
                 qMakePair(false, QStringLiteral("wrongOld")));
        QCOMPARE(pa()->failedAttempts(), 1);

        // Invalid new codes are refused before anything is checked.
        QCOMPARE(change(QStringLiteral("1234"), QStringLiteral("12345"), QStringLiteral("digits")).second,
                 QStringLiteral("invalidNew"));
        QCOMPARE(change(QStringLiteral("1234"), QStringLiteral("12a456"), QStringLiteral("custom")).second,
                 QStringLiteral("invalidNew"));
        QCOMPARE(change(QStringLiteral("1234"), QStringLiteral("123"), QStringLiteral("custom")).second,
                 QStringLiteral("invalidNew"));
        QCOMPARE(pa()->failedAttempts(), 1);

        QCOMPARE(change(QStringLiteral("1234"), QStringLiteral("24681357"), QStringLiteral("custom")),
                 qMakePair(true, QString()));
        QVERIFY(pa()->variableLength());
        QCOMPARE(pa()->failedAttempts(), 0);
        QCOMPARE(change(QStringLiteral("24681357"), QStringLiteral("123456"), QStringLiteral("digits")).first, true);
    }

    void changeCodeDelayedIsRefused()
    {
        pa()->setLockoutScale(10);
        for (int i = 0; i < 5; ++i)
            verifyAndWait(QStringLiteral("000000"), false);
        QVERIFY(pa()->lockedOut());
        QCOMPARE(change(QStringLiteral("123456"), QStringLiteral("654321"), QStringLiteral("digits")).second,
                 QStringLiteral("delayed"));
    }

    void changeCodeThroughTheHelper_data()
    {
        QTest::addColumn<int>("exitCode");
        QTest::addColumn<bool>("ok");
        QTest::addColumn<QString>("error");
        QTest::addColumn<int>("failures");
        QTest::newRow("changed") << 0 << true << QString() << 0;
        QTest::newRow("wrong old") << 2 << false << QStringLiteral("wrongOld") << 1;
        QTest::newRow("pam refused") << 3 << false << QStringLiteral("rejected") << 0;
        QTest::newRow("pam error") << 4 << false << QStringLiteral("system") << 0;
    }

    void changeCodeThroughTheHelper()
    {
        QFETCH(int, exitCode);
        QFETCH(bool, ok);
        QFETCH(QString, error);
        QFETCH(int, failures);
        const QString out = m_tmp.filePath(QStringLiteral("helper-stdin"));
        QFile::remove(out);
        qputenv("FAKE_CHAUTHTOK_OUT", QFile::encodeName(out));
        pa()->setBackendForTesting(QStringLiteral("pam"));
        pa()->setHelperPathForTesting(writeFakeHelper(exitCode));
        pa()->clearFormat();
        const auto r = change(QStringLiteral("147147"), QStringLiteral("2468"), QStringLiteral("digits"));
        QCOMPARE(r.first, ok);
        QCOMPARE(r.second, error);
        QCOMPARE(pa()->failedAttempts(), failures);
        QVERIFY(!pa()->busy());
        QCOMPARE(pa()->formatKnown(), ok); // the format is stored only after a change
        QFile f(out);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), QByteArray("147147\0" "2468\0", 12)); // old NUL new NUL, nothing else
        pa()->setBackendForTesting(QStringLiteral("mock"));
    }

    // The whole 4-digit path on a real libpam with the shipped service files (pam_unix replaced by
    // the test module, see CMakeLists.txt): Settings' change from the install password 147147 to a
    // 4-digit code through the helper, the stored format (4 digits, auto-submit), unlocking with the
    // new code through PAM service "tessera", and the escalating delays for wrong 4-digit codes.
    void fourDigitCodeThroughPam()
    {
#if !defined(TESSERA_TEST_PAM_DIR) || !defined(TESSERA_HAVE_PAM)
        QSKIP("libpam without pam_start_confdir: no PAM test stack");
#else
        const struct passwd *pw = getpwuid(getuid());
        QVERIFY(pw);
        const QString db = QStringLiteral(TESSERA_TEST_PAM_DIR "/passwords");
        auto setPassword = [&](const QByteArray &password) {
            QFile f(db);
            QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
            f.write(QByteArray(pw->pw_name) + ':' + password + '\n');
        };
        auto password = [&] {
            QFile f(db);
            if (!f.open(QIODevice::ReadOnly))
                return QByteArray();
            const QByteArray line = f.readAll().trimmed();
            return line.mid(line.indexOf(':') + 1);
        };
        setPassword("147147");
        PasscodeAuth::setPamConfDirForTesting(QStringLiteral(TESSERA_TEST_PAM_DIR "/pam.d"));
        pa()->setBackendForTesting(QStringLiteral("pam"));
        pa()->setHelperPathForTesting(QStringLiteral(TESSERA_TEST_CHAUTHTOK));
        pa()->clearFormat(); // fresh install: digits/6 assumed
        QCOMPARE(pa()->digits(), 6);
        verifyAndWait(QStringLiteral("147147"), true);

        QSignalSpy formats(pa(), &PasscodeAuth::formatChanged);
        auto r = change(QStringLiteral("147147"), QStringLiteral("1234"), QStringLiteral("digits"));
        QCOMPARE(r, qMakePair(true, QString()));
        QCOMPARE(password(), QByteArray("1234"));    // the account password (login, sudo, SSH)
        QVERIFY(formats.size() > 0);
        QCOMPARE(pa()->kind(), QStringLiteral("digits"));
        QCOMPARE(pa()->digits(), 4);                  // the pad shows 4 dots, submits on the 4th
        QVERIFY(pa()->formatKnown());
        const QVariantMap stored = SettingsStore::instance()->value(QStringLiteral("passcodeFormat")).toMap();
        QCOMPARE(stored.value(QStringLiteral("kind")).toString(), QStringLiteral("digits"));
        QCOMPARE(stored.value(QStringLiteral("length")).toInt(), 4);
        QVERIFY(!stored.contains(QStringLiteral("learned")));

        verifyAndWait(QStringLiteral("147147"), false); // the old code no longer opens
        verifyAndWait(QStringLiteral("1234"), true);
        QCOMPARE(pa()->failedAttempts(), 0);

        // Wrong 4-digit codes: no delay for four, 1 minute after the fifth (scaled down here).
        pa()->setLockoutScale(10);
        for (int i = 0; i < 4; ++i)
            verifyAndWait(QStringLiteral("4321"), false);
        QVERIFY(!pa()->lockedOut());
        verifyAndWait(QStringLiteral("4321"), false);
        QCOMPARE(pa()->failedAttempts(), 5);
        QVERIFY(pa()->lockedOut());
        QVERIFY(pa()->lockoutRemaining() > 60 * 10 - 5);
        // the right code is not even tried while delayed
        bool ran = true;
        pa()->verifyWith(QStringLiteral("1234"), [&](bool, bool didRun) { ran = didRun; });
        QVERIFY(!ran);
        pa()->reset();

        // A wrong current code counts as a failed attempt and leaves the password alone.
        r = change(QStringLiteral("0000"), QStringLiteral("5678"), QStringLiteral("digits"));
        QCOMPARE(r, qMakePair(false, QStringLiteral("wrongOld")));
        QCOMPARE(pa()->failedAttempts(), 1);
        QCOMPARE(password(), QByteArray("1234"));
        // Back to six digits.
        r = change(QStringLiteral("1234"), QStringLiteral("147147"), QStringLiteral("digits"));
        QCOMPARE(r, qMakePair(true, QString()));
        QCOMPARE(pa()->digits(), 6);

        PasscodeAuth::setPamConfDirForTesting(QString());
        pa()->setBackendForTesting(QStringLiteral("mock"));
#endif
    }

    void changeCodeWithoutTheHelper()
    {
        pa()->setBackendForTesting(QStringLiteral("pam"));
        pa()->setHelperPathForTesting(m_tmp.filePath(QStringLiteral("does-not-exist")));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("passcode helper missing")));
        QCOMPARE(change(QStringLiteral("147147"), QStringLiteral("2468"), QStringLiteral("digits")).second,
                 QStringLiteral("helperMissing"));
        QCOMPARE(pa()->failedAttempts(), 0);
        pa()->setBackendForTesting(QStringLiteral("mock"));
    }

    void legacyRecordTakesPrecedence()
    {
        auto *pc = Passcode::instance();
        QVERIFY(pc->set(QStringLiteral("4321")));
        QVERIFY(pa()->legacyRecord());
        QVERIFY(pa()->passcodeSet());
        QCOMPARE(pa()->kind(), QStringLiteral("digits"));
        QCOMPARE(pa()->digits(), 4);
        QVERIFY(pa()->formatKnown());
        verifyAndWait(QStringLiteral("123456"), false); // the mock code no longer opens
        verifyAndWait(QStringLiteral("4321"), true);
        // A successful change deletes the record: from then on only the account password.
        QCOMPARE(change(QStringLiteral("123456"), QStringLiteral("135790"), QStringLiteral("digits")).first, true);
        QVERIFY(!pc->isSet());
        QVERIFY(!pa()->legacyRecord());
        verifyAndWait(QStringLiteral("135790"), true);
        QCOMPARE(change(QStringLiteral("135790"), QStringLiteral("123456"), QStringLiteral("digits")).first, true);
    }

    void pamConversationOrder()
    {
#ifndef TESSERA_HAVE_PAM
        QSKIP("built without PAM");
#else
        auto ask = [](tessera_pam_secrets *s, const QList<int> &styles) {
            QList<pam_message> msgs;
            for (int st : styles)
                msgs.append(pam_message{st, "prompt text in any language"});
            QList<const pam_message *> ptrs;
            for (const pam_message &m : msgs)
                ptrs.append(&m);
            pam_response *resp = nullptr;
            const int rc = PasscodeAuth::pamConverse(int(ptrs.size()), ptrs.data(), &resp, s);
            QStringList answers;
            if (rc == PAM_SUCCESS) {
                for (int i = 0; i < styles.size(); ++i) {
                    answers << (resp[i].resp ? QString::fromUtf8(resp[i].resp) : QStringLiteral("-"));
                    free(resp[i].resp);
                }
                free(resp);
            } else {
                answers << QStringLiteral("error");
            }
            return answers;
        };
        tessera_pam_secrets auth{"147147", nullptr, 0, 0, nullptr};
        QCOMPARE(ask(&auth, {PAM_PROMPT_ECHO_OFF, PAM_TEXT_INFO}), QStringList({"147147", "-"}));
        QCOMPARE(ask(&auth, {PAM_PROMPT_ECHO_OFF}), QStringList({"147147"}));
        QCOMPARE(ask(&auth, {PAM_ERROR_MSG, PAM_PROMPT_ECHO_ON}), QStringList({"-", "147147"}));
        QCOMPARE(ask(&auth, {PAM_PROMPT_ECHO_OFF, 99}), QStringList({"error"}));

        // pam_chauthtok: current password first, then new + retype; one prompt per call or batched.
        tessera_pam_secrets chg{"147147", "2468", 1, 0, nullptr};
        QCOMPARE(ask(&chg, {PAM_TEXT_INFO, PAM_PROMPT_ECHO_OFF}), QStringList({"-", "147147"}));
        QCOMPARE(ask(&chg, {PAM_PROMPT_ECHO_OFF}), QStringList({"2468"}));
        QCOMPARE(ask(&chg, {PAM_PROMPT_ECHO_OFF}), QStringList({"2468"}));
        tessera_pam_secrets chg2{"147147", "2468", 1, 0, nullptr};
        QCOMPARE(ask(&chg2, {PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_OFF}),
                 QStringList({"147147", "2468", "2468"}));
#endif
    }

    void failDelayCallbackIsInstalled()
    {
#ifndef TESSERA_HAVE_PAM
        QSKIP("built without PAM");
#else
        tessera_pam_secrets s{"x", nullptr, 0, 0, nullptr};
        pam_conv conv{&tessera_pam_converse, &s};
        pam_handle_t *h = nullptr;
        // No authentication happens: the handle only carries items.
        QCOMPARE(pam_start("tessera-test-no-such-service", "nobody", &conv, &h), PAM_SUCCESS);
        QVERIFY(PasscodeAuth::disablePamFailDelay(h));
        const void *item = nullptr;
        QCOMPARE(pam_get_item(h, PAM_FAIL_DELAY, &item), PAM_SUCCESS);
        QCOMPARE(item, static_cast<const void *>(PasscodeAuth::pamFailDelayCallback()));
        pam_end(h, PAM_SUCCESS);
#endif
    }

    void cleanupTestCase()
    {
        AuthClock::setOverride(-1, QString());
        AuthState::instance()->setPath(QString());
        pa()->reset();
    }
};

QTEST_MAIN(TestPasscodeAuth)
#include "tst_passcodeauth.moc"
