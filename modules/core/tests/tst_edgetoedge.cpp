// SPDX-License-Identifier: GPL-3.0-or-later
// Edge to edge (foundations spec 2.3): Kit apps (X-Tessera-App=true) are configured to the whole
// screen and learn the safe-area insets; every other client keeps the app area and the shell
// fills the strip above it with the colour of its top edge. Real tessera-testclient processes
// against an in-process compositor (xdg-shell + shm, as in shell/Compositor.qml).
#include <QDir>
#include <QFile>
#include <QLoggingCategory>
#include <QProcess>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QtWaylandCompositor/QWaylandOutput>
#include <QtWaylandCompositor/QWaylandQuickCompositor>
#include <QtWaylandCompositor/QWaylandXdgShell>
#include <csignal>

#include "appmodel.h"
#include "appsurfaceitem.h"
#include "appwindowmodel.h"
#include "edgecolorsampler.h"
#include "session.h"
#include "shellstate.h"

#ifndef TESSERA_TESTCLIENT
#define TESSERA_TESTCLIENT ""
#endif

class TestEdgeToEdge : public QObject
{
    Q_OBJECT

    QWaylandQuickCompositor *m_compositor = nullptr;
    QQuickWindow *m_window = nullptr;
    QTemporaryDir m_tmp;
    QList<qint64> m_pids;
    QPointer<AppShellSurfaceItem> m_item;

    // The test client's desktop entry, as a Kit app or not, in its own directory.
    QString useDesktop(bool kit)
    {
        const QString dir = m_tmp.filePath(kit ? QStringLiteral("kit") : QStringLiteral("plain"));
        QDir().mkpath(dir);
        QFile f(dir + QStringLiteral("/org.tessera.TestClient.desktop"));
        if (!f.open(QIODevice::WriteOnly))
            return {};
        f.write("[Desktop Entry]\nType=Application\nName=Test Client\nExec=");
        f.write(QByteArray(TESSERA_TESTCLIENT));
        f.write("\n");
        if (kit)
            f.write("X-Tessera-App=true\n");
        f.close();
        AppModel::instance()->setApplicationDirs({dir});
        return dir;
    }

    void closeEverything()
    {
        AppWindowModel *w = AppWindowModel::instance();
        w->closeAll();
        QTRY_COMPARE_WITH_TIMEOUT(w->count(), 0, 10000);
        for (qint64 pid : std::as_const(m_pids))
            ::kill(pid_t(pid), SIGTERM);
        m_pids.clear();
    }

    // Launches the client and returns the size of the buffer it draws once it has followed the
    // compositor's configure (surface units = points here: output scale 1, surfaceScale 1). The
    // client asks for 360 x 640 itself; anything else is the shell's size.
    QSize launchAndReadSize()
    {
        if (!AppModel::instance()->launch(QStringLiteral("org.tessera.TestClient")))
            return {-1, -1};
        if (!QTest::qWaitFor([this] { return AppWindowModel::instance()->count() == 1 && m_item && m_item->width() > 0; }, 15000))
            return {-2, -2};
        // Settles at the configured width (the screen's, 393, either way).
        if (!QTest::qWaitFor([this] { return m_item && int(m_item->width()) == 393; }, 5000))
            qWarning("client did not follow the configure");
        return m_item ? QSize(int(m_item->width()), int(m_item->height())) : QSize(-3, -3);
    }

private Q_SLOTS:
    void initTestCase()
    {
        if (!QFileInfo(QStringLiteral(TESSERA_TESTCLIENT)).isExecutable())
            QSKIP("tessera-testclient was not built");
        QVERIFY(m_tmp.isValid());
        // AppModel starts the clients with this environment: plain surfaces, no client decorations.
        qputenv("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1");
        qunsetenv("QT_SCALE_FACTOR");
        QLoggingCategory::setFilterRules(QStringLiteral("qt.waylandcompositor.hardwareintegration.warning=false"));
        const QString socket = Session::findFreeSocketName(QStringLiteral("tessera-e2e"));
        Session::instance()->setSocketName(socket);
        m_compositor = new QWaylandQuickCompositor(this);
        m_compositor->setSocketName(socket.toUtf8());
        auto *xdg = new QWaylandXdgShell(m_compositor);
        connect(xdg, &QWaylandXdgShell::toplevelCreated, this,
                [this](QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *surface) {
                    AppWindowModel::instance()->addXdgToplevel(surface, toplevel);
                    auto *item = new AppShellSurfaceItem(m_window->contentItem());
                    item->setShellSurface(surface);
                    m_item = item;
                    connect(item, &QWaylandQuickItem::surfaceDestroyed, item, &QObject::deleteLater);
                });
        m_window = new QQuickWindow;
        m_window->resize(393, 851);
        m_window->show();
        new QWaylandOutput(m_compositor, m_window);
        m_compositor->create();
        QVERIFY(m_compositor->isCreated());
        ShellState::instance()->reset(); // mock: unlocked, so new windows activate
        AppWindowModel *w = AppWindowModel::instance();
        w->setSurfaceScale(1);
        w->setWindowSize(QSizeF(393, 807));
        w->setFullscreenSize(QSizeF(393, 851));
        w->setSafeArea({{QStringLiteral("top"), 44}, {QStringLiteral("right"), 0},
                        {QStringLiteral("bottom"), 34}, {QStringLiteral("left"), 0}});
        w->setKillTimeoutMs(500);
        AppModel::instance()->setPendingLaunchMs(20000);
        connect(AppModel::instance(), &AppModel::processStarted, this,
                [this](const QString &, const QStringList &, qint64 pid) { m_pids << pid; });
    }

