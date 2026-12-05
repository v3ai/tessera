// SPDX-License-Identifier: GPL-3.0-or-later
// ShellState, AppWindowModel, Haptics, HardwareKeys, Registry, Session.
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QDBusMessage>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QWindow>

#include "appwindowmodel.h"
#include "hardwarekeys.h"
#include "haptics.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"

// Stands in for feedbackd: records what Haptics would play.
class FakeHapticsBackend : public QObject
{
    Q_OBJECT
public:
    QStringList events;
    Q_INVOKABLE void trigger(const QVariant &event) { events << event.toString(); }
};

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
        // Mock runs never probe the host: the reference canvas, whatever machine runs the tests.
        QCOMPARE(s->deviceName(), QStringLiteral("reference"));
        QCOMPARE(s->profileSource(), QStringLiteral("default"));
        QCOMPARE(s->device().value(QStringLiteral("logicalWidth")).toInt(), 393);
        QCOMPARE(s->device().value(QStringLiteral("scale")).toDouble(), 2.75);
        QVERIFY(s->loadDevice(QStringLiteral("generic-phone")));
        QCOMPARE(s->deviceName(), QStringLiteral("auto"));
        QVERIFY(s->autoDevice());
        QTest::ignoreMessage(QtWarningMsg, "tessera: unknown device profile 'no-such-phone', deriving one from the screen");
        QVERIFY(s->loadDevice(QStringLiteral("no-such-phone"))); // unknown: derived, not FP4
        QCOMPARE(s->deviceName(), QStringLiteral("auto"));
        QVERIFY(s->loadDevice(QStringLiteral("fairphone-fp4")));
        QVERIFY(!s->autoDevice());
        QCOMPARE(s->device().value(QStringLiteral("logicalHeight")).toInt(), 851);
        QVERIFY(Session::findFreeSocketName(QStringLiteral("tessera-test")).startsWith(QLatin1String("tessera-test-")));
    }

    void autoProfileDerivation()
    {
        struct Row { int w, h; double dpi; double scale; int lw, lh, out; };
        const Row rows[] = {
            {1080, 2340, 410, 2.75, 393, 851, 3},  // FP4-like: 2.5625 dpi scale gives 432 pt, so the width guess wins
            {720, 1440, 300, 2.0, 360, 720, 2},    // dpi scale 1.875 -> 2.0, 360 pt
            {1080, 2400, 400, 2.75, 393, 873, 3},
            {1080, 2400, 0, 2.75, 393, 873, 3},    // unknown DPI: width guess
            {2340, 1080, 410, 2.75, 393, 851, 3},  // landscape report is turned portrait
            {1600, 2560, 280, 4.0, 400, 640, 4},   // tablet: clamped, phone-width layout
            {540, 960, 220, 1.5, 360, 640, 2},
        };
        for (const Row &r : rows) {
            const QVariantMap m = Session::deriveAutoProfile(r.w, r.h, r.dpi);
            QVERIFY2(qFuzzyCompare(m.value(QStringLiteral("scale")).toDouble(), r.scale), qPrintable(QStringLiteral("%1x%2@%3").arg(r.w).arg(r.h).arg(r.dpi)));
            QCOMPARE(m.value(QStringLiteral("logicalWidth")).toInt(), r.lw);
            QCOMPARE(m.value(QStringLiteral("logicalHeight")).toInt(), r.lh);
            QCOMPARE(m.value(QStringLiteral("outputScale")).toInt(), r.out);
            QCOMPARE(m.value(QStringLiteral("cutout")).toMap().value(QStringLiteral("shape")).toString(), QStringLiteral("none"));
            QCOMPARE(m.value(QStringLiteral("cornerRadius")).toInt(), 0);
        }
    }

    void edidAndDrmProbe()
    {
        QByteArray edid(128, '\0');
        const char hdr[] = {0, char(0xff), char(0xff), char(0xff), char(0xff), char(0xff), char(0xff), 0};
        edid.replace(0, 8, QByteArray(hdr, 8));
        edid[54] = 0x01; // a detailed timing descriptor
        edid[66] = char(67);  // 67 mm wide
        edid[67] = char(0x91); // 145 mm tall
        edid[68] = 0x00;
        QCOMPARE(Session::edidSizeMm(edid), QSize(67, 145));
        edid[66] = char(0x2C); // high nibbles: 0x12C = 300 mm
        edid[68] = 0x10;
        QCOMPARE(Session::edidSizeMm(edid).width(), 300);
        edid[66] = char(67);
        edid[68] = 0x00;
        QVERIFY(Session::edidSizeMm(QByteArray(10, 'x')).isEmpty());

        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QDir().mkpath(dir.filePath(QStringLiteral("card0-DSI-1")));
        const auto put = [&](const char *file, const QByteArray &data) {
            QFile f(dir.filePath(QStringLiteral("card0-DSI-1/")) + QLatin1String(file));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(data);
        };
        put("status", "connected\n");
        put("modes", "1080x2340\n720x1560\n");
        put("edid", edid);
        const Session::Panel p = Session::probeDrmPanel(dir.path());
        QCOMPARE(p.width, 1080);
        QCOMPARE(p.height, 2340);
        QVERIFY(p.dpi > 400 && p.dpi < 430); // 2340 px over 145 mm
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

    // biometrics CO-1: lockAuthenticated is only ever true while locked on a lit screen.
    void lockAuthenticated()
    {
        ShellState *st = ShellState::instance();
        QSignalSpy spy(st, &ShellState::lockAuthenticatedChanged);
        QVERIFY(!st->property("lockAuthenticated").toBool());
        // Unlocked (mock default): a match cannot be claimed.
        QVERIFY(!st->property("locked").toBool());
        st->setProperty("lockAuthenticated", true);
        QVERIFY(!st->property("lockAuthenticated").toBool());
        QCOMPARE(spy.count(), 0);

        st->lock();
        st->setProperty("lockAuthenticated", true);
        QVERIFY(st->property("lockAuthenticated").toBool());
        QCOMPARE(spy.count(), 1);
        // Unlocking ends it.
        st->setProperty("locked", false);
        QVERIFY(!st->property("lockAuthenticated").toBool());
        QCOMPARE(spy.count(), 2);

        // So does the screen going off; a blanked screen cannot claim it either.
        st->lock();
        st->setProperty("lockAuthenticated", true);
        QVERIFY(st->property("lockAuthenticated").toBool());
        st->setProperty("screenOn", false);
        QVERIFY(!st->property("lockAuthenticated").toBool());
        st->setProperty("lockAuthenticated", true);
        QVERIFY(!st->property("lockAuthenticated").toBool());
        st->setProperty("screenOn", true);

        // apply() orders it after locked, whatever the map order; reset() clears it.
        st->setProperty("locked", false);
        QVERIFY(st->apply({{QStringLiteral("lockAuthenticated"), true}, {QStringLiteral("locked"), true}}).isEmpty());
        QVERIFY(st->property("lockAuthenticated").toBool());
        st->reset();
        QVERIFY(!st->property("lockAuthenticated").toBool());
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
        h->resetRateLimit();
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

    // Motion spec 6.4: selection within 35 ms of the previous haptic and impacts within 50 ms of the
    // same style are dropped; notifications never.
    void hapticsRateLimit()
    {
        Haptics *h = Haptics::instance();
        QVERIFY(!h->rateLimited()); // mock mode: every request is recorded
        h->setRateLimited(true);
        h->resetRateLimit();
        int admitted = 0;
        for (int i = 0; i < 10; ++i)
            admitted += h->admit(QStringLiteral("selection"), 1000 + i * 5) ? 1 : 0;
        QVERIFY(admitted >= 1 && admitted <= 2);
        h->resetRateLimit();
        QVERIFY(h->admit(QStringLiteral("impact-light"), 0));
        QVERIFY(!h->admit(QStringLiteral("impact-light"), 30));
        QVERIFY(h->admit(QStringLiteral("impact-medium"), 31));     // other style
        QVERIFY(h->admit(QStringLiteral("impact-light"), 60));
        QVERIFY(!h->admit(QStringLiteral("selection"), 70));         // < 35 ms after the impact
        QVERIFY(h->admit(QStringLiteral("notification-error"), 71)); // never dropped
        QVERIFY(h->admit(QStringLiteral("notification-error"), 72));
        QVERIFY(!h->admit(QStringLiteral("long-press"), 80));        // alias of impact-medium (31)... 49 ms
        QVERIFY(h->admit(QStringLiteral("selection"), 200));
        h->resetRateLimit();

        // Through the API: ten selections in a burst record 1-2 events, and a dropped one is not sent.
        QObject *old = h->backend();
        FakeHapticsBackend fake;
        h->setBackend(&fake);
        const int before = h->eventCount();
        const int droppedBefore = h->droppedCount();
        for (int i = 0; i < 10; ++i)
            h->selection();
        const int recorded = h->eventCount() - before;
        QVERIFY(recorded >= 1 && recorded <= 2);
        QCOMPARE(fake.events.size(), recorded);
        QCOMPARE(h->droppedCount() - droppedBefore, 10 - recorded);
        h->setRateLimited(false);
        h->selection();
        h->selection();
        QCOMPARE(h->eventCount() - before, recorded + 2);
        h->setBackend(old);
        h->resetRateLimit();
    }

    // Keyboard spec K1: a missing virtual-keyboard plugin is reported, a present one is not.
    void inputMethodProbe()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath(QStringLiteral("platforminputcontexts")));
        const QStringList dirs{dir.path()};
        QVERIFY(Session::inputMethodProblem(QString(), dirs).isEmpty());
        QVERIFY(Session::inputMethodProblem(QStringLiteral("ibus"), dirs).isEmpty());
        const QString problem = Session::inputMethodProblem(QStringLiteral("qtvirtualkeyboard"), dirs);
        QVERIFY(problem.contains(QLatin1String("qtvirtualkeyboard")));
        QVERIFY(problem.contains(dir.path()));
        QFile plugin(dir.path() + QStringLiteral("/platforminputcontexts/libqtvirtualkeyboardplugin.so"));
        QVERIFY(plugin.open(QIODevice::WriteOnly));
        plugin.close();
        QVERIFY(Session::inputMethodProblem(QStringLiteral("qtvirtualkeyboard"), dirs).isEmpty());
        // This process: tests do not request the virtual keyboard.
        if (qEnvironmentVariable("QT_IM_MODULE").isEmpty())
            QVERIFY(Session::instance()->inputMethodProblem().isEmpty());
    }

    // Motion spec 3.7 / C4: status bar tap -> ScrollToTop(appId) for the foreground app only.
    void scrollToTopRequest()
    {
        AppWindowModel *w = AppWindowModel::instance();
        QList<QDBusMessage> sent;
        w->setBusSender([&](const QDBusMessage &m) {
            sent << m;
            return true;
        });
        QSignalSpy qml(w, &AppWindowModel::scrollToTopRequested);
        // No app in front: QML signal for shell surfaces, nothing on the bus.
        QVERIFY(!w->requestScrollToTop());
        QCOMPARE(sent.size(), 0);
        QCOMPARE(qml.count(), 1);
        QCOMPARE(qml.last().at(0).toString(), QString());
        w->addMockWindow(QStringLiteral("org.tessera.mock.notes"));
        QVERIFY(ShellState::instance()->property("appVisible").toBool());
        QVERIFY(w->requestScrollToTop());
        QCOMPARE(sent.size(), 1);
        QCOMPARE(sent.first().type(), QDBusMessage::SignalMessage);
        QCOMPARE(sent.first().interface(), QStringLiteral("org.tessera.Shell1"));
        QCOMPARE(sent.first().path(), QStringLiteral("/org/tessera/Shell1"));
        QCOMPARE(sent.first().member(), QStringLiteral("ScrollToTop"));
        QCOMPARE(sent.first().arguments(), QVariantList{QStringLiteral("org.tessera.mock.notes")});
        QCOMPARE(qml.last().at(0).toString(), QStringLiteral("org.tessera.mock.notes"));
        // Minimized (home in front): no bus signal.
        w->minimizeAll();
        QVERIFY(!w->requestScrollToTop());
        QCOMPARE(sent.size(), 1);
        w->setBusSender(nullptr);
        w->closeAll();
    }

    void hapticsPatterns()
    {
        auto pulses = [](const QVariantList &p) {
            int n = 0;
            for (const QVariant &s : p)
                n += s.toMap().value(QStringLiteral("magnitude")).toDouble() > 0 ? 1 : 0;
            return n;
        };
        QCOMPARE(pulses(Haptics::pattern(QStringLiteral("notification-error"))), 4);
        QCOMPARE(pulses(Haptics::pattern(QStringLiteral("notification-success"))), 2);
        QCOMPARE(pulses(Haptics::pattern(QStringLiteral("selection"))), 1);
        QCOMPARE(Haptics::pattern(QStringLiteral("long-press")), Haptics::pattern(QStringLiteral("impact-medium")));
        const QVariantList success = Haptics::pattern(QStringLiteral("notification-success"));
        QVERIFY(success.last().toMap().value(QStringLiteral("magnitude")).toDouble()
                > success.first().toMap().value(QStringLiteral("magnitude")).toDouble());
        const QVariantList warning = Haptics::pattern(QStringLiteral("notification-warning"));
        QVERIFY(warning.last().toMap().value(QStringLiteral("magnitude")).toDouble()
                < warning.first().toMap().value(QStringLiteral("magnitude")).toDouble());
        // Pulses the motor can render: >= 8 ms.
        for (const QString &e : {QStringLiteral("selection"), QStringLiteral("impact-rigid"), QStringLiteral("notification-error")})
            for (const QVariant &s : Haptics::pattern(e))
                QVERIFY(s.toMap().value(QStringLiteral("duration")).toInt() >= 8);
        QVERIFY(Haptics::pattern(QStringLiteral("nope")).isEmpty());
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

    void hardwareKeysPowerVolumeUpCombo()
    {
        HardwareKeys *k = HardwareKeys::instance();
        k->setLongPressMs(80);
        QSignalSpy shortPress(k, &HardwareKeys::powerShortPress);
        QSignalSpy longPress(k, &HardwareKeys::powerLongPress);
        QSignalSpy combo(k, &HardwareKeys::powerVolumeUpLongPress);
        QSignalSpy up(k, &HardwareKeys::volumeUp);
        const QString power = QStringLiteral("power"), vol = QStringLiteral("volumeUp");
        // power first, then volume up: the combo, not the plain long press, and no volume step.
        k->simulate(power, true);
        k->simulate(vol, true);
        QVERIFY(combo.wait(1000));
        QCOMPARE(longPress.count(), 0);
        QCOMPARE(up.count(), 0);
        k->simulate(vol, false);
        k->simulate(power, false);
        QCOMPARE(shortPress.count(), 0);
        // volume up first, then power.
        k->simulate(vol, true);
        QCOMPARE(up.count(), 1);
        k->simulate(power, true);
        QVERIFY(combo.wait(1000));
        QCOMPARE(combo.count(), 2);
        QCOMPARE(longPress.count(), 0);
        k->simulate(power, false);
        k->simulate(vol, false);
        QCOMPARE(shortPress.count(), 0);
        // released before the time: nothing fires, and no short press (power was part of a chord).
        k->simulate(power, true);
        k->simulate(vol, true);
        k->simulate(vol, false);
        QTest::qWait(200);
        QCOMPARE(combo.count(), 2);
        QCOMPARE(longPress.count(), 0);
        k->simulate(power, false);
        // plain power long press still works afterwards.
        k->simulate(power, true);
        QVERIFY(longPress.wait(1000));
        k->simulate(power, false);
        QCOMPARE(combo.count(), 2);
        k->setLongPressMs(600);
    }

    void hardwareKeysChordAfterLongPressAndAutoRepeat()
    {
        HardwareKeys *k = HardwareKeys::instance();
        k->setLongPressMs(80);
        QSignalSpy longPress(k, &HardwareKeys::powerLongPress);
        QSignalSpy combo(k, &HardwareKeys::powerVolumeUpLongPress);
        QSignalSpy shortPress(k, &HardwareKeys::powerShortPress);
        const QString power = QStringLiteral("power"), vol = QStringLiteral("volumeUp");
        // hold power until the long press fired, then add volume up: the chord still fires
        k->simulate(power, true);
        QVERIFY(longPress.wait(1000));
        k->simulate(vol, true);
        QVERIFY(combo.wait(1000));
        k->simulate(vol, false);
        k->simulate(power, false);
        QCOMPARE(shortPress.count(), 0);
        // key auto-repeat sends release + press pairs: the release must not drop the held volume key
        k->install();
        QWindow w;
        k->simulate(power, true);
        k->simulate(vol, true);
        for (int i = 0; i < 4; ++i) {
            QKeyEvent rel(QEvent::KeyRelease, Qt::Key_VolumeUp, Qt::NoModifier, 0, 0, 0, QString(), true);
            QKeyEvent prs(QEvent::KeyPress, Qt::Key_VolumeUp, Qt::NoModifier, 0, 0, 0, QString(), true);
            QCoreApplication::sendEvent(&w, &rel);
            QCoreApplication::sendEvent(&w, &prs);
            QTest::qWait(10);
        }
        QVERIFY(combo.wait(1000));
        QCOMPARE(combo.count(), 2);
        k->simulate(vol, false);
        k->simulate(power, false);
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
