// SPDX-License-Identifier: GPL-3.0-or-later
// ReadbackGate: readbacks wait while a finger is down or something animates, and run once the
// shell is quiet. LaunchSnapshots::capture goes through it (picture still taken after settle).
#include <QElapsedTimer>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTest>

#include "launchsnapshots.h"
#include "readbackgate.h"

class TestReadbackGate : public QObject
{
    Q_OBJECT
    QQmlEngine m_engine;
    QQuickWindow *m_win = nullptr;
    QQuickItem *m_box = nullptr;

private Q_SLOTS:
    void init()
    {
        QQmlComponent c(&m_engine);
        c.setData(R"(
            import QtQuick
            Rectangle {
                width: 100; height: 100; color: "red"
                function run() { anim.restart() }
                function loop() { spin.running = true }
                function stop() { spin.running = false }
                NumberAnimation on y { id: spin; running: false; from: 0; to: 20; duration: 100; loops: Animation.Infinite }
                NumberAnimation on x { id: anim; running: false; from: 0; to: 20; duration: 400 }
            })", QUrl());
        m_box = qobject_cast<QQuickItem *>(c.create());
        QVERIFY2(m_box, qPrintable(c.errorString()));
        m_win = new QQuickWindow;
        m_win->resize(100, 100);
        m_box->setParentItem(m_win->contentItem());
        m_win->show();
        QVERIFY(QTest::qWaitForWindowExposed(m_win));
        auto *g = ReadbackGate::instance();
        g->reset();
        g->setQuietMs(100);
        g->watch(m_win);
        QTRY_VERIFY_WITH_TIMEOUT(g->idle(), 5000);
    }
    void cleanup()
    {
        ReadbackGate::instance()->reset();
        delete m_box;
        delete m_win;
        m_win = nullptr;
    }

    void waitsForTheFingerAndTheFrames()
    {
        auto *g = ReadbackGate::instance();
        int ran = 0;
        QTest::mousePress(m_win, Qt::LeftButton, {}, QPoint(10, 10));
        QVERIFY(!g->idle());
        g->runWhenIdle(QStringLiteral("a"), [&] { g->noteReadback(); ++ran; });
        // Drag for longer than the quiet time: still nothing.
        for (int i = 0; i < 12; ++i) {
            QTest::mouseMove(m_win, QPoint(10 + i, 10 + i));
            QTest::qWait(25);
        }
        QCOMPARE(ran, 0);
        QCOMPARE(g->pending(), 1);
        QTest::mouseRelease(m_win, Qt::LeftButton, {}, QPoint(22, 22));
        QTRY_COMPARE_WITH_TIMEOUT(ran, 1, 5000);
        QCOMPARE(g->readbackCount(), 1);
        QCOMPARE(g->violations(), 0);
        QCOMPARE(g->pending(), 0);
    }

    void waitsForAnimations()
    {
        auto *g = ReadbackGate::instance();
        int ran = 0;
        QElapsedTimer t;
        t.start();
        QVERIFY(QMetaObject::invokeMethod(m_box, "run"));
        g->noteActivity();
        g->runWhenIdle(QStringLiteral("b"), [&] { ++ran; });
        // The animation takes 400 ms: the callback must not run before it ended.
        while (t.elapsed() < 300) {
            QTest::qWait(20);
            QCOMPARE(ran, 0);
        }
        QTRY_COMPARE_WITH_TIMEOUT(ran, 1, 5000);
        QVERIFY(t.elapsed() >= 400);
    }

