// SPDX-License-Identifier: GPL-3.0-or-later
// AppPrewarmer + AppModel: a first-party app is handed to the idle host, everything else (and
// every failure) is started from its Exec line. The host here is a shell script that records
// the launch message; the real tessera-apphost is covered by kit.tst_apphost and the nested
// run apps.nested_prewarm.
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "appprewarmer.h"
#include "appwindowmodel.h"
#include "session.h"

#include <csignal>

class TestPrewarm : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    QList<QStringList> m_started;
    QStringList m_extraEnv;

    static bool write(const QString &path, const QByteArray &content, bool executable = false)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate) || f.write(content) != content.size())
            return false;
        f.close();
        return !executable || f.setPermissions(f.permissions() | QFile::ExeOwner | QFile::ExeUser);
    }

    QString out(const char *name) const { return m_tmp.filePath(QLatin1String(name)); }

    QJsonObject received() const
    {
        QFile f(out("message"));
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }

    static bool alive(qint64 pid) { return pid > 0 && ::kill(pid_t(pid), 0) == 0; }
    int wait(int ms) const { return ms * Session::instance()->timeoutScale(); }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        // The stand-in host: remember who we are, wait for one line, record it, stay around
        // for a moment like an app would. End of input without a line: just go.
        // Each file is written next to its name and renamed into place: the tests wait for a
        // file to exist and read it at once, and `echo > file` creates it before it writes
        // (CI read an empty launch message now and then).
        const QByteArray pid = out("pid").toLocal8Bit(), env = out("env").toLocal8Bit(), msg = out("message").toLocal8Bit();
        const QByteArray host = "#!/bin/sh\necho $$ > '" + pid + ".new' && mv '" + pid + ".new' '" + pid + "'\n"
                                "echo \"$TESSERA_SAFE_AREA|$PREWARM_TEST\" > '" + env + ".new' && mv '" + env + ".new' '" + env + "'\n"
                                "if read line; then echo \"$line\" > '" + msg + ".new' && mv '" + msg + ".new' '" + msg + "'; sleep 1; fi\n";
        QVERIFY(write(out("tessera-apphost"), host, true));
        QVERIFY(write(out("bin/tessera-app-notes"), "#!/bin/sh\n", true));
        const QByteArray notes = "[Desktop Entry]\nType=Application\nName=Notes\nExec=" + out("bin/tessera-app-notes").toLocal8Bit()
                                 + " %u\nX-Tessera-App=true\nX-Tessera-Module=TesseraApp.Notes\nX-Tessera-Suspend=true\nMimeType=text/plain;\n"
                                   "Actions=new;\n\n[Desktop Action new]\nName=New Note\nExec="
                                 + out("bin/tessera-app-notes").toLocal8Bit() + " --new\n";
        QVERIFY(write(m_tmp.filePath(QStringLiteral("apps/org.tessera.Notes.desktop")), notes));
        // No module: a Kit app that must not be hosted (NO_PREWARM), and a foreign app.
        QVERIFY(write(m_tmp.filePath(QStringLiteral("apps/org.tessera.Web.desktop")),
                      "[Desktop Entry]\nType=Application\nName=Web\nExec=/usr/bin/web\nX-Tessera-App=true\n"));
        QVERIFY(write(m_tmp.filePath(QStringLiteral("apps/org.example.Other.desktop")),
                      "[Desktop Entry]\nType=Application\nName=Other\nExec=/usr/bin/other\nX-Tessera-Module=TesseraApp.Other\n"));
        AppModel *apps = AppModel::instance();
        apps->setApplicationDirs({m_tmp.filePath(QStringLiteral("apps"))});
        apps->setProcessStarter([this](const QStringList &argv) {
            m_started << argv;
            return qint64(4242);
        });
        apps->setHostInTests(true);
        AppPrewarmer *p = AppPrewarmer::instance();
        p->setProgramProvider([this] { return out("tessera-apphost"); });
        p->setEnvironmentProvider([this] { return AppModel::instance()->hostEnvironment() + m_extraEnv; });
        p->setStartDelayMs(600000); // the tests spawn by hand
        p->setRespawnDelayMs(600000);
        p->setEnabled(true);
    }

    void cleanupTestCase()
    {
        AppPrewarmer::instance()->setEnabled(false);
        AppModel::instance()->setHostInTests(false);
        AppModel::instance()->setProcessStarter(nullptr);
    }

    void init()
    {
        m_started.clear();
        m_extraEnv = {QStringLiteral("PREWARM_TEST=1")};
        AppPrewarmer::instance()->discard();
        AppModel::instance()->setPendingLaunchMs(0);
        AppWindowModel::instance()->closeAll();
        for (const char *f : {"pid", "message", "env"})
            QFile::remove(out(f));
    }

    void desktopKey()
    {
        const AppModel *apps = AppModel::instance();
        QCOMPARE(apps->find(QStringLiteral("org.tessera.Notes"))->entry.tesseraModule, QStringLiteral("TesseraApp.Notes"));
        QVERIFY(apps->find(QStringLiteral("org.tessera.Web"))->entry.tesseraModule.isEmpty());
        // X-Tessera-Suspend is its own key: off unless the app opted in.
        QVERIFY(apps->find(QStringLiteral("org.tessera.Notes"))->entry.suspendable);
        QVERIFY(!apps->find(QStringLiteral("org.tessera.Web"))->entry.suspendable);
        // Hosted: the app's own executable, with its arguments.
        const QStringList argv{out("bin/tessera-app-notes"), QStringLiteral("file:///a.txt")};
        const QJsonObject m = apps->hostMessage(QStringLiteral("org.tessera.Notes"), argv);
        QCOMPARE(m.value(QStringLiteral("module")).toString(), QStringLiteral("TesseraApp.Notes"));
        QCOMPARE(m.value(QStringLiteral("desktopId")).toString(), QStringLiteral("org.tessera.Notes"));
        QCOMPARE(m.value(QStringLiteral("title")).toString(), QStringLiteral("Notes"));
        QCOMPARE(m.value(QStringLiteral("argv")).toVariant().toStringList(), argv);
        // Not hosted: another program in front, no module, a module on a foreign app.
        QVERIFY(apps->hostMessage(QStringLiteral("org.tessera.Notes"), {QStringLiteral("foot"), QStringLiteral("-e")}).isEmpty());
        QVERIFY(apps->hostMessage(QStringLiteral("org.tessera.Web"), {QStringLiteral("/usr/bin/web")}).isEmpty());
        QVERIFY(apps->hostMessage(QStringLiteral("org.example.Other"), {QStringLiteral("/usr/bin/other")}).isEmpty());
        QVERIFY(apps->hostMessage(QString(), argv).isEmpty());
    }

    void hostTakesTheLaunch()
    {
        AppPrewarmer *p = AppPrewarmer::instance();
        QSignalSpy started(AppModel::instance(), &AppModel::processStarted);
        QVERIFY(p->spawnNow());
        QVERIFY(p->ready());
        const qint64 spare = p->sparePid();
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out("pid")), wait(5000));
        QVERIFY(alive(spare));

        QVERIFY(AppModel::instance()->launchWithUrl(QStringLiteral("org.tessera.Notes"), QStringLiteral("file:///tmp/a b.txt")));
        // The host's pid is the app's pid, and nothing was exec'd.
        QCOMPARE(started.size(), 1);
        QCOMPARE(started.first().at(2).toLongLong(), spare);
        QVERIFY(m_started.isEmpty());
        QVERIFY(!p->ready());
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out("message")), wait(5000));
        const QJsonObject m = received();
        QCOMPARE(m.value(QStringLiteral("module")).toString(), QStringLiteral("TesseraApp.Notes"));
        QCOMPARE(m.value(QStringLiteral("argv")).toVariant().toStringList(),
                 (QStringList{out("bin/tessera-app-notes"), QStringLiteral("file:///tmp/a b.txt")}));
        // The host got the environment of a Kit app (and is its own process, in its own session).
        QFile env(out("env"));
        QVERIFY(env.open(QIODevice::ReadOnly));
        QVERIFY(env.readAll().trimmed().endsWith("|1"));
        QFile pid(out("pid"));
        QVERIFY(pid.open(QIODevice::ReadOnly));
        QCOMPARE(pid.readAll().trimmed().toLongLong(), spare);
        QVERIFY(::getsid(pid_t(spare)) != ::getsid(0));
        // Killed before the shell under memory pressure, and nobody's zombie: not our child.
        QFile oom(QStringLiteral("/proc/%1/oom_score_adj").arg(spare));
        QVERIFY(oom.open(QIODevice::ReadOnly));
        QCOMPARE(oom.readAll().trimmed(), QByteArray("200"));
        QFile stat(QStringLiteral("/proc/%1/stat").arg(spare));
        QVERIFY(stat.open(QIODevice::ReadOnly));
        const QList<QByteArray> fields = stat.readAll().split(')').last().trimmed().split(' ');
        QVERIFY(fields.size() > 2);
        QVERIFY(fields.at(1).toLongLong() != ::getpid());
        // The pid maps back to the app, like an exec'd one.
        QCOMPARE(AppModel::instance()->resolveAppId(spare, QString()), QStringLiteral("org.tessera.Notes"));
        AppModel::instance()->forgetPid(spare);
    }

    void desktopActionIsHosted()
    {
        AppPrewarmer *p = AppPrewarmer::instance();
        QVERIFY(p->spawnNow());
        QVERIFY(AppModel::instance()->launchAction(QStringLiteral("org.tessera.Notes"), QStringLiteral("new")));
        QVERIFY(m_started.isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out("message")), wait(5000));
        QCOMPARE(received().value(QStringLiteral("argv")).toVariant().toStringList(),
                 (QStringList{out("bin/tessera-app-notes"), QStringLiteral("--new")}));
    }

    void otherAppsAreExecd()
    {
        AppPrewarmer *p = AppPrewarmer::instance();
        QVERIFY(p->spawnNow());
        const qint64 spare = p->sparePid();
        QVERIFY(AppModel::instance()->launch(QStringLiteral("org.tessera.Web")));
        QVERIFY(AppModel::instance()->launch(QStringLiteral("org.example.Other")));
        QCOMPARE(m_started.size(), 2);
        // The host is still there for the next first-party app.
        QVERIFY(p->ready());
        QCOMPARE(p->sparePid(), spare);
    }

    void noHostMeansExec()
    {
        QVERIFY(!AppPrewarmer::instance()->ready());
        QVERIFY(AppModel::instance()->launch(QStringLiteral("org.tessera.Notes")));
        QCOMPARE(m_started.size(), 1);
        QCOMPARE(m_started.first().first(), out("bin/tessera-app-notes"));
    }

    void changedEnvironmentMeansExec()
    {
        AppPrewarmer *p = AppPrewarmer::instance();
        QVERIFY(p->spawnNow());
        const qint64 spare = p->sparePid();
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out("pid")), wait(5000));
        m_extraEnv = {QStringLiteral("PREWARM_TEST=2")}; // e.g. new safe-area insets
        QVERIFY(AppModel::instance()->launch(QStringLiteral("org.tessera.Notes")));
        QCOMPARE(m_started.size(), 1);
        QVERIFY(!p->ready());
        // The outdated host ends by itself (its control socket closed) and never saw a message.
        QTRY_VERIFY_WITH_TIMEOUT(!alive(spare), wait(5000));
        QVERIFY(!QFile::exists(out("message")));
    }

    void deadHostMeansExec()
    {
        AppPrewarmer *p = AppPrewarmer::instance();
        QSignalSpy lost(p, &AppPrewarmer::spareLost);
        QVERIFY(p->spawnNow());
        const qint64 spare = p->sparePid();
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out("pid")), wait(5000));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("app host pid \\d+ went away before it was used")));
        ::kill(pid_t(spare), SIGKILL);
        QTRY_COMPARE_WITH_TIMEOUT(lost.size(), 1, wait(5000));
        QVERIFY(!p->ready());
        QVERIFY(AppModel::instance()->launch(QStringLiteral("org.tessera.Notes")));
        QCOMPARE(m_started.size(), 1);
    }

    void disablingEndsTheHost()
    {
        AppPrewarmer *p = AppPrewarmer::instance();
        QVERIFY(p->spawnNow());
        const qint64 spare = p->sparePid();
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out("pid")), wait(5000));
        p->setEnabled(false);
        QVERIFY(!p->ready());
        QTRY_VERIFY_WITH_TIMEOUT(!alive(spare), wait(5000));
        p->setEnabled(true);
    }
};

QTEST_MAIN(TestPrewarm)
#include "tst_prewarm.moc"
