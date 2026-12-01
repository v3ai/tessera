// SPDX-License-Identifier: GPL-3.0-or-later
// An idle shell must not render (device bug W6: GPU pinned at its maximum clock).
//
// Loads the whole shell (Tessera.Shell/Main) in a window, lets it settle, then
// counts frameSwapped for 2 s. Anything that keeps the scene graph busy while
// nothing changes - an infinite animation, a SpringValue that never rests, a
// repeating Timer that rewrites a property, a live ShaderEffectSource over
// changing content - shows up as frames. On failure the test lists the
// animations, timers and springs still running, with their QML file.
//
// Auto-lock is off while frames are counted: its dim stage starts 25 s after the
// last input and is a transition, not idle (on a slow host the test's timeline
// got there). dimmedScreenComesToRest checks that the dim stage itself ends.
#include <QAbstractAnimation>
#include <QElapsedTimer>
#include <QSet>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtTest>

#include "appwindowmodel.h"
#include "session.h"
#include "shellstate.h"

namespace {

QString where(QObject *o)
{
    QString s = QString::fromLatin1(o->metaObject()->className());
    if (!o->objectName().isEmpty())
        s += QLatin1Char('"') + o->objectName() + QLatin1Char('"');
    for (QObject *p = o; p; p = p->parent()) {
        if (QQmlContext *ctx = qmlContext(p)) {
            s += QStringLiteral(" in ") + ctx->baseUrl().fileName();
            break;
        }
    }
    return s;
}

// Every object of the scene: QObject children and visual children (delegates,
// Loader items and Repeater rows are not always QObject children of their item).
void collect(QObject *o, QSet<QObject *> &seen)
{
    if (!o || seen.contains(o))
        return;
    seen.insert(o);
    for (QObject *c : o->children())
        collect(c, seen);
    if (auto *item = qobject_cast<QQuickItem *>(o)) {
        for (QQuickItem *c : item->childItems())
            collect(c, seen);
    } else if (auto *w = qobject_cast<QQuickWindow *>(o)) {
        collect(w->contentItem(), seen);
    }
}

QList<QObject *> sceneObjects(QObject *root)
{
    QSet<QObject *> seen;
    collect(root, seen);
    return seen.values();
}

// Objects that keep the animation driver or a timer going. A top-level pause renders
// nothing and does not run the driver (Main.qml keeps one forever on purpose).
QStringList busyObjects(QObject *root)
{
    QStringList out;
    const QList<QObject *> all = sceneObjects(root);
    for (QObject *o : all) {
        if (o->inherits("QQuickPauseAnimation"))
            continue;
        const QMetaObject *mo = o->metaObject();
        const int running = mo->indexOfProperty("running");
        if (running < 0)
            continue;
        if (!mo->property(running).read(o).toBool())
            continue;
        const bool isTimer = mo->indexOfProperty("repeat") >= 0 && mo->indexOfProperty("interval") >= 0;
        if (isTimer && !o->property("repeat").toBool())
            continue; // a one-shot timer ends by itself
        out << where(o);
    }
    return out;
}

} // namespace

class TestIdleFrames : public QObject
{
    Q_OBJECT

private:
    QQmlEngine *m_engine = nullptr;
    QQuickWindow *m_window = nullptr;
    QQuickItem *m_shell = nullptr;
    QObject *m_power = nullptr;
    int m_unlockedTimeout = 0;
    int m_lockedTimeout = 0;
    int m_dimLead = 0;
    int m_frames = 0;
    QElapsedTimer m_clock;

    // 0 = never: no dim stage, no blank. Each change re-arms the idle timer.
    void setAutoLock(int unlockedMs, int lockedMs)
    {
        m_power->setProperty("unlockedTimeoutMs", unlockedMs);
        m_power->setProperty("lockedTimeoutMs", lockedMs);
    }

    // Frames rendered in `ms` after the shell had `settleMs` to come to rest.
    int idleFrames(int settleMs, int ms)
    {
        QTest::qWait(settleMs);
        m_frames = 0;
        QTest::qWait(ms);
        return m_frames;
    }

