// SPDX-License-Identifier: GPL-3.0-or-later
// TouchResampler: synthetic touch streams (60/90/120/133 Hz with jitter and dropped reports)
// against 60 Hz frames: evenness of the finger-following steps, velocity, rest rule, bounds.
#include <QTest>
#include <QRandomGenerator>
#include <cmath>

#include "touchresampler.h"

namespace {
constexpr double kFrame = 1000.0 / 60;

struct Stream {
    QVector<double> t;   // report times (ms)
    QVector<double> x;   // positions (pt)
};

// A finger at `speed` pt/s from t = 0 to `durationMs`, reporting at `hz` with +-`jitterMs` on the
// timestamps and `dropPercent` of the reports lost. Positions are where the finger really was at
// the report's time.
Stream makeStream(double hz, double speed, double durationMs, double jitterMs, int dropPercent, quint32 seed = 7)
{
    QRandomGenerator rng(seed);
    Stream s;
    const double period = 1000.0 / hz;
    double last = -1e9;
    for (double base = 0; base <= durationMs; base += period) {
        if (int(rng.bounded(100)) < dropPercent)
            continue;
        const double t = qMax(last + 0.5, base + (rng.generateDouble() * 2 - 1) * jitterMs);
        last = t;
        s.t.append(t);
        s.x.append(speed * t / 1000.0);
    }
    return s;
}

struct Steps {
    QVector<double> resampled, newest;
};

// Frame by frame: feed the reports that arrived by the frame time, read both positions.
Steps runFrames(const Stream &s, double phaseMs, double fromMs, double toMs)
{
    TouchResampler r;
    Steps out;
    int i = 0;
    double prevR = 0, prevN = 0;
    bool have = false;
    for (double tf = phaseMs; tf <= toMs; tf += kFrame) {
        while (i < s.t.size() && s.t[i] <= tf) {
            r.addSample(s.x[i], 0, s.t[i]);
            ++i;
        }
        if (r.sampleCount() == 0 || tf < fromMs)
            continue;
        const double pr = r.resampled(tf).x();
        const double pn = r.latest().x();
        if (have) {
            out.resampled.append(pr - prevR);
            out.newest.append(pn - prevN);
        }
        prevR = pr;
        prevN = pn;
        have = true;
    }
    return out;
}

double stddev(const QVector<double> &v)
{
    double m = 0;
    for (double d : v)
        m += d;
    m /= v.size();
    double q = 0;
    for (double d : v)
        q += (d - m) * (d - m);
    return std::sqrt(q / v.size());
}
}

class TestTouchResampler : public QObject
{
    Q_OBJECT

private slots:
    void evenSteps_data()
    {
        QTest::addColumn<double>("hz");
        QTest::addColumn<double>("jitter");
        QTest::addColumn<int>("drop");
        QTest::newRow("60 Hz jitter") << 60.0 << 1.5 << 0;
        QTest::newRow("60 Hz drops") << 60.0 << 1.5 << 10;
        QTest::newRow("90 Hz jitter") << 90.0 << 1.5 << 0;
        QTest::newRow("120 Hz jitter") << 120.0 << 1.0 << 0;
        QTest::newRow("120 Hz drops") << 120.0 << 1.0 << 8;
        QTest::newRow("133 Hz jitter") << 133.0 << 1.0 << 0;
        QTest::newRow("133 Hz drops") << 133.0 << 1.0 << 8;
    }
    // A finger at constant speed: the steps between frames are even, never backwards.
    void evenSteps()
    {
        QFETCH(double, hz);
        QFETCH(double, jitter);
        QFETCH(int, drop);
        const double speed = 1200;   // pt/s: 20 pt per frame
        const Stream s = makeStream(hz, speed, 1200, jitter, drop);
        const Steps st = runFrames(s, 3.3, 100, 1100);
        QVERIFY(st.resampled.size() > 50);
        const double sdR = stddev(st.resampled), sdN = stddev(st.newest);
        qInfo("%-8.0f Hz jitter %.1f ms drops %2d%%: step stddev newest report %.2f pt, resampled %.2f pt",
              hz, jitter, drop, sdN, sdR);
        for (double d : st.resampled) {
            QVERIFY2(d > 0, "moved backwards");
            // A lost report leaves a gap the extrapolation bound (8 ms, half the gap) cannot always span.
            QVERIFY2(std::abs(d - speed * kFrame / 1000) < (drop ? 14 : 1.5), "uneven step");
        }
        if (!drop)
            QVERIFY(sdR < 0.5);
        QVERIFY(sdR < sdN * 0.5);
    }

    void velocityConstantSpeed_data()
    {
        QTest::addColumn<double>("hz");
        QTest::newRow("60") << 60.0;
        QTest::newRow("90") << 90.0;
        QTest::newRow("120") << 120.0;
        QTest::newRow("133") << 133.0;
    }
    void velocityConstantSpeed()
    {
        QFETCH(double, hz);
        const double speed = 1500;
        const Stream s = makeStream(hz, speed, 400, 1.0, 5);
        TouchResampler r;
        for (int i = 0; i < s.t.size(); ++i)
            r.addSample(s.x[i], 0, s.t[i]);
        const double v = r.releaseVelocity(s.t.last() + 2).x();
        QVERIFY2(std::abs(v - speed) < speed * 0.05, qPrintable(QString::number(v)));
    }

