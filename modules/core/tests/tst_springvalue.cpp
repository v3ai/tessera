// SPDX-License-Identifier: GPL-3.0-or-later
#include <QSignalSpy>
#include <QTest>

#include "session.h"
#include "shellstate.h"
#include "springvalue.h"
#include "velocitytracker.h"

class TestSpringValue : public QObject
{
    Q_OBJECT

    // Advance the simulation in fixed 1/120 s steps; returns the max value seen.
    static qreal simulate(SpringValue &s, qreal seconds)
    {
        qreal maxV = s.value();
        for (int i = 0; i < int(seconds * 120); ++i) {
            s.advance(1.0 / 120);
            maxV = qMax(maxV, s.value());
        }
        return maxV;
    }

    // Start an animation towards `target` without the real-time driver.
    static void aim(SpringValue &s, qreal target, qreal velocity = 0)
    {
        s.setVelocity(velocity);
        s.setTarget(target);
        s.stop();
        s.setVelocity(velocity);
    }

private Q_SLOTS:
    void criticallyDampedDoesNotOvershoot()
    {
        SpringValue s;
        s.setResponse(0.5);
        s.setDampingFraction(1.0);
        s.snapTo(0);
        aim(s, 100);
        const qreal maxV = simulate(s, 3.0);
        QVERIFY(maxV <= 100.0 + 0.05);
        QCOMPARE(s.value(), 100.0);
    }

    void bouncyOvershoots()
    {
        SpringValue s;
        s.setPreset(QVariantMap{{QStringLiteral("response"), 0.5}, {QStringLiteral("dampingFraction"), 0.6}});
        QCOMPARE(s.response(), 0.5);
        QCOMPARE(s.dampingFraction(), 0.6);
        s.snapTo(0);
        aim(s, 100);
        const qreal maxV = simulate(s, 3.0);
        QVERIFY2(maxV > 105, qPrintable(QString::number(maxV)));
        QCOMPARE(s.value(), 100.0);
    }

    void fasterResponseSettlesSooner()
    {
        auto settleTime = [](qreal response) {
            SpringValue s;
            s.setResponse(response);
            s.setDampingFraction(1.0);
            s.snapTo(0);
            aim(s, 100);
            qreal t = 0;
            while (s.value() != 100.0 && t < 5) {
                s.advance(1.0 / 120);
                t += 1.0 / 120;
            }
            return t;
        };
        QVERIFY(settleTime(0.3) < settleTime(0.8));
    }

    void initialVelocityCarriesThrough()
    {
        // A fling towards the target overshoots even a critically damped spring.
        SpringValue s;
        s.setResponse(0.5);
        s.setDampingFraction(1.0);
        s.snapTo(0);
        aim(s, 100, 3000.0);
        const qreal maxV = simulate(s, 3.0);
        QVERIFY2(maxV > 110, qPrintable(QString::number(maxV)));
    }

    void retargetKeepsVelocity()
    {
        SpringValue s;
        s.setResponse(0.4);
        s.snapTo(0);
        aim(s, 100);
        for (int i = 0; i < 12; ++i)
            s.advance(1.0 / 120);
        const qreal before = s.velocity();
        QVERIFY(before > 0);
        s.animateTo(-50); // interrupt mid-flight: velocity is preserved
        QCOMPARE(s.velocity(), before);
        QVERIFY(s.running());
        s.stop();
        QCOMPARE(s.velocity(), 0.0);
    }

    void snapToTracksFingerVelocity()
    {
        SpringValue s;
        s.snapTo(0);
        QTest::qWait(20);
        s.snapTo(10);
        QTest::qWait(20);
        s.snapTo(20);
        QVERIFY2(s.velocity() > 100, qPrintable(QString::number(s.velocity()))); // ~500 px/s
        QVERIFY(!s.running());
    }

    void runsOnAnimationDriver()
    {
        SpringValue s;
        s.setResponse(0.2);
        s.snapTo(0);
        QSignalSpy settled(&s, &SpringValue::settled);
        QSignalSpy running(&s, &SpringValue::runningChanged);
        s.setTarget(10);
        QVERIFY(s.running());
        QVERIFY(settled.wait(3000));
        QCOMPARE(s.value(), 10.0);
        QVERIFY(!s.running());
        QVERIFY(running.count() >= 2);
    }

    // Motion spec 2.4: a finger that rested 80 ms before lifting never flings.
    void animateToAfterRestHasNoVelocity()
    {
        SpringValue s;
        s.setPreset(QVariantMap{{QStringLiteral("response"), 0.35}, {QStringLiteral("dampingFraction"), 0.9}});
        s.snapTo(0);
        QTest::qWait(15);
        s.snapTo(20);
        QTest::qWait(15);
        s.snapTo(40);
        QVERIFY(s.velocity() > 500);
        QTest::qWait(120);
        s.animateTo(100);
        QCOMPARE(s.velocity(), 0.0);
        s.stop();
    }

