// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-chauthtok refuses bad callers and bad input before it ever reaches PAM
// (docs/specs/biometrics.md 4.5, 10.2). The helper is not setuid in the build tree; those cases
// exit before pam_start, which the timing check confirms (a PAM failure sleeps 2 s).
//
// The *ThroughPam cases run a test build of the same helper against a real libpam with the shipped
// /etc/pam.d/tessera-passwd (packaging/pam.d), pam_unix swapped for tests/pam/pam_tessera_test.so,
// which keeps the passwords in a file and refuses like pam_unix does (same as old, minlen).
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QTest>

#include <fcntl.h>
#include <pwd.h>
#include <stdlib.h>
#include <unistd.h>

class TestChauthtok : public QObject
{
    Q_OBJECT

    static QString helper()
    {
#ifdef TESSERA_CHAUTHTOK_BIN
        return QStringLiteral(TESSERA_CHAUTHTOK_BIN);
#else
        return QString();
#endif
    }

    // Runs the helper; returns its exit code (-1 = did not exit normally).
    static int run(const QByteArray &input, const QStringList &args = {}, const QString &stdinFile = {},
                   qint64 *elapsed = nullptr)
    {
        QProcess p;
        p.setProgram(helper());
        p.setArguments(args);
        if (!stdinFile.isEmpty())
            p.setStandardInputFile(stdinFile);
        QElapsedTimer t;
        t.start();
        p.start();
        if (!p.waitForStarted(5000))
            return -1;
        if (stdinFile.isEmpty()) {
            p.write(input);
            p.closeWriteChannel();
        }
        if (!p.waitForFinished(10000)) {
            p.kill();
            return -1;
        }
        if (elapsed)
            *elapsed = t.elapsed();
        return p.exitStatus() == QProcess::NormalExit ? p.exitCode() : -1;
    }

    // The fake PAM stack (CMake: test-pam/tst_chauthtok).
    static QString pamDir()
    {
#ifdef TESSERA_TEST_PAM_DIR
        return QStringLiteral(TESSERA_TEST_PAM_DIR);
#else
        return QString();
#endif
    }
    static QString pamHelper()
    {
#ifdef TESSERA_TEST_CHAUTHTOK
        return QStringLiteral(TESSERA_TEST_CHAUTHTOK);
#else
        return QString();
#endif
    }
    static QByteArray userName()
    {
        const struct passwd *pw = getpwuid(getuid());
        return pw ? QByteArray(pw->pw_name) : QByteArray();
    }
    // The account password the fake pam_unix holds for the caller.
    static void setAccountPassword(const QByteArray &password)
    {
        QFile f(pamDir() + QStringLiteral("/passwords"));
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(userName() + ':' + password + '\n');
    }
    static QByteArray accountPassword()
    {
        QFile f(pamDir() + QStringLiteral("/passwords"));
        if (!f.open(QIODevice::ReadOnly))
            return {};
        for (const QByteArray &line : f.readAll().split('\n'))
            if (line.startsWith(userName() + ':'))
                return line.mid(userName().size() + 1);
        return {};
    }
    // Runs the PAM-backed helper; returns the exit code and fills `err` with its stderr.
    static int runPam(const QByteArray &input, QByteArray *err = nullptr, qint64 *elapsed = nullptr)
    {
        QProcess p;
        p.setProgram(pamHelper());
        QElapsedTimer t;
        t.start();
        p.start();
        if (!p.waitForStarted(5000))
            return -1;
        p.write(input);
        p.closeWriteChannel();
        if (!p.waitForFinished(15000)) {
            p.kill();
            return -1;
        }
        if (elapsed)
            *elapsed = t.elapsed();
        if (err)
            *err = p.readAllStandardError();
        return p.exitStatus() == QProcess::NormalExit ? p.exitCode() : -1;
    }
    static void needPam()
    {
        if (pamHelper().isEmpty())
            QSKIP("libpam without pam_start_confdir: no PAM-backed helper build");
    }

    static QByteArray fields(const QByteArray &a, const QByteArray &b)
    {
        QByteArray x = a;
        x.append('\0');
        x.append(b);
        x.append('\0');
        return x;
    }

private Q_SLOTS:
    void initTestCase()
    {
        if (helper().isEmpty())
            QSKIP("built without PAM: no tessera-chauthtok");
        if (getuid() == 0)
            QSKIP("the helper refuses root callers; run the tests as a normal user");
    }

    void refusesArguments()
    {
        qint64 ms = 0;
        QCOMPARE(run(fields("147147", "123456"), {QStringLiteral("root")}, {}, &ms), 5);
        QVERIFY(ms < 1500);
    }

