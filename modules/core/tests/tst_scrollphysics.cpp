// SPDX-License-Identifier: GPL-3.0-or-later
// ScrollPhysics: the shell scrolling model (motion spec 2.5, 2.6, 3.1-3.4), acceptance K7 (a)-(e).
#include <QSignalSpy>
#include <QTest>
#include <cmath>

#include "scrollphysics.h"

class TestScrollPhysics : public QObject
{
    Q_OBJECT

    // A long list in an 807 pt viewport, stepped by hand at 120 Hz.
    static void setup(ScrollPhysics &s, qreal maximum = 100000)
    {
        s.setDriven(false);
        s.setViewportSize(807);
        s.setMinimum(0);
        s.setMaximum(maximum);
        s.setPixelRatio(0); // no pixel snapping: compare with the formulas
    }
    static qreal run(ScrollPhysics &s, qreal seconds, qreal *maxPos = nullptr, qreal *minPos = nullptr)
    {
        for (int i = 0; i < int(std::round(seconds * 120)); ++i) {
            s.advance(1.0 / 120);
            if (maxPos)
                *maxPos = qMax(*maxPos, s.position());
            if (minPos)
                *minPos = qMin(*minPos, s.position());
        }
        return s.position();
    }

private Q_SLOTS:
    // (a) release at 3000 pt/s: total coast 1497 pt.
    void coastDistance()
    {
        ScrollPhysics s;
        setup(s);
        s.setPosition(1000);
        s.release(3000);
        QVERIFY(s.moving());
        run(s, 5.0);
        QVERIFY(!s.moving());
        QVERIFY2(qAbs(s.position() - 1000 - 1497) <= 15, qPrintable(QString::number(s.position() - 1000)));
        QCOMPARE(s.project(0), s.position());
        // and the projection formula agrees (2.5)
        ScrollPhysics p;
        setup(p);
        QVERIFY(qAbs(p.project(3000) - 1497) < 1);
        p.setRate(0.99);
        QVERIFY(qAbs(p.project(3000) - 297) < 1);
    }

    // (b) after 300 ms: 3000 x 0.499 x (1 - 0.998^300) within 2 %.
    void coastCurve()
    {
        ScrollPhysics s;
        setup(s);
        s.release(3000);
        run(s, 0.3);
        const qreal expected = 3000 * 0.499 * (1 - std::pow(0.998, 300));
        QVERIFY2(qAbs(s.position() - expected) <= expected * 0.02,
                 qPrintable(QStringLiteral("%1 vs %2").arg(s.position()).arg(expected)));
        QVERIFY(qAbs(s.velocity() - 3000 * std::pow(0.998, 300)) < 30);
    }

    // (c) drag 400 pt past the top: displayed overshoot 172.9 (d = 807); back along the same curve.
    void rubberBandWhileDragging()
    {
        ScrollPhysics s;
        setup(s);
        QSignalSpy started(&s, &ScrollPhysics::dragStarted);
        s.touchDown(100, 0);
        s.touchMove(105, 10);
        QVERIFY(!s.dragging());          // inside the 10 pt slop: nothing moves
        QCOMPARE(s.position(), 0.0);
        s.touchMove(110, 20);            // slop crossed: offsets count from here (no jump)
        QVERIFY(s.dragging());
        QCOMPARE(started.count(), 1);
        QCOMPARE(s.position(), 0.0);
        s.touchMove(510, 120);           // 400 pt down past the top
        QVERIFY2(qAbs(s.position() + 172.9) <= 1, qPrintable(QString::number(s.position())));
        QCOMPARE(s.overshoot(), s.position());
        s.touchMove(310, 220);           // back to 200 pt: same curve, no hysteresis
        QVERIFY(qAbs(s.position() + ScrollPhysics::rubberBand(200, 807)) < 1e-6);
        QVERIFY(qAbs(ScrollPhysics::rubberBand(200, 807) - 96.8) < 0.1);
        // in bounds it is 1:1
        s.touchMove(110 - 50, 320);
        QCOMPARE(s.position(), 50.0);
        // released past the top after resting: back to 0 without crossing it
        s.touchMove(410, 420);
        QVERIFY(s.position() < 0);
        s.touchUp(600);                  // rested 180 ms: velocity 0
        QVERIFY(s.moving());
        qreal maxPos = -1e9;
        run(s, 2.0, &maxPos);
        QVERIFY(!s.moving());
        QCOMPARE(s.position(), 0.0);
        QVERIFY(maxPos <= 0.0);
    }

    // (d) flick into the bottom at 2000 pt/s: overshoot 55-62 pt, settles without a second overshoot.
    void bounceAtTheEdge()
    {
        ScrollPhysics s;
        setup(s, 2000);
        s.setPosition(2000);
        s.release(2000);
        qreal maxPos = 0;
        qreal minAfterPeak = 1e9;
        bool peaked = false;
        qreal prev = s.position();
        for (int i = 0; i < 240; ++i) {
            s.advance(1.0 / 120);
            maxPos = qMax(maxPos, s.position());
            if (s.position() < prev)
                peaked = true;
            if (peaked)
                minAfterPeak = qMin(minAfterPeak, s.position());
            prev = s.position();
        }
        const qreal over = maxPos - 2000;
        QVERIFY2(over >= 55 && over <= 62, qPrintable(QString::number(over)));
        QVERIFY(minAfterPeak >= 2000 - 0.01); // never below the bound on the way back
        QVERIFY(!s.moving());
        QCOMPARE(s.position(), 2000.0);
        // Hard clamp: 0.15 x viewport even at the velocity cap.
        ScrollPhysics h;
        setup(h, 2000);
        h.setPosition(2000);
        h.release(8000);
        qreal hMax = 0;
        run(h, 2.0, &hMax);
        QVERIFY(hMax - 2000 <= 0.15 * 807 + 0.01);
        QVERIFY(hMax - 2000 > 100);
    }

