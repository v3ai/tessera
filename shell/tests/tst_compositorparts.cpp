// SPDX-License-Identifier: GPL-3.0-or-later
// Compositor helpers that can be checked without a running compositor:
// client-buffer choice, global version raising on a real wl_display, the
// process reaper, the X11 display claim of the satellite launcher and the
// on-screen test of the frame throttle. The end-to-end paths run as
// shell.nested_clipboard / nested_hidden_frames / nested_reap.
#include <QFile>
#include <QLocalSocket>
#include <QProcess>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "appwindowmodel.h"
#include "clientbuffers.h"
#include "framethrottle.h"
#include "processreaper.h"
#include "protocolversions.h"
#include "xwaylandsatellite.h"

#include <csignal>
#include <sys/socket.h>
#include <unistd.h>
#include <wayland-server-core.h>
#include <wayland-server-protocol.h>

namespace {
void bindNothing(wl_client *, void *, uint32_t, uint32_t) {}
}

class TestCompositorParts : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // ------------------------------------------------------------ client buffers
    void clientBuffersFromPluginDir()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QDir(dir.path()).mkpath(QStringLiteral("wayland-graphics-integration-server"));
        for (const char *f : {"libqt-wayland-compositor-wayland-egl.so", "libqt-wayland-compositor-linux-dmabuf-v1.so",
                              "libqt-wayland-compositor-shm-emulation-server.so", "README"}) {
            QFile file(dir.path() + QStringLiteral("/wayland-graphics-integration-server/") + QLatin1String(f));
            QVERIFY(file.open(QIODevice::WriteOnly));
        }
        const QStringList keys = ClientBuffers::available({dir.path(), QStringLiteral("/nonexistent")});
        QVERIFY(keys.contains(QStringLiteral("wayland-egl")));
        QVERIFY(keys.contains(QStringLiteral("linux-dmabuf-v1")));
        QVERIFY(keys.contains(QStringLiteral("shm-emulation-server")));
        QCOMPARE(keys.size(), 3);
    }

    void clientBuffersChoice_data()
    {
        QTest::addColumn<QStringList>("available");
        QTest::addColumn<QByteArray>("platform");
        QTest::addColumn<bool>("software");
        QTest::addColumn<QByteArray>("expected");
        const QStringList qt612{QStringLiteral("wayland-egl"), QStringLiteral("linux-dmabuf-unstable-v1"),
                                QStringLiteral("linux-dmabuf-v1"), QStringLiteral("shm-emulation-server")};
        // The FP4: Qt 6.12 on eglfs, Mesa 26 (no bind-display).
        QTest::newRow("device") << qt612 << QByteArray("eglfs") << false
                                << QByteArray("linux-dmabuf-v1;wayland-egl");
        QTest::newRow("nested wayland") << qt612 << QByteArray("wayland") << false
                                        << QByteArray("linux-dmabuf-v1;wayland-egl");
        QTest::newRow("older Qt") << QStringList{QStringLiteral("wayland-egl"), QStringLiteral("linux-dmabuf-unstable-v1")}
                                  << QByteArray("eglfs") << false << QByteArray("linux-dmabuf-unstable-v1");
        // No dmabuf plugin (desktop Qt 6.10): leave Qt's default alone.
        QTest::newRow("no dmabuf") << QStringList{QStringLiteral("wayland-egl")} << QByteArray("xcb") << false
                                   << QByteArray();
        QTest::newRow("offscreen") << qt612 << QByteArray("offscreen") << false << QByteArray();
        QTest::newRow("software renderer") << qt612 << QByteArray("eglfs") << true << QByteArray();
        QTest::newRow("dmabuf only") << QStringList{QStringLiteral("linux-dmabuf-v1")} << QByteArray("eglfs") << false
                                     << QByteArray("linux-dmabuf-v1");
    }
    void clientBuffersChoice()
    {
        QFETCH(QStringList, available);
        QFETCH(QByteArray, platform);
        QFETCH(bool, software);
        QFETCH(QByteArray, expected);
        QCOMPARE(ClientBuffers::choose(available, platform, software), expected);
    }

    void clientBuffersRespectUserChoice()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath(QStringLiteral("wayland-graphics-integration-server"));
        QFile f(dir.path() + QStringLiteral("/wayland-graphics-integration-server/libqt-wayland-compositor-linux-dmabuf-v1.so"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        qputenv("QT_WAYLAND_HARDWARE_INTEGRATION", "wayland-egl");
        QCOMPARE(ClientBuffers::configureEnvironment({dir.path()}, "eglfs", false), QByteArray());
        QCOMPARE(qgetenv("QT_WAYLAND_HARDWARE_INTEGRATION"), QByteArray("wayland-egl"));
        qunsetenv("QT_WAYLAND_HARDWARE_INTEGRATION");
        QCOMPARE(ClientBuffers::configureEnvironment({dir.path()}, "eglfs", false), QByteArray("linux-dmabuf-v1"));
        QCOMPARE(qgetenv("QT_WAYLAND_HARDWARE_INTEGRATION"), QByteArray("linux-dmabuf-v1"));
        QVERIFY(!qEnvironmentVariableIsSet("QT_WAYLAND_IGNORE_BIND_DISPLAY"));
        qunsetenv("QT_WAYLAND_HARDWARE_INTEGRATION");
    }

    // Qt 6.10 has only the v3 plugin, which stops without eglBindWaylandDisplayWL (gone
    // in Mesa 26) unless QT_WAYLAND_IGNORE_BIND_DISPLAY is set.
    void clientBuffersV3IgnoresBindDisplay()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath(QStringLiteral("wayland-graphics-integration-server"));
        for (const char *key : {"linux-dmabuf-unstable-v1", "wayland-egl"}) {
            QFile f(dir.path() + QStringLiteral("/wayland-graphics-integration-server/libqt-wayland-compositor-%1.so").arg(QLatin1String(key)));
            QVERIFY(f.open(QIODevice::WriteOnly));
        }
        qunsetenv("QT_WAYLAND_HARDWARE_INTEGRATION");
        qunsetenv("QT_WAYLAND_IGNORE_BIND_DISPLAY");
        // without wayland-egl: with the variable set it crashes on the first buffer it sees
        QCOMPARE(ClientBuffers::configureEnvironment({dir.path()}, "eglfs", false),
                 QByteArray("linux-dmabuf-unstable-v1"));
        QCOMPARE(qgetenv("QT_WAYLAND_IGNORE_BIND_DISPLAY"), QByteArray("1"));
        // a value the user set stays
        qunsetenv("QT_WAYLAND_HARDWARE_INTEGRATION");
        qputenv("QT_WAYLAND_IGNORE_BIND_DISPLAY", "0");
        ClientBuffers::configureEnvironment({dir.path()}, "eglfs", false);
        QCOMPARE(qgetenv("QT_WAYLAND_IGNORE_BIND_DISPLAY"), QByteArray("0"));
        qunsetenv("QT_WAYLAND_HARDWARE_INTEGRATION");
        qunsetenv("QT_WAYLAND_IGNORE_BIND_DISPLAY");
    }

    // ------------------------------------------------------------ global versions
    // Qt creates wl_seat v4 and wl_data_device_manager v1; the raise must stick on
    // this libwayland and leave other globals alone.
    void raiseGlobalVersion()
    {
        wl_display *display = wl_display_create();
        QVERIFY(display);
        wl_global *seat = wl_global_create(display, &wl_seat_interface, 4, nullptr, bindNothing);
        wl_global *ddm = wl_global_create(display, &wl_data_device_manager_interface, 1, nullptr, bindNothing);
        wl_global *output = wl_global_create(display, &wl_output_interface, 3, nullptr, bindNothing);
        QVERIFY(seat && ddm && output);
        int fds[2];
        QCOMPARE(::socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, fds), 0);
        wl_client *client = wl_client_create(display, fds[0]);
        QVERIFY(client);

        QVERIFY(ProtocolVersions::raiseVersion(seat, client, 5));
        QCOMPARE(wl_global_get_version(seat), 5u);
        QVERIFY(ProtocolVersions::raiseVersion(ddm, client, 3));
        QCOMPARE(wl_global_get_version(ddm), 3u);
        // Neighbours untouched.
        QCOMPARE(wl_global_get_version(output), 3u);
        QCOMPARE(wl_global_get_interface(seat), &wl_seat_interface);
        QCOMPARE(wl_global_get_interface(ddm), &wl_data_device_manager_interface);
        QVERIFY(wl_global_get_name(seat, client) != 0);
        QVERIFY(wl_global_get_name(seat, client) != wl_global_get_name(ddm, client));
        // Robust against garbage: no client, no global.
        QVERIFY(!ProtocolVersions::raiseVersion(nullptr, client, 5));
        QVERIFY(!ProtocolVersions::raiseVersion(seat, nullptr, 6));
        QCOMPARE(wl_global_get_version(seat), 5u);

        wl_client_destroy(client);
        ::close(fds[1]);
        wl_display_destroy(display);
    }

    // ------------------------------------------------------------ process reaper
    void reaperEndsProcessWithoutWindows()
    {
        QProcess child;
        child.start(QStringLiteral("sleep"), {QStringLiteral("30")});
        QVERIFY(child.waitForStarted());
        const qint64 pid = child.processId();
        QVERIFY(ProcessReaper::startTime(pid) > 0);
        ProcessReaper reaper(nullptr);
        reaper.setGraceMs(100);
        QSignalSpy signalled(&reaper, &ProcessReaper::signalled);
        reaper.windowAdded(1, pid);
        reaper.windowAdded(2, pid); // a dialog of the same process
        reaper.windowRemoved(2);
        QVERIFY(!reaper.isPending(pid));
        reaper.windowRemoved(1);
        QVERIFY(reaper.isPending(pid));
        // The reaper's timers need the event loop (waitForFinished would block it).
        QTRY_COMPARE_WITH_TIMEOUT(child.state(), QProcess::NotRunning, 5000);
        QCOMPARE(child.exitStatus(), QProcess::CrashExit); // killed by SIGTERM
        QCOMPARE(signalled.size(), 1);
        QCOMPARE(signalled.at(0).at(1).toInt(), int(SIGTERM));
    }

    void reaperKillsWhatIgnoresTerm()
    {
        ProcessReaper reaper(nullptr);
        reaper.setGraceMs(50);
        QList<int> sent;
        reaper.setKiller([&sent](qint64, int sig) { sent << sig; return 0; });
        reaper.windowAdded(7, 424242);
        reaper.windowRemoved(7);
        QTRY_COMPARE(sent, (QList<int>{SIGTERM, SIGKILL}));
        QTRY_VERIFY(!reaper.isPending(424242));
    }

    void reaperSparesReturningExemptAndSelf()
    {
        ProcessReaper reaper(nullptr);
        reaper.setGraceMs(50);
        QList<qint64> hit;
        reaper.setKiller([&hit](qint64 pid, int) { hit << pid; return 0; });
        // A new window before the grace ends cancels the reap.
        reaper.windowAdded(1, 5001);
        reaper.windowRemoved(1);
        reaper.windowAdded(2, 5001);
        // xwayland-satellite serves all X11 windows from one pid.
        reaper.setExempt(5002, true);
        reaper.windowAdded(3, 5002);
        reaper.windowRemoved(3);
        // Never the shell itself, never pid 0/1.
        reaper.windowAdded(4, QCoreApplication::applicationPid());
        reaper.windowRemoved(4);
        reaper.windowAdded(5, 1);
        reaper.windowRemoved(5);
        reaper.windowAdded(6, 0);
        reaper.windowRemoved(6);
        QTest::qWait(250);
        QVERIFY2(hit.isEmpty(), qPrintable(QStringLiteral("signalled %1 pids").arg(hit.size())));
    }

    // A shared client (one process serving the windows of several apps, or one inside a
    // container) is never ended when its last window goes; ordinary apps still are.
    void reaperLeavesSharedClientsAlone()
    {
        ProcessReaper reaper(nullptr);
        reaper.setGraceMs(50);
        QList<qint64> hit;
        reaper.setKiller([&hit](qint64 pid, int) { hit << pid; return 0; });
        QSet<qint64> shared{6001};
        reaper.setProtector([&shared](qint64 pid) { return shared.contains(pid); });
        // The shared client: two windows, both closed.
        reaper.windowAdded(1, 6001);
        reaper.windowAdded(2, 6001);
        reaper.windowRemoved(1);
        reaper.windowRemoved(2);
        QVERIFY(!reaper.isPending(6001));
        // An ordinary app next to it is still ended.
        reaper.windowAdded(3, 6002);
        reaper.windowRemoved(3);
        QVERIFY(reaper.isPending(6002));
        // A client that turns out to be shared while the grace runs.
        reaper.windowAdded(4, 6003);
        reaper.windowRemoved(4);
        QVERIFY(reaper.isPending(6003));
        shared.insert(6003);
        QTRY_VERIFY(!reaper.isPending(6002));
        QTest::qWait(150);
        QCOMPARE(hit, (QList<qint64>{6002, 6002})); // SIGTERM, SIGKILL: only the ordinary app
        QVERIFY(!reaper.isPending(6003));
    }

    // How a container process is told apart: /proc/<pid>/status lists one pid per PID namespace.
    void containerProcessesAreRecognised()
    {
        const QByteArray host = "Name:\tfoot\nUmask:\t0022\nPid:\t4242\nNSpid:\t4242\nNSpgid:\t4242\n";
        const QByteArray container = "Name:\tcomposer@2.1-se\nPid:\t9133\nPPid:\t8800\nNSpid:\t9133\t212\nNSpgid:\t9133\t212\n";
        QVERIFY(!AppWindowModel::nestedPidNamespace(host));
        QVERIFY(AppWindowModel::nestedPidNamespace(container));
        QVERIFY(AppWindowModel::nestedPidNamespace("NSpid:\t9133\t212\t7\n"));
        QVERIFY(!AppWindowModel::nestedPidNamespace("Name:\told kernel\nPid:\t1\n"));
        QVERIFY(!AppWindowModel::nestedPidNamespace(QByteArray()));
        QVERIFY(!AppWindowModel::processInContainer(QCoreApplication::applicationPid()));
        QVERIFY(!AppWindowModel::processInContainer(0));
        QVERIFY(!AppWindowModel::processInContainer(-1));

        // A real process in a PID namespace of its own, where the host allows making one.
        QProcess boxed;
        boxed.start(QStringLiteral("unshare"), {QStringLiteral("--user"), QStringLiteral("--map-root-user"), QStringLiteral("--pid"),
                                                QStringLiteral("--fork"), QStringLiteral("sh"), QStringLiteral("-c"),
                                                QStringLiteral("echo $$; exec sleep 30")});
        if (!boxed.waitForStarted(3000) || !boxed.waitForReadyRead(3000)) {
            boxed.kill();
            boxed.waitForFinished(1000);
            QSKIP("no unprivileged PID namespaces here: the real-process check is skipped");
        }
        // The shell inside is pid 1 of its namespace; find it among unshare's children.
        qint64 inner = 0;
        QFile children(QStringLiteral("/proc/%1/task/%1/children").arg(boxed.processId()));
        if (children.open(QIODevice::ReadOnly))
            inner = children.readAll().trimmed().split(' ').value(0).toLongLong();
        if (inner <= 0) {
            boxed.kill();
            boxed.waitForFinished(1000);
            QSKIP("cannot find the namespaced child here");
        }
        const bool nested = AppWindowModel::processInContainer(inner);
        const bool outer = AppWindowModel::processInContainer(boxed.processId());
        boxed.kill();
        boxed.waitForFinished(1000);
        QVERIFY(nested);
        QVERIFY(!outer);
    }

    void reaperIgnoresReusedPid()
    {
        // A pid whose process is gone (or was replaced) is never signalled.
        QProcess child;
        child.start(QStringLiteral("sleep"), {QStringLiteral("30")});
        QVERIFY(child.waitForStarted());
        const qint64 pid = child.processId();
        ProcessReaper reaper(nullptr);
        reaper.setGraceMs(100);
        QSignalSpy signalled(&reaper, &ProcessReaper::signalled);
        reaper.windowAdded(1, pid);
        child.kill();
        QVERIFY(child.waitForFinished(3000)); // reaped: /proc/<pid> is gone
        reaper.windowRemoved(1);
        QTest::qWait(300);
        QCOMPARE(signalled.size(), 0);
    }

    // ------------------------------------------------------------ X11 display
    void satelliteClaimsDisplayAndSpawnsOnConnect()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString out = dir.path() + QStringLiteral("/args.txt");
        const QString fake = dir.path() + QStringLiteral("/fake-satellite");
        {
            QFile f(fake);
            QVERIFY(f.open(QIODevice::WriteOnly));
            // Records its arguments and whether each -listenfd is an open fd in it.
            f.write("#!/bin/sh\n"
                    "echo \"$@\" > \"$OUT.tmp\"\n"
                    "while [ $# -gt 0 ]; do\n"
                    "  if [ \"$1\" = -listenfd ]; then [ -e /proc/$$/fd/$2 ] && echo \"fd $2 open\" >> \"$OUT.tmp\"; fi\n"
                    "  shift\n"
                    "done\n"
                    "mv \"$OUT.tmp\" \"$OUT\"\n"
                    "sleep 1\n");
            f.close();
            f.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        }
        XWaylandSatellite x11;
        x11.setProgram(fake);
        x11.setEnvironment({QStringLiteral("OUT=") + out, QStringLiteral("PATH=/usr/bin:/bin")});
        x11.setAbstractSockets(false);
        x11.setSocketDir(dir.path() + QStringLiteral("/x11"));
        x11.setLockDir(dir.path());
        x11.setFirstDisplay(57);
        QVERIFY(x11.start());
        QCOMPARE(x11.display(), QStringLiteral(":57"));
        QVERIFY(QFile::exists(dir.path() + QStringLiteral("/.X57-lock")));
        QVERIFY(QFile::exists(dir.path() + QStringLiteral("/x11/X57")));
        QFile lock(dir.path() + QStringLiteral("/.X57-lock"));
        QVERIFY(lock.open(QIODevice::ReadOnly));
        QCOMPARE(lock.readAll().trimmed().toLongLong(), QCoreApplication::applicationPid());
        QVERIFY(!x11.running()); // on demand: nothing runs yet

        // A second claimant skips the taken display.
        XWaylandSatellite other;
        other.setProgram(fake);
        other.setAbstractSockets(false);
        other.setSocketDir(dir.path() + QStringLiteral("/x11"));
        other.setLockDir(dir.path());
        other.setFirstDisplay(57);
        QVERIFY(other.start());
        QCOMPARE(other.display(), QStringLiteral(":58"));
        other.stop();
        QVERIFY(!QFile::exists(dir.path() + QStringLiteral("/.X58-lock")));

        // The first X11 client starts satellite with the listening socket.
        QSignalSpy started(&x11, &XWaylandSatellite::started);
        QLocalSocket client;
        client.connectToServer(dir.path() + QStringLiteral("/x11/X57"));
        QVERIFY(client.waitForConnected(2000));
        QTRY_COMPARE(started.size(), 1);
        QTRY_VERIFY(QFile::exists(out));
        QFile args(out);
        QVERIFY(args.open(QIODevice::ReadOnly));
        const QString text = QString::fromUtf8(args.readAll());
        const QString expectArgs = QStringLiteral(":57 -listenfd %1").arg(x11.listenFd(0));
        QVERIFY2(text.startsWith(expectArgs), qPrintable(text));
        QVERIFY2(text.contains(QStringLiteral("fd %1 open").arg(x11.listenFd(0))), qPrintable(text));

        x11.stop();
        QVERIFY(!QFile::exists(dir.path() + QStringLiteral("/.X57-lock")));
        QVERIFY(!QFile::exists(dir.path() + QStringLiteral("/x11/X57")));
    }

    void satelliteTakesOverStaleLock()
    {
        QTemporaryDir dir;
        // A lock left by a dead server (pid that does not exist).
        QFile lock(dir.path() + QStringLiteral("/.X61-lock"));
        QVERIFY(lock.open(QIODevice::WriteOnly));
        lock.write("   4194300\n");
        lock.close();
        XWaylandSatellite x11;
        x11.setProgram(QStringLiteral("/bin/true"));
        x11.setAbstractSockets(false);
        x11.setSocketDir(dir.path() + QStringLiteral("/x11"));
        x11.setLockDir(dir.path());
        x11.setFirstDisplay(61);
        QVERIFY(x11.start());
        QCOMPARE(x11.display(), QStringLiteral(":61"));
    }

    void satelliteWantedFollowsEnvironment()
    {
        qputenv("TESSERA_XWAYLAND_SATELLITE", "/bin/true");
        QVERIFY(XWaylandSatellite::wanted(false));
        QVERIFY(!XWaylandSatellite::wanted(true)); // mock runs: off unless asked
        qputenv("TESSERA_XWAYLAND", "1");
        QVERIFY(XWaylandSatellite::wanted(true));
        qputenv("TESSERA_XWAYLAND", "0");
        QVERIFY(!XWaylandSatellite::wanted(false));
        qunsetenv("TESSERA_XWAYLAND");
        qputenv("TESSERA_XWAYLAND_SATELLITE", "/nonexistent/xwayland-satellite");
        QVERIFY(!XWaylandSatellite::wanted(false));
        qunsetenv("TESSERA_XWAYLAND_SATELLITE");
    }

    // ------------------------------------------------------------ frame throttle
    void itemOnScreen()
    {
        QQuickWindow window;
        window.resize(200, 400);
        QQuickItem *root = window.contentItem();
        auto make = [root](QQuickItem *parent, qreal x, qreal y) {
            auto *i = new QQuickItem(parent ? parent : root);
            i->setPosition(QPointF(x, y));
            i->setSize(QSizeF(100, 100));
            return i;
        };
        QQuickItem *shown = make(nullptr, 10, 10);
        QVERIFY(FrameThrottle::itemOnScreen(shown));
        QQuickItem *hiddenParent = make(nullptr, 0, 0);
        hiddenParent->setVisible(false);
        QVERIFY(!FrameThrottle::itemOnScreen(make(hiddenParent, 10, 10)));
        QQuickItem *clear = make(nullptr, 0, 0);
        clear->setOpacity(0);
        QVERIFY(!FrameThrottle::itemOnScreen(make(clear, 10, 10)));
        QQuickItem *half = make(nullptr, 0, 0);
        half->setOpacity(0.5);
        QVERIFY(FrameThrottle::itemOnScreen(make(half, 10, 10)));
        // Scrolled off (a page to the left), partly on screen, empty.
        QVERIFY(!FrameThrottle::itemOnScreen(make(nullptr, -300, 0)));
        QVERIFY(FrameThrottle::itemOnScreen(make(nullptr, -50, 0)));
        QQuickItem *empty = make(nullptr, 0, 0);
        empty->setSize(QSizeF(0, 0));
        QVERIFY(!FrameThrottle::itemOnScreen(empty));
        QVERIFY(!FrameThrottle::itemOnScreen(nullptr));
        QQuickItem orphan;
        orphan.setSize(QSizeF(10, 10));
        QVERIFY(!FrameThrottle::itemOnScreen(&orphan));
    }
};

QTEST_MAIN(TestCompositorParts)
#include "tst_compositorparts.moc"
