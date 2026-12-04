// SPDX-License-Identifier: GPL-3.0-or-later
// SheetGesture: synthetic strokes (event times, the shared VelocityTracker for the release
// velocity, the pause probe every 16 ms) against the sheet model of the bottom-edge gesture
// (docs/specs/gestures-home-bar.md section 7): the card follows 1:1 at any angle from anywhere on
// the strip, and only the release decides.
#include <QSignalSpy>
#include <QTest>

#include <limits>
#include <cmath>

#include "sheetgesture.h"
#include "velocitytracker.h"

namespace {
constexpr qreal W = 393, H = 851;
constexpr qreal kStep = W + 20;

// One finger on the bottom strip, feeding the gesture like AppSwitcher does with EdgeSwipeArea:
// travel from the press (up, right), event times, the release velocity from VelocityTracker (100 ms
// window, 4 pt reversal hysteresis, 3 samples), the pause probe once per 16 ms frame.
struct Finger {
    SheetGesture &g;
    VelocityTracker vt;
    qreal x0, y0;
    double t = 1000;
    qreal d = 0, l = 0;
    // Largest distance between the finger and the grabbed point of the card, from the public pose
    // (the grabbed point is the press point, the card at rest covers the screen).
    qreal maxError = 0;
    bool checkAnchor = true;

    Finger(SheetGesture &gesture, qreal x, qreal y, bool homeScreen = false)
        : g(gesture), x0(x), y0(y)
    {
        vt.setReversalThreshold(4);
        vt.setMinSamples(3);
        vt.addSample(0, 0, t);
        g.setProperty("homeScreen", homeScreen);
        if (homeScreen) {
            // The newest app waits off the left edge.
            g.begin(x, y, W / 2 - kStep, H / 2, 0.9, 26, W / 2, H / 2, 0);
            checkAnchor = false;
        } else {
            g.begin(x, y, W / 2, H / 2, 1, 0, W / 2, H / 2, 0);
        }
    }
    // Let time pass without a report (the probe runs every frame).
    void idle(double ms)
    {
        const double end = t + ms;
        while (t + 16 <= end) {
            t += 16;
            g.tick(t);
        }
        t = end;
        g.tick(t);
    }
    void moveTo(qreal up, qreal right, double ms)
    {
        idle(ms);
        d = up;
        l = right;
        vt.addSample(d, l, t);
        g.move(d, l, t, vt.velocity().x());
        if (checkAnchor) {
            const qreal ax = g.cx() + (x0 - W / 2) * g.scale();
            const qreal ay = g.cy() + (y0 - H / 2) * g.scale();
            maxError = qMax(maxError, std::hypot(ax - (x0 + right), ay - (y0 - up)));
        }
    }
    // A straight stroke by (up, right) in `steps` reports over `ms`.
    void stroke(qreal up, qreal right, int steps, double ms)
    {
        const qreal d1 = d, l1 = l;
        for (int i = 1; i <= steps; ++i)
            moveTo(d1 + up * i / steps, l1 + right * i / steps, ms / steps);
    }
    int lift(double afterMs = 0)
    {
        idle(afterMs);
        const QPointF v = vt.releaseVelocity(t);
        return g.release(v.x(), v.y(), t);
    }
};

QString name(int action)
{
    switch (action) {
    case SheetGesture::Back: return QStringLiteral("Back");
    case SheetGesture::Home: return QStringLiteral("Home");
    case SheetGesture::Switcher: return QStringLiteral("Switcher");
    case SheetGesture::Switch: return QStringLiteral("Switch");
    default: return QStringLiteral("None");
    }
}
#define COMPARE_ACTION(actual, expected) QCOMPARE(name(actual), name(expected))

void configure(SheetGesture &g, bool left, bool right)
{
    g.setProperty("switchStep", kStep);
    g.setProperty("cornerRadius", 32);
    g.setProperty("canSwitchLeft", left);
    g.setProperty("canSwitchRight", right);
}
} // namespace

