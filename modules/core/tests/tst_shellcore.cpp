// SPDX-License-Identifier: GPL-3.0-or-later
// ShellState, AppWindowModel, Haptics, HardwareKeys, Registry, Session.
#include <QGuiApplication>
#include <QKeyEvent>
#include <QSignalSpy>
#include <QTest>
#include <QWindow>

#include "appwindowmodel.h"
#include "hardwarekeys.h"
#include "haptics.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"

class TestShellCore : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void init()
    {
        ShellState::instance()->reset();
        AppWindowModel::instance()->closeAll();
    }

    void sessionDefaultsInTests()
    {
        Session *s = Session::instance();
        QVERIFY(s->mock());
        QVERIFY(s->ephemeral());
        QCOMPARE(s->deviceName(), QStringLiteral("fairphone-fp4"));
        QCOMPARE(s->device().value(QStringLiteral("logicalWidth")).toInt(), 393);
        QCOMPARE(s->device().value(QStringLiteral("scale")).toDouble(), 2.75);
        QVERIFY(s->loadDevice(QStringLiteral("generic-phone")));
        QCOMPARE(s->deviceName(), QStringLiteral("generic-phone"));
        QVERIFY(s->loadDevice(QStringLiteral("fairphone-fp4")));
        QVERIFY(Session::findFreeSocketName(QStringLiteral("tessera-test")).startsWith(QLatin1String("tessera-test-")));
    }

    void shellStateDefaultsAndApply()
    {
        ShellState *st = ShellState::instance();
        QVERIFY(!st->property("locked").toBool()); // mock starts unlocked
        QVERIFY(st->property("setupComplete").toBool());
        QSignalSpy cc(st, &ShellState::ccOpenChanged);
        const QStringList unknown = st->apply({{QStringLiteral("ccOpen"), true},
                                               {QStringLiteral("darkMode"), true},
                                               {QStringLiteral("launchOrigin"), QVariantMap{{QStringLiteral("x"), 10}, {QStringLiteral("y"), 20}, {QStringLiteral("width"), 60}, {QStringLiteral("height"), 60}}},
                                               {QStringLiteral("bogus"), 1},
                                               {QStringLiteral("foregroundAppId"), QStringLiteral("x")}});
        QCOMPARE(unknown, (QStringList{QStringLiteral("bogus"), QStringLiteral("foregroundAppId")})); // read-only rejected
        QCOMPARE(cc.count(), 1);
        QVERIFY(st->property("darkMode").toBool());
        QCOMPARE(st->property("launchOrigin").toRectF(), QRectF(10, 20, 60, 60));
        st->dismissOverlays();
        QVERIFY(!st->property("ccOpen").toBool());
        QVERIFY(st->property("darkMode").toBool()); // preferences untouched
        st->lock();
        QVERIFY(st->property("locked").toBool());
    }

    void windowModelMruAndFocus()
    {
        AppWindowModel *m = AppWindowModel::instance();
        ShellState *st = ShellState::instance();
        const int a = m->addMockWindow(QStringLiteral("org.tessera.mock.notes"));
        const int b = m->addMockWindow(QStringLiteral("org.tessera.mock.music"));
        QCOMPARE(m->count(), 2);
        QCOMPARE(m->activeWindowId(), b);
        QCOMPARE(m->get(0).value(QStringLiteral("windowId")).toInt(), b); // MRU first
        QCOMPARE(st->foregroundAppId(), QStringLiteral("org.tessera.mock.music"));
        QVERIFY(st->appVisible());
        QCOMPARE(m->get(0).value(QStringLiteral("name")).toString(), QStringLiteral("Music"));
        QVERIFY(m->get(0).value(QStringLiteral("mock")).toBool());

        m->activate(a);
        QCOMPARE(m->get(0).value(QStringLiteral("windowId")).toInt(), a);
        QCOMPARE(m->activeAppId(), QStringLiteral("org.tessera.mock.notes"));
        QCOMPARE(m->findByAppId(QStringLiteral("org.tessera.mock.music")), b);

        st->goHome();
        QCOMPARE(m->activeWindowId(), -1);
        QCOMPARE(st->foregroundAppId(), QString());
        QCOMPARE(m->count(), 2); // still alive in the switcher

        m->activate(b);
        m->close(b); // closing the foreground app returns home
        QCOMPARE(m->count(), 1);
        QCOMPARE(m->activeWindowId(), -1);
        m->close(a);
        QCOMPARE(m->count(), 0);
    }

    void windowSizeProperty()
    {
        AppWindowModel *m = AppWindowModel::instance();
        QSignalSpy spy(m, &AppWindowModel::windowSizeChanged);
        m->setWindowSize(QSizeF(393, 807));
        m->setWindowSize(QSizeF(393, 807));
        QCOMPARE(spy.count(), 1);
    }

    void hapticsRecordsInMock()
    {
        Haptics *h = Haptics::instance();
        QSignalSpy spy(h, &Haptics::triggered);
        const int before = h->eventCount();
        h->selection();
        h->impact(Haptics::Heavy);
        h->notification(Haptics::Error);
        QCOMPARE(spy.count(), 3);
        QCOMPARE(h->eventCount(), before + 3);
        QCOMPARE(h->lastEvent(), QStringLiteral("notification-error"));
        h->setEnabled(false);
        h->selection();
        QCOMPARE(spy.count(), 3);
        h->setEnabled(true);
    }

    void hardwareKeysPowerShortAndLong()
    {
        HardwareKeys *k = HardwareKeys::instance();
        k->setLongPressMs(80);
        QSignalSpy shortPress(k, &HardwareKeys::powerShortPress);
        QSignalSpy longPress(k, &HardwareKeys::powerLongPress);
        k->click(QStringLiteral("power"));
        QCOMPARE(shortPress.count(), 1);
        QCOMPARE(longPress.count(), 0);
        k->simulate(QStringLiteral("power"), true);
        QVERIFY(k->powerHeld());
        QVERIFY(longPress.wait(1000));
        k->simulate(QStringLiteral("power"), false);
        QCOMPARE(shortPress.count(), 1); // long press suppresses the short one
        k->setLongPressMs(600);
    }

    void hardwareKeysFilterSwallowsVolume()
    {
        HardwareKeys *k = HardwareKeys::instance();
        k->install();
        QSignalSpy up(k, &HardwareKeys::volumeUp);
        QWindow w;
        QKeyEvent press(QEvent::KeyPress, Qt::Key_VolumeUp, Qt::NoModifier);
        QVERIFY(QCoreApplication::sendEvent(&w, &press) || up.count() == 1);
        QCOMPARE(up.count(), 1);
        QKeyEvent other(QEvent::KeyPress, Qt::Key_A, Qt::NoModifier);
        QCoreApplication::sendEvent(&w, &other);
        QCOMPARE(up.count(), 1);
    }

    void registry()
    {
        Registry *r = Registry::instance();
        auto *o = new QObject;
        r->registerObject(QStringLiteral("test.thing"), o);
        QCOMPARE(r->object(QStringLiteral("test.thing")), o);
        QVERIFY(r->names().contains(QStringLiteral("test.thing")));
        delete o;
        QTRY_VERIFY(!r->has(QStringLiteral("test.thing")));
    }
};

QTEST_MAIN(TestShellCore)
#include "tst_shellcore.moc"
