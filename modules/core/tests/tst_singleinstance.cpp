// SPDX-License-Identifier: GPL-3.0-or-later
// W4 single instance with real Wayland clients: tessera-testclient processes connect to an
// in-process compositor (xdg-shell + shm, as in shell/Compositor.qml); launching an app whose
// window exists activates it instead of starting a second process. Matches by desktop id,
// StartupWMClass, and while the first process is still starting.
#include <QDir>
#include <QFile>
#include <QLoggingCategory>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QWindow>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandOutput>
#include <QtWaylandCompositor/QWaylandXdgShell>
#include <csignal>

#include "appmodel.h"
#include "appwindowmodel.h"
#include "session.h"
#include "shellstate.h"

#ifndef TESSERA_TESTCLIENT
#define TESSERA_TESTCLIENT ""
#endif

class TestSingleInstance : public QObject
{
    Q_OBJECT

    QWaylandCompositor *m_compositor = nullptr;
    QWindow *m_window = nullptr;
    QTemporaryDir m_tmp;
    QList<qint64> m_pids;

    QString writeDesktop(const QString &dir, const QString &id, const QString &extra)
    {
        QDir().mkpath(dir);
        QFile f(dir + QLatin1Char('/') + id + QStringLiteral(".desktop"));
        if (!f.open(QIODevice::WriteOnly))
            return {};
        f.write("[Desktop Entry]\nType=Application\nName=Test Client\nExec=");
        f.write(QByteArray(TESSERA_TESTCLIENT));
        f.write("\n");
        f.write(extra.toUtf8());
        return f.fileName();
    }

    // Closes every window and waits for the clients to go (they quit with their last window).
    void closeEverything()
    {
        AppWindowModel *w = AppWindowModel::instance();
        w->closeAll();
        QTRY_COMPARE_WITH_TIMEOUT(w->count(), 0, 10000);
        for (qint64 pid : std::as_const(m_pids))
            ::kill(pid_t(pid), SIGTERM);
        m_pids.clear();
    }

private Q_SLOTS:
    void initTestCase()
    {
        if (!QFileInfo(QStringLiteral(TESSERA_TESTCLIENT)).isExecutable())
            QSKIP("tessera-testclient was not built");
        QVERIFY(m_tmp.isValid());
        const QString socket = Session::findFreeSocketName(QStringLiteral("tessera-si"));
        Session::instance()->setSocketName(socket);
        // Offscreen has no EGL display: the compositor serves shm clients only (that is all we need).
        QLoggingCategory::setFilterRules(QStringLiteral("qt.waylandcompositor.hardwareintegration.warning=false"));
        m_compositor = new QWaylandCompositor(this);
        m_compositor->setSocketName(socket.toUtf8());
        auto *xdg = new QWaylandXdgShell(m_compositor);
        connect(xdg, &QWaylandXdgShell::toplevelCreated, this,
                [](QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *surface) {
                    AppWindowModel::instance()->addXdgToplevel(surface, toplevel);
                });
        m_window = new QWindow;
        m_window->resize(393, 852);
        m_window->show();
        new QWaylandOutput(m_compositor, m_window);
        m_compositor->create();
        QVERIFY(m_compositor->isCreated());
        ShellState::instance()->reset(); // mock: unlocked, so new windows activate
        AppWindowModel::instance()->setWindowSize(QSizeF(360, 640));
        AppWindowModel::instance()->setKillTimeoutMs(500);
        connect(AppModel::instance(), &AppModel::processStarted, this,
                [this](const QString &, const QStringList &, qint64 pid) { m_pids << pid; });
    }

    void cleanupTestCase()
    {
        if (m_compositor)
            closeEverything();
        delete m_window;
    }

    void init() { AppModel::instance()->setPendingLaunchMs(20000); }
    void cleanup() { closeEverything(); }