class TestSheetGesture : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // A NaN / infinite release velocity is a stationary lift: finite spring velocities, no flick.
    void nonFiniteReleaseVelocityCountsAsZero()
    {
        SheetGesture g;
        configure(g, false, false);
        Finger f(g, W / 2, H - 10);
        f.stroke(40, 0, 6, 120);
        f.idle(300);
        const qreal nan = std::numeric_limits<qreal>::quiet_NaN();
        const qreal inf = std::numeric_limits<qreal>::infinity();
        g.release(nan, inf, f.t);
        QVERIFY(std::isfinite(g.property("velocityCy").toReal()));
        QVERIFY(std::isfinite(g.property("velocityCx").toReal()));
        QVERIFY(std::isfinite(g.property("velocityScale").toReal()));
        QVERIFY(std::isfinite(g.property("velocityRadius").toReal()));
    }

    // Any angle from anywhere on the strip: 1:1 under the finger from the first report, home on a flick.
    void anyAngleFollowsAndFlicksHome_data()
    {
        QTest::addColumn<qreal>("deg");
        QTest::addColumn<qreal>("xFrac");
        QTest::addColumn<bool>("neighbours");
        for (qreal deg : { 10.0, 30.0, 45.0, 60.0, 80.0 })
            for (qreal xf : { 0.02, 0.5, 0.98 }) {
                QTest::addRow("%g deg from %g%%, alone", deg, xf * 100) << deg << xf << false;
                // With apps on both sides only a stroke flatter than the side cone (63 degrees) is
                // a quick switch; the 80 degree case is in sideways80IsQuickSwitchWithNeighbour.
                if (deg <= 60)
                    QTest::addRow("%g deg from %g%%, neighbours", deg, xf * 100) << deg << xf << true;
            }
    }
    void anyAngleFollowsAndFlicksHome()
    {
        QFETCH(qreal, deg);
        QFETCH(qreal, xFrac);
        QFETCH(bool, neighbours);
        SheetGesture g;
        configure(g, neighbours, neighbours);
        const qreal x0 = W * xFrac;
        // Toward the middle of the screen (from the centre: to the right).
        const qreal side = xFrac > 0.6 ? -1 : 1;
        const qreal len = 200, r = qDegreesToRadians(deg);
        Finger f(g, x0, H - 4);
        // First report at the claim (6 pt): the card is already there.
        f.moveTo(6 * std::cos(r), side * 6 * std::sin(r), 8);
        QVERIFY2(f.maxError < 0.01, qPrintable(QString::number(f.maxError)));
        f.stroke(len * std::cos(r) - f.d, side * len * std::sin(r) - f.l, 6, 100);   // 2000 pt/s
        QVERIFY2(f.maxError < 0.01, qPrintable(QStringLiteral("anchor error %1 pt").arg(f.maxError)));
        QVERIFY2(g.maxAnchorError() < 0.01, qPrintable(QString::number(g.maxAnchorError())));
        QVERIFY(g.scale() < 1);
        COMPARE_ACTION(f.lift(), SheetGesture::Home);
        // The springs get the finger's velocity in both axes.
        QVERIFY(g.velocityCy() < 0);
        QCOMPARE(g.velocityCx() > 0, side > 0);
    }

    // Following does not depend on speed or path: a wandering slow finger stays under the card too.
    void followsAnyPath()
    {
        SheetGesture g;
        configure(g, true, true);
        Finger f(g, 120, H - 10);
        f.stroke(30, 60, 5, 200);
        f.stroke(120, -40, 8, 300);
        f.stroke(-50, 90, 6, 250);
        f.stroke(250, -150, 10, 400);
        QVERIFY2(f.maxError < 0.01, qPrintable(QString::number(f.maxError)));
        f.stroke(-300, 0, 10, 200);
        COMPARE_ACTION(f.lift(), SheetGesture::Back);
    }

    // A slow push up and a release in place: switcher after a pause, or from far up; the app when short.
    void slowPushThenRelease()
    {
        SheetGesture g;
        configure(g, true, true);
        QSignalSpy armed(&g, &SheetGesture::pauseArmed);
        {
            Finger f(g, W / 2, H - 5);
            f.stroke(200, 0, 25, 400);          // 500 pt/s
            f.idle(200);                         // stop and hold (a gentle stop: < 60 pt/s for 100 ms)
            QCOMPARE(armed.count(), 1);
            QVERIFY(g.armed());
            COMPARE_ACTION(f.lift(), SheetGesture::Switcher);
        }
        {
            Finger f(g, W / 2, H - 5);
            f.stroke(150, 0, 50, 1000);         // 150 pt/s: never a pause
            QVERIFY(!g.armed());
            COMPARE_ACTION(f.lift(), SheetGesture::Home);   // still moving up
        }
        {
            Finger f(g, W / 2, H - 5);
            f.stroke(150, 0, 50, 1000);
            f.moveTo(150, 0, 16);
            COMPARE_ACTION(f.lift(90), SheetGesture::Switcher);   // rested (velocity 0), not armed yet
        }
        {
            Finger f(g, W / 2, H - 5);
            f.stroke(40, 0, 10, 400);           // 100 pt/s
            COMPARE_ACTION(f.lift(100), SheetGesture::Back);
        }
        {
            // Armed, then dragged back down toward the bottom: the app.
            Finger f(g, W / 2, H - 5);
            f.stroke(200, 0, 12, 200);
            f.idle(150);
            QVERIFY(g.armed());
            f.stroke(-180, 0, 10, 200);
            COMPARE_ACTION(f.lift(100), SheetGesture::Back);
        }
    }

    // The touch reports stop just before the lift: the pause may arm, the lift guard keeps the flick.
    void liftGuardKeepsTheFlick()
    {
        SheetGesture g;
        configure(g, true, true);
        Finger f(g, W / 2, H - 5);
        f.stroke(120, 0, 5, 80);                // 1500 pt/s
        f.idle(60);
        QVERIFY(g.armed());
        COMPARE_ACTION(f.lift(), SheetGesture::Home);
    }

    // Starts sideways along the bottom, then curves up: the sheet goes up, home.
    void sidewaysThenUpGoesHome()
    {
        SheetGesture g;
        configure(g, true, true);
        Finger f(g, 60, H - 5);
        f.stroke(6, 90, 6, 90);
        QVERIFY(g.offset() > 80);
        QCOMPARE(g.direction(), 1);
        f.stroke(200, 30, 6, 100);
        QVERIFY2(f.maxError < 0.01, qPrintable(QString::number(f.maxError)));
        COMPARE_ACTION(f.lift(), SheetGesture::Home);
    }

    // Starts up, then curves sideways low: a quick switch, either direction.
    void upThenSidewaysLowSwitches_data()
    {
        QTest::addColumn<qreal>("dir");
        QTest::newRow("right") << 1.0;
        QTest::newRow("left") << -1.0;
    }
    void upThenSidewaysLowSwitches()
    {
        QFETCH(qreal, dir);
        SheetGesture g;
        configure(g, true, true);
        Finger f(g, W / 2 - dir * 100, H - 5);
        f.stroke(40, 0, 4, 60);
        f.stroke(4, dir * 160, 8, 130);
        QVERIFY2(f.maxError < 0.01, qPrintable(QString::number(f.maxError)));
        COMPARE_ACTION(f.lift(), SheetGesture::Switch);
        QCOMPARE(g.actionDirection(), int(dir));
        QVERIFY(g.velocityCx() * dir > 300);
    }
    // ... and without an app on that side it is not a switch (the card goes back).
    void sidewaysWithoutNeighbourGoesBack()
    {
        SheetGesture g;
        configure(g, false, true);
        Finger f(g, 300, H - 5);
        f.stroke(4, -200, 10, 160);
        COMPARE_ACTION(f.lift(), SheetGesture::Back);
    }
    // Up, then a sideways fling higher up (arc): the neighbour, like before.
    void arcSwitches()
    {
        SheetGesture g;
        configure(g, false, true);
        Finger f(g, 100, H - 5);
        f.stroke(120, 0, 6, 120);
        f.stroke(10, 220, 8, 130);
        COMPARE_ACTION(f.lift(), SheetGesture::Switch);
        QCOMPARE(g.actionDirection(), 1);
    }
    // A slow sideways drag along the bottom commits after 0.4 card steps, not before.
    void slowSidewaysDrag()
    {
        SheetGesture g;
        configure(g, true, true);
        {
            Finger f(g, 40, H - 5);
            f.stroke(10, 200, 20, 800);
            COMPARE_ACTION(f.lift(100), SheetGesture::Switch);
        }
        {
            Finger f(g, 40, H - 5);
            f.stroke(10, 120, 20, 800);
            COMPARE_ACTION(f.lift(100), SheetGesture::Back);
        }
    }
    // A 60 degree flick is home even toward a neighbour; an 80 degree one along the bottom is a
    // quick switch when there is an app on that side (the trade-off of the side cone).
    void sideways80IsQuickSwitchWithNeighbour()
    {
        SheetGesture g;
        configure(g, true, true);
        const qreal r = qDegreesToRadians(80.0);
        Finger f(g, 40, H - 5);
        f.stroke(200 * std::cos(r), 200 * std::sin(r), 6, 100);
        COMPARE_ACTION(f.lift(), SheetGesture::Switch);
    }

    // Grazes: a light fast flick from the bezel goes home; a slow short drag does not.
    void graze()
    {
        SheetGesture g;
        configure(g, true, true);
        {
            Finger f(g, W / 2, H - 2);
            f.stroke(12, 0, 2, 30);
            COMPARE_ACTION(f.lift(8), SheetGesture::Home);
        }
        {
            Finger f(g, W / 2, H - 2);
            f.stroke(12, 12, 2, 30);            // 45 degrees
            COMPARE_ACTION(f.lift(8), SheetGesture::Home);
        }
        {
            Finger f(g, W / 2, H - 2);
            f.stroke(15, 0, 6, 300);
            COMPARE_ACTION(f.lift(8), SheetGesture::Back);
        }
    }

    // Home screen: every direction follows (the newest app comes in from the left with the finger,
    // left and down move it along) and settles back unless it is a switch or "home again".
    void homeScreenFollowsAndSettles()
    {
        SheetGesture g;
        configure(g, false, true);
        {
            Finger f(g, 300, H - 5, true);
            const qreal cx0 = g.cx();
            f.stroke(0, -200, 8, 200);
            QCOMPARE(g.cx(), cx0 - 200);        // follows left 1:1 (off screen)
            QVERIFY(g.veil() > 0);              // the reveal follows too
            COMPARE_ACTION(f.lift(), SheetGesture::Back);
        }
        {
            Finger f(g, 196, H - 30, true);
            const qreal cy0 = g.cy();
            f.stroke(-25, 0, 5, 150);
            QCOMPARE(g.cy(), cy0 + 25);         // follows down
            COMPARE_ACTION(f.lift(), SheetGesture::Back);
        }
        {
            Finger f(g, 40, H - 5, true);
            const qreal cx0 = g.cx();
            f.stroke(0, 150, 6, 120);
            QCOMPARE(g.cx(), cx0 + 150);        // the newest app comes in with the finger
            COMPARE_ACTION(f.lift(), SheetGesture::Switch);
            QCOMPARE(g.actionDirection(), 1);
        }
        {
            Finger f(g, 196, H - 5, true);
            f.stroke(120, 0, 4, 60);
            COMPARE_ACTION(f.lift(), SheetGesture::Home);   // home again
        }
        {
            // Up and hold: the switcher arms (and stays when the finger lifts).
            Finger f(g, 196, H - 5, true);
            f.stroke(200, 0, 12, 250);
            f.idle(150);
            QVERIFY(g.armed());
            COMPARE_ACTION(f.lift(), SheetGesture::Switcher);
        }
    }

    // Pushed on past the pause: disarms; the caller re-anchors and the card does not jump.
    void disarmAndRebase()
    {
        SheetGesture g;
        configure(g, true, true);
        QSignalSpy disarmed(&g, &SheetGesture::pauseDisarmed);
        Finger f(g, W / 2, H - 5);
        f.stroke(200, 0, 12, 200);
        f.idle(150);
        QVERIFY(g.armed());
        g.setSlot(W * 0.567, H * 0.49, 0.66, 26);
        f.moveTo(220, 0, 16);
        const qreal cx = g.cx(), cy = g.cy(), s = g.scale(), r = g.radius();
        QVERIFY(std::abs(s - 0.66) < 0.01);
        connect(&g, &SheetGesture::pauseDisarmed, &g, [&] { g.rebase(cx, cy, s, r); });
        f.moveTo(310, 0, 16);
        QCOMPARE(disarmed.count(), 1);
        QVERIFY(!g.armed());
        QVERIFY2(std::abs(g.scale() - s) < 0.01, "no jump in scale");
        QVERIFY2(std::abs(g.cy() - cy) < 1, "the card stays where it was at the rebase");
        f.moveTo(360, 0, 16);
        QVERIFY(g.cy() < cy - 30);              // and follows from there,
        QVERIFY(std::abs(g.anchorY() - g.fingerY()) < 0.01);   // the point under the finger 1:1
    }

    // Pause tokens: a slow steady drag never arms; a hard stop arms within 60 ms.
    void pauseDetection()
    {
        SheetGesture g;
        configure(g, true, true);
        {
            Finger f(g, W / 2, H - 5);
            f.stroke(90, 0, 30, 600);           // 150 pt/s
            QVERIFY(!g.armed());
        }
        {
            Finger f(g, W / 2, H - 5);
            f.stroke(245, 0, 8, 100);           // ~2500 pt/s, then stop
            f.idle(70);
            QVERIFY(g.armed());
            QCOMPARE(g.progress(), 1.0);
        }
        {
            g.setProperty("pauseEnabled", false);
            Finger f(g, W / 2, H - 5);
            f.stroke(245, 0, 8, 100);
            f.idle(300);
            QVERIFY(!g.armed());
            QVERIFY(!g.probing());
            g.setProperty("pauseEnabled", true);
        }
    }
};

QTEST_GUILESS_MAIN(TestSheetGesture)
#include "tst_sheetgesture.moc"
