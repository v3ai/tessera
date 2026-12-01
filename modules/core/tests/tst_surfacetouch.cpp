// SPDX-License-Identifier: GPL-3.0-or-later
// Touch points reach app clients in surface coordinates. With an output scale that differs
// from the window's device pixel ratio (FP4: 3 vs 2.75) an item point is not a surface unit;
// QWaylandQuickItem forwards touch points unmapped, so taps landed lower and further right
// than the finger. A real tessera-testclient prints where its touches begin.
#include <QLoggingCategory>
#include <QPointingDevice>
#include <QProcess>
#include <QQuickWindow>
#include <QTest>
#include <QtWaylandCompositor/QWaylandOutput>
#include <QtWaylandCompositor/QWaylandQuickCompositor>
#include <QtWaylandCompositor/QWaylandXdgShell>

#include "appsurfaceitem.h"
#include "session.h"

#ifndef TESSERA_TESTCLIENT
#define TESSERA_TESTCLIENT ""
#endif

class TestSurfaceTouch : public QObject
{
    Q_OBJECT

    QWaylandQuickCompositor *m_compositor = nullptr;
    QWaylandOutput *m_output = nullptr;
    QQuickWindow *m_window = nullptr;
    QPointingDevice *m_touch = nullptr;
    QQuickItem *m_item = nullptr;
    QProcess m_client;
    QString m_socket;
    QByteArray m_out;

    // Starts the client and waits until its surface shows in an item of type T.
    template<typename T>
    void startClient()
    {
        m_out.clear();
        m_client.setProcessEnvironment([this] {
            QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
            env.insert(QStringLiteral("WAYLAND_DISPLAY"), m_socket);
            env.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("wayland"));
            env.remove(QStringLiteral("QT_SCALE_FACTOR"));
            env.insert(QStringLiteral("QT_WAYLAND_DISABLE_WINDOWDECORATION"), QStringLiteral("1"));
            return env;
        }());
        m_client.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        m_client.start(QStringLiteral(TESSERA_TESTCLIENT), {});
        QVERIFY(m_client.waitForStarted());
        m_itemFactory = [](QQuickItem *parent) -> QQuickItem * { return new T(parent); };
        QTRY_VERIFY_WITH_TIMEOUT(m_item && m_item->width() > 0, 10000);
    }

    std::function<QQuickItem *(QQuickItem *)> m_itemFactory;

    QPointF touchAndRead(QPoint at)
    {
        m_out.clear();
        QTest::touchEvent(m_window, m_touch).press(0, at, m_window);
        QTest::touchEvent(m_window, m_touch).release(0, at, m_window);
        // Nothing renders offscreen, so flush the queued wl_touch events to the client here.
        m_compositor->processWaylandEvents();
        QPointF got(-1, -1);
        if (!QTest::qWaitFor([this] { return m_out.contains("touch "); }, 5000))
            return got;
        const int i = m_out.indexOf("touch ");
        const QList<QByteArray> xy = m_out.mid(i + 6, m_out.indexOf('\n', i) - i - 6).split(',');
        if (xy.size() == 2)
            got = QPointF(xy[0].toDouble(), xy[1].toDouble());
        return got;
    }

    void stopClient()
    {
        m_client.kill();
        m_client.waitForFinished();
        QTRY_VERIFY(!m_item);
    }

private Q_SLOTS:
    void initTestCase()
    {
        if (!QFileInfo(QStringLiteral(TESSERA_TESTCLIENT)).isExecutable())
            QSKIP("tessera-testclient was not built");
        QLoggingCategory::setFilterRules(QStringLiteral("qt.waylandcompositor.hardwareintegration.warning=false"));
        m_socket = Session::findFreeSocketName(QStringLiteral("tessera-touch"));
        m_compositor = new QWaylandQuickCompositor(this);
        m_compositor->setSocketName(m_socket.toUtf8());
        auto *xdg = new QWaylandXdgShell(m_compositor);
        connect(xdg, &QWaylandXdgShell::toplevelCreated, this,
                [this](QWaylandXdgToplevel *, QWaylandXdgSurface *surface) {
                    QQuickItem *item = m_itemFactory(m_window->contentItem());
                    auto *shellItem = static_cast<QWaylandQuickShellSurfaceItem *>(item);
                    shellItem->setShellSurface(surface);
                    m_item = item;
                    connect(shellItem, &QWaylandQuickItem::surfaceDestroyed, item, [this, item] {
                        if (m_item == item)
                            m_item = nullptr;
                        item->deleteLater();
                    });
                });
        m_window = new QQuickWindow;
        m_window->resize(393, 852);
        m_window->show();
        m_output = new QWaylandOutput(m_compositor, m_window);
        // dpr 1 here: each surface unit is drawn as 2 item points, like 3 / 2.75 on the FP4.
        m_output->setScaleFactor(2);
        m_compositor->create();
        m_touch = QTest::createTouchDevice();
        connect(&m_client, &QProcess::readyReadStandardOutput, this,
                [this] { m_out += m_client.readAllStandardOutput(); });
        QVERIFY(QTest::qWaitForWindowExposed(m_window));
    }

    void cleanup()
    {
        if (m_client.state() != QProcess::NotRunning)
            stopClient();
    }

    void cleanupTestCase()
    {
        delete m_window;
    }

    void touchIsInSurfaceUnits()
    {
        startClient<AppShellSurfaceItem>();
        QCOMPARE(m_item->width(), 720.0); // 360 surface units x 2
        const QPointF got = touchAndRead(QPoint(100, 600));
        QVERIFY2(qAbs(got.x() - 50) < 1 && qAbs(got.y() - 300) < 1,
                 qPrintable(QStringLiteral("client saw %1,%2 for item point 100,600 at scale 2")
                                .arg(got.x()).arg(got.y())));
    }

    // Documents why AppShellSurfaceItem exists: if this ever fails, Qt maps touch itself
    // and the override can go.
    void stockItemDoesNotMapTouch()
    {
        startClient<QWaylandQuickShellSurfaceItem>();
        const QPointF got = touchAndRead(QPoint(100, 600));
        QCOMPARE(got, QPointF(100, 600));
    }
};

QTEST_MAIN(TestSurfaceTouch)
#include "tst_surfacetouch.moc"
