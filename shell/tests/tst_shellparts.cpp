// SPDX-License-Identifier: GPL-3.0-or-later
// Pure parts of the shell's C++ helpers (no window, no bus).
#include <QImage>
#include <QTemporaryDir>
#include <QtTest>

#include "backdropsampler.h"

class TestShellParts : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void luminanceOfSolidLayers()
    {
        QImage white(8, 8, QImage::Format_ARGB32_Premultiplied);
        white.fill(Qt::white);
        QImage black(8, 8, QImage::Format_ARGB32_Premultiplied);
        black.fill(Qt::black);
        const QRectF all(0, 0, 8, 8);
        QCOMPARE(BackdropSampler::compositeLuminance({white}, {all}), 1.0);
        QCOMPARE(BackdropSampler::compositeLuminance({black}, {all}), 0.0);
        QCOMPARE(BackdropSampler::compositeLuminance({}, {}), 0.0);
        // Top layer wins where it is opaque.
        QCOMPARE(BackdropSampler::compositeLuminance({white, black}, {all, all}), 0.0);
    }

    void luminanceCompositesTranslucentLayersOverBlack()
    {
        QImage clear(8, 8, QImage::Format_ARGB32_Premultiplied);
        clear.fill(Qt::transparent);
        QCOMPARE(BackdropSampler::compositeLuminance({clear}, {QRectF(0, 0, 8, 8)}), 0.0);
        // 50 % black over white: 0.5.
        QImage white(8, 8, QImage::Format_ARGB32_Premultiplied);
        white.fill(Qt::white);
        QImage veil(8, 8, QImage::Format_ARGB32_Premultiplied);
        veil.fill(QColor(0, 0, 0, 128));
        QVERIFY(qAbs(BackdropSampler::compositeLuminance({white, veil}, {QRectF(0, 0, 8, 8), QRectF(0, 0, 8, 8)}) - 0.5) < 0.01);
    }

    void luminanceOnlyCountsTheRegion()
    {
        // White top strip, black below: a region over the strip reads 1.
        QImage img(10, 20, QImage::Format_ARGB32_Premultiplied);
        img.fill(Qt::black);
        for (int y = 0; y < 4; ++y)
            for (int x = 0; x < 10; ++x)
                img.setPixel(x, y, qRgb(255, 255, 255));
        QCOMPARE(BackdropSampler::compositeLuminance({img}, {QRectF(0, 0, 10, 4)}), 1.0);
        QCOMPARE(BackdropSampler::compositeLuminance({img}, {QRectF(0, 10, 10, 10)}), 0.0);
        // Green weighs most (gamma-space luma).
        QImage green(4, 4, QImage::Format_ARGB32_Premultiplied);
        green.fill(QColor(0, 255, 0));
        QVERIFY(qAbs(BackdropSampler::compositeLuminance({green}, {QRectF(0, 0, 4, 4)}) - 0.7152) < 0.001);
    }
};

QTEST_GUILESS_MAIN(TestShellParts)
#include "tst_shellparts.moc"