    void animateToRightAfterMovingKeepsVelocity()
    {
        SpringValue s;
        s.snapTo(0);
        QTest::qWait(15);
        s.snapTo(20);
        QTest::qWait(15);
        s.snapTo(40);
        s.animateTo(100);
        QVERIFY2(s.velocity() > 500, qPrintable(QString::number(s.velocity())));
        s.stop();
    }

    // Motion spec 7.1: reduce motion clamps the damping to >= 1, response unchanged.
    void reduceMotionNeverOvershoots()
    {
        ShellState::instance()->setProperty("reduceMotion", true);
        SpringValue s;
        s.setPreset(QVariantMap{{QStringLiteral("response"), 0.5}, {QStringLiteral("dampingFraction"), 0.7}});
        QCOMPARE(s.dampingFraction(), 0.7);
        QCOMPARE(s.effectiveDampingFraction(), 1.0);
        s.snapTo(0);
        aim(s, 100, 800);
        const qreal maxV = simulate(s, 3.0);
        ShellState::instance()->setProperty("reduceMotion", false);
        QVERIFY2(maxV <= 100.0 + 0.05, qPrintable(QString::number(maxV)));
        QCOMPARE(s.value(), 100.0);
        QCOMPARE(s.effectiveDampingFraction(), 0.7);
    }

    // The test speed-up is separate from reduce motion: springs reach their target at once.
    void instantAnimationsJump()
    {
        Session::instance()->setInstantAnimations(true);
        SpringValue s;
        s.snapTo(0);
        QSignalSpy settled(&s, &SpringValue::settled);
        s.animateTo(50);
        s.advance(0);
        Session::instance()->setInstantAnimations(false);
        QCOMPARE(s.value(), 50.0);
        QVERIFY(!s.running());
        QVERIFY(settled.count() >= 1);
    }

    void velocityTrackerRules()
    {
        VelocityTracker t;
        // 1000 units/s, samples every 10 ms with explicit timestamps.
        for (int i = 0; i <= 5; ++i)
            t.addSample(i * 10.0, 0, 1000.0 + i * 10);
        QVERIFY(qAbs(t.velocity().x() - 1000.0) < 1e-6);
        QVERIFY(qAbs(t.releaseVelocity(1050.0).x() - 1000.0) < 1e-6);
        QVERIFY(qAbs(t.releaseVelocity(1120.0).x() - 1000.0) < 1e-6);   // 70 ms idle: still a fling
        QCOMPARE(t.releaseVelocity(1131.0).x(), 0.0);                    // > 80 ms idle: rested
        // Samples older than 100 ms before the newest are dropped: a slow start does not dilute a flick.
        VelocityTracker w;
        w.addSample(0, 0, 0);
        w.addSample(1, 0, 150);
        w.addSample(51, 0, 160);
        w.addSample(101, 0, 170);
        QVERIFY(qAbs(w.velocity().x() - 5000.0) < 1e-6);
        QCOMPARE(w.sampleCount(), 3);
        // A reversal starts over at the turning point: up 160 then back down 150 is a downward fling.
        VelocityTracker r;
        r.addSample(0, 0, 0);
        r.addSample(60, 0, 10);
        r.addSample(160, 0, 20);
        r.addSample(10, 0, 30);
        QVERIFY(r.velocity().x() < 0);
        QCOMPARE(r.sampleCount(), 2);
        // Cap and floor.
        VelocityTracker c;
        c.addSample(0, 0, 0);
        c.addSample(200, 1, 10);
        QCOMPARE(c.releaseVelocity(10.0).x(), 8000.0);
        QCOMPARE(c.releaseVelocity(10.0).y(), 100.0);
        VelocityTracker f;
        f.addSample(0, 0, 0);
        f.addSample(0.1, 0, 10);
        QCOMPARE(f.releaseVelocity(10.0).x(), 0.0);  // 10 units/s < 20: treated as 0
    }