    void expectIdle(const char *what)
    {
        // 6 s: one-shot transitions end first (lock screen "Charging" dwell: 4 s).
        const int frames = idleFrames(6000, 2000);
        const QStringList busy = busyObjects(m_window);
        if (frames > 0)
            qInfo("%s: %d frames in 2 s; running: %s", what, frames, qPrintable(busy.join(QStringLiteral("; "))));
        QVERIFY2(frames == 0, qPrintable(QStringLiteral("%1 rendered %2 frames in 2 s while idle (running: %3)")
                                             .arg(QLatin1String(what)).arg(frames).arg(busy.join(QStringLiteral("; ")))));
        QVERIFY2(busy.isEmpty(), qPrintable(QStringLiteral("%1 idle, still running: %2")
                                                .arg(QLatin1String(what), busy.join(QStringLiteral("; ")))));
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_engine = new QQmlEngine(this);
        m_engine->addImportPath(qEnvironmentVariable("TESSERA_QML_DIR"));
        QQmlComponent c(m_engine);
        c.setData("import QtQuick\nimport Tessera.Shell\nWindow { width: 393; height: 851; visible: true;"
                  " Main { objectName: \"main\"; anchors.fill: parent } }",
                  QUrl(QStringLiteral("qrc:/tst_idleframes/Host.qml")));
        QObject *obj = c.create();
        QVERIFY2(obj, qPrintable(c.errorString()));
        m_window = qobject_cast<QQuickWindow *>(obj);
        QVERIFY(m_window);
        m_shell = m_window->findChild<QQuickItem *>(QStringLiteral("main"));
        QVERIFY(m_shell);
        // TESSERA_IDLE_DEBUG=1 prints each frame's time, to tell bursts from a steady drain.
        m_clock.start();
        connect(m_window, &QQuickWindow::frameSwapped, this, [this] {
            ++m_frames;
            if (qEnvironmentVariableIsSet("TESSERA_IDLE_DEBUG"))
                qInfo("frame at %lld ms", m_clock.elapsed());
        });
        QVERIFY(QTest::qWaitForWindowExposed(m_window));
        m_power = m_engine->singletonInstance<QObject *>("Tessera.Power", "PowerController");
        QVERIFY(m_power);
        m_unlockedTimeout = m_power->property("unlockedTimeoutMs").toInt();
        m_lockedTimeout = m_power->property("lockedTimeoutMs").toInt();
        m_dimLead = m_power->property("dimLeadMs").toInt();
        setAutoLock(0, 0);
    }

    void cleanupTestCase()
    {
        if (m_power) {
            m_power->setProperty("dimLeadMs", m_dimLead);
            setAutoLock(m_unlockedTimeout, m_lockedTimeout);
        }
        AppWindowModel::instance()->closeAll();
        delete m_window;
        m_window = nullptr;
    }

