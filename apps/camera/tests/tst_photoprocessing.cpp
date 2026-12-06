// SPDX-License-Identifier: GPL-3.0-or-later
// The photo path from frame to file: rotation, digital zoom and frame-shape crops (pure geometry,
// no resampling) and the single JPEG encode.
#include <QBuffer>
#include <QImage>
#include <QImageReader>
#include <QPainter>
#include <QTest>

#include "photoprocessing.h"

using namespace PhotoProcessing;

namespace {

// A sensor-like landscape frame with a marker in the top-left corner (red) and one in the
// top-right corner (blue), so rotations can be told apart.
QImage sensorFrame(int w, int h)
{
    QImage img(w, h, QImage::Format_RGB32);
    img.fill(Qt::gray);
    QPainter p(&img);
    p.fillRect(0, 0, 8, 8, Qt::red);
    p.fillRect(w - 8, 0, 8, 8, Qt::blue);
    return img;
}

// Sum of absolute channel differences between two equal-sized images, per pixel.
double meanError(const QImage &a, const QImage &b)
{
    const QImage x = a.convertToFormat(QImage::Format_RGB32), y = b.convertToFormat(QImage::Format_RGB32);
    double sum = 0;
    for (int row = 0; row < x.height(); ++row) {
        const auto *p = reinterpret_cast<const QRgb *>(x.constScanLine(row));
        const auto *q = reinterpret_cast<const QRgb *>(y.constScanLine(row));
        for (int col = 0; col < x.width(); ++col)
            sum += qAbs(qRed(p[col]) - qRed(q[col])) + qAbs(qGreen(p[col]) - qGreen(q[col]))
                   + qAbs(qBlue(p[col]) - qBlue(q[col]));
    }
    return sum / (qreal(x.width()) * x.height());
}

QImage decode(const QByteArray &bytes)
{
    QImage img;
    img.loadFromData(bytes, "JPEG");
    return img;
}

QByteArray encode(const QImage &img, int quality = kJpegQuality)
{
    QByteArray bytes;
    QBuffer buf(&bytes);
    buf.open(QIODevice::WriteOnly);
    return writeJpeg(img, &buf, quality) ? bytes : QByteArray();
}

// Fine detail and noise, like a soft ISP frame at high gain: what a low JPEG quality smears.
QImage detailFrame(int w, int h)
{
    QImage img(w, h, QImage::Format_RGB32);
    quint32 seed = 12345;
    for (int y = 0; y < h; ++y) {
        auto *line = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < w; ++x) {
            seed = seed * 1664525u + 1013904223u;
            const int n = int(seed >> 26);               // 0..63 of noise
            const int v = ((x / 2 + y / 2) % 2 ? 160 : 90) + n;
            line[x] = qRgb(v, qMin(255, v + 20), qMax(0, v - 30));
        }
    }
    return img;
}

} // namespace

