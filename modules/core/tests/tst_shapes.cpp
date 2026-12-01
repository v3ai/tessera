// SPDX-License-Identifier: GPL-3.0-or-later
// ContinuousRect geometry (foundations 6.1).
#include <QImage>
#include <QPainter>
#include <QTest>

#include "continuousrect.h"

class TestShapes : public QObject
{
    Q_OBJECT

    static QImage render(const QPainterPath &path, int w = 100, int h = 100)
    {
        QImage img(w, h, QImage::Format_ARGB32_Premultiplied);
        img.fill(Qt::transparent);
        QPainter p(&img);
        p.setRenderHint(QPainter::Antialiasing);
        p.fillPath(path, Qt::black);
        return img;
    }

    static qreal coverage(const QImage &img, const QRect &r)
    {
        qreal sum = 0;
        for (int y = r.top(); y <= r.bottom(); ++y)
            for (int x = r.left(); x <= r.right(); ++x)
                sum += qAlpha(img.pixel(x, y)) / 255.0;
        return sum;
    }

private Q_SLOTS:
    void cornerIsSofterThanACircle()
    {
        const QImage cont = render(ContinuousRect::path(QRectF(0, 0, 100, 100), 24));
        QPainterPath circlePath;
        circlePath.addRoundedRect(QRectF(0, 0, 100, 100), 24, 24);
        const QImage circle = render(circlePath);
        QCOMPARE(qAlpha(cont.pixel(50, 1)), 255);
        QCOMPARE(qAlpha(cont.pixel(50, 50)), 255);
        QCOMPARE(qAlpha(cont.pixel(1, 1)), 0);
        // The curve starts 1.528 r from the corner: at x = 30 the circle is already straight,
        // the continuous corner is still rising.
        QCOMPARE(qAlpha(circle.pixel(30, 0)), 255);
        QVERIFY(qAlpha(cont.pixel(30, 0)) < 255);
        // Less of the corner square is covered, at every corner.
        const QRect corners[4] = {QRect(0, 0, 40, 40), QRect(60, 0, 40, 40), QRect(60, 60, 40, 40), QRect(0, 60, 40, 40)};
        for (const QRect &r : corners)
            QVERIFY2(coverage(cont, r) < coverage(circle, r) - 3, // analytic: 130.0 vs 123.6 pt² cut away
                     qPrintable(QStringLiteral("%1 vs %2").arg(coverage(cont, r)).arg(coverage(circle, r))));
        // Same circle in the middle of the turn: the 45 degree point is on the arc of radius 24.
        const qreal k = 24 - 24 / M_SQRT2;  // 7.03
        QVERIFY(qAlpha(cont.pixel(int(k) + 2, int(k) + 2)) == 255);
        QVERIFY(qAlpha(cont.pixel(int(k) - 2, int(k) - 2)) == 0);
        // Symmetric.
        for (int i = 0; i < 100; i += 7)
            QCOMPARE(qAlpha(cont.pixel(i, 3)), qAlpha(cont.pixel(99 - i, 96)));
    }

    void smoothingZeroIsACircle()
    {
        const QImage cont = render(ContinuousRect::path(QRectF(0, 0, 100, 100), 24, 0));
        QPainterPath circlePath;
        circlePath.addRoundedRect(QRectF(0, 0, 100, 100), 24, 24);
        const QImage circle = render(circlePath);
        QVERIFY(qAbs(coverage(cont, QRect(0, 0, 40, 40)) - coverage(circle, QRect(0, 0, 40, 40))) < 2);
    }

    void capsuleIsSemicircular()
    {
        // radius >= half the height: plain semicircle ends, no overshoot or kinks.
        const QPainterPath pill = ContinuousRect::path(QRectF(0, 0, 120, 40), 40);
        QVERIFY(pill.contains(QPointF(60, 1)));
        QVERIFY(pill.contains(QPointF(1, 20)));
        QVERIFY(!pill.contains(QPointF(2, 2)));
        QCOMPARE(pill.boundingRect().toRect(), QRect(0, 0, 120, 40));
        QPainterPath circlePath;
        circlePath.addRoundedRect(QRectF(0, 0, 120, 40), 20, 20);
        QVERIFY(qAbs(coverage(render(pill, 120, 40), QRect(0, 0, 20, 40))
                     - coverage(render(circlePath, 120, 40), QRect(0, 0, 20, 40))) < 2);
    }

    void perCornerRadii()
    {
        const qreal radii[4] = {0, 30, 0, 30};
        const QImage img = render(ContinuousRect::path(QRectF(0, 0, 100, 100), radii, 0.6));
        QCOMPARE(qAlpha(img.pixel(0, 0)), 255);
        QCOMPARE(qAlpha(img.pixel(99, 99)), 255);
        QCOMPARE(qAlpha(img.pixel(99, 0)), 0);
        QCOMPARE(qAlpha(img.pixel(0, 99)), 0);
    }

    void superellipseMatchesTile()
    {
        const QPainterPath se = ContinuousRect::superellipsePath(QRectF(0, 0, 60, 60));
        QVERIFY(se.contains(QPointF(30, 0.5)));
        QVERIFY(se.contains(QPointF(30, 30)));
        QVERIFY(!se.contains(QPointF(1.5, 1.5)));
        QCOMPARE(se.boundingRect().toRect(), QRect(0, 0, 60, 60));
    }
};

QTEST_GUILESS_MAIN(TestShapes)
#include "tst_shapes.moc"