    // The frame counter itself works: a state change renders.
    void stateChangeRenders()
    {
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), false}});
        QTest::qWait(500);
        m_frames = 0;
        ShellState::instance()->setProperty("ccOpen", true);
        QTRY_VERIFY(m_frames > 0);
        ShellState::instance()->setProperty("ccOpen", false);
    }

    void idleHomeScreenRendersNothing()
    {
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), false}});
        expectIdle("home screen");
    }

    // On the device Clock.now ticks every second. A tick may redraw a seconds hand
    // (one frame), never start an animation that renders on for the rest of the
    // second: that is a steady drain of up to 60 frames/s on an idle phone.
    void clockTickRendersAtMostOneFrame_data()
    {
        QTest::addColumn<bool>("locked");
        QTest::addColumn<bool>("app");
        QTest::newRow("home") << false << false;
        QTest::newRow("lock") << true << false;
        QTest::newRow("app") << false << true;
    }
    void clockTickRendersAtMostOneFrame()
    {
        QFETCH(bool, locked);
        QFETCH(bool, app);
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), locked}});
        if (app)
            AppWindowModel::instance()->addMockWindow(QStringLiteral("org.tessera.Notes"));
        auto *clock = m_engine->singletonInstance<QObject *>("Tessera.Core", "Clock");
        QVERIFY(clock);
        const QDateTime start = clock->property("now").toDateTime();
        QTest::qWait(6000);
        m_frames = 0;
        QStringList busy;
        const int ticks = 4;
        for (int s = 1; s <= ticks; ++s) {
            clock->setProperty("now", start.addSecs(s));
            QTest::qWait(100);
            busy << busyObjects(m_window);
            QTest::qWait(400);
        }
        const int frames = m_frames;
        clock->setProperty("now", start);
        AppWindowModel::instance()->closeAll();
        busy.removeDuplicates();
        // The analog clock widget springs its seconds hand on every tick, also off screen;
        // Main.qml holds it while it cannot be seen (Today scrolled off, app, lock screen).
        QVERIFY2(frames <= ticks, qPrintable(QStringLiteral("%1 frames for %2 clock ticks (running: %3)")
                                                 .arg(frames).arg(ticks).arg(busy.join(QStringLiteral("; ")))));
        QVERIFY2(busy.isEmpty(), qPrintable(QStringLiteral("running 100 ms after a clock tick: %1")
                                                .arg(busy.join(QStringLiteral("; ")))));
    }

    // The dim stage before auto-lock fades in once and then rests: a dimmed phone
    // waiting for its blank renders nothing either.
    void dimmedScreenComesToRest()
    {
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), false}});
        // Dim 2 s from now, blank a minute later (well after this test).
        m_power->setProperty("dimLeadMs", 60000);
        setAutoLock(62000, 0);
        QVERIFY(!m_power->property("dimmed").toBool());
        QTRY_VERIFY_WITH_TIMEOUT(m_power->property("dimmed").toBool(), 6000);
        QTRY_VERIFY_WITH_TIMEOUT(busyObjects(m_window).isEmpty(), 5000 * Session::instance()->timeoutScale());
        const int frames = idleFrames(500, 2000);
        const QStringList busy = busyObjects(m_window);
        const bool dimmed = m_power->property("dimmed").toBool();
        m_power->setProperty("dimLeadMs", m_dimLead);
        setAutoLock(0, 0);
        QVERIFY(dimmed);
        QVERIFY2(frames == 0, qPrintable(QStringLiteral("dimmed screen rendered %1 frames in 2 s (running: %2)")
                                             .arg(frames).arg(busy.join(QStringLiteral("; ")))));
    }

    // The workaround keeps the spring where someone can see it: the Today page clock
    // springs while Today is on screen and jumps once it is scrolled off or covered.
    void todayClockSpringsOnlyWhileShown()
    {
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), false}});
        QObject *today = nullptr;
        for (QObject *o : sceneObjects(m_window))
            if (o->objectName() == QLatin1String("todayPage"))
                today = o;
        QVERIFY(today);
        QObject *analog = nullptr;
        for (QObject *o : sceneObjects(today))
            if (o->objectName() == QLatin1String("widgetAnalog"))
                analog = o;
        QVERIFY(analog);
        QTRY_COMPARE(analog->property("_ready").toBool(), false);
        auto *home = m_window->findChild<QObject *>(QStringLiteral("slot.homescreen"));
        QVERIFY(home);
        QObject *homeScreen = home->property("item").value<QObject *>();
        QVERIFY(homeScreen);
        QVERIFY(QMetaObject::invokeMethod(homeScreen, "goToPage", Q_ARG(QVariant, -1), Q_ARG(QVariant, false)));
        QTRY_COMPARE(analog->property("_ready").toBool(), true);
        const int id = AppWindowModel::instance()->addMockWindow(QStringLiteral("org.tessera.Notes"));
        QTRY_COMPARE(analog->property("_ready").toBool(), false);
        AppWindowModel::instance()->close(id);
        QTRY_COMPARE(analog->property("_ready").toBool(), true);
        QVERIFY(QMetaObject::invokeMethod(homeScreen, "goToPage", Q_ARG(QVariant, 0), Q_ARG(QVariant, false)));
        QTRY_COMPARE(analog->property("_ready").toBool(), false);
    }

    void idleLockScreenRendersNothing()
    {
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), true}});
        expectIdle("lock screen");
    }

    void idleAppRendersNothing()
    {
        ShellState::instance()->apply({{QStringLiteral("setupComplete"), true}, {QStringLiteral("locked"), false}});
        AppWindowModel::instance()->addMockWindow(QStringLiteral("org.tessera.Notes"));
        expectIdle("app in front");
        AppWindowModel::instance()->closeAll();
    }
};

QTEST_MAIN(TestIdleFrames)
#include "tst_idleframes.moc"
