// SPDX-License-Identifier: GPL-3.0-or-later
#include <QImage>
#include <QPainter>
#include <QTemporaryDir>
#include <QTest>

#include "artpalette.h"

// Background colours of the Now Playing card from synthetic cover images.
class TestPalette : public QObject
{
    Q_OBJECT

    static void checkClamped(const QColor &c)
    {
        float h, s, l;
        c.toHsl().getHslF(&h, &s, &l);
        QVERIFY2(l >= ArtPalette::kMinLightness - 0.01f && l <= ArtPalette::kMaxLightness + 0.01f,
                 qPrintable(QStringLiteral("lightness %1").arg(l)));
        QVERIFY2(s <= ArtPalette::kMaxSaturation + 0.01f, qPrintable(QStringLiteral("saturation %1").arg(s)));
    }
    static float hueOf(const QColor &c)
    {
        float h, s, l;
        c.toHsl().getHslF(&h, &s, &l);
        return h;
    }
    static bool near(float a, float b, float tol)
    {
        const float d = std::abs(a - b);
        return std::min(d, 1.0f - d) <= tol;
    }

private Q_SLOTS:
    void dominantAndSecondHue()
    {
        // 70 % red, 25 % blue, 5 % white.
        QImage img(100, 100, QImage::Format_RGB32);
        img.fill(QColor(220, 30, 30));
        QPainter p(&img);
        p.fillRect(0, 70, 100, 25, QColor(30, 60, 220));
        p.fillRect(0, 95, 100, 5, Qt::white);
        p.end();
        const QList<QColor> c = ArtPalette::fromImage(img);
        QCOMPARE(c.size(), 2);
        QVERIFY(near(hueOf(c[0]), 0.0f, 0.03f));                 // red first
        QVERIFY(near(hueOf(c[1]), hueOf(QColor(30, 60, 220)), 0.04f));
        checkClamped(c[0]);
        checkClamped(c[1]);
    }

    void lightAndDarkImagesAreClamped()
    {
        QImage pale(40, 40, QImage::Format_RGB32);
        pale.fill(QColor(250, 210, 230));            // very light pink
        const QList<QColor> a = ArtPalette::fromImage(pale);
        QCOMPARE(a.size(), 2);
        checkClamped(a[0]);
        checkClamped(a[1]);

        QImage dark(40, 40, QImage::Format_RGB32);
        dark.fill(QColor(20, 40, 25));               // near-black green
        const QList<QColor> b = ArtPalette::fromImage(dark);
        checkClamped(b[0]);
        checkClamped(b[1]);

        QImage loud(40, 40, QImage::Format_RGB32);
        loud.fill(QColor(0, 255, 0));                // fully saturated
        const QList<QColor> c = ArtPalette::fromImage(loud);
        checkClamped(c[0]);
        QVERIFY(near(hueOf(c[0]), 1.0f / 3.0f, 0.03f));
    }

    void greyImageGivesGreys()
    {
        QImage grey(40, 40, QImage::Format_RGB32);
        grey.fill(QColor(128, 128, 128));
        const QList<QColor> c = ArtPalette::fromImage(grey);
        QCOMPARE(c.size(), 2);
        checkClamped(c[0]);
        QVERIFY(c[0].hslSaturationF() < 0.05f);
    }

    void seedColours()
    {
        const QList<QColor> c = ArtPalette::fromSeed(0.56);
        QCOMPARE(c.size(), 2);
        checkClamped(c[0]);
        checkClamped(c[1]);
        QVERIFY(near(hueOf(c[0]), 0.56f, 0.01f));
        QVERIFY(c != ArtPalette::fromSeed(0.07));
        QCOMPARE(ArtPalette::fromSeed(0.56), ArtPalette::fromSeed(1.56));   // stable
    }

    void colorsFromFileAndFallback()
    {
        QTemporaryDir dir;
        const QString path = dir.path() + QStringLiteral("/cover.png");
        QImage img(300, 300, QImage::Format_RGB32);
        img.fill(QColor(240, 160, 20));                // orange
        QVERIFY(img.save(path));
        ArtPalette pal;
        const QVariantList v = pal.colors(QUrl::fromLocalFile(path), 0.7);
        QCOMPARE(v.size(), 2);
        const QColor first = v[0].value<QColor>();
        QVERIFY(near(hueOf(first), hueOf(QColor(240, 160, 20)), 0.03f));
        // Cached: the file may go away.
        QVERIFY(QFile::remove(path));
        QCOMPARE(pal.colors(QUrl::fromLocalFile(path), 0.7).at(0).value<QColor>(), first);
        // No picture: the seed hue.
        const QColor seeded = pal.colors(QUrl(), 0.7).at(0).value<QColor>();
        QVERIFY(near(hueOf(seeded), 0.7f, 0.01f));
        // An unreadable file falls back too.
        const QColor missing = pal.colors(QUrl::fromLocalFile(dir.path() + "/nope.png"), 0.7).at(0).value<QColor>();
        QCOMPARE(missing, seeded);
    }
};

QTEST_GUILESS_MAIN(TestPalette)
#include "tst_palette.moc"