    // An app that draws every frame never leaves 100 ms of rest: the readback runs anyway after
    // maxWaitMs, and is counted as forced.
    void continuousAnimationForcesAReadbackAfterTheMaxWait()
    {
        auto *g = ReadbackGate::instance();
        QCOMPARE(g->maxWaitMs(), 1500);
        int ran = 0;
        QElapsedTimer t;
        t.start();
        QVERIFY(QMetaObject::invokeMethod(m_box, "loop"));
        QTest::qWait(200);
        QVERIFY(!g->idle());
        g->runWhenIdle(QStringLiteral("c"), [&] { ++ran; });
        QTest::qWait(1000);
        QCOMPARE(ran, 0);
        QCOMPARE(g->forcedCount(), 0);
        QTRY_COMPARE_WITH_TIMEOUT(ran, 1, 3000);
        QVERIFY(t.elapsed() >= 1500);
        QVERIFY(t.elapsed() < 3000);
        QCOMPARE(g->forcedCount(), 1);
        QCOMPARE(g->violations(), 0); // forced is not a violation
        QTest::qWait(1500);
        QVERIFY(QMetaObject::invokeMethod(m_box, "stop"));
    }

    // A finger held down for 3 s: no forced readback (only the hard cap would release it).
    void heldFingerIsNeverForcedBeforeTheHardCap()
    {
        auto *g = ReadbackGate::instance();
        QVERIFY(QMetaObject::invokeMethod(m_box, "loop"));
        int ran = 0;
        QTest::mousePress(m_win, Qt::LeftButton, {}, QPoint(10, 10));
        g->runWhenIdle(QStringLiteral("d"), [&] { ++ran; });
        QTest::qWait(3000);
        QCOMPARE(ran, 0);
        QCOMPARE(g->forcedCount(), 0);
        QCOMPARE(g->pending(), 1);
        QVERIFY(QMetaObject::invokeMethod(m_box, "stop"));
        QTest::mouseRelease(m_win, Qt::LeftButton, {}, QPoint(10, 10));
        QTRY_COMPARE_WITH_TIMEOUT(ran, 1, 5000); // released: the waited time now allows it
    }

    void hardCapReleasesAStuckFinger()
    {
        auto *g = ReadbackGate::instance();
        g->setHardCapMs(800);
        int ran = 0;
        QTest::mousePress(m_win, Qt::LeftButton, {}, QPoint(10, 10));
        g->runWhenIdle(QStringLiteral("e"), [&] { ++ran; });
        QTRY_COMPARE_WITH_TIMEOUT(ran, 1, 3000);
        QCOMPARE(g->forcedCount(), 1);
        QTest::mouseRelease(m_win, Qt::LeftButton, {}, QPoint(10, 10));
        g->setHardCapMs(5000);
    }

    void sameKeyKeepsTheLatestCallback()
    {
        auto *g = ReadbackGate::instance();
        int a = 0, b = 0;
        g->noteActivity();
        g->runWhenIdle(QStringLiteral("k"), [&] { ++a; });
        g->runWhenIdle(QStringLiteral("k"), [&] { ++b; });
        QCOMPARE(g->pending(), 1);
        QTRY_COMPARE_WITH_TIMEOUT(b, 1, 5000);
        QCOMPARE(a, 0);
    }

    void snapshotIsTakenAfterTheGestureEnds()
    {
        auto *s = LaunchSnapshots::instance();
        auto *g = ReadbackGate::instance();
        s->setEnabled(true);
        s->clear();
        const QString app = QStringLiteral("org.tessera.GateTest");
        QTest::mousePress(m_win, Qt::LeftButton, {}, QPoint(10, 10));
        QVERIFY(s->capture(m_box, app, false));
        for (int i = 0; i < 8; ++i) {
            QTest::mouseMove(m_win, QPoint(10 + i, 12));
            QTest::qWait(25);
        }
        QCOMPARE(g->readbackCount(), 0);
        QVERIFY(!s->has(app, false));
        QTest::mouseRelease(m_win, Qt::LeftButton, {}, QPoint(18, 12));
        QTRY_VERIFY_WITH_TIMEOUT(s->has(app, false), 10000);
        QCOMPARE(g->readbackCount(), 1);
        QCOMPARE(g->violations(), 0);
        s->clear();
    }
};

QTEST_MAIN(TestReadbackGate)
#include "tst_readbackgate.moc"
