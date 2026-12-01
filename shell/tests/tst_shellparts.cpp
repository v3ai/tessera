// SPDX-License-Identifier: GPL-3.0-or-later
// Pure parts of the shell's C++ helpers (no window, no bus).
#include <QImage>
#include <QTemporaryDir>
#include <QtTest>

#include "backdropsampler.h"
#include "smsnotifier.h"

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

    void numbersNormalizeLikeTheMessagesStore()
    {
        QCOMPARE(SmsNotifier::normalize(QStringLiteral(" +1 (555) 010-0100 ")), QStringLiteral("+15550100100"));
        QCOMPARE(SmsNotifier::normalize(QStringLiteral("0049 151 23")), QStringLiteral("004915123"));
        QCOMPARE(SmsNotifier::normalize(QStringLiteral("BANK")), QStringLiteral("BANK"));
        QVERIFY(SmsNotifier::sameNumber(QStringLiteral("+44 20 7946 0000"), QStringLiteral("020 7946 0000")));
        QVERIFY(!SmsNotifier::sameNumber(QStringLiteral("112"), QStringLiteral("0112")));
        QVERIFY(!SmsNotifier::sameNumber(QStringLiteral("BANK"), QStringLiteral("bank1")));
        QVERIFY(!SmsNotifier::sameNumber(QString(), QString()));
    }

    void namesComeFromVcards()
    {
        const QByteArray vcf =
            "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Camille Durand\r\nN:Durand;Camille;;;\r\n"
            "TEL;TYPE=cell:+33 6 12 34 56 78\r\nEND:VCARD\r\n"
            "BEGIN:VCARD\nVERSION:4.0\nN:Okafor;Ada;;;\nTEL;VALUE=uri:tel:+1-555-0100\nEND:VCARD\n"
            "BEGIN:VCARD\nFN:Long\n  Name\nTEL:+1 555 0199\nEND:VCARD\n";
        QCOMPARE(SmsNotifier::nameInVcf(vcf, QStringLiteral("0612345678")), QStringLiteral("Camille Durand"));
        QCOMPARE(SmsNotifier::nameInVcf(vcf, QStringLiteral("+15550100")), QStringLiteral("Ada Okafor"));
        QCOMPARE(SmsNotifier::nameInVcf(vcf, QStringLiteral("+15550199")), QStringLiteral("Long Name"));
        QCOMPARE(SmsNotifier::nameInVcf(vcf, QStringLiteral("+15550000")), QString());
    }

    void displayNameReadsTheContactDirs()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QFile f(dir.filePath(QStringLiteral("people.vcf")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\nFN:Mira Patel\nTEL:+1 555 0142\nEND:VCARD\n");
        f.close();
        SmsNotifier n;
        n.setContactDirs({dir.path(), dir.filePath(QStringLiteral("missing"))});
        QCOMPARE(n.displayName(QStringLiteral("+15550142")), QStringLiteral("Mira Patel"));
        QCOMPARE(n.displayName(QStringLiteral(" +1 555 0999 ")), QStringLiteral("+1 555 0999"));
    }
};

QTEST_GUILESS_MAIN(TestShellParts)
#include "tst_shellparts.moc"
