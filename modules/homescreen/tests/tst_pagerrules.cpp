// SPDX-License-Identifier: GPL-3.0-or-later
// PagerRules: the home pager's arithmetic (docs/specs/motion.md 2.6, 3.1, 3.4, 3.5): the strip
// follows the finger 1:1 without a jump, rubber-bands past the ends and is caught there along the
// curve, a release goes one page per flick or to the projected rest, mirror-symmetric, at most one
// page from where the stroke started, and the settle spring gets the finger's velocity capped so
// it does not overshoot.
#include <QTest>
#include <QtMath>

#include <initializer_list>

#include <cmath>
#include <limits>

#include "pagerrules.h"

namespace {
constexpr qreal W = 393;
const qreal NaN = std::numeric_limits<qreal>::quiet_NaN();

void setUp(PagerRules &r, qreal minPage, qreal maxPage)
{
    r.setProperty("pageWidth", W);
    r.setProperty("minPage", minPage);
    r.setProperty("maxPage", maxPage);
}
} // namespace

class TestPagerRules : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void followsOneToOneWithoutAJump()
    {
        PagerRules r;
        setUp(r, -1, 3);
        // the finger 12 pt from its press when the drag began: no movement at that point
        QCOMPARE(r.follow(1, -12, -12), 1.0);
        // then 1:1
        QVERIFY(qAbs(r.follow(1, -12 - 39.3, -12) - 1.1) < 1e-9);
        QVERIFY(qAbs(r.follow(1, 39.3, 0) - 0.9) < 1e-9);
        // caught (measured from the press)
        QVERIFY(qAbs(r.follow(1.37, 3, 0) - (1.37 - 3 / W)) < 1e-9);
    }

    void rubberBandsAndCatchesAlongTheCurve()
    {
        PagerRules r;
        setUp(r, -1, 3);
        // past the ends the strip moves less than the finger, and never a page or more
        const qreal over = r.banded(3.5);
        QVERIFY(over > 3 && over < 3.5);
        QVERIFY(r.banded(10) < 4);
        QVERIFY(r.banded(-1.5) < -1 && r.banded(-1.5) > -1.5);
        // inside, nothing changes
        QCOMPARE(r.banded(2.25), 2.25);
        QCOMPARE(r.unbanded(2.25), 2.25);
        // a strip caught at its displayed overshoot continues along the curve
        for (qreal shown : {-1.02, -1.2, -1.45, 3.01, 3.2, 3.45})
            QVERIFY2(qAbs(r.banded(r.unbanded(shown)) - shown) < 1e-9, qPrintable(QString::number(shown)));
        // edit mode: no Today / App Library, so the ends move in
        setUp(r, 0, 2);
        QVERIFY(r.banded(-0.3) < 0 && r.banded(-0.3) > -0.3);
    }

    void flickGoesOnePageEitherWay()
    {
        PagerRules r;
        setUp(r, -1, 3);
        // 40 pt at ~1.5 pages/s (590 pt/s), from rest on page 1
        QCOMPARE(r.releaseTarget(1, 1.07, 1.5, -40, 0, 1), 2.0);
        QCOMPARE(r.releaseTarget(1, 0.93, -1.5, 40, 0, 1), 0.0);
        // a quick flick that has hardly moved the page (no jump at the slop) still pages: the
        // finger's travel counts
        QCOMPARE(r.releaseTarget(1, 1.0, 1.5, -12, 0, 1), 2.0);
        // too short (under flickTravel) or too slow: the projection decides; a slow one stays
        QCOMPARE(r.releaseTarget(1, 1.01, 0.3, -5, 0, 1), 1.0);
        QCOMPARE(r.releaseTarget(1, 1.1, 0.2, -40, 0, 1), 1.0);
        // ... and a fast one goes where it is carried (half a page or more)
        QCOMPARE(r.releaseTarget(1, 1.01, 1.5, -5, 0, 1), 2.0);
        // a steep stroke is not a flick: the projection decides
        QCOMPARE(r.releaseTarget(1, 1.05, 0.3, -20, 60, 1), 1.0);
    }

    void releaseIsMirrorSymmetric()
    {
        PagerRules r;
        setUp(r, -1, 3);
        for (qreal v : {0.0, 0.3, 0.7, 1.5, 4.0})
            for (qreal at : {0.05, 0.3, 0.49, 0.51, 0.55, 0.9})
                for (qreal travel : {0.0, 5.0, 40.0}) {
                    const qreal next = r.releaseTarget(1, 1 + at, v, -travel, 0, NaN) - 1;
                    const qreal prev = r.releaseTarget(1, 1 - at, -v, travel, 0, NaN) - 1;
                    QVERIFY2(next == -prev, qPrintable(QStringLiteral("v %1 at %2 travel %3: %4 vs %5")
                                                         .arg(v).arg(at).arg(travel).arg(next).arg(prev)));
                }
    }

    void atMostOnePageFromWhereTheStrokeStarted()
    {
        PagerRules r;
        setUp(r, -1, 3);
        // a hard flick from rest: one page
        QCOMPARE(r.releaseTarget(1, 1.4, 8, -150, 0, 1), 2.0);
        // a second flick that caught the first one settling to 2 counts from 2: two flicks, two pages
        QCOMPARE(r.releaseTarget(1.6, 1.7, 2, -40, 0, 2), 3.0);
        // caught on the way to 2 and lifted without a flick: the nearest page
        QCOMPARE(r.releaseTarget(1.3, 1.3, 0, 0, 0, 2), 1.0);
        QCOMPARE(r.releaseTarget(1.7, 1.7, 0, 0, 0, 2), 2.0);
        // NaN `from`: the page the stroke started nearest to
        QCOMPARE(r.releaseTarget(0.9, 1.2, 0, -100, 0, NaN), 1.0);
    }

    void settleVelocityIsCappedNotFlipped()
    {
        PagerRules r;
        setUp(r, -1, 3);
        r.setProperty("springResponse", 0.30);
        const qreal omega = 2 * M_PI / 0.30;
        QCOMPARE(r.settleVelocity(2, 1.5, 1.0), 1.0);                     // slow: as it is
        QVERIFY(qAbs(r.settleVelocity(2, 1.9, 20) - omega * 0.1) < 1e-9);   // fast: capped
        QVERIFY(qAbs(r.settleVelocity(1, 1.1, -20) + omega * 0.1) < 1e-9);
        QCOMPARE(r.settleVelocity(2, 2, 5), 0.0);                          // already there
    }
};

QTEST_GUILESS_MAIN(TestPagerRules)
#include "tst_pagerrules.moc"
