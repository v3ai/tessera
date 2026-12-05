// SPDX-License-Identifier: GPL-3.0-or-later
// UnlockRule: the lock screen's release decision (gestures-home-bar.md 7.5) on synthetic strokes:
// position and velocity decide, never the direction the stroke started in.
#include <QTest>
#include <QtMath>
#include <cmath>

#include "unlockrule.h"

// A press 2 pt above the bottom edge (in the 30 pt graze strip) of an 851 pt lock screen.
static constexpr qreal kStrip = 849;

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
        QVERIFY(r.releases(d, d, l, v, kStrip));
        // Slowly, the same stroke only commits by position (a fifth of the height, 170 pt).
        QCOMPARE(r.releases(d, d, l, 0, kStrip), d >= 0.2 * 851);
    }
    // Sideways first, then up: the release is what counts.
    void sidewaysThenUpCommits()
    {
        UnlockRule r;
        QVERIFY(r.releases(200, 200, 110, 1800, kStrip));
    }
    // Up a little, then sideways along the bottom: not moving up when it lifts, settles back.
    void upThenSidewaysLowSettles()
    {
        UnlockRule r;
        QVERIFY(!r.releases(40, 40, 160, 20, kStrip));
        QVERIFY(!r.releases(40, 40, -160, 0, kStrip));
    }
    // Flat swipes along the bottom never unlock (short of the minimum travel, not a graze).
    void flatSwipeSettles()
    {
        UnlockRule r;
        QVERIFY(!r.releases(6, 6, 200, 120, kStrip));
        QVERIFY(!r.releases(10, 10, 150, 300, kStrip));   // 10 pt up but flatter than the side cone
    }
    // A graze from the bezel: 8+ pt at 250+ pt/s, inside the cone.
    void grazeCommits()
    {
        UnlockRule r;
        QVERIFY(r.releases(12, 12, 0, 400, kStrip));
        QVERIFY(r.releases(12, 12, 12, 400, kStrip));     // 45 degrees
        QVERIFY(!r.releases(12, 12, 0, 150, kStrip));     // too slow
        QVERIFY(!r.releases(6, 6, 0, 600, kStrip));       // too short
    }
    // A graze counts only from the bottom strip (grazeStrip, Theme.edge.bottom): higher up in the
    // zone a light brush does not unlock, a real flick still does (the commit rule, any angle).
    void grazeOnlyFromTheStrip()
    {
        UnlockRule r;
        QVERIFY(r.inGrazeStrip(851));
        QVERIFY(r.inGrazeStrip(821));
        QVERIFY(!r.inGrazeStrip(820));
        QVERIFY(!r.inGrazeStrip(qQNaN()));
        QVERIFY(r.releases(12, 12, 4, 400, 830));
        QVERIFY(!r.releases(12, 12, 4, 400, 771));     // the same graze 80 pt up
        QVERIFY(!r.releases(12, 12, 4, 400, 751));     // 100 pt up
        QVERIFY(!r.releases(20, 20, 0, 600, 771));     // short of flickMinTravel
        // A real flick from 80 pt up at 60 degrees: 90 pt up, 156 sideways, 1000 pt/s up.
        QVERIFY(r.releases(90, 90, 156, 1000, 771));
        QVERIFY(r.releases(30, 30, 0, 600, 771));      // 24+ pt and projected past 170 pt
        r.setProperty("grazeStrip", 100);
        QVERIFY(r.releases(12, 12, 4, 400, 771));
    }
    // Moving down cancels; a twitch never commits.
    void downAndTwitch()
    {
        UnlockRule r;
        QVERIFY(!r.releases(120, 120, 0, -400, kStrip));
        QVERIFY(!r.releases(4, 4, 0, 1000, kStrip));
    }
    // A caught flight (cover already high) commits by position, whatever the stroke did.
    void caughtFlight()
    {
        UnlockRule r;
        QVERIFY(r.releases(600, 3, 40, 0, kStrip));
        QVERIFY(!r.releases(600, -30, 0, -800, kStrip));
    }
    // Bad input never commits.
    void notFinite()
    {
        UnlockRule r;
        QVERIFY(!r.releases(qQNaN(), 10, 0, 500, kStrip));
        QVERIFY(!r.releases(200, 200, 0, qInf(), kStrip));
    }
};

QTEST_GUILESS_MAIN(TestUnlockRule)
#include "tst_unlockrule.moc"
