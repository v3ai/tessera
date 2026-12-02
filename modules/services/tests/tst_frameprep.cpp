// SPDX-License-Identifier: GPL-3.0-or-later
// FramePrep (docs/specs/biometrics.md 6.1, 6.2): libcamera's orientation turned into the right Qt
// transform (the face preview showed the Fairphone 4 front camera upside down because its Rotation of
// 90 was applied clockwise), dark frames lifted, the enrolment preview mirrored exactly once.
#include <QTest>

#include "fakeface.h"
#include "frameprep.h"

using namespace FakeFace;

namespace {
// A 4 x 2 frame, red in the left column, green at the top-right pixel, the rest black.
QImage marked()
{
    QImage img(4, 2, QImage::Format_RGB888);
    img.fill(Qt::black);
    img.setPixelColor(0, 0, Qt::red);
    img.setPixelColor(0, 1, Qt::red);
    img.setPixelColor(3, 0, Qt::green);
    return img;
}

QColor at(const QImage &img, int x, int y)
{
    return img.pixelColor(x, y);
}

double meanLuma(const QImage &img)
{
    return FramePrep::lumaStats(img.convertToFormat(QImage::Format_RGB888)).mean;
}
} // namespace

class TestFramePrep : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void exifOrientations()
    {
        using FramePrep::Orientation;
        QCOMPARE(FramePrep::fromExif(1), (Orientation{0, false}));
        QCOMPARE(FramePrep::fromExif(2), (Orientation{0, true}));
        QCOMPARE(FramePrep::fromExif(3), (Orientation{180, false}));
        QCOMPARE(FramePrep::fromExif(4), (Orientation{180, true}));
        QCOMPARE(FramePrep::fromExif(5), (Orientation{90, true}));
        QCOMPARE(FramePrep::fromExif(6), (Orientation{270, false}));
        QCOMPARE(FramePrep::fromExif(7), (Orientation{270, true}));
        QCOMPARE(FramePrep::fromExif(8), (Orientation{90, false}));
        QCOMPARE(FramePrep::fromExif(0), (Orientation{0, false}));
        QCOMPARE(FramePrep::fromRotation(90), (Orientation{90, false}));
        QCOMPARE(FramePrep::fromRotation(-90), (Orientation{270, false}));
        QCOMPARE(FramePrep::fromRotation(45), (Orientation{0, false}));
        QCOMPARE(FramePrep::describe(FramePrep::fromRotation(90)), QStringLiteral("rotate 90 ccw"));
        QCOMPARE(FramePrep::describe({}), QStringLiteral("upright"));
    }

    // properties::Rotation 90 (the FP4 front sensor) means a quarter turn counter-clockwise: the left
    // column ends up at the bottom. Applying it clockwise is what turned the face preview upside down.
    void rotationIsCounterClockwise()
    {
        QCOMPARE(FramePrep::clockwiseDegrees(FramePrep::fromRotation(90)), 270);
        QCOMPARE(FramePrep::clockwiseDegrees(FramePrep::fromRotation(270)), 90);
        const QImage up = FramePrep::upright(marked(), FramePrep::fromRotation(90));
        QCOMPARE(up.size(), QSize(2, 4));
        QCOMPARE(up.format(), QImage::Format_RGB888);
        QCOMPARE(at(up, 0, 3), QColor(Qt::red));
        QCOMPARE(at(up, 1, 3), QColor(Qt::red));
        QCOMPARE(at(up, 0, 0), QColor(Qt::green)); // top-right corner went to the top-left
        // The rear sensor's 270: a quarter turn clockwise, the left column on top.
        const QImage back = FramePrep::upright(marked(), FramePrep::fromRotation(270));
        QCOMPARE(at(back, 0, 0), QColor(Qt::red));
        QCOMPARE(at(back, 1, 0), QColor(Qt::red));
        QCOMPARE(at(back, 1, 3), QColor(Qt::green));
        // 180: upside down and back.
        const QImage half = FramePrep::upright(marked(), FramePrep::fromRotation(180));
        QCOMPARE(at(half, 3, 0), QColor(Qt::red));
        QCOMPARE(at(half, 0, 1), QColor(Qt::green));
    }

    // Mirrored orientations flip first (EXIF 5 is a transpose, 7 a transverse).
    void mirroredOrientations()
    {
        const QImage t = FramePrep::upright(marked(), FramePrep::fromExif(5));
        QCOMPARE(t.size(), QSize(2, 4));
        QCOMPARE(at(t, 0, 0), QColor(Qt::red));   // (0,0) stays
        QCOMPARE(at(t, 1, 0), QColor(Qt::red));   // (0,1) -> (1,0)
        QCOMPARE(at(t, 0, 3), QColor(Qt::green)); // (3,0) -> (0,3)
        const QImage v = FramePrep::upright(marked(), FramePrep::fromExif(4));
        QCOMPARE(at(v, 0, 0), QColor(Qt::red));   // a vertical flip
        QCOMPARE(at(v, 3, 1), QColor(Qt::green));
        const QImage m = FramePrep::upright(marked(), FramePrep::fromExif(2));
        QCOMPARE(at(m, 3, 0), QColor(Qt::red));
        QCOMPARE(at(m, 0, 0), QColor(Qt::green));
    }

    // Every orientation the pipeline can report turns the card captured that way back upright.
    void cardComesBackUpright_data()
    {
        QTest::addColumn<int>("exif");
        for (int e = 1; e <= 8; ++e)
            QTest::addRow("exif %d", e) << e;
    }
    void cardComesBackUpright()
    {
        QFETCH(int, exif);
        const FramePrep::Orientation o = FramePrep::fromExif(exif);
        const QImage card = testCard();
        const QImage raw = card.transformed(FramePrep::uprightTransform(o).inverted()).convertToFormat(QImage::Format_RGB888);
        if (exif != 1)
            QVERIFY(!CardModel::isFace(raw)); // turned or flipped: no face for the detector
        const QImage up = FramePrep::upright(raw, o);
        QCOMPARE(up, card);
        QVERIFY(CardModel::isFace(up));
    }

    void keepsFrameText()
    {
        QImage raw = marked();
        raw.setText(QStringLiteral("face"), QStringLiteral("0,0,0"));
        QCOMPARE(FramePrep::upright(raw, FramePrep::fromRotation(90)).text(QStringLiteral("face")),
                 QStringLiteral("0,0,0"));
        QCOMPARE(FramePrep::upright(raw, {}).text(QStringLiteral("face")), QStringLiteral("0,0,0"));
    }

    void lumaStats()
    {
        QImage img(100, 100, QImage::Format_RGB888);
        img.fill(QColor(50, 50, 50));
        QImage white = img.copy();
        white.fill(Qt::white);
        FramePrep::LumaStats s = FramePrep::lumaStats(img);
        QCOMPARE(qRound(s.mean), 50);
        QCOMPARE(s.low, 50);
        QCOMPARE(s.high, 50);
        s = FramePrep::lumaStats(white);
        QCOMPARE(qRound(s.mean), 255);
        QCOMPARE(FramePrep::lumaStats(QImage()).mean, 0.0);
    }

    // A frame in dim light comes out near the target brightness with its order of tones kept.
    void darkFrameIsLifted()
    {
        QImage dark = asCaptured(testCard(), 0, 0.18);
        const double before = meanLuma(dark);
        QVERIFY2(before < 35, qPrintable(QString::number(before)));
        QVERIFY(!CardModel::isFace(dark)); // too dim for the detector
        const FramePrep::Normalised n = FramePrep::normalise(dark);
        QVERIFY(n.applied);
        QCOMPARE(qRound(n.before), qRound(before));
        QVERIFY2(n.after >= 85 && n.after <= 140, qPrintable(QString::number(n.after)));
        QCOMPARE(qRound(meanLuma(dark)), qRound(n.after));
        QVERIFY(lumaAt(dark, Card::kFace.x(), Card::kFace.y()) > lumaAt(dark, Card::kRightEye.x(), Card::kRightEye.y()) + 40);
        QVERIFY(CardModel::isFace(dark)); // and now the face is there
        QCOMPARE(FramePrep::judgedLuma(n), n.after);
    }

    void brightFrameIsLeftAlone()
    {
        QImage card = testCard();
        const QImage copy = card.copy();
        const FramePrep::Normalised n = FramePrep::normalise(card);
        QVERIFY(!n.applied);
        QCOMPARE(n.before, n.after);
        QCOMPARE(card, copy);
    }

    // A flat dark frame stays a flat grey (not clipped to black); a nearly black one is judged by its
    // own light, so the scan can still say "too dark".
    void flatAndBlackFrames()
    {
        QImage flat(64, 64, QImage::Format_RGB888);
        flat.fill(QColor(40, 40, 40));
        const FramePrep::Normalised f = FramePrep::normalise(flat);
        QVERIFY(f.applied);
        QVERIFY(f.after > 40);
        QCOMPARE(flat.pixelColor(10, 10), flat.pixelColor(50, 50));

        QImage black(64, 64, QImage::Format_RGB888);
        black.fill(QColor(6, 6, 6));
        const FramePrep::Normalised b = FramePrep::normalise(black);
        QVERIFY(b.applied);
        QCOMPARE(FramePrep::judgedLuma(b), b.before);
        QVERIFY(FramePrep::judgedLuma(b) < 35);
    }

    // The preview is the centre square of the upright frame, mirrored once: the red marker (image
    // left) shows on the right, as in a mirror.
    void previewIsMirroredOnce()
    {
        const QImage p = FramePrep::previewImage(testCard(), 240);
        QCOMPARE(p.size(), QSize(240, 240));
        // card y 100..140 -> square starts at y 80, scale 0.5 -> y 10..30
        QVERIFY(reddish(p.pixel(240 - 15, 20)));
        QVERIFY(bluish(p.pixel(15, 20)));
        QVERIFY(FramePrep::previewImage(QImage(), 240).isNull());
    }
};

QTEST_GUILESS_MAIN(TestFramePrep)
#include "tst_frameprep.moc"