    // (e) a touch during coasting stops it on that frame; lifting is a stop tap (no activation).
    void touchCatchesCoasting()
    {
        ScrollPhysics s;
        setup(s);
        QSignalSpy tapped(&s, &ScrollPhysics::tapped);
        QSignalSpy caught(&s, &ScrollPhysics::caught);
        s.release(3000);
        run(s, 0.2);
        const qreal at = s.position();
        QVERIFY(s.moving());
        s.touchDown(300, 0);
        QVERIFY(!s.moving());
        QCOMPARE(s.position(), at);      // no jump
        QCOMPARE(s.velocity(), 0.0);
        run(s, 0.1);
        QCOMPARE(s.position(), at);      // and it stays
        QVERIFY(!s.touchUp(50));         // not a tap
        QCOMPARE(tapped.count(), 0);
        QCOMPARE(caught.count(), 1);
        // On still content the same touch is a tap.
        s.touchDown(300, 100);
        QVERIFY(s.touchUp(150));
        QCOMPARE(tapped.count(), 1);
    }

    void releaseVelocityFromTheFinger()
    {
        ScrollPhysics s;
        setup(s);
        s.setPosition(5000);
        // finger moves up 20 pt every 10 ms -> content scrolls down at 2000 pt/s
        qreal f = 600;
        s.touchDown(f, 0);
        for (int t = 10; t <= 100; t += 10) {
            f -= 20;
            s.touchMove(f, t);
        }
        QVERIFY(s.dragging());
        QVERIFY(!s.touchUp(100));
        QVERIFY(s.moving());
        QVERIFY2(qAbs(s.velocity() - 2000) < 1, qPrintable(QString::number(s.velocity())));
        // a finger that rested 80+ ms before lifting does not fling
        ScrollPhysics r;
        setup(r);
        r.setPosition(5000);
        r.touchDown(600, 0);
        r.touchMove(560, 10);
        r.touchMove(500, 20);
        r.touchUp(120);
        QVERIFY(!r.moving());
    }

    void repeatedFlicksAccelerate()
    {
        ScrollPhysics s;
        setup(s);
        s.release(3000);
        run(s, 0.1);
        const qreal coasting = s.velocity(); // ~2456
        s.touchDown(500, 0);
        QSignalSpy released(&s, &ScrollPhysics::released);
        s.touchMove(480, 10);
        s.touchMove(460, 20);
        s.touchMove(440, 30);
        s.touchUp(30);
        QCOMPARE(released.count(), 1);
        const qreal v = released.first().first().toReal();
        QVERIFY2(qAbs(v - (2000 + 0.8 * coasting)) < 5, qPrintable(QString::number(v)));
        // opposite direction: no boost
        ScrollPhysics o;
        setup(o);
        o.setPosition(5000);
        o.release(3000);
        run(o, 0.1);
        o.touchDown(500, 0);
        QSignalSpy r2(&o, &ScrollPhysics::released);
        o.touchMove(520, 10);
        o.touchMove(540, 20);
        o.touchMove(560, 30);
        o.touchUp(30);
        QVERIFY(qAbs(r2.first().first().toReal() + 2000) < 5);
    }

    void scrollToTopUsesASpring()
    {
        ScrollPhysics s;
        setup(s);
        s.setPosition(2000);
        s.scrollTo(0);
        run(s, 0.1);
        QVERIFY(s.position() > 0 && s.position() < 2000);
        run(s, 1.5);
        QCOMPARE(s.position(), 0.0);
        // very long distance: jumps to one viewport first
        s.setPosition(50000);
        s.scrollTo(0);
        QVERIFY(s.position() <= 807 + 0.01);
        run(s, 2.0);
        QCOMPARE(s.position(), 0.0);
    }

    void catchWhileRubberBandedContinuesTheCurve()
    {
        ScrollPhysics s;
        setup(s);
        s.touchDown(100, 0);
        s.touchMove(110, 10);
        s.touchMove(410, 20);            // 300 pt past the top
        const qreal shown = s.position();
        s.touchUp(200);                  // rested: springs back
        run(s, 0.05);
        const qreal mid = s.position();
        QVERIFY(mid > shown && mid < 0);
        s.touchDown(410, 300);           // caught mid-bounce
        QCOMPARE(s.position(), mid);
        s.touchMove(430, 310);
        s.touchMove(450, 320);           // 20 pt more along the curve after the slop was crossed at 430
        const qreal x = ScrollPhysics::rubberBandInverse(mid, 807);
        QVERIFY2(qAbs(s.position() - ScrollPhysics::rubberBand(x - 20, 807)) < 1e-6,
                 qPrintable(QStringLiteral("%1 vs %2").arg(s.position()).arg(ScrollPhysics::rubberBand(x - 20, 807))));
    }
};

QTEST_GUILESS_MAIN(TestScrollPhysics)
#include "tst_scrollphysics.moc"
