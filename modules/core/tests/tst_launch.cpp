// SPDX-License-Identifier: GPL-3.0-or-later
// Launch audit + shutdown safeguard (LaunchGuard, AppModel::startCommand), the "still starting"
// single-instance rule, AppImage entries, XDG_CURRENT_DESKTOP filtering and live directory watching.
// No process is ever started here: AppModel's process starter is replaced by a recorder.
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "appwindowmodel.h"
#include "launchguard.h"
#include "session.h"

#include <csignal>
#include <cstring>
#include <poll.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

using Argv = QStringList;

class TestLaunch : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    QList<QStringList> m_started;
    qint64 m_nextPid = 4242;

    static bool write(const QString &path, const QByteArray &content)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
            return false;
        return f.write(content) == content.size();
    }

    static QByteArray entry(const QByteArray &name, const QByteArray &exec, const QByteArray &extra = {})
    {
        return "[Desktop Entry]\nType=Application\nName=" + name + "\nExec=" + exec + "\n" + extra;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        AppModel::instance()->setProcessStarter([this](const QStringList &argv) {
            m_started << argv;
            return m_nextPid;
        });
    }

    void init()
    {
        m_started.clear();
        m_nextPid = 4242;
        AppModel::instance()->setPendingLaunchMs(20000);
        AppWindowModel::instance()->closeAll();
    }

    void refusesPowerCommands_data()
    {
        QTest::addColumn<Argv>("argv");
        QTest::addColumn<QString>("reason");
        auto add = [](const char *name, const Argv &argv, const char *reason) {
            QTest::newRow(name) << argv << QString::fromLatin1(reason);
        };
        add("poweroff", {"poweroff"}, "poweroff");
        add("path", {"/usr/sbin/reboot"}, "reboot");
        add("shutdown", {"shutdown", "-h", "now"}, "shutdown");
        add("halt", {"halt"}, "halt");
        add("systemctl", {"systemctl", "poweroff"}, "systemctl poweroff");
        add("systemctl opts", {"systemctl", "--no-wall", "-i", "reboot"}, "systemctl reboot");
        add("systemctl suspend", {"systemctl", "suspend"}, "systemctl suspend");
        add("systemctl hibernate", {"/usr/bin/systemctl", "hibernate"}, "systemctl hibernate");
        add("systemctl kexec", {"systemctl", "kexec"}, "systemctl kexec");
        add("systemctl start target", {"systemctl", "start", "poweroff.target"}, "systemctl start poweroff.target");
        add("systemctl isolate", {"systemctl", "isolate", "reboot.target"}, "systemctl isolate reboot.target");
        add("loginctl poweroff", {"loginctl", "poweroff"}, "loginctl poweroff");
        add("loginctl reboot", {"loginctl", "reboot"}, "loginctl reboot");
        add("env", {"env", "poweroff"}, "poweroff");
        add("env opts", {"/usr/bin/env", "-i", "-u", "X", "FOO=1", "systemctl", "poweroff"}, "systemctl poweroff");
        add("env -S", {"env", "-S", "systemctl poweroff"}, "systemctl poweroff");
        add("sh -c", {"sh", "-c", "poweroff"}, "poweroff");
        add("bash -lc list", {"bash", "-lc", "sleep 1; systemctl reboot"}, "systemctl reboot");
        add("sh and", {"sh", "-c", "echo hi && loginctl poweroff"}, "loginctl poweroff");
        add("sh subst", {"sh", "-c", "x=$(systemctl suspend)"}, "systemctl suspend");
        add("sh quotes", {"sh", "-c", "'systemctl' \"poweroff\""}, "systemctl poweroff");
        add("sh exec assign", {"dash", "-c", "FOO=1 exec /sbin/poweroff"}, "poweroff");
        add("sh sysfs", {"sh", "-c", "echo mem > /sys/power/state"}, "write to /sys/power/state");
        add("sh sysrq", {"sh", "-c", "echo b > /proc/sysrq-trigger"}, "write to /proc/sysrq-trigger");
        add("sh eval", {"sh", "-c", "eval poweroff"}, "poweroff");
        add("env sh", {"env", "sh", "-c", "reboot"}, "reboot");
        add("busybox", {"busybox", "poweroff"}, "poweroff");
        add("busybox sh", {"busybox", "sh", "-c", "reboot"}, "reboot");
        add("foot -e", {"foot", "-e", "poweroff"}, "poweroff");
        add("foot cmd", {"foot", "-T", "x", "systemctl", "poweroff"}, "systemctl poweroff");
        add("kgx --", {"kgx", "--", "sh", "-c", "reboot"}, "reboot");
        add("xterm string", {"xterm", "-e", "sudo poweroff"}, "poweroff");
        add("sudo", {"sudo", "-u", "root", "poweroff"}, "poweroff");
        add("nohup setsid", {"nohup", "setsid", "reboot"}, "reboot");
        add("timeout", {"timeout", "5", "systemctl", "poweroff"}, "systemctl poweroff");
        add("nice", {"nice", "-n", "5", "reboot"}, "reboot");
        add("unknown wrapper option", {"nice", "--weird", "5", "reboot"}, "reboot");
        add("systemd-run", {"systemd-run", "--user", "-p", "X=1", "poweroff"}, "poweroff");
        add("telinit", {"telinit", "0"}, "telinit 0");
        add("init 6", {"init", "6"}, "init 6");
        add("kexec -e", {"kexec", "-e"}, "kexec -e");
        add("dbus-send", {"dbus-send", "--system", "--print-reply", "--dest=org.freedesktop.login1",
                          "/org/freedesktop/login1", "org.freedesktop.login1.Manager.PowerOff", "boolean:true"},
            "dbus-send call PowerOff");
        add("busctl", {"busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1",
                       "org.freedesktop.login1.Manager", "Reboot", "b", "true"},
            "busctl call Reboot");
        add("gdbus", {"gdbus", "call", "--system", "--dest", "org.freedesktop.login1", "--object-path",
                      "/org/freedesktop/login1", "--method", "org.freedesktop.login1.Manager.Suspend", "true"},
            "gdbus call Suspend");
    }

    void refusesPowerCommands()
    {
        QFETCH(Argv, argv);
        QFETCH(QString, reason);
        QCOMPARE(LaunchGuard::powerCommand(argv), reason);
    }

    void allowsOrdinaryCommands_data()
    {
        QTest::addColumn<Argv>("argv");
        auto add = [](const char *name, const Argv &argv) { QTest::newRow(name) << argv; };
        add("empty", {});
        add("true", {"true"});
        add("app", {"/usr/bin/org.tessera.Notes", "--reboot-hint"});
        add("systemctl status", {"systemctl", "--user", "status"});
        add("systemctl restart", {"systemctl", "--user", "restart", "pipewire"});
        add("loginctl lock", {"loginctl", "lock-session"});
        add("echo in sh", {"sh", "-c", "echo poweroff"});
        add("quoted in sh", {"sh", "-c", "notify-send 'poweroff; reboot'"});
        add("sh script file", {"sh", "/home/user/reboot.sh"});
        add("kexec load", {"kexec", "-l", "/boot/vmlinuz"});
        add("init 3", {"init", "3"});
        add("session dbus", {"dbus-send", "--session", "--dest=org.example.App", "/x", "org.example.App.PowerOff"});
        add("wrapper arg", {"nohup", "cat", "reboot"});
        add("flatpak", {"flatpak", "run", "org.example.Reboot"});
        add("appimage", {"tessera-appimage", "run", "com.example.poweroff"});
        add("terminal app", {"foot", "-e", "htop"});
        add("echo", {"echo", "reboot"});
    }

    void allowsOrdinaryCommands()
    {
        QFETCH(Argv, argv);
        QCOMPARE(LaunchGuard::powerCommand(argv), QString());
    }

    // A symlink with an innocent name that points at poweroff is still poweroff.
    void followsSymlinks()
    {
        const QString real = m_tmp.filePath(QStringLiteral("bin/poweroff"));
        QVERIFY(write(real, "#!/bin/sh\nexit 0\n"));
        QVERIFY(QFile::setPermissions(real, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        const QString link = m_tmp.filePath(QStringLiteral("bin/off"));
        QVERIFY(QFile::link(real, link));
        QCOMPARE(LaunchGuard::powerCommand({link}), QStringLiteral("poweroff"));
        QCOMPARE(LaunchGuard::powerCommand({QStringLiteral("sh"), QStringLiteral("-c"), link + QStringLiteral(" now")}),
                 QStringLiteral("poweroff"));
    }

    // Alpine / postmarketOS: sh, echo, cat, nohup, timeout and poweroff are all links to one
    // busybox binary. A link runs the applet of its own name, so "echo reboot" is echo and
    // "sh -c 'echo poweroff'" runs echo; only the power applets themselves are refused.
    void busyboxLayout_data()
    {
        QTest::addColumn<Argv>("argv");
        QTest::addColumn<QString>("reason");
        auto add = [](const char *name, const Argv &argv, const char *reason) {
            QTest::newRow(name) << argv << QString::fromLatin1(reason);
        };
        add("echo in sh", {"sh", "-c", "echo poweroff"}, "");
        add("wrapper arg", {"nohup", "cat", "reboot"}, "");
        add("echo", {"echo", "reboot"}, "");
        add("cat by path", {"@/cat", "poweroff"}, "");
        add("timeout echo", {"timeout", "5", "echo", "halt"}, "");
        add("sh script", {"sh", "-c", "echo hi; cat /etc/os-release"}, "");
        add("poweroff applet", {"poweroff"}, "poweroff");
        add("poweroff by path", {"@/poweroff"}, "poweroff");
        add("sh -c reboot", {"sh", "-c", "reboot"}, "reboot");
        add("nohup reboot", {"nohup", "reboot"}, "reboot");
        add("timeout poweroff", {"timeout", "5", "poweroff"}, "poweroff");
        add("busybox applet", {"busybox", "poweroff"}, "poweroff");
        add("busybox sh", {"busybox", "sh", "-c", "halt"}, "halt");
        add("sh busybox", {"sh", "-c", "busybox reboot"}, "reboot");
        add("link to a power applet", {"@/off"}, "poweroff");
    }

    void busyboxLayout()
    {
        QFETCH(Argv, argv);
        QFETCH(QString, reason);
        // A fake busybox and its applet links in a directory put first on PATH.
        const QString bin = m_tmp.filePath(QStringLiteral("busybox-bin"));
        const QString busybox = bin + QStringLiteral("/busybox");
        if (!QFileInfo::exists(busybox)) {
            QVERIFY(write(busybox, "#!/bin/sh\nexit 0\n"));
            QVERIFY(QFile::setPermissions(busybox, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
            for (const char *applet : {"sh", "echo", "cat", "nohup", "timeout", "poweroff", "reboot", "halt"})
                QVERIFY(QFile::link(busybox, bin + QLatin1Char('/') + QLatin1String(applet)));
            QVERIFY(QFile::link(bin + QStringLiteral("/poweroff"), bin + QStringLiteral("/off")));
        }
        for (QString &a : argv)
            if (a.startsWith(QLatin1Char('@')))
                a = bin + a.mid(1);
        const QByteArray oldPath = qgetenv("PATH");
        qputenv("PATH", QFile::encodeName(bin) + ':' + oldPath);
        const QString r = LaunchGuard::powerCommand(argv);
        qputenv("PATH", oldPath);
        QCOMPARE(r, reason);
    }

    void quotesArgvForTheLog()
    {
        QCOMPARE(LaunchGuard::quoteArgv({QStringLiteral("a"), QStringLiteral("b c"), QStringLiteral("d\"e"), QString()}),
                 QStringLiteral("a \"b c\" \"d\\\"e\" \"\""));
    }

    // Every launch path refuses, logs a warning, reports it and never starts anything.
    void appModelRefusesPowerLaunches()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("refuse/applications"));
        QVERIFY(write(dir + QStringLiteral("/power.desktop"), entry("Power", "systemctl poweroff")));
        QVERIFY(write(dir + QStringLiteral("/wrapped.desktop"),
                      entry("Wrapped", "env A=1 sh -c \"sleep 0; loginctl reboot\"")));
        QVERIFY(write(dir + QStringLiteral("/fine.desktop"),
                      entry("Fine", "true --flag \"a b\"", "Actions=off;\nMimeType=x-scheme-handler/fine;\n"
                                                         "[Desktop Action off]\nName=Off\nExec=sh -c reboot\n")));
        QVERIFY(write(dir + QStringLiteral("/term.desktop"), entry("Term", "systemctl suspend", "Terminal=true\n")));
        AppModel *m = AppModel::instance();
        m->setApplicationDirs({dir});
        QCOMPARE(m->count(), 4);
        QSignalSpy refused(m, &AppModel::launchRefused);
        QSignalSpy failed(m, &AppModel::launchFailed);
        QSignalSpy launched(m, &AppModel::launched);

        const QRegularExpression warn(QStringLiteral("^tessera: refused to launch .*only the power slider may"));
        for (int i = 0; i < 6; ++i)
            QTest::ignoreMessage(QtWarningMsg, warn);
        QVERIFY(!m->launch(QStringLiteral("power")));
        QVERIFY(!m->launch(QStringLiteral("wrapped")));
        QVERIFY(!m->launch(QStringLiteral("term")));
        QVERIFY(!m->launchAction(QStringLiteral("fine"), QStringLiteral("off")));
        QVERIFY(!m->launchCommand(QStringLiteral("sh -c \"exec systemctl poweroff\"")));
        QCOMPARE(m->startCommand({QStringLiteral("loginctl"), QStringLiteral("poweroff")}), qint64(-1));

        QCOMPARE(m_started.size(), 0);
        QCOMPARE(launched.count(), 0);
        QCOMPARE(refused.count(), 6);
        QCOMPARE(refused.at(0).at(0).toString(), QStringLiteral("power"));
        QCOMPARE(refused.at(0).at(2).toString(), QStringLiteral("systemctl poweroff"));
        QCOMPARE(refused.at(1).at(2).toString(), QStringLiteral("loginctl reboot"));
        QCOMPARE(refused.at(2).at(2).toString(), QStringLiteral("systemctl suspend")); // inside the terminal
        QCOMPARE(failed.count(), 6);
        QVERIFY(failed.at(0).at(1).toString().startsWith(QLatin1String("refused: ")));
        QCOMPARE(m->launchCount(QStringLiteral("power")), 0);

        // The ordinary app still starts, and the start is in the session log.
        QTest::ignoreMessage(QtInfoMsg, "tessera: launch fine pid 4242: true --flag \"a b\"");
        QSignalSpy started(m, &AppModel::processStarted);
        QVERIFY(m->launch(QStringLiteral("fine")));
        QCOMPARE(m_started.size(), 1);
        QCOMPARE(m_started.first(), (QStringList{QStringLiteral("true"), QStringLiteral("--flag"), QStringLiteral("a b")}));
        QCOMPARE(started.count(), 1);
        QCOMPARE(started.first().at(2).toLongLong(), qint64(4242));
        m->clearUsage();
    }

    // A second tap while the first process is alive and has no window starts nothing.
    void stillStartingIsNotStartedAgain()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("pending/applications"));
        QVERIFY(write(dir + QStringLiteral("/slow.desktop"), entry("Slow", "slow-app")));
        AppModel *m = AppModel::instance();
        m->setApplicationDirs({dir});
        m_nextPid = QCoreApplication::applicationPid(); // alive for the whole test
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch slow pid")));
        QVERIFY(m->launch(QStringLiteral("slow")));
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: slow is still starting")));
        QSignalSpy launched(m, &AppModel::launched);
        QVERIFY(m->launch(QStringLiteral("slow")));
        QCOMPARE(m_started.size(), 1);
        QCOMPARE(launched.count(), 1);

        m->setPendingLaunchMs(0); // expired
        m_nextPid = 0x3ffffff0; // and from now on the process "dies" at once: no such pid
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch slow pid")));
        QVERIFY(m->launch(QStringLiteral("slow")));
        QCOMPARE(m_started.size(), 2);

        m->setPendingLaunchMs(20000);
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch slow pid")));
        QVERIFY(m->launch(QStringLiteral("slow")));
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch slow pid")));
        QVERIFY(m->launch(QStringLiteral("slow")));
        QCOMPARE(m_started.size(), 4);
        m->clearUsage();
    }

    // X-Tessera-Prewarm=true: the app keeps a process without a window. The shell starts it once
    // with --background; that is not a launch (nothing pending, nothing recorded).
    void backgroundAppsAreStartedWithoutALaunch()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("background/applications"));
        QVERIFY(write(dir + QStringLiteral("/web.desktop"), entry("Web", "web-app %u", "X-Tessera-Prewarm=true\n")));
        QVERIFY(write(dir + QStringLiteral("/plain.desktop"), entry("Plain", "plain-app")));
        AppModel *m = AppModel::instance();
        m->setApplicationDirs({dir});
        QVERIFY(m->keepsBackgroundProcess(QStringLiteral("web")));
        QVERIFY(!m->keepsBackgroundProcess(QStringLiteral("plain")));
        QVERIFY(!m->keepsBackgroundProcess(QStringLiteral("missing")));

        m_nextPid = QCoreApplication::applicationPid(); // alive
        QSignalSpy launched(m, &AppModel::launched);
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch \\(command\\) pid")));
        QCOMPARE(m->startBackgroundApps(), 1);
        QCOMPARE(m_started.size(), 1);
        QCOMPARE(m_started.first(), (QStringList{QStringLiteral("web-app"), QStringLiteral("--background")}));
        QCOMPARE(launched.count(), 0);
        QCOMPARE(m->launchCount(QStringLiteral("web")), 0);

        // A tap right after is a real launch, not "still starting".
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch web pid")));
        QVERIFY(m->launch(QStringLiteral("web")));
        QCOMPARE(m_started.size(), 2);
        QCOMPARE(m_started.last(), QStringList{QStringLiteral("web-app")});
        m->clearUsage();
    }

    void appImageEntries()
    {
        const QString home = m_tmp.filePath(QStringLiteral("appimage-home"));
        const QString apps = home + QStringLiteral("/applications");
        QVERIFY(write(apps + QStringLiteral("/io.example.Music.desktop"),
                      entry("Music", "tessera-appimage run io.example.Music %u",
                            "StartupWMClass=example-music\nX-Tessera-AppImage=io.example.Music\n")));
        QVERIFY(write(apps + QStringLiteral("/org.example.Native.desktop"), entry("Native", "native-app")));
        // Preinstalled by a package (tessera-appimage install --system): no X-Tessera-AppImage, so a
        // built-in app (no Delete App), even though it runs through tessera-appimage.
        const QString sys = m_tmp.filePath(QStringLiteral("appimage-system/applications"));
        QVERIFY(write(sys + QStringLiteral("/io.example.Tunes.desktop"),
                      entry("Tunes", "/usr/bin/tessera-appimage run io.example.Tunes %u", "StartupWMClass=io.example.Tunes\n")));
        AppModel *m = AppModel::instance();
        m->setApplicationDirs({apps, sys});
        QCOMPARE(m->count(), 3);
        QVERIFY(!m->isAppImage(QStringLiteral("io.example.Tunes")));
        QVERIFY(!m->app(QStringLiteral("io.example.Tunes")).value(QStringLiteral("isAppImage")).toBool());
        QVERIFY(!m->uninstall(QStringLiteral("io.example.Tunes")));
        m->setApplicationDirs({apps});
        QCOMPARE(m->count(), 2);

        const QVariantMap music = m->app(QStringLiteral("io.example.Music"));
        QVERIFY(music.value(QStringLiteral("isAppImage")).toBool());
        QCOMPARE(music.value(QStringLiteral("appImageId")).toString(), QStringLiteral("io.example.Music"));
        QVERIFY(m->isAppImage(QStringLiteral("io.example.Music")));
        QVERIFY(!m->isAppImage(QStringLiteral("org.example.Native")));
        QVERIFY(!m->app(QStringLiteral("org.example.Native")).value(QStringLiteral("isAppImage")).toBool());

        // GTK apps name their window after the application id or StartupWMClass.
        QCOMPARE(m->resolveAppId(0, QStringLiteral("example-music")), QStringLiteral("io.example.Music"));
        AppWindowModel *w = AppWindowModel::instance();
        const int win = w->addMockWindow(QStringLiteral("io.example.Music"));
        QVERIFY(w->window(win).value(QStringLiteral("isAppImage")).toBool());
        w->minimizeAll();
        QVERIFY(m->launch(QStringLiteral("io.example.Music")));
        QCOMPARE(w->activeWindowId(), win);
        QCOMPARE(m_started.size(), 0);

        // Uninstall: only AppImages; their window is closed and the tool removes the files.
        QVERIFY(!m->uninstall(QStringLiteral("org.example.Native")));
        const QString tool = m_tmp.filePath(QStringLiteral("fake-appimage-tool"));
        const QString log = m_tmp.filePath(QStringLiteral("fake-appimage-tool.log"));
        QVERIFY(write(tool, "#!/bin/sh\necho \"$@\" > '" + log.toUtf8() + "'\nrm -f '" + apps.toUtf8()
                                + "/io.example.Music.desktop'\n"));
        QFile::setPermissions(tool, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        qputenv("TESSERA_APPIMAGE_TOOL", tool.toUtf8());
        QSignalSpy done(m, &AppModel::uninstalled);
        QVERIFY(m->uninstall(QStringLiteral("io.example.Music")));
        QCOMPARE(m->windowFor(QStringLiteral("io.example.Music")), -1);   // mock windows close at once
        QVERIFY(done.wait(5000));
        QCOMPARE(done.at(0).at(0).toString(), QStringLiteral("io.example.Music"));
        QVERIFY(done.at(0).at(1).toBool());
        QFile l(log);
        QVERIFY(l.open(QIODevice::ReadOnly));
        QCOMPARE(l.readAll().trimmed(), QByteArray("remove io.example.Music"));
        QCOMPARE(m->count(), 1);

        // A failing tool reports its last line.
        QVERIFY(write(apps + QStringLiteral("/io.example.Music.desktop"),
                      entry("Music", "tessera-appimage run io.example.Music", "X-Tessera-AppImage=io.example.Music\n")));
        m->reload();
        QVERIFY(write(tool, "#!/bin/sh\necho starting\necho 'cannot remove: busy' >&2\nexit 1\n"));
        QVERIFY(m->uninstall(QStringLiteral("io.example.Music")));
        QVERIFY(done.wait(5000));
        QVERIFY(!done.at(1).at(1).toBool());
        QCOMPARE(done.at(1).at(2).toString(), QStringLiteral("cannot remove: busy"));
        qunsetenv("TESSERA_APPIMAGE_TOOL");
        w->closeAll();
        m->clearUsage();
    }

    void currentDesktopFilter()
    {
        const QByteArray old = qgetenv("XDG_CURRENT_DESKTOP");
        qputenv("XDG_CURRENT_DESKTOP", "Phosh:GNOME");
        const QStringList d = AppModel::currentDesktops();
        QVERIFY(d.contains(QStringLiteral("Phosh")));
        QVERIFY(d.contains(QStringLiteral("GNOME")));
        QVERIFY(d.contains(QStringLiteral("Tessera")));
        const QString dir = m_tmp.filePath(QStringLiteral("desktops/applications"));
        QVERIFY(write(dir + QStringLiteral("/phosh-only.desktop"), entry("Phosh Only", "x", "OnlyShowIn=Phosh;\n")));
        QVERIFY(write(dir + QStringLiteral("/not-gnome.desktop"), entry("Not GNOME", "x", "NotShowIn=GNOME;\n")));
        QVERIFY(write(dir + QStringLiteral("/tessera-only.desktop"), entry("Tessera Only", "x", "OnlyShowIn=Tessera;\n")));
        QVERIFY(write(dir + QStringLiteral("/no-display.desktop"), entry("Hidden", "x", "NoDisplay=true\n")));
        QVERIFY(write(dir + QStringLiteral("/try-exec.desktop"), entry("Missing", "x", "TryExec=no-such-binary-xyz\n")));
        AppModel *m = AppModel::instance();
        m->setApplicationDirs({dir});
        QCOMPARE(m->count(), 2);
        QVERIFY(m->indexOf(QStringLiteral("phosh-only")) >= 0);
        QVERIFY(m->indexOf(QStringLiteral("tessera-only")) >= 0);
        QVERIFY(m->indexOf(QStringLiteral("not-gnome")) < 0);

        qputenv("XDG_CURRENT_DESKTOP", "Tessera");
        m->reload();
        QCOMPARE(m->count(), 2);
        QVERIFY(m->indexOf(QStringLiteral("not-gnome")) >= 0);
        QVERIFY(m->indexOf(QStringLiteral("tessera-only")) >= 0);
        if (old.isNull())
            qunsetenv("XDG_CURRENT_DESKTOP");
        else
            qputenv("XDG_CURRENT_DESKTOP", old);
    }

    // New installs appear live, also in a directory that did not exist yet; an unchanged rescan keeps
    // the model; in-place edits of the user's entries are picked up.
    void watchesDirectories()
    {
        const QString base = m_tmp.filePath(QStringLiteral("live"));
        QVERIFY(QDir().mkpath(base));
        const QString apps = base + QStringLiteral("/applications");
        AppModel *m = AppModel::instance();
        m->setApplicationDirs({apps});
        QCOMPARE(m->count(), 0);
        QVERIFY(m->watchedPaths().contains(base));

        QVERIFY(write(apps + QStringLiteral("/one.desktop"), entry("One", "one")));
        QTRY_COMPARE_WITH_TIMEOUT(m->count(), 1, 15000);
        QVERIFY(m->watchedPaths().contains(apps));

        QVERIFY(write(apps + QStringLiteral("/vendor/two.desktop"), entry("Two", "two")));
        QTRY_COMPARE_WITH_TIMEOUT(m->count(), 2, 15000);
        QVERIFY(m->indexOf(QStringLiteral("vendor-two")) >= 0);

        QSignalSpy reset(m, &QAbstractItemModel::modelReset);
        m->reload();
        QCOMPARE(reset.count(), 0);

        QVERIFY(write(apps + QStringLiteral("/one.desktop"), entry("One Renamed", "one")));
        QTRY_COMPARE_WITH_TIMEOUT(m->app(QStringLiteral("one")).value(QStringLiteral("name")).toString(),
                                  QStringLiteral("One Renamed"), 15000);

        QVERIFY(QFile::remove(apps + QStringLiteral("/vendor/two.desktop")));
        QTRY_COMPARE_WITH_TIMEOUT(m->count(), 1, 15000);
    }

    // A launched app is the OOM killer's choice before the compositor (packaging request).
    void launchedAppsGoFirstUnderMemoryPressure()
    {
        AppModel *m = AppModel::instance();
        m->setProcessStarter({});   // really start a process
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch \\(command\\) pid")));
        const qint64 pid = m->startCommand({QStringLiteral("sleep"), QStringLiteral("30")});
        m->setProcessStarter([this](const QStringList &argv) {
            m_started << argv;
            return m_nextPid;
        });
        QVERIFY(pid > 0);
        QFile adj(QStringLiteral("/proc/%1/oom_score_adj").arg(pid));
        QVERIFY(adj.open(QIODevice::ReadOnly));
        const int score = adj.readAll().trimmed().toInt();
        ::kill(pid_t(pid), SIGTERM);
        QVERIFY2(score >= 200, qPrintable(QString::number(score)));
    }

    // An app's stdout and stderr go to the journal's stream socket (timestamps, identifier =
    // program name) instead of the session log. A fake journal socket stands in for journald.
    void appOutputGoesToTheJournal()
    {
        const QString path = m_tmp.filePath(QStringLiteral("journal-stdout"));
        const QByteArray local = QFile::encodeName(path);
        sockaddr_un addr{};
        QVERIFY(local.size() < int(sizeof addr.sun_path));
        const int srv = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        QVERIFY(srv >= 0);
        addr.sun_family = AF_UNIX;
        ::memcpy(addr.sun_path, local.constData(), size_t(local.size()));
        QVERIFY(::bind(srv, reinterpret_cast<const sockaddr *>(&addr), sizeof addr) == 0);
        QVERIFY(::listen(srv, 1) == 0);
        qputenv("TESSERA_JOURNAL_STDOUT", local);
        qputenv("JOURNAL_STREAM", "8:1");

        AppModel *m = AppModel::instance();
        m->setProcessStarter({});   // really start a process
        QTest::ignoreMessage(QtInfoMsg, QRegularExpression(QStringLiteral("^tessera: launch \\(command\\) pid")));
        const qint64 pid = m->startCommand({QStringLiteral("sh"), QStringLiteral("-c"),
                                            QStringLiteral("echo to-stdout; echo to-stderr >&2")});
        m->setProcessStarter([this](const QStringList &argv) {
            m_started << argv;
            return m_nextPid;
        });
        qunsetenv("TESSERA_JOURNAL_STDOUT");
        qunsetenv("JOURNAL_STREAM");
        QVERIFY(pid > 0);

        pollfd p{srv, POLLIN, 0, };
        QVERIFY(::poll(&p, 1, 10000) == 1);
        const int conn = ::accept(srv, nullptr, nullptr);
        QVERIFY(conn >= 0);
        QByteArray got;
        for (;;) {
            pollfd c{conn, POLLIN, 0, };
            if (::poll(&c, 1, 10000) != 1)
                break;
            char buf[512];
            const ssize_t n = ::read(conn, buf, sizeof buf);
            if (n <= 0)
                break;
            got.append(buf, int(n));
        }
        ::close(conn);
        ::close(srv);
        QVERIFY2(got.startsWith("sh\n\n"), got.constData());   // identifier = program name
        QVERIFY2(got.contains("to-stdout\n"), got.constData());
        QVERIFY2(got.contains("to-stderr\n"), got.constData());
    }
};

QTEST_MAIN(TestLaunch)
#include "tst_launch.moc"