class TestPhotoProcessing : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void normalizesRotations()
    {
        QCOMPARE(normalizedRotation(0), 0);
        QCOMPARE(normalizedRotation(90), 90);
        QCOMPARE(normalizedRotation(450), 90);
        QCOMPARE(normalizedRotation(-90), 270);
        QCOMPARE(normalizedRotation(-270), 90);
        QCOMPARE(normalizedRotation(359), 270);
    }

    void cropRects_data()
    {
        QTest::addColumn<QSize>("size");
        QTest::addColumn<qreal>("zoom");
        QTest::addColumn<qreal>("aspect");
        QTest::addColumn<bool>("square");
        QTest::addColumn<QRect>("expected");
        // FP4 main camera after turning upright: 2256 x 4000 (portrait 16:9).
        QTest::newRow("keep") << QSize(2256, 4000) << 1.0 << 0.0 << false << QRect(0, 0, 2256, 4000);
        QTest::newRow("16:9 already") << QSize(2256, 4000) << 1.0 << 16.0 / 9 << false << QRect(0, 0, 2256, 4000);
        QTest::newRow("4:3 from 16:9") << QSize(2256, 4000) << 1.0 << 4.0 / 3 << false << QRect(0, 496, 2256, 3008);
        QTest::newRow("square") << QSize(2256, 4000) << 1.0 << 0.0 << true << QRect(0, 872, 2256, 2256);
        QTest::newRow("square wins over aspect") << QSize(2256, 4000) << 1.0 << 16.0 / 9 << true << QRect(0, 872, 2256, 2256);
        QTest::newRow("zoom 2") << QSize(2256, 4000) << 2.0 << 0.0 << false << QRect(564, 1000, 1128, 2000);
        QTest::newRow("zoom 2 square") << QSize(2256, 4000) << 2.0 << 0.0 << true << QRect(564, 1436, 1128, 1128);
        QTest::newRow("tiny zoom ignored") << QSize(2256, 4000) << 1.005 << 0.0 << false << QRect(0, 0, 2256, 4000);
        // A landscape frame asked for a tall shape trims the width.
        QTest::newRow("16:9 from landscape") << QSize(2592, 1944) << 1.0 << 16.0 / 9 << false << QRect(749, 0, 1094, 1944);
        QTest::newRow("empty") << QSize() << 2.0 << 1.0 << true << QRect(QPoint(0, 0), QSize());
    }

    void cropRects()
    {
        QFETCH(QSize, size);
        QFETCH(qreal, zoom);
        QFETCH(qreal, aspect);
        QFETCH(bool, square);
        QFETCH(QRect, expected);
        QCOMPARE(cropRect(size, zoom, aspect, square), expected);
    }

    // The FP4 back camera: sensor frame landscape, turned 90 degrees clockwise to portrait. The
    // pixels are moved, not resampled: the corners land where a clockwise turn puts them.
    void processTurnsAndCropsWithoutResampling()
    {
        const QImage frame = sensorFrame(400, 226);
        const QImage upright = process(frame, 1.0, 0, 90);
        QCOMPARE(upright.size(), QSize(226, 400));
        QCOMPARE(QColor(upright.pixel(225, 0)), QColor(Qt::red));      // top-left -> top-right
        QCOMPARE(QColor(upright.pixel(225, 399)), QColor(Qt::blue));   // top-right -> bottom-right
        // Same frame through the whole chain: turn, 2x zoom, square.
        const QImage sq = process(frame, 2.0, 0, 90, true);
        QCOMPARE(sq.size(), QSize(113, 113));
        // The crop is an exact copy of the centre of the turned frame.
        const QRect r = cropRect(upright.size(), 2.0, 0, true);
        QCOMPARE(sq, upright.copy(r));
        // Nothing to do: the very same image comes back (no copy, no conversion).
        QCOMPARE(process(frame, 1.0, 0, 0).constBits(), frame.constBits());
        QVERIFY(process(QImage(), 2.0, 1.0, 90).isNull());
    }

    void writesJpegAtTheConfiguredQuality()
    {
        const QImage img = detailFrame(320, 240);
        QByteArray bytes = encode(img);
        QVERIFY(!bytes.isEmpty());
        QBuffer buf(&bytes);
        QImageReader reader(&buf, "jpeg");
        QCOMPARE(reader.format(), QByteArray("jpeg"));
        const QImage back = reader.read();
        QCOMPARE(back.size(), img.size());
        // Closer to the original than the old q92 encode, and far closer than a typical q75.
        const double e95 = meanError(img, back);
        const double e92 = meanError(img, decode(encode(img, 92)));
        const double e75 = meanError(img, decode(encode(img, 75)));
        QVERIFY2(e95 < e92 && e92 < e75, qPrintable(QStringLiteral("%1 %2 %3").arg(e95).arg(e92).arg(e75)));
        QVERIFY(!writeJpeg(QImage(), nullptr));
    }

    // One encode instead of encode + decode + encode: the extra generation the old capture path
    // (save, then turn / crop and save again) added on every back-camera photo is measurable.
    void oneEncodeBeatsTwo()
    {
        const QImage frame = detailFrame(320, 180);
        const QImage target = process(frame, 1.0, 0, 90);
        const QImage once = decode(encode(target));
        const QImage firstPass = decode(encode(frame, 92));
        const QImage twice = decode(encode(process(firstPass, 1.0, 0, 90), 92));
        QCOMPARE(once.size(), target.size());
        QCOMPARE(twice.size(), target.size());
        QVERIFY(meanError(target, once) < meanError(target, twice));
    }
};

QTEST_GUILESS_MAIN(TestPhotoProcessing)
#include "tst_photoprocessing.moc"
