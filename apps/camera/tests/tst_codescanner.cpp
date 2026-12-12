// SPDX-License-Identifier: GPL-3.0-or-later
// CodeScanner: eSIM QR codes in pictures and preview frames.
#include "codescanner.h"

#include <QPainter>
#include <QSignalSpy>
#include <QVideoFrameFormat>
#include <QtTest>

#ifdef CAMERA_TEST_ZXING
#include <ZXing/BitMatrix.h>
#include <ZXing/MultiFormatWriter.h>
#endif

static const QString kCode = QStringLiteral("LPA:1$smdp.example.com$ABCD-1234-EFGH");

class TstCodeScanner : public QObject
{
    Q_OBJECT

    // A QR code somewhere in a grey picture, like a phone looking at a screen.
    static QImage picture(const QString &text, QSize size, int side)
    {
        QImage img(size, QImage::Format_RGB32);
        img.fill(QColor(120, 120, 120));
#ifdef CAMERA_TEST_ZXING
        const auto bits = ZXing::MultiFormatWriter(ZXing::BarcodeFormat::QRCode).setMargin(4).encode(text.toStdString(), side, side);
        const auto grey = ZXing::ToMatrix<uint8_t>(bits);
        const QImage qr(grey.data(), grey.width(), grey.height(), grey.width(), QImage::Format_Grayscale8);
        QPainter(&img).drawImage((size.width() - side) / 2, (size.height() - side) / 3, qr);
#else
        Q_UNUSED(text)
        Q_UNUSED(side)
#endif
        return img;
    }
    static QVideoFrame nv12(const QImage &img)
    {
        QVideoFrame f(QVideoFrameFormat(img.size(), QVideoFrameFormat::Format_NV12));
        if (!f.map(QVideoFrame::WriteOnly))
            return {};
        const QImage grey = img.convertToFormat(QImage::Format_Grayscale8);
        for (int y = 0; y < grey.height(); ++y)
            memcpy(f.bits(0) + y * f.bytesPerLine(0), grey.constScanLine(y), size_t(grey.width()));
        memset(f.bits(1), 128, size_t(f.mappedBytes(1)));
        f.unmap();
        return f;
    }

private Q_SLOTS:
    void whatIsAnEsimCode()
    {
        QVERIFY(CodeScanner::isEsimCode(kCode));
        QVERIFY(CodeScanner::isEsimCode("lpa:1$smdp.example.com$"));
        QVERIFY(CodeScanner::isEsimCode("LPA:1$smdp.example.com$ABC$$1"));
        QVERIFY(CodeScanner::isEsimCode("LPA:1$smdp.example.com$ABC$1.3.6.1$1"));
        QVERIFY(!CodeScanner::isEsimCode("https://example.com/LPA:1$a$b"));
        QVERIFY(!CodeScanner::isEsimCode("LPA:1$smdp.example.com$A B"));
        QVERIFY(!CodeScanner::isEsimCode("LPA:2$smdp.example.com$ABC"));
        QVERIFY(!CodeScanner::isEsimCode(QString()));
    }

    void readsPictures()
    {
        if (!CodeScanner::supported())
            QSKIP("built without zxing-cpp");
        QCOMPARE(CodeScanner::decode(picture(kCode, {640, 480}, 240)), kCode);
        QCOMPARE(CodeScanner::decode(picture(kCode, {4000, 2256}, 1200)), kCode);      // a full-size frame
        QCOMPARE(CodeScanner::decode(picture("https://example.com", {640, 480}, 240)), QString("https://example.com"));
        QImage blank(640, 480, QImage::Format_RGB32);
        blank.fill(Qt::gray);
        QCOMPARE(CodeScanner::decode(blank), QString());
        QCOMPARE(CodeScanner::decode(QImage()), QString());
        QCOMPARE(CodeScanner::decode(nv12(picture(kCode, {1280, 720}, 400))), kCode);
        QCOMPARE(CodeScanner::decode(QVideoFrame()), QString());
    }

    void offersWhatTheSinkShows()
    {
        if (!CodeScanner::supported())
            QSKIP("built without zxing-cpp");
        QVideoSink sink;
        CodeScanner s;
        s.setVideoSink(&sink);
        s.setProperty("interval", 0);
        s.setProperty("holdMs", 300);
        const QVideoFrame frame = nv12(picture(kCode, {1280, 720}, 400));
        sink.setVideoFrame(frame);                         // not active: not looked at
        QTest::qWait(100);
        QCOMPARE(s.esimCode(), QString());
        s.setActive(true);
        sink.setVideoFrame(nv12(picture("https://example.com", {1280, 720}, 400)));
        QTest::qWait(300);
        QCOMPARE(s.esimCode(), QString());                 // other codes are ignored
        sink.setVideoFrame(frame);
        QTRY_COMPARE_WITH_TIMEOUT(s.esimCode(), kCode, 10000);
        QTRY_COMPARE_WITH_TIMEOUT(s.esimCode(), QString(), 10000);   // out of the picture
    }

    void reportAndOpen()
    {
        CodeScanner s;
        QSignalSpy opened(&s, &CodeScanner::opened);
        s.report(kCode);
        QCOMPARE(s.esimCode(), QString());                 // inactive
        s.setActive(true);
        QVERIFY(!s.openEsim());
        s.report(kCode);
        QCOMPARE(s.esimCode(), kCode);
        QVERIFY(s.openEsim());                             // mock mode: only recorded
        QCOMPARE(opened.count(), 1);
        QCOMPARE(opened.first().first().toString(), kCode);
        s.setActive(false);
        QCOMPARE(s.esimCode(), QString());
    }
};

QTEST_MAIN(TstCodeScanner)
#include "tst_codescanner.moc"