    void cleanupTestCase()
    {
        if (m_compositor)
            closeEverything();
        delete m_window;
    }

    void cleanup() { closeEverything(); }

    // ---- pure helpers
    void insetsInClientUnits()
    {
        const QMarginsF fp4(0, 44, 0, 34); // left, top, right, bottom (points)
        QCOMPARE(AppWindowModel::insetsString(fp4, 1), QStringLiteral("44,0,34,0"));
        // FP4: 3 / 2.75 points per unit; rounded up so content never ends under the bar.
        QCOMPARE(AppWindowModel::insetsString(fp4, 3 / 2.75), QStringLiteral("41,0,32,0"));
        QCOMPARE(AppWindowModel::insetsString(QMarginsF(0, 0, 0, 0), 3 / 2.75), QStringLiteral("0,0,0,0"));
        // Exact multiples do not grow by floating-point noise.
        QCOMPARE(AppWindowModel::insetsString(QMarginsF(0, 3 / 2.75 * 40, 0, 0), 3 / 2.75), QStringLiteral("40,0,0,0"));
    }

    void barStyleFollowsLuminance()
    {
        QCOMPARE(AppWindowModel::barStyleOver(Qt::white), QStringLiteral("dark"));
        QCOMPARE(AppWindowModel::barStyleOver(QColor(0xf2, 0xf2, 0xf7)), QStringLiteral("dark"));
        QCOMPARE(AppWindowModel::barStyleOver(Qt::black), QStringLiteral("light"));
        QCOMPARE(AppWindowModel::barStyleOver(QColor(0x10, 0x9e, 0x8f)), QStringLiteral("light"));
        QCOMPARE(AppWindowModel::barStyleOver(QColor()), QString());
    }

    void edgeColorIsMedianOfTopBand()
    {
        QImage img(100, 40, QImage::Format_ARGB32);
        img.fill(QColor(0, 0, 255));
        // A red header with a white title in the middle and a black icon: still red.
        for (int y = 0; y < 8; ++y)
            for (int x = 0; x < 100; ++x)
                img.setPixelColor(x, y, x >= 40 && x < 60 ? Qt::white : (x < 10 ? Qt::black : QColor(220, 20, 30)));
        QCOMPARE(EdgeColorSampler::edgeColor(img, 4), QColor(220, 20, 30));
        // Rows below the band do not count.
        QCOMPARE(EdgeColorSampler::edgeColor(img, 8), QColor(220, 20, 30));
        // Transparent pixels are skipped; all transparent gives nothing.
        QImage clear(50, 10, QImage::Format_ARGB32);
        clear.fill(Qt::transparent);
        QVERIFY(!EdgeColorSampler::edgeColor(clear, 4).isValid());
        for (int x = 0; x < 10; ++x)
            clear.setPixelColor(x, 0, QColor(10, 200, 10));
        QCOMPARE(EdgeColorSampler::edgeColor(clear, 4), QColor(10, 200, 10));
        QVERIFY(!EdgeColorSampler::edgeColor(QImage(), 4).isValid());
    }

    // ---- launch environment
    void kitAppsGetInsetsAtLaunch()
    {
        useDesktop(true);
        AppModel *apps = AppModel::instance();
        QVERIFY(apps->isEdgeToEdge(QStringLiteral("org.tessera.TestClient")));
        const QStringList env = apps->environmentFor(QStringLiteral("org.tessera.TestClient"));
        QVERIFY2(env.contains(QStringLiteral("TESSERA_SAFE_AREA=44,0,34,0")), qPrintable(env.filter(QStringLiteral("TESSERA")).join(' ')));
        QCOMPARE(AppWindowModel::instance()->safeAreaInsetsFor(QStringLiteral("org.tessera.TestClient")), QStringLiteral("44,0,34,0"));

        useDesktop(false);
        QVERIFY(!apps->isEdgeToEdge(QStringLiteral("org.tessera.TestClient")));
        QVERIFY(apps->environmentFor(QStringLiteral("org.tessera.TestClient")).filter(QStringLiteral("TESSERA_SAFE_AREA=")).isEmpty());
        QCOMPARE(AppWindowModel::instance()->safeAreaInsetsFor(QStringLiteral("org.tessera.TestClient")), QString());
    }