    // Gesture spec 2.4: with a reversal threshold, the roll-off of a lifting fingertip (1-3 pt back)
    // and a wobble on the other axis keep the flick; 4 pt back on the main axis start over.
    void velocityTrackerReversalHysteresis()
    {
        auto flick = [](VelocityTracker &t) {
            // Upward flick on x (EdgeSwipeArea's distance axis): 20, 45, 70, 90 pt every 16 ms.
            const qreal d[] = {20, 45, 70, 90};
            for (int i = 0; i < 4; ++i)
                t.addSample(d[i], 0, 1000.0 + i * 16);
        };
        // The old rule: a 2 pt roll-off at lift-off reads as a slow move back down.
        VelocityTracker legacy;
        flick(legacy);
        legacy.addSample(88, 0, 1056);
        QVERIFY(legacy.releaseVelocity(1056.0).x() < 0);

        VelocityTracker t;
        t.setReversalThreshold(4);
        flick(t);
        t.addSample(88, 0, 1056);                       // 2 pt back: kept
        QCOMPARE(t.sampleCount(), 5);
        QVERIFY(t.releaseVelocity(1056.0).x() > 900);
        t.addSample(87, 0, 1060);                       // 3 pt back in all: still kept
        QCOMPARE(t.sampleCount(), 6);
        QVERIFY(t.releaseVelocity(1060.0).x() > 700);
        t.addSample(86, 0, 1064);                       // 4 pt back: start over at the turning point
        QCOMPARE(t.sampleCount(), 4);                   // 90, 88, 87, 86
        QVERIFY(t.releaseVelocity(1064.0).x() < 0);

        // A sideways wobble at the end never cuts the main axis, even if it is the bigger step.
        VelocityTracker w;
        w.setReversalThreshold(4);
        for (int i = 0; i < 4; ++i)
            w.addSample(25.0 * (i + 1), i % 2 ? 1.0 : -1.0, 2000.0 + i * 16);
        w.addSample(101, -4, 2064);
        QCOMPARE(w.sampleCount(), 5);
        QVERIFY(w.releaseVelocity(2064.0).x() > 1000);

        // A fixed main axis: y. A 10 unit move back on x does not cut.
        VelocityTracker y;
        y.setReversalThreshold(4);
        y.setAxis(VelocityTracker::YAxis);
        y.addSample(0, 0, 0);
        y.addSample(20, 10, 10);
        y.addSample(10, 20, 20);
        QCOMPARE(y.sampleCount(), 3);
        y.addSample(10, 15, 30);                       // 5 back on y: cut
        QCOMPARE(y.sampleCount(), 2);
    }

    // Sparse samples: with minSamples 3 the window stretches to 150 ms, not further.
    void velocityTrackerSparseWindow()
    {
        VelocityTracker t;
        t.setMinSamples(3);
        t.addSample(0, 0, 0);
        t.addSample(50, 0, 70);
        t.addSample(100, 0, 140);
        QCOMPARE(t.sampleCount(), 3);                   // 140 ms span kept: only 3 samples
        t.addSample(150, 0, 160);
        QCOMPARE(t.sampleCount(), 3);                   // 4 samples: back to the 100 ms window
        t.addSample(200, 0, 330);
        QCOMPARE(t.sampleCount(), 1);                   // a 170 ms gap: older samples go even when sparse
    }

    // The pointer event clock keeps the spacing of event timestamps (a burst of queued events after
    // a stall), never places an event after its arrival, and falls back to arrival time when the
    // timestamps do not follow real time.
    void eventClockMapping()
    {
        using C = VelocityTracker::EventClock;
        C::resetForTest();
        QCOMPARE(C::map(5000, 100), 100.0);             // first event: arrival
        QCOMPARE(C::map(5016, 116), 116.0);
        // A 50 ms stall: three events written 16 ms apart arrive together.
        const double a = C::map(5032, 182);
        const double b = C::map(5048, 182.5);
        const double c = C::map(5064, 183);
        QVERIFY(a >= 132 && a <= 132 + 0.05 * 66 + 0.1);  // 16 ms after the event before it (+ baseline drift)
        QVERIFY(c - a > 20 && c - b > 10);              // spacing kept (not 0.5 ms apart)
        QVERIFY(c <= 183);
        // A 200 ms stall (one very slow frame): the queue keeps its own times, so a finger that
        // lifted early in the stall is not taken to have moved until the end of it.
        C::resetForTest();
        C::map(7000, 300);
        C::map(7016, 316);
        const double d = C::map(7032, 516);
        const double e = C::map(7048, 516.2);
        const double f = C::map(7064, 516.4);             // the release, 152 ms before it arrived
        QVERIFY(d - 316 >= 16 && d - 316 <= 16 + 0.05 * 200 + 0.1);   // + baseline drift
        QVERIFY(qAbs((e - d) - 16) < 1.0 && qAbs((f - e) - 16) < 1.0);
        // Never more than 250 ms before the arrival.
        QVERIFY(C::map(7080, 1000) >= 750);
        // Synthetic timestamps that barely move (test input without delays): arrival time.
        C::resetForTest();
        double prev = C::map(1, 0);
        for (int i = 1; i <= 20; ++i) {
            const double t = C::map(1 + i, i * 12.0);
            QVERIFY(t >= prev);
            QCOMPARE(t, i * 12.0);
            if (i > 5)
                QVERIFY(qAbs((t - prev) - 12.0) < 1.0);
            prev = t;
        }
        C::resetForTest();
    }

    void settlingTimeEstimate()
    {
        SpringValue s;
        s.setResponse(0.5);
        s.setDampingFraction(1.0);
        QVERIFY(s.settlingTime() > 0.1 && s.settlingTime() < 2.0);
    }
};

QTEST_GUILESS_MAIN(TestSpringValue)
#include "tst_springvalue.moc"
