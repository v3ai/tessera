// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-chauthtok refuses bad callers and bad input before it ever reaches PAM
// (docs/specs/biometrics.md 4.5, 10.2). The helper is not setuid in the build tree; every case here
// exits before pam_start, which the timing check confirms (a PAM failure sleeps 2 s).
#include <QElapsedTimer>
#include <QProcess>
#include <QTest>

#include <fcntl.h>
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
};

QTEST_GUILESS_MAIN(TestChauthtok)
#include "tst_chauthtok.moc"