    void insetsFollowSafeAreaAndScale()
    {
        AppWindowModel *w = AppWindowModel::instance();
        QSignalSpy spy(w, &AppWindowModel::safeAreaChanged);
        w->setSafeArea({{QStringLiteral("top"), 44}, {QStringLiteral("right"), 0},
                        {QStringLiteral("bottom"), 0}, {QStringLiteral("left"), 0}});
        QCOMPARE(spy.count(), 1);
        QCOMPARE(w->safeAreaInsets(), QStringLiteral("44,0,0,0"));
        w->setSurfaceScale(3 / 2.75);
        QCOMPARE(w->safeAreaInsets(), QStringLiteral("41,0,0,0"));
        w->setSurfaceScale(1);
        w->setSafeArea({{QStringLiteral("top"), 44}, {QStringLiteral("right"), 0},
                        {QStringLiteral("bottom"), 34}, {QStringLiteral("left"), 0}});
        QCOMPARE(w->safeAreaInsets(), QStringLiteral("44,0,34,0"));
    }

    // ---- configure sizes with a real client
    void kitClientIsConfiguredFullScreen()
    {
        useDesktop(true);
        QCOMPARE(launchAndReadSize(), QSize(393, 851));
        AppWindowModel *w = AppWindowModel::instance();
        QVERIFY(w->get(0).value(QStringLiteral("edgeToEdge")).toBool());
        // Before a report it follows the appearance; a report by pid applies to its windows.
        const qint64 pid = w->get(0).value(QStringLiteral("pid")).toLongLong();
        QVERIFY(pid > 0);
        ShellState::instance()->setProperty("darkMode", false);
        QCOMPARE(w->activeBarStyle(), QStringLiteral("dark"));
        QCOMPARE(w->setStatusBarStyle(pid, QStringLiteral("light")), 1);
        QCOMPARE(w->get(0).value(QStringLiteral("barStyle")).toString(), QStringLiteral("light"));
        QCOMPARE(w->activeBarStyle(), QStringLiteral("light"));
        QCOMPARE(w->setStatusBarStyle(pid, QString()), 1);
        QCOMPARE(w->activeBarStyle(), QStringLiteral("dark"));
        // Anything else means automatic.
        QCOMPARE(w->setStatusBarStyle(pid, QStringLiteral("light")), 1);
        QCOMPARE(w->setStatusBarStyle(pid, QStringLiteral("purple")), 1);
        QCOMPARE(w->activeBarStyle(), QStringLiteral("dark"));
    }

    void otherClientKeepsAppAreaAndIsSampled()
    {
        useDesktop(false);
        QCOMPARE(launchAndReadSize(), QSize(393, 807));
        AppWindowModel *w = AppWindowModel::instance();
        QVERIFY(!w->get(0).value(QStringLiteral("edgeToEdge")).toBool());
        // The strip colour: the client's top edge is teal (#109e8f) under a black/white checker.
        EdgeColorSampler sampler;
        QSignalSpy sampled(&sampler, &EdgeColorSampler::sampled);
        sampler.setItem(m_item);
        sampler.setActive(true);
        sampler.sample();
        QTRY_VERIFY_WITH_TIMEOUT(sampler.color().isValid(), 5000);
        const QColor c = sampler.color();
        QVERIFY2(qAbs(c.red() - 0x10) <= 12 && qAbs(c.green() - 0x9e) <= 12 && qAbs(c.blue() - 0x8f) <= 12,
                 qPrintable(c.name()));
        const int id = w->get(0).value(QStringLiteral("windowId")).toInt();
        w->setTopColor(id, c);
        QCOMPARE(w->get(0).value(QStringLiteral("topColor")).value<QColor>(), c);
        QCOMPARE(w->activeBarStyle(), QStringLiteral("light"));
        w->setTopColor(id, QColor(250, 250, 250));
        QCOMPARE(w->activeBarStyle(), QStringLiteral("dark"));
        // A reported style does not override the sampled colour of other clients.
        QVERIFY(w->setWindowStatusBarStyle(id, QStringLiteral("light")));
        QCOMPARE(w->activeBarStyle(), QStringLiteral("dark"));
    }
};

QTEST_MAIN(TestEdgeToEdge)
#include "tst_edgetoedge.moc"