    void refusesTerminalStdin()
    {
        const int master = posix_openpt(O_RDWR | O_NOCTTY);
        if (master < 0)
            QSKIP("no pseudo terminals");
        QVERIFY(grantpt(master) == 0 && unlockpt(master) == 0);
        const QString slave = QString::fromLocal8Bit(ptsname(master));
        qint64 ms = 0;
        QCOMPARE(run({}, {}, slave, &ms), 5);
        QVERIFY(ms < 1500);
        ::close(master);
    }

    void refusesNonDigitNewCode()
    {
        qint64 ms = 0;
        QCOMPARE(run(fields("147147", "12ab56"), {}, {}, &ms), 3);
        QVERIFY(ms < 1500);
        QCOMPARE(run(fields("147147", "123")), 3);            // too short
        QCOMPARE(run(fields("147147", QByteArray(33, '1'))), 3); // too long
        QCOMPARE(run(fields("147147", "")), 3);
    }

    void refusesOversizeOrMalformedInput()
    {
        qint64 ms = 0;
        QCOMPARE(run(QByteArray(400, '1'), {}, {}, &ms), 5);
        QVERIFY(ms < 1500);
        QCOMPARE(run(fields(QByteArray(65, 'x'), "123456")), 5); // old longer than 64 bytes
        QCOMPARE(run(QByteArray("147147")), 5);                  // no separator
        QCOMPARE(run(QByteArray("147147\0" "123456", 13)), 5);   // second field unterminated
        QCOMPARE(run(fields("147147", "123456") + "extra"), 5);  // trailing data
        QCOMPARE(run(fields("", "123456")), 5);                  // empty old password
        QCOMPARE(run({}), 5);                                    // nothing at all
    }

    // The shipped tessera-passwd stack lets the account password become a 4-digit code
    // (pam_unix minlen=4) and nothing in it judges "strength" (no pwquality / cracklib / obscure).
    void shippedPasswdStackAllowsFourDigits()
    {
#ifndef TESSERA_SHIPPED_PAM_DIR
        QSKIP("built without the PAM test stack");
#else
        QFile f(QStringLiteral(TESSERA_SHIPPED_PAM_DIR "/tessera-passwd"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        int passwordLines = 0;
        for (QByteArray line : f.readAll().split('\n')) {
            line = line.simplified();
            if (line.isEmpty() || line.startsWith('#'))
                continue;
            QVERIFY2(!line.contains("pwquality") && !line.contains("cracklib") && !line.contains("passwdqc")
                         && !line.contains("obscure"),
                     line.constData());
            if (line.startsWith("password")) {
                ++passwordLines;
                QVERIFY2(line.contains("pam_unix.so"), line.constData());
                const QRegularExpression minlen(QStringLiteral("\\bminlen=(\\d+)"));
                const auto m = minlen.match(QString::fromLatin1(line));
                QVERIFY2(m.hasMatch(), "pam_unix needs an explicit minlen (its default may be 6)");
                QVERIFY(m.captured(1).toInt() <= 4);
            }
        }
        QCOMPARE(passwordLines, 1);
#endif
    }

    // 147147 (the install password) -> 1234: exit 0 and the account password is now the 4 digits.
    // PAM is asked current, new, retype once each (no refused first try).
    void changesToFourDigitsThroughPam()
    {
        needPam();
        setAccountPassword("147147");
        QByteArray err;
        QCOMPARE(runPam(fields("147147", "1234"), &err), 0);
        QCOMPARE(accountPassword(), QByteArray("1234"));
        QVERIFY2(!err.contains("has not been changed"), err.constData());
        QVERIFY2(!err.contains("longer password"), err.constData());
        // and back to six digits, starting from the 4-digit code
        QCOMPARE(runPam(fields("1234", "147147"), &err), 0);
        QCOMPARE(accountPassword(), QByteArray("147147"));
    }

    void wrongOldPasswordThroughPam()
    {
        needPam();
        setAccountPassword("147147");
        qint64 ms = 0;
        QCOMPARE(runPam(fields("000000", "1234"), nullptr, &ms), 2);
        QVERIFY2(ms >= 1900, "a failed authentication waits 2 s");
        QCOMPARE(accountPassword(), QByteArray("147147"));
    }

    // PAM refusing the new password is exit 3 (Settings: "This passcode isn't allowed").
    void samePasswordRefusedThroughPam()
    {
        needPam();
        setAccountPassword("1234");
        QByteArray err;
        QCOMPARE(runPam(fields("1234", "1234"), &err), 3);
        QVERIFY2(err.contains("has not been changed"), err.constData());
        QCOMPARE(accountPassword(), QByteArray("1234"));
    }
};

QTEST_GUILESS_MAIN(TestChauthtok)
#include "tst_chauthtok.moc"
