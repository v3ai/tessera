// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-apphost, the prewarmed host (runner/apprunner.h, runHost): it becomes the app named in
// its one launch message (process name, command line, arguments, app id), refuses anything
// else, and ends when its control input closes unused.
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QTest>

class TestAppHost : public QObject
{
    Q_OBJECT

    static QString bin(const QString &name) { return QCoreApplication::applicationDirPath() + QStringLiteral("/../bin/") + name; }
    static int scale() { return qMax(1, qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE")); }

    // The environment the shell gives a host, headless: offscreen platform, software renderer.
    static void start(QProcess &host, const QStringList &extraEnv = {})
    {
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.remove(QStringLiteral("WAYLAND_DISPLAY"));
        env.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("offscreen"));
        env.insert(QStringLiteral("QT_QUICK_BACKEND"), QStringLiteral("software"));
        env.insert(QStringLiteral("TESSERA_MOCK"), QStringLiteral("1"));
        env.insert(QStringLiteral("TESSERA_QML_DIR"), QCoreApplication::applicationDirPath() + QStringLiteral("/../qml"));
        env.insert(QStringLiteral("TESSERA_APPHOST_VERBOSE"), QStringLiteral("1"));
        for (const QString &e : extraEnv)
            env.insert(e.section(QLatin1Char('='), 0, 0), e.section(QLatin1Char('='), 1));
        host.setProcessEnvironment(env);
        host.setProgram(bin(QStringLiteral("tessera-apphost")));
        host.setArguments({QStringLiteral("--pad=") + QString(300, QLatin1Char('.'))});
        host.start();
    }

    // Wait for a line containing `needle` on the host's stderr; everything read is appended to `log`.
    static bool waitForLine(QProcess &host, const QByteArray &needle, QByteArray *log, int ms = 30000)
    {
        QElapsedTimer t;
        t.start();
        while (!log->contains(needle) && t.elapsed() < ms * scale()) {
            if (!host.waitForReadyRead(100) && host.state() == QProcess::NotRunning) {
                log->append(host.readAllStandardError());
                break;
            }
            log->append(host.readAllStandardError());
        }
        return log->contains(needle);
    }

    static QByteArray proc(qint64 pid, const char *file)
    {
        QFile f(QStringLiteral("/proc/%1/%2").arg(pid).arg(QLatin1String(file)));
        return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
    }

    static QByteArray message(const QString &module, const QStringList &argv)
    {
        return QJsonDocument(QJsonObject{{QStringLiteral("module"), module},
                                         {QStringLiteral("desktopId"), QStringLiteral("org.tessera.KitGallery")},
                                         {QStringLiteral("title"), QStringLiteral("Kit Gallery")},
                                         {QStringLiteral("argv"), QJsonArray::fromStringList(argv)}})
                   .toJson(QJsonDocument::Compact)
               + '\n';
    }

private Q_SLOTS:
    void initTestCase()
    {
        if (!QFile::exists(bin(QStringLiteral("tessera-apphost"))) || !QFile::exists(bin(QStringLiteral("tessera-app-kitgallery"))))
            QSKIP("tessera-apphost or the Kit Gallery is not built");
    }

    void becomesTheApp()
    {
        QProcess host;
        // The perf mode reports the first frame of the app the host became.
        start(host, {QStringLiteral("TESSERA_APP_PERF=1")});
        QVERIFY(host.waitForStarted());
        QByteArray log;
        QVERIFY2(waitForLine(host, "tessera-apphost: ready", &log), log.constData());
        const qint64 pid = host.processId();
        QCOMPARE(proc(pid, "comm").trimmed(), QByteArray("tessera-apphost"));

        const QString exe = QFileInfo(bin(QStringLiteral("tessera-app-kitgallery"))).absoluteFilePath();
        host.write(message(QStringLiteral("TesseraApp.Kitgallery"), {exe, QStringLiteral("--some=argument")}));
        host.closeWriteChannel();
        QVERIFY2(waitForLine(host, "\"label\":\"startup\"", &log), log.constData());
        // Same pid, the app's identity: comm (15 characters, as after an exec) and cmdline.
        QCOMPARE(host.processId(), pid);
        QCOMPARE(proc(pid, "comm").trimmed(), QByteArray("tessera-app-kit"));
        const QList<QByteArray> cmdline = proc(pid, "cmdline").split('\0');
        // Under QEMU user-mode emulation (the aarch64 package check on an x86 build host) the
        // kernel's cmdline is the emulator's own ("qemu-aarch64-static <program> <arguments>"),
        // taken from its start: the argv the host rewrites lives in guest memory and never shows
        // there. Only on a real kernel can the rewritten command line be checked.
        const bool emulated = !cmdline.isEmpty()
            && QFileInfo(QString::fromLocal8Bit(cmdline.first())).fileName().startsWith(QLatin1String("qemu-"));
        if (!emulated) {
            QVERIFY(cmdline.size() >= 2);
            QCOMPARE(cmdline.at(0), exe.toLocal8Bit());
            QCOMPARE(cmdline.at(1), QByteArray("--some=argument"));
        }
        QVERIFY2(log.contains("\"prewarmed\":true"), log.constData());
        // Nothing the app printed is a QML warning (the warm-up scene included).
        QVERIFY2(!log.contains(".qml:") && !log.contains("Warm.qml"), log.constData());
        host.kill();
        QVERIFY(host.waitForFinished());
    }

    void endsWithoutAMessage()
    {
        QProcess host;
        start(host);
        QVERIFY(host.waitForStarted());
        QByteArray log;
        QVERIFY2(waitForLine(host, "tessera-apphost: ready", &log), log.constData());
        host.closeWriteChannel(); // the shell went away, or prewarming was turned off
        QVERIFY(host.state() == QProcess::NotRunning || host.waitForFinished(30000 * scale()));
        QCOMPARE(host.exitStatus(), QProcess::NormalExit);
        QCOMPARE(host.exitCode(), 0);
    }

    void launchDuringWarmUp()
    {
        // The message is already waiting when the host starts: it is served, not lost.
        QProcess host;
        start(host, {QStringLiteral("TESSERA_APP_PERF=1"), QStringLiteral("TESSERA_APP_PERF_EXIT=1")});
        QVERIFY(host.waitForStarted());
        host.write(message(QStringLiteral("TesseraApp.Kitgallery"), {bin(QStringLiteral("tessera-app-kitgallery"))}));
        host.closeWriteChannel();
        QByteArray log;
        QVERIFY2(waitForLine(host, "\"label\":\"startup\"", &log), log.constData());
        QVERIFY(host.state() == QProcess::NotRunning || host.waitForFinished(30000 * scale()));
        QCOMPARE(host.exitCode(), 0);
    }

    void refusesBadMessages_data()
    {
        QTest::addColumn<QByteArray>("line");
        QTest::addColumn<int>("exitCode");
        const QStringList argv{bin(QStringLiteral("tessera-app-kitgallery"))};
        QTest::newRow("not json") << QByteArray("launch notes\n") << 2;
        QTest::newRow("a path as module") << message(QStringLiteral("/tmp/Evil"), argv) << 2;
        QTest::newRow("not an app module") << message(QStringLiteral("QtQuick.Controls"), argv) << 2;
        QTest::newRow("no argv") << message(QStringLiteral("TesseraApp.Kitgallery"), {}) << 2;
        QTest::newRow("unknown app") << message(QStringLiteral("TesseraApp.NoSuchApp"), argv) << 3;
    }

    void refusesBadMessages()
    {
        QFETCH(QByteArray, line);
        QFETCH(int, exitCode);
        QProcess host;
        start(host);
        QVERIFY(host.waitForStarted());
        host.write(line);
        host.closeWriteChannel();
        QVERIFY(host.state() == QProcess::NotRunning || host.waitForFinished(30000 * scale()));
        QCOMPARE(host.exitStatus(), QProcess::NormalExit);
        QCOMPARE(host.exitCode(), exitCode);
    }
};

QTEST_MAIN(TestAppHost)
#include "tst_apphost.moc"
