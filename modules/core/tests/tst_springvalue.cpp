// SPDX-License-Identifier: GPL-3.0-or-later
#include <QSignalSpy>
#include <QTest>

#include "springvalue.h"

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