    // Launch, wait for the window, launch again: the existing window is activated, no second process.
    void secondLaunchActivatesWindow()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("direct"));
        QVERIFY(!writeDesktop(dir, QStringLiteral("org.tessera.TestClient"), {}).isEmpty());
        AppModel *apps = AppModel::instance();
        AppWindowModel *windows = AppWindowModel::instance();
        apps->setApplicationDirs({dir});
        QCOMPARE(apps->count(), 1);
        QSignalSpy started(apps, &AppModel::processStarted);

        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QCOMPARE(started.count(), 1);
        QTRY_COMPARE_WITH_TIMEOUT(windows->count(), 1, 15000);
        const int win = windows->get(0).value(QStringLiteral("windowId")).toInt();
        QCOMPARE(windows->get(0).value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.TestClient"));
        QTRY_COMPARE(windows->activeWindowId(), win);

        windows->minimizeAll();
        QCOMPARE(windows->activeWindowId(), -1);
        QSignalSpy launched(apps, &AppModel::launched);
        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QCOMPARE(launched.count(), 1);
        QCOMPARE(windows->activeWindowId(), win);
        QTest::qWait(800); // a second client would have mapped by now
        QCOMPARE(started.count(), 1);
        QCOMPARE(windows->count(), 1);
        QCOMPARE(apps->windowFor(QStringLiteral("org.tessera.TestClient")), win);
    }

    // Two taps before the first window maps start one process; with the guard off, two.
    void doubleTapWhileStarting()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("direct"));
        AppModel *apps = AppModel::instance();
        AppWindowModel *windows = AppWindowModel::instance();
        apps->setApplicationDirs({dir});
        QSignalSpy started(apps, &AppModel::processStarted);
        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QCOMPARE(started.count(), 1);
        QTRY_COMPARE_WITH_TIMEOUT(windows->count(), 1, 15000);
        QTest::qWait(800);
        QCOMPARE(windows->count(), 1);
        closeEverything();

        apps->setPendingLaunchMs(0); // the old behaviour: every tap starts a process
        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QTest::qWait(5);
        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QCOMPARE(started.count(), 3);
        QTRY_COMPARE_WITH_TIMEOUT(windows->count(), 2, 15000);
    }

    // A window whose app_id is another entry's StartupWMClass counts as that app's window, even
    // when it was mapped (and resolved) before the entry existed.
    void matchesStartupWmClass()
    {
        const QString direct = m_tmp.filePath(QStringLiteral("direct"));
        const QString alias = m_tmp.filePath(QStringLiteral("alias"));
        QVERIFY(!writeDesktop(alias, QStringLiteral("testclient-alias"),
                              QStringLiteral("StartupWMClass=org.tessera.testclient\n")).isEmpty());
        AppModel *apps = AppModel::instance();
        AppWindowModel *windows = AppWindowModel::instance();
        apps->setApplicationDirs({direct});
        QSignalSpy started(apps, &AppModel::processStarted);
        QVERIFY(apps->launch(QStringLiteral("org.tessera.TestClient")));
        QTRY_COMPARE_WITH_TIMEOUT(windows->count(), 1, 15000);
        const int win = windows->get(0).value(QStringLiteral("windowId")).toInt();

        apps->setApplicationDirs({alias});
        QCOMPARE(apps->count(), 1);
        QCOMPARE(windows->findByAppId(QStringLiteral("testclient-alias")), -1); // resolved under the old id
        QCOMPARE(apps->windowFor(QStringLiteral("testclient-alias")), win);
        windows->minimizeAll();
        QVERIFY(apps->launch(QStringLiteral("testclient-alias")));
        QCOMPARE(windows->activeWindowId(), win);
        QTest::qWait(800);
        QCOMPARE(started.count(), 1);
        QCOMPARE(windows->count(), 1);

        // A new client of the alias entry resolves through StartupWMClass right away.
        closeEverything();
        QVERIFY(apps->launch(QStringLiteral("testclient-alias")));
        QTRY_COMPARE_WITH_TIMEOUT(windows->count(), 1, 15000);
        QCOMPARE(windows->get(0).value(QStringLiteral("appId")).toString(), QStringLiteral("testclient-alias"));
        QCOMPARE(started.count(), 2);
    }
};

QTEST_MAIN(TestSingleInstance)
#include "tst_singleinstance.moc"
