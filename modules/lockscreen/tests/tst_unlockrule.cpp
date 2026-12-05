// SPDX-License-Identifier: GPL-3.0-or-later
// UnlockRule: the lock screen's release decision (gestures-home-bar.md 7.5) on synthetic strokes:
// position and velocity decide, never the direction the stroke started in.
#include <QTest>
#include <QtMath>
#include <cmath>

#include "unlockrule.h"

class TestUnlockRule : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // A 200 pt flick at 2000 pt/s at any angle up to 80 degrees off vertical, either way: unlocks.
    void anyAngleFlickCommits_data()
    {
        QTest::addColumn<qreal>("deg");
        for (qreal deg : { 0.0, 10.0, 30.0, 45.0, 60.0, 80.0, -30.0, -60.0, -80.0 })
            QTest::addRow("%g deg", deg) << deg;
    }
    void anyAngleFlickCommits()
    {
        QFETCH(qreal, deg);
        UnlockRule r;
        const qreal a = qDegreesToRadians(deg);
        const qreal d = 200 * std::cos(a), l = 200 * std::sin(a), v = 2000 * std::cos(a);
        QVERIFY(r.releases(d, d, l, v));
        // Slowly, the same stroke only commits by position (a fifth of the height, 170 pt).
        QCOMPARE(r.releases(d, d, l, 0), d >= 0.2 * 851);
    }
    // Sideways first, then up: the release is what counts.
    void sidewaysThenUpCommits()
    {
        UnlockRule r;
        QVERIFY(r.releases(200, 200, 110, 1800));
    }
    // Up a little, then sideways along the bottom: not moving up when it lifts, settles back.
    void upThenSidewaysLowSettles()
    {
        UnlockRule r;
        QVERIFY(!r.releases(40, 40, 160, 20));
        QVERIFY(!r.releases(40, 40, -160, 0));
    }
    // Flat swipes along the bottom never unlock (short of the minimum travel, not a graze).
    void flatSwipeSettles()
    {
        UnlockRule r;
        QVERIFY(!r.releases(6, 6, 200, 120));
        QVERIFY(!r.releases(10, 10, 150, 300));   // 10 pt up but flatter than the side cone
    }
    // A graze from the bezel: 8+ pt at 250+ pt/s, inside the cone.
    void grazeCommits()
    {
        UnlockRule r;
        QVERIFY(r.releases(12, 12, 0, 400));
        QVERIFY(r.releases(12, 12, 12, 400));     // 45 degrees
        QVERIFY(!r.releases(12, 12, 0, 150));     // too slow
        QVERIFY(!r.releases(6, 6, 0, 600));       // too short
    }
    // Moving down cancels; a twitch never commits.
    void downAndTwitch()
    {
        UnlockRule r;
        QVERIFY(!r.releases(120, 120, 0, -400));
        QVERIFY(!r.releases(4, 4, 0, 1000));
    }
    // A caught flight (cover already high) commits by position, whatever the stroke did.
    void caughtFlight()
    {
        UnlockRule r;
        QVERIFY(r.releases(600, 3, 40, 0));
        QVERIFY(!r.releases(600, -30, 0, -800));
    }
    // Bad input never commits.
    void notFinite()
    {
        UnlockRule r;
        QVERIFY(!r.releases(qQNaN(), 10, 0, 500));
        QVERIFY(!r.releases(200, 200, 0, qInf()));
    }
};

QTEST_GUILESS_MAIN(TestUnlockRule)
#include "tst_unlockrule.moc"
