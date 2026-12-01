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