    // The finger stops before it lifts: the series has no report, or repeated ones; the velocity
    // decays to 0 once it rested for restMs.
    void restBeforeLift_data()
    {
        QTest::addColumn<int>("restMs");
        QTest::addColumn<bool>("repeats");
        QTest::newRow("80 ms, silent panel") << 80 << false;
        QTest::newRow("80 ms, repeated position") << 80 << true;
        QTest::newRow("40 ms, silent panel") << 40 << false;
        QTest::newRow("40 ms, repeated position") << 40 << true;
    }
    void restBeforeLift()
    {
        QFETCH(int, restMs);
        QFETCH(bool, repeats);
        TouchResampler r;
        r.setRestMs(restMs);
        double t = 0, x = 0;
        for (; t <= 200; t += 8) {
            x = 1000 * t / 1000;
            r.addSample(x, 0, t);
        }
        const double last = t - 8;
        QVERIFY(std::abs(r.releaseVelocity(last + 4).x() - 1000) < 50);
        if (repeats) {
            // The panel keeps reporting the resting finger: after restMs of no movement, 0.
            double u = last + 8;
            for (; u - last <= restMs; u += 8)
                r.addSample(x, 0, u);
            QVERIFY(r.releaseVelocity(u).x() < 300);
            r.addSample(x, 0, u);
            QCOMPARE(r.releaseVelocity(u + 1).x(), 0.0);
        } else {
            QCOMPARE(r.releaseVelocity(last + restMs + 5).x(), 0.0);
            QVERIFY(r.releaseVelocity(last + restMs - 20).x() > 0);
        }
    }

    void extrapolationIsBounded()
    {
        TouchResampler r;
        r.addSample(0, 0, 0);
        r.addSample(16, 0, 16);    // 1000 pt/s, gap 16 ms
        // 30 ms after the newest: at most min(8 ms, 50 % of 16 ms) = 8 ms ahead.
        QCOMPARE(r.positionAt(16 + 30).x(), 16 + 8.0);
        QCOMPARE(r.positionAt(16 + 3).x(), 16 + 3.0);
        // Closer reports: 50 % of the 4 ms gap.
        TouchResampler q;
        q.setMinDeltaMs(1);
        q.addSample(0, 0, 0);
        q.addSample(4, 0, 4);
        QCOMPARE(q.positionAt(40).x(), 4 + 2.0);
    }

    void interpolates()
    {
        TouchResampler r;
        r.addSample(0, 0, 0);
        r.addSample(10, 20, 10);
        r.addSample(40, 20, 20);
        QCOMPARE(r.positionAt(5), QPointF(5, 10));
        QCOMPARE(r.positionAt(15), QPointF(25, 20));
        QCOMPARE(r.resampled(20), r.positionAt(15));    // 5 ms offset
        QCOMPARE(r.positionAt(-50), QPointF(0, 0));     // before the series
    }

    void disabledUsesNewestReport()
    {
        TouchResampler r;
        r.setEnabled(false);
        r.addSample(0, 0, 0);
        r.addSample(10, 0, 10);
        QCOMPARE(r.resampled(30).x(), 10.0);
    }

    // Reports without real spacing (a burst after a stall, synthetic input) are taken as they are.
    void burstsAndDuplicates()
    {
        TouchResampler r;
        r.addSample(0, 0, 100);
        r.addSample(5, 0, 100.4);
        r.addSample(9, 0, 100.9);
        QCOMPARE(r.resampled(101).x(), 9.0);
        // Same time again: replaces the position.
        r.addSample(11, 0, 100.9);
        QCOMPARE(r.sampleCount(), 3);
        QCOMPARE(r.latest().x(), 11.0);
        // One report alone.
        TouchResampler one;
        one.addSample(4, 5, 10);
        QCOMPARE(one.resampled(100), QPointF(4, 5));
        QCOMPARE(TouchResampler().resampled(0), QPointF());
    }

    // A stall (30 ms without reports) and then its queued reports at once: no jump backwards.
    void stallThenBurstStaysMonotonic()
    {
        TouchResampler r;
        double prev = -1;
        double t = 0;
        for (; t <= 100; t += 8.33) {
            r.addSample(t, 0, t);
            const double p = r.resampled(t + 2).x();
            QVERIFY(p >= prev);
            prev = p;
        }
        // frames during the stall
        for (double tf = t + 4; tf < t + 40; tf += kFrame) {
            const double p = r.resampled(tf).x();
            QVERIFY(p >= prev);
            prev = p;
        }
        for (double u = t + 40; u < t + 41.5; u += 0.4)    // the burst: no spacing
            r.addSample(u, 0, u);
        QVERIFY(r.resampled(t + 42).x() >= prev);
    }
};

QTEST_GUILESS_MAIN(TestTouchResampler)
#include "tst_touchresampler.moc"
